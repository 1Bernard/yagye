defmodule YagyeCore.Payouts.Workers.PayoutSagaWorker do
  @moduledoc false

  use Oban.Worker, queue: :payouts, max_attempts: 5

  require Logger
  import Ecto.Query

  alias YagyeCore.Ledger
  alias YagyeCore.Payments.Adapters.{MTNMomoAdapter, PaystackAdapter, SimulatorAdapter}
  alias YagyeCore.Payments.Schemas.MomoNetworkConfig
  alias YagyeCore.Payouts
  alias YagyeCore.Payouts.Schemas.{Payout, PayoutDestination, PayoutRecipient}
  alias YagyeCore.Providers
  alias YagyeCore.Repo

  # Network → PSP code mapping (mirrors Payouts context).
  # Add entries here when new adapters are built.
  @momo_psp_codes %{
    "MTN" => "mtn_momo_gh",
    "TELECEL" => "telecel_cash_gh",
    "VODAFONE" => "telecel_cash_gh",
    "AIRTELTIGO" => "airteltigo_money_gh"
  }

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"payout_id" => payout_id}}) do
    with {:ok, payout} <- load_payout(payout_id) do
      advance(payout)
    end
  end

  # ── State machine ─────────────────────────────────────────────────────────────

  defp advance(%Payout{state: "scheduled"} = payout) do
    case load_payout_target(payout) do
      {:destination, destination} -> advance_with_destination(payout, destination)
      {:recipient, recipient} -> advance_with_recipient(payout, recipient)
    end
  end

  defp advance(%Payout{state: "validating"} = payout) do
    case check_merchant_balance(payout) do
      :ok ->
        with {:ok, updated} <- Payouts.transition(payout, "reserving") do
          advance(updated)
        end

      {:error, :insufficient_balance} ->
        if payout.is_disbursement do
          Payouts.mark_awaiting_funds(payout)
        else
          Payouts.mark_failed(payout, "insufficient_payable_balance")
        end

        :ok
    end
  end

  # Waiting for the next settlement to fund this payout — no-op here.
  # PayoutFundsScanWorker re-enqueues the saga after each settlement sweep.
  defp advance(%Payout{state: "awaiting_funds"}), do: :ok

  defp advance(%Payout{state: "reserving"} = payout) do
    case reserve_payout_funds(payout) do
      {:ok, _entry} ->
        now = DateTime.utc_now()

        case Payouts.transition(payout, "submitted", %{
               submitted_at: now,
               saga_state: %{committed_at: DateTime.to_iso8601(now)}
             }) do
          {:ok, submitted} -> advance(submitted)
          err -> err
        end

      {:error, :insufficient_balance} ->
        Payouts.mark_failed(payout, "insufficient_payable_balance")
        :ok

      {:error, reason} ->
        Payouts.mark_failed(payout, "ledger_commit_failed:#{inspect(reason)}")
        :ok
    end
  end

  # Already dispatched — provider_reference is set; wait for webhook.
  defp advance(%Payout{state: "submitted", provider_reference: ref}) when is_binary(ref), do: :ok

  # Submitted but not yet dispatched — attempt provider submission now.
  defp advance(%Payout{state: "submitted"} = payout) do
    case dispatch_payout(payout) do
      {:ok, ref} ->
        case Payouts.mark_paid(payout, ref) do
          {:ok, _} -> :ok
          {:error, reason} -> {:error, {:mark_paid_failed, reason}}
        end

      {:pending, ref} ->
        Payouts.transition(payout, "submitted", %{provider_reference: ref})
        :ok

      {:error, reason} ->
        Logger.error("[PayoutSagaWorker] dispatch failed for payout #{payout.id}",
          reason: inspect(reason)
        )

        {:error, reason}
    end
  end

  # Terminal states — nothing to do
  defp advance(%Payout{state: state})
       when state in ~w[paid returned failed cancelled],
       do: :ok

  # ── Target-specific advance helpers ──────────────────────────────────────────

  defp advance_with_destination(payout, %{active: false}) do
    Payouts.mark_failed(payout, "destination_inactive")
    :ok
  end

  defp advance_with_destination(payout, %{verification_state: state}) when state != "verified" do
    Payouts.mark_failed(payout, "destination_unverified")
    :ok
  end

  defp advance_with_destination(payout, _destination) do
    with {:ok, updated} <- Payouts.transition(payout, "validating") do
      advance(updated)
    end
  end

  defp advance_with_recipient(payout, %{active: false}) do
    Payouts.mark_failed(payout, "destination_inactive")
    :ok
  end

  defp advance_with_recipient(payout, _recipient) do
    with {:ok, updated} <- Payouts.transition(payout, "validating") do
      advance(updated)
    end
  end

  # ── Helpers ──────────────────────────────────────────────────────────────────

  defp load_payout(payout_id) do
    case Repo.get(Payout, payout_id) do
      nil -> {:error, :not_found}
      payout -> {:ok, payout}
    end
  end

  defp check_merchant_balance(payout) do
    {:ok, raw_balance} =
      Ledger.merchant_payable_balance(payout.merchant_id, payout.currency, payout.mode)

    balance = raw_balance || 0

    if balance >= payout.amount do
      :ok
    else
      {:error, :insufficient_balance}
    end
  end

  # Debit merchant_payable, credit payout_transit — funds committed for transfer.
  # Runs inside a transaction and re-verifies that merchant_payable did not cross
  # below zero after acquiring the row lock in apply_balance.
  defp reserve_payout_funds(payout) do
    Repo.transaction(fn ->
      case check_merchant_balance(payout) do
        :ok -> commit_and_verify(payout)
        {:error, :insufficient_balance} -> Repo.rollback(:insufficient_balance)
      end
    end)
  end

  defp commit_and_verify(payout) do
    case Ledger.post_payout_committed(payout) do
      {:ok, entry} ->
        {:ok, post_balance} =
          Ledger.merchant_payable_balance(payout.merchant_id, payout.currency, payout.mode)

        if (post_balance || 0) < 0, do: Repo.rollback(:insufficient_balance), else: entry

      {:error, reason} ->
        Repo.rollback(reason)
    end
  end

  # ── Disbursement routing ──────────────────────────────────────────────────────

  defp load_payout_target(%Payout{destination_id: dest_id, recipient_id: recip_id}) do
    cond do
      not is_nil(dest_id) ->
        {:destination, Repo.get!(PayoutDestination, dest_id)}

      not is_nil(recip_id) ->
        {:recipient, Repo.get!(PayoutRecipient, recip_id)}
    end
  end

  defp target_kind({:destination, %PayoutDestination{kind: k}}), do: k
  defp target_kind({:recipient, %PayoutRecipient{kind: k}}), do: k

  defp extract_details({:destination, dest}), do: PayoutDestination.decrypt_details(dest)
  defp extract_details({:recipient, recip}), do: PayoutRecipient.decrypt_details(recip)

  # Simulation: route through the real simulator so disbursements are recorded
  # in the simulator DB (visible in admin UI) with genuine DISB_... references.
  defp dispatch_payout(%Payout{mode: "simulation"} = payout) do
    target = load_payout_target(payout)
    kind = target_kind(target)

    case extract_details(target) do
      {:ok, details} ->
        with {:ok, {credential, _source}} <-
               Providers.fetch_credential_for_psp("simulator", "simulation") do
          SimulatorAdapter.disburse(
            build_sim_disburse_params(payout, kind, details),
            credential
          )
          |> normalize_disburse_result()
        end

      {:error, reason} ->
        {:error, {:decrypt_failed, reason}}
    end
  end

  defp dispatch_payout(%Payout{} = payout) do
    target = load_payout_target(payout)
    kind = target_kind(target)

    case extract_details(target) do
      {:ok, details} -> route_payout_dispatch(payout, kind, details)
      {:error, reason} -> {:error, {:decrypt_failed, reason}}
    end
  end

  defp build_sim_disburse_params(payout, "mobile_money", details) do
    %{
      amount: payout.amount,
      currency: payout.currency,
      reference: payout.id,
      destination_type: "mobile_money",
      recipient_msisdn: details["msisdn"] || details["phone_number"]
    }
  end

  defp build_sim_disburse_params(payout, kind, details) do
    %{
      amount: payout.amount,
      currency: payout.currency,
      reference: payout.id,
      destination_type: kind,
      recipient_msisdn: details["account_number"] || details["msisdn"]
    }
  end

  defp route_payout_dispatch(payout, "mobile_money", details) do
    msisdn = details["msisdn"] || details["phone_number"]

    with {:ok, psp_code} <- resolve_mobile_money_psp(details),
         {:ok, {credential, _source}} <- Providers.fetch_credential_for_psp(psp_code, payout.mode) do
      mobile_money_adapter(psp_code).disburse(
        %{
          amount: payout.amount,
          currency: payout.currency,
          reference: payout.id,
          recipient_msisdn: msisdn
        },
        credential
      )
      |> normalize_disburse_result()
    end
  end

  defp route_payout_dispatch(payout, "bank", details) do
    with {:ok, {credential, _source}} <-
           Providers.fetch_credential_for_psp("paystack", payout.mode) do
      PaystackAdapter.disburse(
        %{
          amount: payout.amount,
          currency: payout.currency,
          reference: payout.id,
          recipient_bank_code: details["bank_code"],
          recipient_account_number: details["account_number"],
          recipient_name: details["account_name"] || ""
        },
        credential
      )
      |> normalize_disburse_result()
    end
  end

  defp route_payout_dispatch(_payout, kind, _details) do
    {:error, {:unsupported_destination_kind, kind}}
  end

  # Returns {:ok, psp_code} only for networks that have a live adapter.
  # All others return an explicit error rather than silently routing to the wrong network.
  defp resolve_mobile_money_psp(details) do
    network =
      derive_momo_network(details["network"], details["msisdn"] || details["phone_number"])

    case Map.get(@momo_psp_codes, network) do
      "mtn_momo_gh" -> {:ok, "mtn_momo_gh"}
      nil -> {:error, {:unknown_network, network}}
      other -> {:error, {:unsupported_network, other}}
    end
  end

  defp derive_momo_network(network, _msisdn) when is_binary(network) and network != "" do
    String.upcase(network)
  end

  defp derive_momo_network(_network, msisdn) when is_binary(msisdn) and byte_size(msisdn) >= 3 do
    prefix = String.slice(msisdn, 0, 3)

    case Repo.one(from(c in MomoNetworkConfig, where: ^prefix in c.msisdn_prefixes, limit: 1)) do
      %{network: n} -> String.upcase(n)
      nil -> nil
    end
  end

  defp derive_momo_network(_network, _msisdn), do: nil

  defp mobile_money_adapter("mtn_momo_gh"), do: MTNMomoAdapter

  defp normalize_disburse_result({:ok, %{provider_reference: ref}}), do: {:ok, ref}
  defp normalize_disburse_result({:pending, %{provider_reference: ref}}), do: {:pending, ref}
  defp normalize_disburse_result({:error, _} = err), do: err
end
