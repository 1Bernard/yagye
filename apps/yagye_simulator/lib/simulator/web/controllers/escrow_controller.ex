defmodule Simulator.Web.Controllers.EscrowController do
  @moduledoc """
  Simulates buyer-side escrow actions for escrow-enabled payment links.

  POST /charges/:ref/escrow/confirm
    Fire an "escrow.buyer_confirmed" webhook to yagye_core, simulating the buyer
    confirming receipt of goods/services. Core will release the escrow hold and
    credit the merchant's payable balance.

  POST /charges/:ref/escrow/dispute
    Fire an "escrow.buyer_disputed" webhook to yagye_core, simulating the buyer
    opening a dispute against the escrow hold. Core transitions the hold to
    disputed state pending ops resolution.
  """

  use Phoenix.Controller, formats: [:json]

  alias Simulator.Charges

  def confirm(conn, %{"ref" => charge_ref}) do
    account = conn.assigns.current_account

    with {:ok, charge} <- Charges.get_by_ref(charge_ref),
         :ok <- validate_ownership(charge, account),
         :ok <- validate_escrow_actionable(charge) do
      payload = %{"charge_ref" => charge_ref}

      case deliver_webhook(account, "escrow.buyer_confirmed", payload) do
        :ok ->
          json(conn, %{status: "escrow_release_notified", charge_ref: charge_ref})

        {:error, reason} ->
          conn |> put_status(502) |> json(%{error: "webhook_delivery_failed", detail: reason})
      end
    else
      {:error, :not_found} ->
        conn |> put_status(404) |> json(%{error: "charge_not_found"})

      {:error, :wrong_account} ->
        conn |> put_status(403) |> json(%{error: "charge_belongs_to_different_account"})

      {:error, {:not_escrow_actionable, state}} ->
        conn
        |> put_status(422)
        |> json(%{error: "charge_not_escrow_actionable", state: state})
    end
  end

  def dispute(conn, %{"ref" => charge_ref} = params) do
    account = conn.assigns.current_account

    with {:ok, charge} <- Charges.get_by_ref(charge_ref),
         :ok <- validate_ownership(charge, account),
         :ok <- validate_escrow_actionable(charge) do
      payload = %{
        "charge_ref" => charge_ref,
        "note" => params["note"] || "buyer_dispute"
      }

      case deliver_webhook(account, "escrow.buyer_disputed", payload) do
        :ok ->
          json(conn, %{
            status: "escrow_dispute_notified",
            charge_ref: charge_ref,
            note: payload["note"]
          })

        {:error, reason} ->
          conn |> put_status(502) |> json(%{error: "webhook_delivery_failed", detail: reason})
      end
    else
      {:error, :not_found} ->
        conn |> put_status(404) |> json(%{error: "charge_not_found"})

      {:error, :wrong_account} ->
        conn |> put_status(403) |> json(%{error: "charge_belongs_to_different_account"})

      {:error, {:not_escrow_actionable, state}} ->
        conn
        |> put_status(422)
        |> json(%{error: "charge_not_escrow_actionable", state: state})
    end
  end

  # ── Private ──────────────────────────────────────────────────────────────────

  defp validate_ownership(charge, account) do
    if charge.account_id == account.id, do: :ok, else: {:error, :wrong_account}
  end

  # Escrow actions are valid on AUTHORISED charges — the payment has settled in
  # Core and is in escrow_held state. DECLINED/PENDING_AUTH charges haven't
  # reached Core yet and can't have an escrow hold.
  defp validate_escrow_actionable(%{state: "AUTHORISED"}), do: :ok
  defp validate_escrow_actionable(%{state: state}), do: {:error, {:not_escrow_actionable, state}}

  defp deliver_webhook(account, event_type, payload) do
    event_id = Uniq.UUID.uuid7()

    body =
      Jason.encode!(
        %{
          "event_id" => event_id,
          "event_type" => event_type,
          "occurred_at" => DateTime.utc_now() |> DateTime.to_iso8601()
        }
        |> Map.merge(payload)
      )

    signature = sign(body, account.webhook_secret)

    case Req.post(account.webhook_url,
           body: body,
           headers: [
             {"content-type", "application/json"},
             {"x-webhook-signature", "sha256=#{signature}"},
             {"x-webhook-event-id", event_id},
             {"x-webhook-event-type", event_type}
           ],
           receive_timeout: 10_000
         ) do
      {:ok, %Req.Response{status: status}} when status in 200..299 ->
        :ok

      {:ok, %Req.Response{status: status}} ->
        {:error, "unexpected status #{status}"}

      {:error, exception} ->
        {:error, Exception.message(exception)}
    end
  end

  defp sign(payload, secret) do
    :crypto.mac(:hmac, :sha256, secret, payload) |> Base.encode16(case: :lower)
  end
end
