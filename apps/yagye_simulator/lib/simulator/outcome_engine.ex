defmodule Simulator.OutcomeEngine do
  @moduledoc """
  Determines charge and prompt outcomes from scenario rates and an optional seed.

  When a seed is provided the outcome is deterministic — same seed always produces
  the same sequence. This makes failing tests reproducible without needing to
  describe the exact sequence that triggered the failure.

  Without a seed a random value is used, which exercises the rate distribution
  across the full test suite without being tied to a specific run.
  """

  require OpenTelemetry.Tracer

  alias Simulator.Scenarios.Schemas.Scenario

  @type card_outcome :: :authorised | :declined | :timeout | :provider_error
  @type wallet_outcome :: :approved | :declined | :expired | :insufficient_funds | :not_registered

  # Fixed test card numbers for deterministic card/bank outcomes.
  # Spaces are stripped before lookup so testers can enter "4242 4242 4242 4242".
  # Tuples carry a specific decline code; plain atoms use the scenario default.
  @fixed_card_outcomes %{
    "4242424242424242" => :authorised,
    "4000000000000002" => {:declined, "DO_NOT_HONOUR"},
    "4000000000009995" => {:declined, "INSUFFICIENT_FUNDS"},
    "4000000000000069" => {:declined, "EXPIRED_CARD"},
    "4000000000000119" => :timeout,
    "4000000000000259" => :provider_error
  }

  @fixed_card_last4_outcomes %{
    "4242" => :authorised,
    "0002" => {:declined, "DO_NOT_HONOUR"},
    "9995" => {:declined, "INSUFFICIENT_FUNDS"},
    "0069" => {:declined, "EXPIRED_CARD"},
    "0119" => :timeout,
    "0259" => :provider_error
  }

  @spec card_number_outcome(binary() | nil) :: card_outcome() | {:declined, binary()} | nil
  def card_number_outcome(nil), do: nil

  def card_number_outcome(card_number) when is_binary(card_number) do
    normalized = String.replace(card_number, ~r/\s+/, "")

    Map.get(@fixed_card_outcomes, normalized) ||
      Map.get(@fixed_card_last4_outcomes, normalized)
  end

  @spec fixed_card_outcomes() :: map()
  def fixed_card_outcomes, do: @fixed_card_outcomes

  @fixed_msisdn_outcomes %{
    # Standard outcomes
    "0241000001" => :approved,
    "0241000002" => :insufficient_funds,
    "0241000003" => :expired,
    "0241000004" => :not_registered,
    "0501000001" => :approved,
    "0501000002" => :insufficient_funds,
    "0571000001" => :approved,
    "0571000002" => :insufficient_funds,
    # Stuck-payment recovery test MSISDNs.
    # 0241000005: charge resolves AUTHORISED but webhook is not delivered —
    #   forces yagye_core to rely on PaymentStatusCheckWorker polling.
    # 0241000006: charge stays PENDING_AUTH forever (webhook delivery skipped) —
    #   exercises PaymentTimeoutWorker hard deadline.
    "0241000005" => :approved_no_webhook,
    "0241000006" => :pending_no_webhook
  }

  # MSISDNs for which the simulator intentionally suppresses webhook delivery.
  # The charge is still transitioned on the simulator side (so query_charge
  # returns the real state), but no POST is sent to yagye_core.
  @suppress_webhook_msisdns MapSet.new(["0241000005", "0241000006"])

  @spec msisdn_wallet_outcome(binary()) :: wallet_outcome() | nil
  def msisdn_wallet_outcome(msisdn) do
    Map.get(@fixed_msisdn_outcomes, msisdn)
  end

  @spec fixed_msisdn_outcomes() :: %{binary() => wallet_outcome()}
  def fixed_msisdn_outcomes, do: @fixed_msisdn_outcomes

  @spec suppress_webhook?(binary() | nil) :: boolean()
  def suppress_webhook?(msisdn), do: MapSet.member?(@suppress_webhook_msisdns, msisdn || "")

  @spec card_outcome(Scenario.t() | nil, integer() | nil) :: card_outcome()
  def card_outcome(scenario, seed) do
    OpenTelemetry.Tracer.with_span "simulator.outcome_engine.card" do
      roll = roll(seed)
      scenario = scenario || defaults()

      decline = to_float(scenario.decline_rate)
      timeout = to_float(scenario.timeout_rate)
      error = to_float(scenario.provider_error_rate)

      outcome =
        cond do
          roll < decline -> :declined
          roll < decline + timeout -> :timeout
          roll < decline + timeout + error -> :provider_error
          true -> :authorised
        end

      OpenTelemetry.Tracer.set_attributes([{"outcome", Atom.to_string(outcome)}])
      outcome
    end
  end

  @spec wallet_outcome(Scenario.t() | nil, integer() | nil) :: wallet_outcome()
  def wallet_outcome(scenario, seed) do
    OpenTelemetry.Tracer.with_span "simulator.outcome_engine.wallet" do
      roll = roll(seed)
      scenario = scenario || defaults()

      decline = to_float(scenario.decline_rate)
      timeout = to_float(scenario.timeout_rate)

      outcome =
        cond do
          roll < decline -> :declined
          roll < decline + timeout -> :expired
          true -> :approved
        end

      OpenTelemetry.Tracer.set_attributes([{"outcome", Atom.to_string(outcome)}])
      outcome
    end
  end

  # Fixed destination_refs (MSISDNs) for deterministic disbursement outcomes.
  # These simulate mobile money payout failures and returns.
  # 0241000008 → recipient not registered on the network
  # 0241000009 → transient network error (retryable in real life)
  # 0241000000 → account closed / returned by the network
  @fixed_disbursement_outcomes %{
    "0241000008" => {:failed, "RECIPIENT_NOT_REGISTERED"},
    "0241000009" => {:failed, "NETWORK_ERROR"},
    "0241000000" => {:returned, "ACCOUNT_CLOSED"}
  }

  @spec disbursement_outcome(binary()) :: :paid | {:failed, binary()} | {:returned, binary()}
  def disbursement_outcome(destination_ref) do
    Map.get(@fixed_disbursement_outcomes, destination_ref, :paid)
  end

  @spec fixed_disbursement_outcomes() :: map()
  def fixed_disbursement_outcomes, do: @fixed_disbursement_outcomes

  @spec name_enquiry_outcome(binary()) :: :found | :not_found
  def name_enquiry_outcome(msisdn) do
    cond do
      # Fixed test number: always not registered
      msisdn == "0241000004" -> :not_found
      # General heuristic: MSISDN ending in 0 = NOT_FOUND scenario
      String.ends_with?(msisdn, "0") -> :not_found
      true -> :found
    end
  end

  # ── Private ──────────────────────────────────────────────────────────────────

  defp roll(nil) do
    :rand.uniform()
  end

  defp roll(seed) when is_integer(seed) do
    :rand.seed(:exsss, {seed, seed + 1, seed + 2})
    :rand.uniform()
  end

  defp to_float(%Decimal{} = d), do: Decimal.to_float(d)
  defp to_float(f) when is_float(f), do: f
  defp to_float(i) when is_integer(i), do: i / 1.0

  defp defaults do
    %{
      decline_rate: Decimal.new("0.050"),
      timeout_rate: Decimal.new("0.040"),
      provider_error_rate: Decimal.new("0.010")
    }
  end
end
