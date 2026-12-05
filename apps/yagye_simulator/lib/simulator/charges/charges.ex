defmodule Simulator.Charges do
  @moduledoc false

  import Ecto.Query

  alias Simulator.Charges.Schemas.{Charge, ChargeEvent, NameEnquiry, WalletPrompt}
  alias Simulator.OutcomeEngine
  alias Simulator.Repo
  alias Simulator.Scenarios
  alias Simulator.Webhooks

  # ── Public API ───────────────────────────────────────────────────────────────

  def create_charge(account, attrs) do
    seed = attrs[:seed]
    scenario = resolve_scenario(account, attrs[:scenario_id])

    case attrs.instrument_type do
      "WALLET" -> create_wallet_charge(account, attrs, scenario, seed)
      "BANK" -> create_bank_charge(account, attrs, scenario)
      _card -> create_synchronous_charge(account, attrs, scenario, seed)
    end
  end

  @doc """
  Finds a PENDING_AUTH bank charge by virtual account number and authorises it.
  Called by SimulateTransferController to simulate an incoming bank credit.
  """
  def authorise_bank_charge_by_va(virtual_account_number, amount_minor) do
    with {:ok, charge} <- find_pending_bank_by_va(virtual_account_number),
         :ok <- verify_transfer_amount(charge, amount_minor) do
      now = DateTime.utc_now()
      auth_code = ("AUTH" <> :crypto.strong_rand_bytes(4)) |> Base.encode16()

      result =
        charge
        |> Charge.transition_changeset("AUTHORISED", %{
          auth_code: auth_code,
          rrn: generate_rrn_from_id(charge.account_id),
          authorised_amount_minor: charge.amount_minor,
          captured_amount_minor: charge.amount_minor,
          authorised_at: now
        })
        |> Repo.update()

      case result do
        {:ok, updated} ->
          insert_charge_event(updated, "charge.authorised", "PENDING_AUTH", "AUTHORISED")
          {:ok, updated}

        err ->
          err
      end
    end
  end

  def find_pending_bank_by_va(virtual_account_number) do
    case Repo.get_by(Charge,
           virtual_account_number: virtual_account_number,
           instrument_type: "BANK",
           state: "PENDING_AUTH"
         ) do
      nil -> {:error, :not_found}
      charge -> {:ok, charge}
    end
  end

  def get_by_ref(charge_ref) do
    case Repo.get_by(Charge, charge_ref: charge_ref) do
      nil -> {:error, :not_found}
      charge -> {:ok, charge}
    end
  end

  def name_enquiry(account, attrs) do
    outcome = OutcomeEngine.name_enquiry_outcome(attrs.msisdn)
    account_name = if outcome == :found, do: "#{attrs.network} Subscriber", else: nil

    %NameEnquiry{}
    |> NameEnquiry.changeset(%{
      account_id: account.id,
      charge_id: attrs[:charge_id],
      network: attrs.network,
      msisdn: attrs.msisdn,
      outcome: Atom.to_string(outcome) |> String.upcase(),
      account_name: account_name,
      delay_ms: attrs[:delay_ms] || 200,
      queried_at: DateTime.utc_now()
    })
    |> Repo.insert()
    |> case do
      {:ok, enquiry} -> {:ok, enquiry}
      {:error, _} = err -> err
    end
  end

  # ── Private ──────────────────────────────────────────────────────────────────

  defp create_bank_charge(account, attrs, _scenario) do
    va_number = generate_va_number()
    expires_at = DateTime.add(DateTime.utc_now(), 1_800, :second)
    payment_ref = "PAY-" <> Base.encode16(:crypto.strong_rand_bytes(4))

    charge_attrs =
      base_charge_attrs(account, attrs, nil, nil)
      |> Map.merge(%{
        state: "PENDING_AUTH",
        virtual_account_number: va_number,
        virtual_account_bank: "Simulator Bank Ghana",
        virtual_account_name: "YAGYE PAYMENTS (TEST)",
        virtual_account_expires_at: expires_at,
        payment_reference: payment_ref
      })

    Repo.transaction(fn ->
      with {:ok, charge} <- insert_charge(charge_attrs),
           {:ok, _event} <- insert_charge_event(charge, "charge.created", nil, "PENDING_AUTH") do
        charge
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp create_synchronous_charge(account, attrs, scenario, seed) do
    outcome =
      OutcomeEngine.card_number_outcome(attrs[:card_number]) ||
        OutcomeEngine.card_outcome(scenario, seed)

    now = DateTime.utc_now()

    charge_attrs =
      base_charge_attrs(account, attrs, scenario, seed)
      |> Map.merge(outcome_fields(outcome, attrs.amount_minor, account, scenario, now))

    Repo.transaction(fn ->
      with {:ok, charge} <- insert_charge(charge_attrs),
           {:ok, _event} <- insert_charge_event(charge, "charge.created", nil, charge.state) do
        charge
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp create_wallet_charge(account, attrs, scenario, seed) do
    raw_outcome =
      OutcomeEngine.msisdn_wallet_outcome(attrs[:msisdn]) ||
        OutcomeEngine.wallet_outcome(scenario, seed)

    {outcome, suppress_webhook} =
      case raw_outcome do
        :approved_no_webhook -> {:approved, true}
        :pending_no_webhook -> {:expired, true}
        other -> {other, OutcomeEngine.suppress_webhook?(attrs[:msisdn])}
      end

    now = DateTime.utc_now()
    delay_ms = attrs[:approval_delay_ms] || 3_000

    charge_attrs =
      base_charge_attrs(account, attrs, scenario, seed)
      |> Map.merge(%{state: "PENDING_AUTH", msisdn: attrs[:msisdn]})

    Repo.transaction(fn ->
      with {:ok, charge} <- insert_charge(charge_attrs),
           {:ok, _event} <- insert_charge_event(charge, "charge.created", nil, "PENDING_AUTH"),
           {:ok, _prompt} <- insert_wallet_prompt(charge, attrs, outcome, now),
           # Transition without webhook (suppress mode) or enqueue delivery.
           {:ok, result} <-
             maybe_deliver_webhook(charge, account, outcome, suppress_webhook, delay_ms) do
        result
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp maybe_deliver_webhook(charge, account, outcome, true, _delay_ms) do
    {:ok, transition_charge_without_webhook(charge, account, outcome)}
  end

  defp maybe_deliver_webhook(charge, account, _outcome, false, delay_ms) do
    case Webhooks.enqueue_delivery(account.id, charge.charge_ref,
           schedule_in: max(div(delay_ms, 1000), 1)
         ) do
      {:ok, _job} -> {:ok, charge}
      {:error, _} = err -> err
    end
  end

  defp transition_charge_without_webhook(charge, account, :approved) do
    now = DateTime.utc_now()
    auth_code = ("AUTH" <> :crypto.strong_rand_bytes(4)) |> Base.encode16()
    rrn = ("RRN" <> String.slice(account.id, 0, 8)) |> String.upcase()

    charge
    |> Charge.transition_changeset("AUTHORISED", %{
      auth_code: auth_code,
      rrn: rrn,
      authorised_amount_minor: charge.amount_minor,
      captured_amount_minor: charge.amount_minor,
      authorised_at: now
    })
    |> Repo.update!()
  end

  defp transition_charge_without_webhook(charge, _account, _outcome) do
    charge
    |> Charge.transition_changeset("DECLINED", %{decline_code: "PROMPT_EXPIRED"})
    |> Repo.update!()
  end

  defp base_charge_attrs(account, attrs, scenario, seed) do
    %{
      account_id: account.id,
      charge_ref: Uniq.UUID.uuid4(),
      idempotency_key: attrs[:idempotency_key],
      amount_minor: attrs.amount_minor,
      currency: attrs.currency,
      instrument_type: attrs.instrument_type,
      scenario_id: scenario && scenario.id,
      seed: seed
    }
  end

  defp outcome_fields(:authorised, amount, account, scenario, now) do
    auth_hours = (scenario && scenario.auth_validity_hours) || 24
    arn = if arn_at_auth?(scenario), do: generate_arn(), else: nil

    %{
      state: "AUTHORISED",
      authorised_amount_minor: amount,
      captured_amount_minor: amount,
      auth_code: ("AUTH" <> :crypto.strong_rand_bytes(4)) |> Base.encode16(),
      rrn: generate_rrn(account),
      arn: arn,
      authorised_at: now,
      auth_expires_at: DateTime.add(now, auth_hours * 3_600, :second)
    }
  end

  defp outcome_fields(:declined, _amount, _account, _scenario, _now) do
    %{state: "DECLINED", decline_code: "INSUFFICIENT_FUNDS"}
  end

  defp outcome_fields({:declined, code}, _amount, _account, _scenario, _now) do
    %{state: "DECLINED", decline_code: code}
  end

  defp outcome_fields(:timeout, _amount, _account, _scenario, _now) do
    %{state: "PENDING_AUTH"}
  end

  defp outcome_fields(:provider_error, _amount, _account, _scenario, _now) do
    %{state: "PENDING_AUTH"}
  end

  defp insert_charge(attrs) do
    %Charge{}
    |> Charge.changeset(attrs)
    |> Repo.insert()
  end

  defp insert_charge_event(charge, event_type, from_state, to_state) do
    next_seq =
      from(e in ChargeEvent, where: e.charge_id == ^charge.id, select: count())
      |> Repo.one()

    %ChargeEvent{}
    |> ChargeEvent.changeset(%{
      charge_id: charge.id,
      sequence: next_seq + 1,
      event_type: event_type,
      from_state: from_state,
      to_state: to_state,
      payload: %{}
    })
    |> Repo.insert()
  end

  defp insert_wallet_prompt(charge, attrs, outcome, now) do
    {prompt_state, decline_code} =
      case outcome do
        :approved -> {"APPROVED", nil}
        :declined -> {"DECLINED", "DECLINED_BY_CUSTOMER"}
        :expired -> {"EXPIRED", nil}
        :insufficient_funds -> {"DECLINED", "INSUFFICIENT_FUNDS"}
        :not_registered -> {"DECLINED", "NOT_REGISTERED"}
      end

    network = (attrs[:network] || "MTN") |> String.upcase()

    %WalletPrompt{}
    |> WalletPrompt.changeset(%{
      charge_id: charge.id,
      network: network,
      msisdn: attrs[:msisdn] || "0240000001",
      prompt_state: prompt_state,
      decline_code: decline_code,
      approval_delay_ms: attrs[:approval_delay_ms] || 3_000,
      sent_at: now,
      resolved_at: now
    })
    |> Repo.insert()
  end

  defp resolve_scenario(account, nil) do
    case account.default_scenario do
      %Ecto.Association.NotLoaded{} ->
        loaded = Repo.preload(account, :default_scenario)
        loaded.default_scenario || Scenarios.get_default()

      nil ->
        Scenarios.get_default()

      scenario ->
        scenario
    end
  end

  defp resolve_scenario(_account, scenario_id) do
    case Scenarios.get(scenario_id) do
      {:ok, s} -> s
      _ -> nil
    end
  end

  defp arn_at_auth?(nil), do: true
  defp arn_at_auth?(scenario), do: scenario.arn_issued_at == "authorisation"

  defp generate_arn, do: "ARN" <> (:crypto.strong_rand_bytes(9) |> Base.encode16())
  defp generate_rrn(account), do: ("RRN" <> String.slice(account.id, 0, 8)) |> String.upcase()

  defp generate_rrn_from_id(account_id),
    do: ("RRN" <> String.slice(account_id, 0, 8)) |> String.upcase()

  defp generate_va_number do
    # 13-digit number starting with 074 (simulates a GhIPSS format)
    suffix = :crypto.strong_rand_bytes(5) |> :binary.bin_to_list() |> Enum.map(&rem(&1, 10))

    "074" <>
      Enum.join(suffix) <> String.pad_leading(Integer.to_string(:rand.uniform(99_999)), 5, "0")
  end

  defp verify_transfer_amount(charge, amount_minor) do
    if charge.amount_minor == amount_minor do
      :ok
    else
      {:error, :amount_mismatch}
    end
  end
end
