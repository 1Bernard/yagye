defmodule YagyeCore.Escrow do
  @moduledoc false

  require Logger

  import Ecto.Query

  alias Ecto.Multi
  alias YagyeCore.Checkout.Schemas.{CheckoutSession, MerchantCheckoutConfig}
  alias YagyeCore.Escrow.Schemas.{EscrowDisputeEvent, EscrowHold}
  alias YagyeCore.Escrow.Workers.EscrowAutoReleaseWorker
  alias YagyeCore.Ledger
  alias YagyeCore.Merchants.Schemas.Merchant
  alias YagyeCore.Outbox
  alias YagyeCore.PaymentLinks.Schemas.PaymentLink
  alias YagyeCore.Payments.Schemas.{Payment, PaymentAttempt, PaymentEvent}
  alias YagyeCore.Pricing.Schemas.FeeRecord
  alias YagyeCore.Repo

  # ── Public API ───────────────────────────────────────────────────────────────

  @doc """
  Creates an escrow hold for a payment.
  Source can be a PaymentLink (payment-link session) or a MerchantCheckoutConfig (API session).
  Transitions the payment to escrow_held and posts the ledger entry.
  Called inside handle_provider_response/3 (within the Multi transaction context).
  """
  def create_hold(%Payment{} = payment, %PaymentAttempt{} = attempt, %PaymentLink{} = link) do
    do_create_hold(
      payment,
      attempt,
      link.id,
      link.escrow_auto_release_days,
      link.escrow_dispute_window_hours
    )
  end

  def create_hold(
        %Payment{} = payment,
        %PaymentAttempt{} = attempt,
        %MerchantCheckoutConfig{} = config
      ) do
    do_create_hold(
      payment,
      attempt,
      nil,
      config.escrow_auto_release_days,
      config.escrow_dispute_window_hours
    )
  end

  defp do_create_hold(payment, attempt, payment_link_id, auto_release_days, dispute_window_hours) do
    now = DateTime.utc_now()
    auto_release_at = DateTime.add(now, auto_release_days * 86_400, :second)
    dispute_window_ends_at = DateTime.add(now, dispute_window_hours * 3600, :second)

    Multi.new()
    |> Multi.insert(:hold, fn _ ->
      EscrowHold.changeset(%EscrowHold{}, %{
        payment_id: payment.id,
        payment_link_id: payment_link_id,
        merchant_id: payment.merchant_id,
        amount: payment.amount,
        currency: payment.currency,
        mode: payment.mode,
        auto_release_at: auto_release_at,
        dispute_window_ends_at: dispute_window_ends_at
      })
    end)
    |> Multi.run(:ledger, fn _repo, %{hold: hold} ->
      Ledger.post_escrow_hold(payment, attempt, hold.id)
    end)
    |> Multi.run(:transition, fn _repo, _ ->
      payment
      |> Payment.transition_changeset("escrow_held")
      |> Repo.update()
    end)
    |> Multi.run(:event, fn _repo, %{hold: hold, transition: updated_payment} ->
      insert_event(updated_payment, hold, "escrow.held")
    end)
    |> Multi.insert(:outbox, fn %{hold: hold} ->
      Outbox.build_changeset(
        hold,
        "escrow.held",
        %{
          public_id: hold.public_id,
          payment_public_id: payment.public_id,
          merchant_id: payment.merchant_id,
          amount: payment.amount,
          currency: payment.currency,
          auto_release_at: DateTime.to_iso8601(auto_release_at),
          dispute_window_ends_at: DateTime.to_iso8601(dispute_window_ends_at)
        },
        correlation_id: payment.public_id
      )
    end)
    |> Multi.run(:auto_release_job, fn _repo, %{hold: hold} ->
      EscrowAutoReleaseWorker.new(%{"hold_id" => hold.id},
        scheduled_at: hold.auto_release_at
      )
      |> Oban.insert()
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{hold: hold}} -> {:ok, hold}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  @doc """
  Buyer confirms receipt — releases escrow to the merchant.
  Transitions hold to released, payment to escrow_released, posts ledger entries.
  """
  def confirm_release(hold_public_id, %PaymentAttempt{} = _attempt) do
    with {:ok, hold} <- get_hold_for_update(hold_public_id, "held") do
      payment = Repo.get!(Payment, hold.payment_id)

      Multi.new()
      |> Multi.update(:hold, fn _ ->
        hold
        |> EscrowHold.transition_changeset("released")
        |> Ecto.Changeset.put_change(:buyer_confirmed_at, DateTime.utc_now())
        |> Ecto.Changeset.put_change(:released_at, DateTime.utc_now())
      end)
      |> Multi.run(:transition, fn _repo, _ ->
        payment
        |> Payment.transition_changeset("escrow_released")
        |> Repo.update()
      end)
      |> Multi.run(:escrow_ledger, fn _repo, %{hold: h} ->
        Ledger.post_escrow_release(payment, h.id)
      end)
      |> Multi.run(:fee_ledger, fn _repo, _ -> deduct_escrow_fee(payment) end)
      |> Multi.run(:event, fn _repo, %{hold: h, transition: updated_payment} ->
        insert_event(updated_payment, h, "escrow.released")
      end)
      |> Multi.insert(:outbox, fn %{hold: h} ->
        Outbox.build_changeset(
          h,
          "escrow.released",
          %{
            public_id: h.public_id,
            payment_public_id: payment.public_id,
            merchant_id: payment.merchant_id,
            released_at: DateTime.to_iso8601(DateTime.utc_now())
          },
          correlation_id: payment.public_id
        )
      end)
      |> Multi.insert(:payment_state_outbox, fn _ -> release_payment_outbox(payment) end)
      |> Repo.transaction()
      |> case do
        {:ok, %{hold: h}} -> {:ok, h}
        {:error, _step, reason, _changes} -> {:error, reason}
      end
    end
  end

  @doc """
  Auto-releases an escrow hold when the auto_release timer fires.
  """
  def auto_release(hold_id, %PaymentAttempt{} = _attempt) do
    hold = Repo.get!(EscrowHold, hold_id)

    if hold.state != "held" do
      {:error, :not_held}
    else
      payment = Repo.get!(Payment, hold.payment_id)

      Multi.new()
      |> Multi.update(:hold, fn _ ->
        hold
        |> EscrowHold.transition_changeset("released")
        |> Ecto.Changeset.put_change(:released_at, DateTime.utc_now())
      end)
      |> Multi.run(:transition, fn _repo, _ ->
        payment
        |> Payment.transition_changeset("escrow_released")
        |> Repo.update()
      end)
      |> Multi.run(:escrow_ledger, fn _repo, %{hold: h} ->
        Ledger.post_escrow_release(payment, h.id)
      end)
      |> Multi.run(:fee_ledger, fn _repo, _ -> deduct_escrow_fee(payment) end)
      |> Multi.run(:event, fn _repo, %{hold: h, transition: updated_payment} ->
        insert_event(updated_payment, h, "escrow.auto_released")
      end)
      |> Multi.insert(:outbox, fn %{hold: h} ->
        Outbox.build_changeset(
          h,
          "escrow.auto_released",
          %{
            public_id: h.public_id,
            payment_public_id: payment.public_id,
            merchant_id: payment.merchant_id,
            released_at: DateTime.to_iso8601(DateTime.utc_now())
          },
          correlation_id: payment.public_id
        )
      end)
      |> Multi.insert(:payment_state_outbox, fn _ -> release_payment_outbox(payment) end)
      |> Repo.transaction()
      |> case do
        {:ok, %{hold: h}} -> {:ok, h}
        {:error, _step, reason, _changes} -> {:error, reason}
      end
    end
  end

  @doc """
  Buyer opens a dispute against the escrow hold.
  Transitions hold to disputed, payment to escrow_disputed.
  """
  def open_dispute(hold_public_id, actor, note) do
    with {:ok, hold} <- get_hold_for_update(hold_public_id, "held") do
      payment = Repo.get!(Payment, hold.payment_id)

      Multi.new()
      |> Multi.update(:hold, EscrowHold.transition_changeset(hold, "disputed"))
      |> Multi.run(:transition, fn _repo, _ ->
        payment
        |> Payment.transition_changeset("escrow_disputed")
        |> Repo.update()
      end)
      |> Multi.insert(:dispute_event, fn _ ->
        EscrowDisputeEvent.changeset(%EscrowDisputeEvent{}, %{
          escrow_hold_id: hold.id,
          merchant_id: hold.merchant_id,
          event_type: "dispute_opened",
          actor: actor,
          note: note
        })
      end)
      |> Multi.run(:event, fn _repo, %{hold: h, transition: updated_payment} ->
        insert_event(updated_payment, h, "escrow.disputed")
      end)
      |> Multi.insert(:outbox, fn %{hold: h} ->
        Outbox.build_changeset(
          h,
          "escrow.disputed",
          %{
            public_id: h.public_id,
            payment_public_id: payment.public_id,
            merchant_id: payment.merchant_id,
            actor: actor
          },
          correlation_id: payment.public_id
        )
      end)
      |> Multi.insert(:payment_state_outbox, fn _ ->
        Outbox.build_changeset(
          payment,
          "payment.escrow_disputed",
          %{
            public_id: payment.public_id,
            state: "escrow_disputed",
            mode: payment.mode,
            merchant_code: merchant_code(payment.merchant_id),
            amount: payment.amount,
            currency: payment.currency
          },
          correlation_id: payment.public_id
        )
      end)
      |> Repo.transaction()
      |> case do
        {:ok, %{hold: h}} -> {:ok, h}
        {:error, _step, reason, _changes} -> {:error, reason}
      end
    end
  end

  @doc """
  Ops resolves a disputed escrow.
  outcome: "release" (merchant wins) | "refund" (buyer wins)
  """
  def resolve_dispute(hold_public_id, outcome, actor, note, %PaymentAttempt{} = attempt) do
    with {:ok, hold} <- get_hold_for_update(hold_public_id, "disputed"),
         {:ok, outcome_atom} <- validate_outcome(outcome) do
      payment = Repo.get!(Payment, hold.payment_id)

      build_resolve_multi(hold, payment, attempt, actor, note, outcome_atom)
      |> Repo.transaction()
      |> case do
        {:ok, %{hold: h}} -> {:ok, h}
        {:error, _step, reason, _changes} -> {:error, reason}
      end
    end
  end

  defp resolution_params(:release),
    do: {"released", "escrow_released", "resolved_for_merchant", :released_at}

  defp resolution_params(:refund),
    do: {"refunded", "escrow_disputed", "resolved_for_buyer", :refunded_at}

  defp build_resolve_multi(hold, payment, attempt, actor, note, outcome_atom) do
    {hold_state, payment_state, event_type, ts_field} = resolution_params(outcome_atom)

    Multi.new()
    |> Multi.update(:hold, fn _ ->
      hold
      |> EscrowHold.transition_changeset(hold_state)
      |> Ecto.Changeset.put_change(ts_field, DateTime.utc_now())
    end)
    |> Multi.run(:transition, fn _repo, _ ->
      payment |> Payment.transition_changeset(payment_state) |> Repo.update()
    end)
    |> Multi.run(:ledger, fn _repo, %{hold: h} ->
      post_resolution_ledger(outcome_atom, payment, attempt, h.id)
    end)
    |> Multi.insert(:dispute_event, fn _ ->
      EscrowDisputeEvent.changeset(%EscrowDisputeEvent{}, %{
        escrow_hold_id: hold.id,
        merchant_id: hold.merchant_id,
        event_type: event_type,
        actor: actor,
        note: note
      })
    end)
    |> Multi.run(:event, fn _repo, %{hold: h, transition: updated_payment} ->
      insert_event(updated_payment, h, "escrow.#{event_type}")
    end)
    |> Multi.insert(:payment_state_outbox, fn _ ->
      build_resolution_outbox(payment, payment_state)
    end)
  end

  defp build_resolution_outbox(payment, "escrow_released") do
    release_payment_outbox(payment)
  end

  defp build_resolution_outbox(payment, portal_state) do
    fr = fetch_fee_record(payment)
    net_amount = if fr, do: payment.amount - fr.amount, else: payment.amount

    Outbox.build_changeset(
      payment,
      "payment.#{portal_state}",
      %{
        public_id: payment.public_id,
        state: portal_state,
        mode: payment.mode,
        merchant_code: merchant_code(payment.merchant_id),
        amount: payment.amount,
        currency: payment.currency,
        net_amount: net_amount,
        fee_kind: (fr && fr.fee_kind) || "psp_margin"
      },
      correlation_id: payment.public_id
    )
  end

  @doc """
  Finds the active (held) escrow hold for a payment.
  Returns `{:ok, hold}` or `{:error, :not_found}`.
  Used by the webhook processor to route simulator escrow events.
  """
  def find_held_for_payment(payment_id) do
    case Repo.one(
           from h in EscrowHold,
             where: h.payment_id == ^payment_id and h.state == "held",
             limit: 1
         ) do
      nil -> {:error, :not_found}
      hold -> {:ok, hold}
    end
  end

  @doc """
  Fetches an escrow hold by public_id.
  """
  def get_hold("pay_" <> _ = payment_public_id) do
    case Repo.get_by(Payment, public_id: payment_public_id) do
      nil ->
        {:error, :not_found}

      payment ->
        case Repo.get_by(EscrowHold, payment_id: payment.id) do
          nil -> {:error, :not_found}
          hold -> {:ok, hold}
        end
    end
  end

  def get_hold(public_id) do
    case Repo.get_by(EscrowHold, public_id: public_id) do
      nil -> {:error, :not_found}
      hold -> {:ok, hold}
    end
  end

  @doc """
  Lists escrow holds for a merchant, optionally filtered by state.
  """
  def list_holds(merchant_id, opts \\ []) do
    state = Keyword.get(opts, :state)

    EscrowHold
    |> where([h], h.merchant_id == ^merchant_id)
    |> maybe_filter_state(state)
    |> order_by([h], desc: h.inserted_at)
    |> Repo.all()
  end

  @doc """
  Checks whether the given payment should be held in escrow.
  Cascade: payment link escrow setting → merchant checkout config default.
  Returns:
    {:ok, %{enabled: true,  payment_link: %PaymentLink{}, merchant_config: nil}}
    {:ok, %{enabled: true,  payment_link: nil, merchant_config: %MerchantCheckoutConfig{}}}
    {:ok, %{enabled: false, payment_link: nil, merchant_config: nil}}
  """
  def escrow_info_for(payment) do
    with session_id when is_binary(session_id) <-
           get_in(payment.metadata, ["checkout_session_id"]),
         %CheckoutSession{} = session <- Repo.get_by(CheckoutSession, public_id: session_id) do
      resolve_escrow_source(session)
    else
      _ -> {:ok, %{enabled: false, payment_link: nil, merchant_config: nil}}
    end
  end

  defp resolve_escrow_source(%CheckoutSession{payment_link_id: link_id, merchant_id: merchant_id})
       when is_binary(link_id) do
    case Repo.get(PaymentLink, link_id) do
      %PaymentLink{escrow_enabled: true} = link ->
        {:ok, %{enabled: true, payment_link: link, merchant_config: nil}}

      _ ->
        resolve_escrow_from_merchant(merchant_id)
    end
  end

  defp resolve_escrow_source(%CheckoutSession{merchant_id: merchant_id}) do
    resolve_escrow_from_merchant(merchant_id)
  end

  defp resolve_escrow_from_merchant(merchant_id) do
    case Repo.get(MerchantCheckoutConfig, merchant_id) do
      %MerchantCheckoutConfig{escrow_enabled: true} = config ->
        {:ok, %{enabled: true, payment_link: nil, merchant_config: config}}

      _ ->
        {:ok, %{enabled: false, payment_link: nil, merchant_config: nil}}
    end
  end

  # ── Private ──────────────────────────────────────────────────────────────────

  defp get_hold_for_update(public_id, expected_state) do
    case Repo.get_by(EscrowHold, public_id: public_id) do
      nil -> {:error, :not_found}
      %EscrowHold{state: ^expected_state} = hold -> {:ok, hold}
      %EscrowHold{} -> {:error, :invalid_state}
    end
  end

  defp maybe_filter_state(query, nil), do: query
  defp maybe_filter_state(query, state), do: where(query, [h], h.state == ^state)

  defp validate_outcome("release"), do: {:ok, :release}
  defp validate_outcome("refund"), do: {:ok, :refund}
  defp validate_outcome(_), do: {:error, :invalid_outcome}

  defp post_resolution_ledger(:release, payment, _attempt, hold_id) do
    with {:ok, _} <- Ledger.post_escrow_release(payment, hold_id),
         {:ok, _} <- deduct_escrow_fee(payment) do
      {:ok, :released}
    end
  end

  defp post_resolution_ledger(:refund, payment, attempt, hold_id) do
    Ledger.post_escrow_refund(payment, attempt, hold_id)
  end

  defp deduct_escrow_fee(payment) do
    case fetch_fee_record(payment) do
      nil -> {:ok, :no_fee}
      fr -> Ledger.post_fee_deduction(payment, fr)
    end
  end

  defp release_payment_outbox(payment) do
    fr = fetch_fee_record(payment)
    net_amount = if fr, do: payment.amount - fr.amount, else: payment.amount

    Outbox.build_changeset(
      payment,
      "payment.escrow_released",
      %{
        public_id: payment.public_id,
        state: "escrow_released",
        mode: payment.mode,
        merchant_code: merchant_code(payment.merchant_id),
        amount: payment.amount,
        currency: payment.currency,
        net_amount: net_amount,
        paid_at: DateTime.utc_now() |> DateTime.to_iso8601(),
        fee_kind: (fr && fr.fee_kind) || "psp_margin"
      },
      correlation_id: payment.public_id
    )
  end

  defp fetch_fee_record(%Payment{} = payment) do
    Repo.one(
      from(fr in FeeRecord,
        join: pa in PaymentAttempt,
        on: pa.id == fr.source_id,
        where:
          fr.source_type == "payment_attempt" and
            pa.payment_id == ^payment.id and
            fr.party == "platform",
        order_by: [asc: fr.inserted_at],
        limit: 1
      )
    )
  end

  defp merchant_code(merchant_id) do
    case Repo.get(Merchant, merchant_id) do
      %Merchant{public_id: code} -> code
      nil -> nil
    end
  end

  defp insert_event(%Payment{} = payment, %EscrowHold{} = hold, event_type) do
    now = DateTime.utc_now()

    %PaymentEvent{}
    |> PaymentEvent.changeset(%{
      payment_id: payment.id,
      version: payment.version,
      event_type: event_type,
      from_state: hold.state,
      to_state: hold.state,
      actor: "system",
      correlation_id: payment.public_id,
      occurred_at: now,
      recorded_at: now
    })
    |> Repo.insert()
  end
end
