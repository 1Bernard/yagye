defmodule Simulator.Web.Controllers.DisputeController do
  @moduledoc """
  Simulates network-initiated chargebacks and dispute retractions.

  POST /charges/:ref/dispute
    Fire a "charge.disputed" webhook to yagye_core, simulating a card network
    chargeback notification. The charge must be in AUTHORISED state.

  POST /charges/:ref/dispute/retract
    Fire a "charge.dispute.retracted" webhook to yagye_core, simulating the
    card network withdrawing the chargeback.
  """

  use Phoenix.Controller, formats: [:json]

  alias Simulator.Charges

  def create(conn, %{"ref" => charge_ref} = params) do
    account = conn.assigns.current_account

    with {:ok, charge} <- Charges.get_by_ref(charge_ref),
         :ok <- validate_ownership(charge, account),
         :ok <- validate_disputable(charge) do
      payload = %{
        "charge_ref" => charge_ref,
        "reason" => params["reason"] || "chargeback",
        "network" => params["network"] || "visa",
        "amount_minor" => charge.amount_minor
      }

      case deliver_webhook(account, "charge.disputed", payload) do
        :ok ->
          json(conn, %{
            status: "dispute_notified",
            charge_ref: charge_ref,
            reason: payload["reason"],
            network: payload["network"]
          })

        {:error, reason} ->
          conn |> put_status(502) |> json(%{error: "webhook_delivery_failed", detail: reason})
      end
    else
      {:error, :not_found} ->
        conn |> put_status(404) |> json(%{error: "charge_not_found"})

      {:error, :wrong_account} ->
        conn |> put_status(403) |> json(%{error: "charge_belongs_to_different_account"})

      {:error, {:not_disputable, state}} ->
        conn |> put_status(422) |> json(%{error: "charge_not_disputable", state: state})
    end
  end

  def retract(conn, %{"ref" => charge_ref}) do
    account = conn.assigns.current_account

    with {:ok, charge} <- Charges.get_by_ref(charge_ref),
         :ok <- validate_ownership(charge, account) do
      payload = %{"charge_ref" => charge_ref}

      case deliver_webhook(account, "charge.dispute.retracted", payload) do
        :ok ->
          json(conn, %{status: "dispute_retraction_notified", charge_ref: charge_ref})

        {:error, reason} ->
          conn |> put_status(502) |> json(%{error: "webhook_delivery_failed", detail: reason})
      end
    else
      {:error, :not_found} ->
        conn |> put_status(404) |> json(%{error: "charge_not_found"})

      {:error, :wrong_account} ->
        conn |> put_status(403) |> json(%{error: "charge_belongs_to_different_account"})
    end
  end

  # ── Private ──────────────────────────────────────────────────────────────────

  defp validate_ownership(charge, account) do
    if charge.account_id == account.id, do: :ok, else: {:error, :wrong_account}
  end

  defp validate_disputable(%{state: "AUTHORISED"}), do: :ok

  defp validate_disputable(%{state: state}), do: {:error, {:not_disputable, state}}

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
