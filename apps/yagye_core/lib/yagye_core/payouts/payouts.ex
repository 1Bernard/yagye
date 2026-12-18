defmodule YagyeCore.Payouts do
  @moduledoc false

  import Ecto.Query

  require Logger

  alias Ecto.Multi
  alias YagyeCore.Ledger
  alias YagyeCore.Merchants.Schemas.Merchant
  alias YagyeCore.Outbox
  alias YagyeCore.Payments.Schemas.MomoNetworkConfig
  alias YagyeCore.Payouts.Schemas.{Payout, PayoutDestination, PayoutRecipient}
  alias YagyeCore.Payouts.Workers.PayoutSagaWorker
  alias YagyeCore.Pricing
  alias YagyeCore.Repo
  alias YagyeCore.Shared.Pagination

  @momo_network_provider_codes %{
    "MTN" => "mtn_momo_gh",
    "TELECEL" => "telecel_cash_gh",
    "VODAFONE" => "telecel_cash_gh",
    "AIRTELTIGO" => "airteltigo_money_gh"
  }

  # ── Public API ───────────────────────────────────────────────────────────────

  def create_payout(merchant_id, attrs) do
    with :ok <- ensure_merchant_active(merchant_id),
         {:ok, attrs} <- resolve_payout_target(attrs, merchant_id) do
      Multi.new()
      |> Multi.insert(:payout, Payout.create_changeset(%Payout{}, attrs))
      |> Multi.run(:job, fn _repo, %{payout: payout} ->
        PayoutSagaWorker.new(%{payout_id: payout.id}) |> Oban.insert()
      end)
      |> Multi.insert(:outbox, fn %{payout: payout} ->
        Outbox.build_changeset(
          payout,
          "payout.created",
          %{
            payout_code: payout.public_id,
            merchant_code: merchant_code(merchant_id),
            state: payout.state,
            amount: payout.amount,
            currency: payout.currency,
            destination_type: payout.destination_type,
            destination_fingerprint: payout.destination_fingerprint,
            recipient_name: payout.recipient_name,
            is_disbursement: payout.is_disbursement,
            scheduled_for: payout.scheduled_for && Date.to_iso8601(payout.scheduled_for),
            mode: payout.mode
          },
          correlation_id: payout.public_id
        )
      end)
      |> Repo.transaction()
      |> case do
        {:ok, %{payout: payout}} -> {:ok, payout}
        {:error, _step, reason, _changes} -> {:error, reason}
      end
    end
  end

  defp resolve_payout_target(attrs, merchant_id) do
    dest_ref = attrs["destination_id"] || attrs[:destination_id]
    recip_ref = attrs["recipient_id"] || attrs[:recipient_id]

    cond do
      is_binary(recip_ref) and String.starts_with?(recip_ref, "prc_") ->
        resolve_recipient_target(attrs, recip_ref, merchant_id)

      is_binary(dest_ref) and binary_part(dest_ref, 0, 4) == "pdt_" ->
        maybe_resolve_destination(attrs, dest_ref, merchant_id)

      true ->
        {:ok, Map.put(attrs, :merchant_id, merchant_id)}
    end
  end

  defp resolve_recipient_target(attrs, public_id, merchant_id) do
    case Repo.get_by(PayoutRecipient,
           public_id: public_id,
           merchant_id: merchant_id,
           active: true
         ) do
      nil ->
        {:error, :recipient_not_found}

      r ->
        clean = attrs |> Map.delete("recipient_id") |> Map.delete(:recipient_id)

        {:ok,
         clean
         |> Map.put(:merchant_id, merchant_id)
         |> Map.put(:recipient_id, r.id)
         |> Map.put(:destination_type, r.kind)
         |> Map.put(:destination_fingerprint, r.fingerprint)
         |> Map.put(:recipient_name, r.recipient_name)
         |> Map.put(:is_disbursement, true)}
    end
  end

  # Only resolve public_id refs from the API; internal UUID refs bypass (tests, saga).
  defp maybe_resolve_destination(attrs, ref, merchant_id)
       when is_binary(ref) and binary_part(ref, 0, 4) == "pdt_" do
    case Repo.get_by(PayoutDestination, public_id: ref, merchant_id: merchant_id, active: true) do
      nil ->
        {:error, :destination_not_found}

      dest ->
        {:ok,
         attrs
         |> Map.put(:merchant_id, merchant_id)
         |> Map.put(:destination_id, dest.id)
         |> Map.put(:destination_type, dest.kind)
         |> Map.put(:destination_fingerprint, dest.fingerprint)}
    end
  end

  defp maybe_resolve_destination(attrs, _ref, merchant_id) do
    {:ok, Map.put(attrs, :merchant_id, merchant_id)}
  end

  defp merchant_code(merchant_id) do
    case Repo.get(Merchant, merchant_id) do
      %Merchant{public_id: code} -> code
      nil -> nil
    end
  end

  defp ensure_merchant_active(merchant_id) do
    case Repo.get(Merchant, merchant_id) do
      %Merchant{activity_state: "suspended"} -> {:error, :merchant_suspended}
      _ -> :ok
    end
  end

  @doc """
  Returns paid payouts that have no corresponding `payout_completed` ledger entry.
  Used by ops to surface accounting gaps — e.g. when `post_payout_completed` failed
  silently after the payout state was already written.
  """
  def list_ledger_gaps(opts \\ []) do
    mode = Keyword.get(opts, :mode)
    limit = Keyword.get(opts, :limit, 100)

    base =
      from(p in Payout,
        left_join: e in YagyeCore.Ledger.Schemas.Entry,
        on:
          e.source_type == "payout" and e.source_id == p.id and
            e.entry_type == "payout_completed",
        where: p.state == "paid",
        where: is_nil(e.id),
        order_by: [desc: p.completed_at],
        limit: ^limit,
        select: p
      )

    base = if mode, do: where(base, [p], p.mode == ^mode), else: base
    Repo.all(base)
  end

  def get_payout(id) do
    case Repo.get(Payout, id) do
      nil -> {:error, :not_found}
      payout -> {:ok, payout}
    end
  end

  def get_payout_by_public_id(public_id) do
    case Repo.get_by(Payout, public_id: public_id) do
      nil -> {:error, :not_found}
      payout -> {:ok, payout}
    end
  end

  def list_payouts(merchant_id, opts \\ []) do
    state = Keyword.get(opts, :state)
    base = from(p in Payout, where: p.merchant_id == ^merchant_id)
    base = if state, do: where(base, [p], p.state == ^state), else: base
    {:ok, Pagination.paginate(base, :public_id, opts)}
  end

  def transition(payout, to_state, extra \\ %{}) do
    Multi.new()
    |> Multi.update(:payout, Payout.transition_changeset(payout, to_state, extra))
    |> Multi.insert(:outbox, fn %{payout: updated} ->
      build_payout_outbox(updated, "payout.#{to_state}")
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{payout: updated}} -> {:ok, updated}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  def mark_paid(payout, provider_reference) do
    Multi.new()
    |> Multi.update(
      :payout,
      Payout.transition_changeset(payout, "paid", %{
        provider_reference: provider_reference,
        completed_at: DateTime.utc_now()
      })
    )
    |> Multi.run(:ledger, fn _repo, %{payout: updated} ->
      Ledger.post_payout_completed(updated)
    end)
    |> Multi.run(:fee_result, fn _repo, _changes ->
      compute_disbursement_fee(payout)
    end)
    |> Multi.run(:fee_record, fn _repo, %{fee_result: fee_result} ->
      record_disbursement_fee(payout, fee_result)
    end)
    |> Multi.run(:fee_ledger, fn _repo, %{payout: updated, fee_record: fr} ->
      if fr, do: Ledger.post_disbursement_fee_deduction(updated, fr), else: {:ok, nil}
    end)
    |> Multi.run(:payout_with_fee, fn _repo, %{payout: updated, fee_record: fr} ->
      if fr do
        updated
        |> Ecto.Changeset.change(fee_amount: fr.amount)
        |> Repo.update()
      else
        {:ok, updated}
      end
    end)
    |> Multi.insert(:outbox, fn %{payout_with_fee: final} ->
      build_payout_outbox(final, "payout.paid")
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{payout_with_fee: updated}} -> {:ok, updated}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  def mark_returned(payout, failure_code) do
    Multi.new()
    |> Multi.update(
      :payout,
      Payout.transition_changeset(payout, "returned", %{
        failure_code: failure_code,
        returned_at: DateTime.utc_now()
      })
    )
    |> Multi.run(:ledger, fn _repo, %{payout: updated} ->
      Ledger.post_payout_reversed(updated)
    end)
    |> Multi.insert(:outbox, fn %{payout: updated} ->
      build_payout_outbox(updated, "payout.returned")
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{payout: updated}} -> {:ok, updated}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  def mark_awaiting_funds(payout) do
    Multi.new()
    |> Multi.update(
      :payout,
      Payout.transition_changeset(payout, "awaiting_funds")
    )
    |> Multi.insert(:outbox, fn %{payout: updated} ->
      build_payout_outbox(updated, "payout.awaiting_funds")
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{payout: updated}} -> {:ok, updated}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  def mark_failed(payout, failure_code) do
    Multi.new()
    |> Multi.update(
      :payout,
      Payout.transition_changeset(payout, "failed", %{failure_code: failure_code})
    )
    |> Multi.run(:ledger, fn _repo, %{payout: updated} ->
      Ledger.post_payout_reversed(updated)
    end)
    |> Multi.insert(:outbox, fn %{payout: updated} ->
      build_payout_outbox(updated, "payout.failed")
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{payout: updated}} -> {:ok, updated}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  defp build_payout_outbox(payout, event_type) do
    Outbox.build_changeset(
      payout,
      event_type,
      %{
        payout_code: payout.public_id,
        merchant_code: merchant_code(payout.merchant_id),
        state: payout.state,
        amount: payout.amount,
        currency: payout.currency,
        destination_type: payout.destination_type,
        destination_fingerprint: payout.destination_fingerprint,
        recipient_name: payout.recipient_name,
        is_disbursement: payout.is_disbursement,
        failure_code: payout.failure_code,
        mode: payout.mode,
        fee_amount: payout.fee_amount
      },
      correlation_id: payout.public_id
    )
  end

  defp compute_disbursement_fee(%Payout{is_disbursement: true} = payout) do
    provider_code = provider_code_for_payout(payout)

    case Pricing.compute_fee(
           payout.merchant_id,
           payout.amount,
           "disbursement",
           provider_code,
           payout.currency
         ) do
      {:ok, fee} ->
        {:ok, fee}

      {:error, reason} ->
        Logger.info(
          "disbursement_fee_skipped payout=#{payout.public_id} " <>
            "reason=#{inspect(reason)} provider_code=#{inspect(provider_code)}"
        )

        {:ok, nil}
    end
  end

  defp compute_disbursement_fee(_payout), do: {:ok, nil}

  defp provider_code_for_payout(%Payout{
         destination_type: "mobile_money",
         destination_fingerprint: msisdn
       })
       when is_binary(msisdn) and byte_size(msisdn) >= 3 do
    prefix = String.slice(msisdn, 0, 3)

    case Repo.one(from(c in MomoNetworkConfig, where: ^prefix in c.msisdn_prefixes, limit: 1)) do
      %{network: network} -> Map.get(@momo_network_provider_codes, String.upcase(network))
      nil -> nil
    end
  end

  defp provider_code_for_payout(_payout), do: nil

  defp record_disbursement_fee(_payout, nil), do: {:ok, nil}

  defp record_disbursement_fee(payout, fee_result) do
    case Pricing.record_fee(
           "payout",
           payout.id,
           payout.merchant_id,
           fee_result,
           payout.mode,
           "disbursement_fee"
         ) do
      {:ok, fr} ->
        {:ok, fr}

      {:error, reason} ->
        Logger.warning(
          "disbursement_fee_record_failed payout=#{payout.public_id} reason=#{inspect(reason)}"
        )

        {:ok, nil}
    end
  end

  # ── Recipients ───────────────────────────────────────────────────────────────

  def create_recipient(merchant_id, attrs) do
    %PayoutRecipient{}
    |> PayoutRecipient.create_changeset(Map.put(attrs, :merchant_id, merchant_id))
    |> Repo.insert()
  end

  def list_recipients(merchant_id) do
    from(r in PayoutRecipient,
      where: r.merchant_id == ^merchant_id,
      order_by: [asc: :inserted_at]
    )
    |> Repo.all()
  end

  def get_recipient(id) do
    case Repo.get(PayoutRecipient, id) do
      nil -> {:error, :not_found}
      r -> {:ok, r}
    end
  end

  def get_recipient_by_public_id(public_id) do
    case Repo.get_by(PayoutRecipient, public_id: public_id, active: true) do
      nil -> {:error, :not_found}
      r -> {:ok, r}
    end
  end

  def update_recipient(%PayoutRecipient{} = r, attrs) do
    r |> PayoutRecipient.update_changeset(attrs) |> Repo.update()
  end

  def deactivate_recipient(%PayoutRecipient{} = r) do
    r |> PayoutRecipient.deactivate_changeset() |> Repo.update()
  end

  def reactivate_recipient(%PayoutRecipient{} = r) do
    r |> PayoutRecipient.reactivate_changeset() |> Repo.update()
  end

  def get_recipient_by_public_id_for_merchant(public_id, merchant_id) do
    case Repo.get_by(PayoutRecipient, public_id: public_id, merchant_id: merchant_id) do
      nil -> {:error, :not_found}
      r -> {:ok, r}
    end
  end

  # ── Destinations ─────────────────────────────────────────────────────────────

  def create_destination(merchant_id, attrs) do
    %PayoutDestination{}
    |> PayoutDestination.create_changeset(Map.put(attrs, :merchant_id, merchant_id))
    |> Repo.insert()
  end

  def deactivate_destination(%PayoutDestination{} = dest) do
    dest
    |> PayoutDestination.deactivate_changeset()
    |> Repo.update()
  end

  def transition_destination_verification(%PayoutDestination{} = dest, state) do
    dest
    |> PayoutDestination.verification_changeset(state)
    |> Repo.update()
  end

  @doc """
  Marks a payout destination as verified, enforcing SoD (verified_by must differ from added_by).
  Returns {:ok, destination} or {:error, changeset}.
  """
  def verify_destination(%PayoutDestination{} = dest, verified_by) do
    dest
    |> PayoutDestination.verify_changeset(verified_by)
    |> Repo.update()
  end

  @doc """
  Approves a manual payout, enforcing SoD (approved_by must differ from requested_by).
  Returns {:ok, payout} or {:error, changeset}.
  """
  def approve_payout(%Payout{} = payout, approved_by) do
    payout
    |> Payout.approve_changeset(approved_by)
    |> Repo.update()
  end

  def get_destination(id) do
    case Repo.get(PayoutDestination, id) do
      nil -> {:error, :not_found}
      dest -> {:ok, dest}
    end
  end

  def list_destinations(merchant_id) do
    from(d in PayoutDestination,
      where: d.merchant_id == ^merchant_id and d.active == true,
      order_by: [desc: :is_default, asc: :inserted_at]
    )
    |> Repo.all()
  end

  @doc """
  Sets one destination as default, clearing is_default on all others for the same merchant.
  Returns {:ok, destination} or {:error, :not_found | changeset}.
  """
  def set_default_destination(merchant_id, destination_id) do
    Repo.transaction(fn ->
      case Repo.get_by(PayoutDestination,
             id: destination_id,
             merchant_id: merchant_id,
             active: true
           ) do
        nil -> Repo.rollback(:not_found)
        dest -> do_set_default(dest, merchant_id, destination_id)
      end
    end)
  end

  defp do_set_default(dest, merchant_id, destination_id) do
    from(d in PayoutDestination,
      where: d.merchant_id == ^merchant_id and d.id != ^destination_id and d.is_default == true
    )
    |> Repo.update_all(set: [is_default: false])

    case dest |> Ecto.Changeset.change(is_default: true) |> Repo.update() do
      {:ok, updated} -> updated
      {:error, cs} -> Repo.rollback(cs)
    end
  end

  def get_destination_by_public_id(public_id) do
    case Repo.get_by(PayoutDestination, public_id: public_id, active: true) do
      nil -> {:error, :not_found}
      dest -> {:ok, dest}
    end
  end
end
