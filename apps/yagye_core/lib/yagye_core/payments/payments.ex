defmodule YagyeCore.Payments do
  @moduledoc false

  require Logger
  require OpenTelemetry.Tracer

  import Ecto.Query

  alias Ecto.Multi
  alias YagyeCore.Customers
  alias YagyeCore.Customers.Rules.VelocityChecker
  alias YagyeCore.Customers.Workers.CustomerBehaviourWorker
  alias YagyeCore.Ledger
  alias YagyeCore.Merchants.Schemas.Merchant
  alias YagyeCore.Outbox

  alias YagyeCore.Payments.Schemas.{
    MomoNetworkConfig,
    Payment,
    PaymentAttempt,
    PaymentEvent,
    PaymentMobileMoneyDetails
  }

  alias YagyeCore.Pricing.Schemas.FeeRecord

  alias YagyeCore.Payments.Workers.{
    PaymentDispatchWorker,
    PaymentStatusCheckWorker,
    PaymentTimeoutWorker
  }

  alias YagyeCore.Portal.AllowlistGuard
  alias YagyeCore.Pricing
  alias YagyeCore.Repo
  alias YagyeCore.Reserves
  alias YagyeCore.Risk.ScoringClient
  alias YagyeCore.Shared.Pagination
  alias YagyeCore.Splits.Workers.SplitDistributorWorker

  # ── Public API ───────────────────────────────────────────────────────────────

  def list_payments(merchant_id, opts \\ []) do
    base = from(p in Payment, where: p.merchant_id == ^merchant_id)
    page = Pagination.paginate(base, :public_id, opts)
    {:ok, %{page | data: attach_fees(page.data)}}
  end

  def create_payment(merchant_id, attrs) do
    customer_ref = Map.get(attrs, :customer_reference) || Map.get(attrs, "customer_reference")

    customer_attrs = %{
      name: Map.get(attrs, :customer_name) || Map.get(attrs, "customer_name"),
      email: Map.get(attrs, :customer_email) || Map.get(attrs, "customer_email"),
      phone: Map.get(attrs, :customer_phone) || Map.get(attrs, "customer_phone"),
      first_seen_via:
        Map.get(attrs, :customer_first_seen_via) ||
          Map.get(attrs, "customer_first_seen_via") ||
          "api"
    }

    with {:ok, customer_id} <- resolve_customer(merchant_id, customer_ref, customer_attrs),
         :ok <- check_velocity(merchant_id, customer_id, attrs),
         {:ok, merchant} <- resolve_merchant(merchant_id),
         :ok <- ensure_merchant_active(merchant),
         :ok <- AllowlistGuard.check_msisdn_rules(merchant.public_id, customer_attrs.phone),
         :ok <- AllowlistGuard.check_email_rules(merchant.public_id, customer_attrs.email),
         risk_attrs <- score_risk_inline(attrs, merchant),
         :ok <- enforce_risk_block(risk_attrs),
         {:ok, {payment, event}} <-
           insert_payment(
             merchant_id,
             attrs |> Map.put(:customer_id, customer_id) |> Map.merge(risk_attrs)
           ),
         {:ok, _job} <- PaymentDispatchWorker.new(%{payment_id: payment.id}) |> Oban.insert() do
      {:ok, {payment, event}}
    end
  end

  defp score_risk_inline(attrs, merchant) do
    cfg = Application.get_env(:yagye_core, :scoring)

    if cfg[:risk_ml_enabled] do
      apply_risk_score(attrs, merchant)
    else
      Task.start(fn -> ScoringClient.score_risk(build_payment_shell(attrs), merchant) end)
      %{}
    end
  end

  defp apply_risk_score(attrs, merchant) do
    now = DateTime.utc_now()

    case ScoringClient.score_risk(build_payment_shell(attrs), merchant) do
      {:ok, %{decision: decision, risk_score: score}} ->
        %{risk_score: score, risk_decision: decision, risk_assessed_at: now}

      {:ok, %{decision: decision, score: score}} ->
        %{risk_score: score, risk_decision: decision, risk_assessed_at: now}

      _ ->
        %{}
    end
  end

  defp build_payment_shell(attrs) do
    metadata = ensure_msisdn_hash(Map.get(attrs, :metadata) || Map.get(attrs, "metadata") || %{})

    %{
      id: nil,
      amount: Map.get(attrs, :amount) || Map.get(attrs, "amount"),
      currency: Map.get(attrs, :currency) || Map.get(attrs, "currency"),
      method: Map.get(attrs, :method) || Map.get(attrs, "method"),
      mode: Map.get(attrs, :mode) || Map.get(attrs, "mode"),
      metadata: metadata,
      customer_id: Map.get(attrs, :customer_id) || Map.get(attrs, "customer_id")
    }
  end

  defp enforce_risk_block(%{risk_decision: "block"}) do
    {:error, :payment_blocked_by_risk}
  end

  defp enforce_risk_block(_), do: :ok

  def dispatch_payment(payment_id) do
    Multi.new()
    |> Multi.run(:payment, fn _repo, _changes ->
      get_payment_by_id(payment_id)
    end)
    |> Multi.run(:transition, fn _repo, %{payment: payment} ->
      case transition_to_processing(payment) do
        {:ok, p, action} -> {:ok, {p, action}}
        error -> error
      end
    end)
    |> Multi.run(:event, fn _repo, %{transition: {payment, action}} ->
      case action do
        :existing -> {:ok, nil}
        :new -> insert_event(payment, "payment.processing", "created", "processing")
      end
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{transition: {payment, _action}}} -> {:ok, payment}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  def create_attempt(payment, provider_id, routing_meta \\ %{}) do
    attempt_number = next_attempt_number(payment.id)

    %PaymentAttempt{}
    |> PaymentAttempt.changeset(%{
      payment_id: payment.id,
      provider_id: provider_id,
      attempt_number: attempt_number,
      method: payment.method,
      idempotency_token: Uniq.UUID.uuid7(),
      routing_configuration_id: Map.get(routing_meta, :configuration_id),
      routing_node_id: routing_node_id_for(routing_meta),
      credential_source: Map.get(routing_meta, :credential_source, "platform")
    })
    |> Repo.insert()
  end

  defp routing_node_id_for(%{source: :rule, rule_id: rule_id}), do: to_string(rule_id)
  defp routing_node_id_for(_), do: "static_priority"

  def handle_provider_response(payment, attempt, {:ok, result}) do
    case YagyeCore.Escrow.escrow_info_for(payment) do
      {:ok, %{enabled: true, payment_link: link, merchant_config: nil}} ->
        handle_escrow_payment(payment, attempt, result, link)

      {:ok, %{enabled: true, payment_link: nil, merchant_config: config}} ->
        handle_escrow_payment(payment, attempt, result, config)

      _ ->
        handle_standard_payment(payment, attempt, result)
    end
  end

  def handle_provider_response(
        payment,
        attempt,
        {:error, %{error_class: :definite_failure} = err}
      ) do
    Multi.new()
    |> Multi.update(
      :attempt,
      PaymentAttempt.result_changeset(attempt, %{
        state: "failed",
        error_class: Atom.to_string(err.error_class),
        response_code: err.response_code,
        response_message: err.response_message,
        latency_ms: attempt.latency_ms
      })
    )
    |> Multi.update(:payment, Payment.transition_changeset(payment, "failed"))
    |> Multi.run(:event, fn _repo, %{payment: p} ->
      insert_event(p, "payment.failed", "processing", "failed")
    end)
    |> Multi.insert(:outbox, fn %{payment: p} ->
      Outbox.build_changeset(
        p,
        "payment.failed",
        %{
          public_id: p.public_id,
          state: p.state,
          merchant_code: merchant_code(p.merchant_id),
          error_class: Atom.to_string(err.error_class),
          response_code: err.response_code,
          amount: p.amount,
          currency: p.currency,
          method: p.method,
          mode: p.mode,
          provider_code: provider_code_from_attempt(attempt),
          provider_kind: provider_kind_from_attempt(attempt),
          provider: provider_code_from_attempt(attempt),
          customer_msisdn: get_in(p.metadata, ["msisdn"]),
          latency_ms: attempt.latency_ms,
          risk_score: p.risk_score,
          risk_decision: p.risk_decision
        },
        correlation_id: p.public_id
      )
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{payment: payment}} -> {:ok, payment}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  def handle_provider_response(payment, attempt, {:error, %{error_class: :indeterminate} = err}) do
    Multi.new()
    |> Multi.update(
      :attempt,
      PaymentAttempt.result_changeset(attempt, %{
        state: "timed_out",
        error_class: Atom.to_string(err.error_class),
        response_code: err.response_code,
        latency_ms: attempt.latency_ms
      })
    )
    |> Multi.update(:payment, Payment.transition_changeset(payment, "indeterminate"))
    |> Multi.run(:event, fn _repo, %{payment: p} ->
      insert_event(p, "payment.indeterminate", "processing", "indeterminate")
    end)
    |> Multi.insert(:outbox, fn %{payment: p} ->
      Outbox.build_changeset(
        p,
        "payment.indeterminate",
        %{
          public_id: p.public_id,
          state: p.state,
          merchant_code: merchant_code(p.merchant_id),
          response_code: err.response_code,
          amount: p.amount,
          currency: p.currency,
          method: p.method,
          mode: p.mode,
          provider_code: provider_code_from_attempt(attempt),
          provider_kind: provider_kind_from_attempt(attempt),
          provider: provider_code_from_attempt(attempt),
          customer_msisdn: get_in(p.metadata, ["msisdn"]),
          latency_ms: attempt.latency_ms
        },
        correlation_id: p.public_id
      )
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{payment: payment}} -> {:ok, payment}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  def handle_provider_response(
        _payment,
        attempt,
        {:error, %{error_class: :retryable_error} = err}
      ) do
    attempt
    |> PaymentAttempt.result_changeset(%{
      state: "failed",
      error_class: Atom.to_string(err.error_class),
      response_code: err.response_code,
      latency_ms: attempt.latency_ms
    })
    |> Repo.update()

    {:error, :retryable_error}
  end

  def fail_exhausted_retryable_payment(payment, attempt, err) do
    Multi.new()
    |> Multi.update(
      :attempt,
      PaymentAttempt.result_changeset(attempt, %{
        state: "failed",
        error_class: Atom.to_string(err.error_class),
        response_code: err.response_code,
        response_message: Map.get(err, :response_message),
        latency_ms: attempt.latency_ms
      })
    )
    |> Multi.update(:payment, Payment.transition_changeset(payment, "failed"))
    |> Multi.run(:event, fn _repo, %{payment: p} ->
      insert_event(p, "payment.failed", "processing", "failed")
    end)
    |> Multi.insert(:outbox, fn %{payment: p} ->
      Outbox.build_changeset(
        p,
        "payment.failed",
        %{
          public_id: p.public_id,
          state: p.state,
          merchant_code: merchant_code(p.merchant_id),
          error_class: Atom.to_string(err.error_class),
          response_code: err.response_code,
          amount: p.amount,
          currency: p.currency,
          method: p.method,
          mode: p.mode,
          provider_code: provider_code_from_attempt(attempt),
          provider_kind: provider_kind_from_attempt(attempt),
          provider: provider_code_from_attempt(attempt),
          customer_msisdn: get_in(p.metadata, ["msisdn"]),
          latency_ms: attempt.latency_ms,
          risk_score: p.risk_score,
          risk_decision: p.risk_decision,
          risk_assessed_at: p.risk_assessed_at && DateTime.to_iso8601(p.risk_assessed_at)
        },
        correlation_id: p.public_id
      )
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{payment: payment}} -> {:ok, payment}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  def fail_payment_no_provider(payment_id) do
    case get_payment_by_id(payment_id) do
      {:ok, %Payment{state: "processing"} = payment} ->
        Multi.new()
        |> Multi.update(:payment, Payment.transition_changeset(payment, "failed"))
        |> Multi.run(:event, fn _repo, %{payment: p} ->
          insert_event(p, "payment.failed", "processing", "failed")
        end)
        |> Multi.insert(:outbox, fn %{payment: p} ->
          Outbox.build_changeset(
            p,
            "payment.failed",
            %{
              public_id: p.public_id,
              state: p.state,
              merchant_code: merchant_code(p.merchant_id),
              error_class: "retryable_error",
              response_code: "no_provider_available",
              amount: p.amount,
              currency: p.currency,
              method: p.method,
              mode: p.mode,
              customer_msisdn: get_in(p.metadata, ["msisdn"]),
              risk_score: p.risk_score,
              risk_decision: p.risk_decision,
              risk_assessed_at: p.risk_assessed_at && DateTime.to_iso8601(p.risk_assessed_at)
            },
            correlation_id: p.public_id
          )
        end)
        |> Repo.transaction()

      _ ->
        :ok
    end
  end

  def handle_pending_auth(payment, attempt, %{provider_reference: charge_ref} = pending_data) do
    Logger.info(
      "[payments] handle_pending_auth payment_id=#{payment.id} method=#{payment.method} has_va=#{is_map(Map.get(pending_data, :virtual_account))}"
    )

    attempt_cs =
      attempt
      |> PaymentAttempt.result_changeset(%{
        state: "dispatched",
        provider_reference: charge_ref,
        dispatched_at: DateTime.utc_now(),
        latency_ms: attempt.latency_ms
      })

    case get_payment_by_id(payment.id) do
      {:ok, %Payment{state: s} = latest}
      when s in ~w[succeeded refunded partially_refunded escrow_held escrow_released] ->
        Repo.update(attempt_cs)
        {:ok, latest}

      {:ok, latest_payment} ->
        payment_for_auth = %{
          payment
          | state: latest_payment.state,
            version: latest_payment.version
        }

        Multi.new()
        |> Multi.update(:attempt, attempt_cs)
        |> Multi.update(
          :payment,
          Payment.transition_changeset(payment_for_auth, "requires_action")
        )
        |> maybe_store_virtual_account(payment_for_auth, pending_data)
        |> maybe_insert_momo_details(payment_for_auth, charge_ref)
        |> Multi.run(:event, fn _repo, %{payment: p} ->
          insert_event(p, "payment.requires_action", "processing", "requires_action")
        end)
        |> Multi.insert(:outbox, fn %{payment: p} ->
          Outbox.build_changeset(
            p,
            "payment.requires_action",
            %{
              public_id: p.public_id,
              state: p.state,
              merchant_code: merchant_code(p.merchant_id),
              method: p.method,
              amount: p.amount,
              currency: p.currency
            },
            correlation_id: p.public_id
          )
        end)
        |> add_pending_auth_jobs(payment_for_auth)
        |> Repo.transaction()
        |> case do
          {:ok, %{payment: payment}} -> {:ok, payment}
          {:error, _step, reason, _changes} -> {:error, reason}
        end
    end
  end

  defp handle_escrow_payment(payment, attempt, result, link) do
    Multi.new()
    |> Multi.update(
      :attempt,
      PaymentAttempt.result_changeset(attempt, %{
        state: "succeeded",
        provider_reference: result.provider_reference,
        dispatched_at: DateTime.utc_now(),
        latency_ms: attempt.latency_ms
      })
    )
    |> Multi.update(:authorised, Payment.transition_changeset(payment, "authorised"))
    |> Multi.run(:authorised_event, fn _repo, %{authorised: p} ->
      insert_event(p, "payment.authorised", "processing", "authorised")
    end)
    |> Multi.insert(:authorised_outbox, fn %{authorised: p} ->
      Outbox.build_changeset(
        p,
        "payment.authorised",
        %{
          public_id: p.public_id,
          state: p.state,
          merchant_code: merchant_code(p.merchant_id),
          amount: p.amount,
          currency: p.currency,
          method: p.method,
          mode: p.mode
        },
        correlation_id: p.public_id
      )
    end)
    |> Multi.run(:fee, fn _repo, %{authorised: p} ->
      fetch_payment_fee(p, provider_code_from_attempt(attempt))
    end)
    |> Multi.run(:fee_record, fn _repo, %{authorised: p, fee: fee} ->
      record_payment_fee(attempt.id, p, fee, attempt.credential_source)
    end)
    |> Multi.run(:escrow, fn _repo, %{authorised: p} ->
      YagyeCore.Escrow.create_hold(p, attempt, link)
    end)
    |> Multi.insert(:escrow_held_outbox, fn %{authorised: p, fee_record: fr, escrow: hold} ->
      net_amount = if fr, do: p.amount - fr.amount, else: p.amount

      Outbox.build_changeset(
        p,
        "payment.escrow_held",
        %{
          public_id: p.public_id,
          state: "escrow_held",
          mode: p.mode,
          method: p.method,
          merchant_code: merchant_code(p.merchant_id),
          merchant_reference: p.merchant_reference,
          description: p.description,
          provider: provider_code_from_attempt(attempt),
          amount: p.amount,
          currency: p.currency,
          net_amount: net_amount,
          paid_at: DateTime.utc_now() |> DateTime.to_iso8601(),
          hold_public_id: hold.public_id,
          customer_msisdn: get_in(p.metadata, ["msisdn"]),
          customer_email: get_in(p.metadata, ["customer_email"]),
          fee_kind: (fr && fr.fee_kind) || "psp_margin",
          credential_source: attempt.credential_source
        },
        correlation_id: p.public_id
      )
    end)
    |> maybe_update_momo_financial_id(payment, result)
    |> Repo.transaction()
    |> case do
      {:ok, %{escrow: hold}} ->
        {:ok, Repo.get!(Payment, hold.payment_id)}

      {:error, _step, reason, _changes} ->
        {:error, reason}
    end
  end

  defp handle_standard_payment(payment, attempt, result) do
    Multi.new()
    |> Multi.update(
      :attempt,
      PaymentAttempt.result_changeset(attempt, %{
        state: "succeeded",
        provider_reference: result.provider_reference,
        dispatched_at: DateTime.utc_now(),
        latency_ms: attempt.latency_ms
      })
    )
    |> Multi.update(:authorised, Payment.transition_changeset(payment, "authorised"))
    |> Multi.run(:authorised_event, fn _repo, %{authorised: p} ->
      insert_event(p, "payment.authorised", "processing", "authorised")
    end)
    |> Multi.insert(:authorised_outbox, fn %{authorised: p} ->
      Outbox.build_changeset(
        p,
        "payment.authorised",
        %{
          public_id: p.public_id,
          state: p.state,
          merchant_code: merchant_code(p.merchant_id),
          amount: p.amount,
          currency: p.currency,
          method: p.method,
          mode: p.mode
        },
        correlation_id: p.public_id
      )
    end)
    |> Multi.update(:succeeded, fn %{authorised: p} ->
      Payment.transition_changeset(p, "succeeded")
    end)
    |> Multi.run(:succeeded_event, fn _repo, %{succeeded: p} ->
      insert_event(p, "payment.succeeded", "authorised", "succeeded")
    end)
    |> Multi.run(:ledger, fn _repo, %{succeeded: p} ->
      Ledger.post_payment_settled(p, attempt)
    end)
    |> Multi.run(:fee, fn _repo, %{succeeded: p} ->
      fetch_payment_fee(p, provider_code_from_attempt(attempt))
    end)
    |> Multi.run(:fee_record, fn _repo, %{succeeded: p, fee: fee} ->
      record_payment_fee(attempt.id, p, fee, attempt.credential_source)
    end)
    |> Multi.run(:payment_customer, fn _repo, %{succeeded: p} -> fetch_payment_customer(p) end)
    |> Multi.insert(:succeeded_outbox, fn %{succeeded: p, fee_record: fr, payment_customer: c} ->
      Outbox.build_changeset(
        p,
        "payment.succeeded",
        build_succeeded_outbox_payload(p, result, attempt, fr, c),
        correlation_id: p.public_id
      )
    end)
    |> Multi.run(:fee_ledger, fn _repo, %{succeeded: p, fee_record: fr} ->
      if fr, do: Ledger.post_fee_deduction(p, fr), else: {:ok, nil}
    end)
    |> Multi.run(:reserve_hold, fn _repo, %{succeeded: p} -> maybe_create_reserve_hold(p) end)
    |> maybe_enqueue_split_job()
    |> maybe_update_momo_financial_id(payment, result)
    |> Repo.transaction()
    |> case do
      {:ok, %{succeeded: payment}} ->
        maybe_complete_checkout_session(payment)
        maybe_enqueue_behaviour_job(payment)
        {:ok, payment}

      {:error, _step, reason, _changes} ->
        {:error, reason}
    end
  end

  defp maybe_complete_checkout_session(%Payment{id: payment_id, metadata: meta})
       when is_map(meta) do
    case Map.get(meta, "checkout_session_id") || Map.get(meta, :checkout_session_id) do
      session_pub_id when is_binary(session_pub_id) and session_pub_id != "" ->
        case YagyeCore.CheckoutSessions.get_session_by_public_id(session_pub_id) do
          {:ok, %{state: state} = session} when state in ~w[open processing] ->
            YagyeCore.CheckoutSessions.complete_session(session, payment_id)

          _ ->
            :ok
        end

      _ ->
        :ok
    end
  rescue
    _ -> :ok
  end

  defp maybe_complete_checkout_session(_), do: :ok

  defp maybe_enqueue_behaviour_job(%Payment{customer_id: nil}), do: :ok

  defp maybe_enqueue_behaviour_job(%Payment{customer_id: customer_id}) do
    CustomerBehaviourWorker.new(%{"customer_id" => customer_id})
    |> Oban.insert()

    :ok
  rescue
    _ -> :ok
  end

  defp build_succeeded_outbox_payload(p, result, attempt, fr, c) do
    provider =
      provider_code_from_attempt(attempt) || result[:provider_code] ||
        network_to_provider(get_in(p.metadata, ["network"]))

    %{
      public_id: p.public_id,
      state: p.state,
      mode: p.mode,
      method: p.method,
      merchant_code: merchant_code(p.merchant_id),
      merchant_reference: p.merchant_reference,
      description: p.description,
      provider_code: result[:provider_code] || provider_code_from_attempt(attempt),
      provider_kind: provider_kind_from_attempt(attempt),
      network: get_in(p.metadata, ["network"]),
      provider: provider,
      amount: p.amount,
      currency: p.currency,
      net_amount: if(fr, do: p.amount - fr.amount, else: p.amount),
      checkout_session_id: get_in(p.metadata, ["checkout_session_id"]),
      customer_msisdn: get_in(p.metadata, ["msisdn"]),
      customer_email: get_in(p.metadata, ["customer_email"]),
      customer_name: c && c.name,
      latency_ms: attempt.latency_ms,
      paid_at: DateTime.utc_now() |> DateTime.to_iso8601(),
      risk_score: p.risk_score,
      risk_decision: p.risk_decision,
      risk_assessed_at: p.risk_assessed_at && DateTime.to_iso8601(p.risk_assessed_at),
      fee_kind: (fr && fr.fee_kind) || "psp_margin",
      credential_source: attempt.credential_source
    }
  end

  defp fetch_payment_customer(%{customer_id: nil}), do: {:ok, nil}

  defp fetch_payment_customer(%{customer_id: id}) do
    {:ok, Repo.get(YagyeCore.Customers.Schemas.Customer, id)}
  end

  defp maybe_create_reserve_hold(payment) do
    case Reserves.create_hold(payment) do
      {:ok, result} ->
        {:ok, result}

      {:error, reason} ->
        Logger.warning("reserve hold skipped", payment_id: payment.id, reason: inspect(reason))
        {:ok, nil}
    end
  end

  defp maybe_enqueue_split_job(multi) do
    Multi.run(multi, :split_job, fn _repo, %{succeeded: p} ->
      enqueue_split_if_needed(p)
    end)
  end

  defp enqueue_split_if_needed(%{split_rule_id: nil}), do: {:ok, nil}

  defp enqueue_split_if_needed(payment) do
    %{"payment_id" => payment.id}
    |> SplitDistributorWorker.new()
    |> Oban.insert()
  end

  defp maybe_store_virtual_account(multi, %{method: "bank_transfer"}, %{virtual_account: va})
       when not is_nil(va) do
    Multi.run(multi, :payment_meta, fn repo, %{payment: p} ->
      new_meta = Map.merge(p.metadata || %{}, %{"virtual_account" => stringify_keys(va)})

      p
      |> Ecto.Changeset.cast(%{metadata: new_meta}, [:metadata])
      |> repo.update()
    end)
  end

  defp maybe_store_virtual_account(multi, _payment, _pending_data), do: multi

  defp add_pending_auth_jobs(multi, %{method: "bank_transfer"}) do
    Multi.run(multi, :timeout_job, fn _repo, %{payment: p, attempt: a} ->
      %{"payment_id" => p.id, "attempt_id" => a.id}
      |> PaymentTimeoutWorker.new(schedule_in: 1_800)
      |> Oban.insert()
    end)
  end

  defp add_pending_auth_jobs(multi, _payment) do
    multi
    |> Multi.run(:status_check_job, fn _repo, %{payment: p, attempt: a} ->
      network = get_in(p.metadata, ["network"])
      config = network && Repo.get(MomoNetworkConfig, network)
      poll_interval = (config && config.poll_interval_seconds) || 30

      %{"payment_id" => p.id, "attempt_id" => a.id, "poll_number" => 1}
      |> PaymentStatusCheckWorker.new(schedule_in: poll_interval)
      |> Oban.insert()
    end)
    |> Multi.run(:timeout_job, fn _repo, %{payment: p, attempt: a} ->
      network = get_in(p.metadata, ["network"])
      config = network && Repo.get(MomoNetworkConfig, network)
      prompt_timeout = (config && config.prompt_timeout_seconds) || 120

      %{"payment_id" => p.id, "attempt_id" => a.id}
      |> PaymentTimeoutWorker.new(schedule_in: prompt_timeout)
      |> Oban.insert()
    end)
  end

  defp stringify_keys(map) when is_map(map) do
    Map.new(map, fn {k, v} -> {to_string(k), v} end)
  end

  def handle_prompt_timeout(payment, attempt) do
    Multi.new()
    |> Multi.update(
      :attempt,
      PaymentAttempt.result_changeset(attempt, %{
        state: "abandoned",
        error_class: "definite_failure",
        response_code: "prompt_timeout"
      })
    )
    |> Multi.update(:payment, Payment.transition_changeset(payment, "failed"))
    |> Multi.run(:event, fn _repo, %{payment: p} ->
      insert_event(p, "payment.failed", "requires_action", "failed")
    end)
    |> Multi.insert(:outbox, fn %{payment: p} ->
      Outbox.build_changeset(
        p,
        "payment.failed",
        %{
          public_id: p.public_id,
          state: p.state,
          merchant_code: merchant_code(p.merchant_id),
          error_class: "definite_failure",
          response_code: "prompt_timeout",
          amount: p.amount,
          currency: p.currency,
          method: p.method,
          mode: p.mode,
          risk_score: p.risk_score,
          risk_decision: p.risk_decision,
          risk_assessed_at: p.risk_assessed_at && DateTime.to_iso8601(p.risk_assessed_at)
        },
        correlation_id: p.public_id
      )
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{payment: payment}} -> {:ok, payment}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  def get_attempt_by_provider_ref(provider_reference) do
    case Repo.get_by(PaymentAttempt, provider_reference: provider_reference) ||
           Repo.get_by(PaymentAttempt, idempotency_token: provider_reference) do
      nil -> {:error, :not_found}
      attempt -> {:ok, attempt}
    end
  end

  def get_payment_by_id(id) do
    case Repo.get(Payment, id) do
      nil -> {:error, :not_found}
      payment -> {:ok, payment}
    end
  end

  def get_payment_by_merchant_reference(merchant_id, merchant_reference) do
    case Repo.get_by(Payment, merchant_id: merchant_id, merchant_reference: merchant_reference) do
      nil -> {:error, :not_found}
      payment -> {:ok, payment}
    end
  end

  def get_payment(public_id) do
    case Repo.get_by(Payment, public_id: public_id) do
      nil -> {:error, :not_found}
      payment -> {:ok, attach_fee(payment)}
    end
  end

  def list_events(payment_id) do
    events =
      from(e in PaymentEvent,
        where: e.payment_id == ^payment_id,
        order_by: [asc: e.version]
      )
      |> Repo.all()

    {:ok, events}
  end

  # ── Private ──────────────────────────────────────────────────────────────────

  defp attach_fee(%Payment{} = payment) do
    fee =
      from(fr in FeeRecord,
        join: pa in PaymentAttempt,
        on: pa.id == fr.source_id,
        where:
          fr.source_type == "payment_attempt" and pa.payment_id == ^payment.id and
            fr.party == "platform",
        select: type(sum(fr.amount), :integer)
      )
      |> Repo.one()

    %{payment | fee_amount: fee}
  end

  defp attach_fees([]), do: []

  defp attach_fees(payments) do
    payment_ids = Enum.map(payments, & &1.id)

    fee_map =
      from(fr in FeeRecord,
        join: pa in PaymentAttempt,
        on: pa.id == fr.source_id,
        where:
          fr.source_type == "payment_attempt" and pa.payment_id in ^payment_ids and
            fr.party == "platform",
        group_by: pa.payment_id,
        select: {pa.payment_id, type(sum(fr.amount), :integer)}
      )
      |> Repo.all()
      |> Map.new()

    Enum.map(payments, fn p -> %{p | fee_amount: Map.get(fee_map, p.id)} end)
  end

  defp resolve_customer(_merchant_id, nil, _attrs), do: {:ok, nil}

  defp resolve_customer(merchant_id, customer_ref, attrs) do
    clean_attrs = attrs |> Enum.reject(fn {_, v} -> is_nil(v) end) |> Map.new()

    case Customers.find_or_create(merchant_id, customer_ref, clean_attrs) do
      {:ok, customer} -> {:ok, customer.id}
      error -> error
    end
  end

  defp check_velocity(merchant_id, customer_id, attrs) do
    if YagyeCore.Merchants.live_mode_enabled?(merchant_id) do
      amount = Map.get(attrs, :amount) || Map.get(attrs, "amount")
      method = Map.get(attrs, :method) || Map.get(attrs, "method")
      currency = Map.get(attrs, :currency) || Map.get(attrs, "currency")

      meta = Map.get(attrs, :metadata) || Map.get(attrs, "metadata") || %{}
      hashed_meta = ensure_msisdn_hash(meta)
      msisdn_hash = Map.get(hashed_meta, "msisdn_hash")

      payment_stub = %{id: nil, merchant_id: merchant_id, amount: amount, method: method}

      VelocityChecker.check(
        merchant_id,
        customer_id,
        amount,
        method,
        currency,
        payment_stub,
        msisdn_hash
      )
    else
      :ok
    end
  end

  defp insert_payment(merchant_id, attrs) do
    Multi.new()
    |> Multi.run(:merchant, fn _repo, _changes ->
      resolve_merchant(merchant_id)
    end)
    |> Multi.insert(:payment, fn %{merchant: merchant} ->
      mode =
        case Map.get(attrs, :mode) do
          nil -> current_mode(merchant)
          m when is_atom(m) -> Atom.to_string(m)
          m -> m
        end

      merged =
        attrs
        |> Map.merge(%{merchant_id: merchant.id, mode: mode})
        |> update_metadata_msisdn_hash()

      risk_fields = Map.take(merged, [:risk_score, :risk_decision, :risk_assessed_at])

      changeset = Payment.changeset(%Payment{}, merged)

      if map_size(risk_fields) > 0 do
        Payment.risk_changeset(changeset, risk_fields)
      else
        changeset
      end
    end)
    |> Multi.run(:event, fn _repo, %{payment: p} ->
      insert_event(p, "payment.created", nil, "created")
    end)
    |> Multi.insert(:outbox, fn %{payment: p, merchant: m} ->
      Outbox.build_changeset(
        p,
        "payment.created",
        %{
          public_id: p.public_id,
          state: p.state,
          mode: p.mode,
          method: p.method,
          amount: p.amount,
          currency: p.currency,
          description: p.description,
          merchant_code: m.public_id,
          merchant_reference: p.merchant_reference,
          customer_reference: Map.get(attrs, :customer_reference),
          customer_msisdn: get_in(p.metadata, ["msisdn"]),
          customer_email: get_in(p.metadata, ["customer_email"])
        },
        correlation_id: p.public_id
      )
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{payment: payment, event: event}} -> {:ok, {payment, event}}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  defp transition_to_processing(%Payment{state: "processing"} = payment),
    do: {:ok, payment, :existing}

  defp transition_to_processing(%Payment{state: "created"} = payment) do
    case payment |> Payment.transition_changeset("processing") |> Repo.update() do
      {:ok, payment} -> {:ok, payment, :new}
      error -> error
    end
  end

  defp transition_to_processing(%Payment{state: state}), do: {:error, {:invalid_state, state}}

  # Returns provider UUIDs for all previous attempts on this payment.
  # Used by PaymentDispatchWorker on retries to route around already-tried providers.
  def attempted_provider_ids(payment_id) do
    from(a in PaymentAttempt,
      where: a.payment_id == ^payment_id,
      select: a.provider_id,
      distinct: true
    )
    |> Repo.all()
  end

  defp next_attempt_number(payment_id) do
    count =
      from(a in PaymentAttempt, where: a.payment_id == ^payment_id, select: count())
      |> Repo.one()

    count + 1
  end

  defp resolve_merchant(merchant_id) do
    case Repo.get(Merchant, merchant_id) do
      nil -> {:error, :merchant_not_found}
      merchant -> {:ok, merchant}
    end
  end

  defp ensure_merchant_active(%Merchant{activity_state: "suspended"}),
    do: {:error, :merchant_suspended}

  defp ensure_merchant_active(%Merchant{}), do: :ok

  defp merchant_code(merchant_id) do
    case Repo.get(Merchant, merchant_id) do
      %Merchant{public_id: code} -> code
      nil -> nil
    end
  end

  defp fetch_payment_fee(payment, provider_code) do
    # When the customer bears the fee, payment.amount = original + fee.
    # Computing the fee on the gross would inflate the fee record ("fee on fee").
    # Use original_amount from metadata when available.
    base_amount =
      case get_in(payment.metadata, ["charge_bearer"]) do
        "customer" ->
          get_in(payment.metadata, ["original_amount"]) || payment.amount

        _ ->
          payment.amount
      end

    case Pricing.compute_fee(
           payment.merchant_id,
           base_amount,
           payment.method,
           provider_code,
           payment.currency
         ) do
      {:ok, fee} -> {:ok, fee}
      {:error, _} -> {:ok, nil}
    end
  end

  defp record_payment_fee(_attempt_id, _payment, nil, _credential_source),
    do: {:ok, nil}

  defp record_payment_fee(attempt_id, payment, fee, credential_source) do
    fee_kind = if credential_source == "merchant", do: "orchestration_fee", else: "psp_margin"

    Pricing.record_fee(
      "payment_attempt",
      attempt_id,
      payment.merchant_id,
      fee,
      payment.mode,
      fee_kind
    )
  end

  defp network_to_provider(network) when is_binary(network) do
    case String.upcase(network) do
      "MTN" -> "mtn_momo"
      "TELECEL" -> "telecel_cash"
      "VODAFONE" -> "telecel_cash"
      "AIRTELTIGO" -> "airteltigo"
      _ -> nil
    end
  end

  defp network_to_provider(_), do: nil

  # Safe provider code extraction — the provider association may or may not be preloaded.
  # The dispatch worker injects the loaded provider struct before calling handle_provider_response,
  # so in normal flow this always returns the code. Falls back to nil in tests or edge cases.
  defp provider_code_from_attempt(%{provider: %{code: code}}), do: code
  defp provider_code_from_attempt(_attempt), do: nil

  defp provider_kind_from_attempt(%{provider: %{kind: kind}}), do: kind
  defp provider_kind_from_attempt(_attempt), do: nil

  defp update_metadata_msisdn_hash(attrs) when is_map(attrs) do
    case Map.get(attrs, :metadata) || Map.get(attrs, "metadata") do
      meta when is_map(meta) ->
        updated_meta = ensure_msisdn_hash(meta)

        if Map.has_key?(attrs, :metadata) do
          Map.put(attrs, :metadata, updated_meta)
        else
          Map.put(attrs, "metadata", updated_meta)
        end

      _ ->
        attrs
    end
  end

  defp ensure_msisdn_hash(meta) when is_map(meta) do
    msisdn = Map.get(meta, "msisdn") || Map.get(meta, :msisdn)
    existing_hash = Map.get(meta, "msisdn_hash") || Map.get(meta, :msisdn_hash)

    if is_binary(msisdn) and msisdn != "" and is_nil(existing_hash) do
      norm = normalise_msisdn_e164(msisdn)
      Map.put(meta, "msisdn_hash", hash_msisdn(norm))
    else
      meta
    end
  end

  defp ensure_msisdn_hash(other), do: other

  defp current_mode(merchant) do
    cond do
      YagyeCore.Merchants.live_mode_enabled?(merchant.id) -> "live"
      YagyeCore.Merchants.sandbox_mode_enabled?(merchant.id) -> "sandbox"
      true -> "simulation"
    end
  end

  # ── MoMo details helpers ─────────────────────────────────────────────────────

  # Inserts a payment_mobile_money_details row when the RequestToPay prompt is
  # sent. on_conflict: :nothing is safe — a retry of handle_pending_auth on the
  # same payment is idempotent.
  defp maybe_insert_momo_details(multi, %{method: "mobile_money"} = payment, charge_ref) do
    msisdn = get_in(payment.metadata, ["msisdn"]) || ""
    norm = normalise_msisdn_e164(msisdn)

    if norm == "" do
      multi
    else
      Multi.run(multi, :momo_details, fn repo, _changes ->
        %PaymentMobileMoneyDetails{}
        |> PaymentMobileMoneyDetails.changeset(%{
          payment_id: payment.id,
          network: normalise_network(get_in(payment.metadata, ["network"])),
          network_source: "user_selected",
          msisdn_masked: mask_payment_msisdn(norm),
          msisdn_hash: hash_msisdn(norm),
          charge_bearer: get_in(payment.metadata, ["charge_bearer"]) || "merchant",
          prompt_sent_at: DateTime.utc_now(),
          network_reference: charge_ref
        })
        |> repo.insert(on_conflict: :nothing)
      end)
    end
  end

  defp maybe_insert_momo_details(multi, _payment, _ref), do: multi

  # Updates financial_transaction_id + approved_at when the network confirms
  # success. This is the MTN financialTransactionId used in settlement files.
  defp maybe_update_momo_financial_id(multi, %{method: "mobile_money"} = payment, %{
         auth_code: code
       })
       when not is_nil(code) do
    Multi.run(multi, :momo_financial_id, fn repo, _changes ->
      {_count, _} =
        from(d in PaymentMobileMoneyDetails, where: d.payment_id == ^payment.id)
        |> repo.update_all(set: [financial_transaction_id: code, approved_at: DateTime.utc_now()])

      {:ok, :updated}
    end)
  end

  defp maybe_update_momo_financial_id(multi, _payment, _result), do: multi

  defp normalise_network("MTN"), do: "mtn"
  defp normalise_network("TELECEL"), do: "telecel"
  defp normalise_network("VODAFONE"), do: "telecel"
  defp normalise_network("AIRTELTIGO"), do: "airteltigo"
  defp normalise_network(_), do: "mtn"

  defp normalise_msisdn_e164("+" <> rest), do: String.replace(rest, ~r/\D/, "")
  defp normalise_msisdn_e164("0" <> rest), do: "233" <> rest
  defp normalise_msisdn_e164(msisdn), do: msisdn

  defp mask_payment_msisdn(digits) do
    len = String.length(digits)

    if len >= 7 do
      prefix = String.slice(digits, 0, 3)
      suffix = String.slice(digits, -4, 4)
      middle = String.duplicate("X", len - 7)
      "#{prefix}#{middle}#{suffix}"
    else
      digits
    end
  end

  defp hash_msisdn(digits) do
    :crypto.hash(:sha256, digits) |> Base.encode16(case: :lower)
  end

  defp insert_event(payment, event_type, from_state, to_state) do
    now = DateTime.utc_now()

    %PaymentEvent{}
    |> PaymentEvent.changeset(%{
      payment_id: payment.id,
      version: payment.version,
      event_type: event_type,
      from_state: from_state,
      to_state: to_state,
      actor: "system",
      correlation_id: payment.public_id,
      trace_id: current_trace_id(),
      occurred_at: now,
      recorded_at: now
    })
    |> Repo.insert()
  end

  defp current_trace_id do
    case OpenTelemetry.Tracer.current_span_ctx() do
      :undefined ->
        nil

      span_ctx ->
        trace_id = :otel_span.trace_id(span_ctx)

        if trace_id == 0,
          do: nil,
          else:
            trace_id |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(32, "0")
    end
  end
end
