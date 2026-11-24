defmodule Simulator.Disbursements do
  @moduledoc """
  Creates and manages disbursements for the simulator.

  Outcome is determined by the destination_ref (MSISDN) via OutcomeEngine.
  Fixed test MSISDNs produce FAILED or RETURNED outcomes; all other refs → PAID.
  """

  alias Simulator.Accounts.Schemas.Account
  alias Simulator.Disbursements.Schemas.Disbursement
  alias Simulator.OutcomeEngine
  alias Simulator.Repo

  @doc """
  Creates a disbursement for `account` with an outcome based on the destination_ref.

  - Default (any ref not in the fixed map) → PAID
  - 0241000008 → FAILED / RECIPIENT_NOT_REGISTERED
  - 0241000009 → FAILED / NETWORK_ERROR
  - 0241000000 → RETURNED / ACCOUNT_CLOSED

  Returns `{:ok, %Disbursement{}}`.
  """
  def create_disbursement(%Account{} = account, attrs) do
    now = DateTime.utc_now()
    ref = "DISB_" <> Uniq.UUID.uuid7()

    {state, failure_code, return_reason, paid_at, returned_at} =
      resolve_outcome(attrs[:destination_ref] || attrs["destination_ref"], now)

    %Disbursement{}
    |> Disbursement.changeset(
      Map.merge(attrs, %{
        account_id: account.id,
        disbursement_ref: ref,
        state: state,
        failure_code: failure_code,
        return_reason: return_reason,
        paid_at: paid_at,
        returned_at: returned_at
      })
    )
    |> Repo.insert()
  end

  defp resolve_outcome(destination_ref, now) do
    case OutcomeEngine.disbursement_outcome(destination_ref || "") do
      :paid -> {"PAID", nil, nil, now, nil}
      {:failed, code} -> {"FAILED", code, nil, nil, nil}
      {:returned, reason} -> {"RETURNED", nil, reason, nil, now}
    end
  end
end
