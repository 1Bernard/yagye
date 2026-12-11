defmodule YagyeCoreWeb.Controllers.Internal.PayoutRecipientsController do
  @moduledoc false

  use YagyeCoreWeb, :controller

  alias YagyeCore.Merchants
  alias YagyeCore.Payouts
  alias YagyeCore.Payouts.Schemas.PayoutRecipient
  alias YagyeCore.Repo

  action_fallback YagyeCoreWeb.FallbackController

  def index(conn, %{"merchant_code" => merchant_code}) do
    with {:ok, merchant} <- Merchants.get_merchant(merchant_code) do
      recipients = Payouts.list_recipients(merchant.id)
      json(conn, %{object: "list", data: Enum.map(recipients, &recipient_json/1)})
    end
  end

  def create(conn, %{"merchant_code" => merchant_code} = params) do
    with {:ok, merchant} <- Merchants.get_merchant(merchant_code),
         {:ok, recipient} <- Payouts.create_recipient(merchant.id, build_attrs(params)) do
      conn |> put_status(201) |> json(recipient_json(recipient))
    else
      {:error, %Ecto.Changeset{} = cs} ->
        conn
        |> put_status(422)
        |> json(%{error: %{code: "validation_error", message: changeset_errors(cs)}})

      {:error, reason} ->
        conn |> put_status(422) |> json(%{error: %{code: to_string(reason)}})
    end
  end

  def destroy(conn, %{"merchant_code" => merchant_code, "id" => public_id}) do
    with {:ok, merchant} <- Merchants.get_merchant(merchant_code),
         {:ok, recipient} <- find_recipient(public_id, merchant.id),
         {:ok, _} <- Payouts.deactivate_recipient(recipient) do
      json(conn, %{id: recipient.public_id, active: false})
    end
  end

  def update(conn, %{"merchant_code" => merchant_code, "id" => public_id} = params) do
    attrs =
      %{
        recipient_name: params["recipient_name"],
        label: params["label"]
      }
      |> Enum.reject(fn {_, v} -> is_nil(v) end)
      |> Map.new()

    with {:ok, merchant} <- Merchants.get_merchant(merchant_code),
         {:ok, recipient} <- find_recipient(public_id, merchant.id),
         {:ok, updated} <- Payouts.update_recipient(recipient, attrs) do
      json(conn, recipient_json(updated))
    else
      {:error, %Ecto.Changeset{} = cs} ->
        conn
        |> put_status(422)
        |> json(%{error: %{code: "validation_error", message: changeset_errors(cs)}})

      other ->
        other
    end
  end

  def enable(conn, %{"merchant_code" => merchant_code, "id" => public_id}) do
    with {:ok, merchant} <- Merchants.get_merchant(merchant_code),
         {:ok, recipient} <- find_recipient(public_id, merchant.id),
         {:ok, updated} <- Payouts.reactivate_recipient(recipient) do
      json(conn, recipient_json(updated))
    end
  end

  def disable(conn, %{"merchant_code" => merchant_code, "id" => public_id}) do
    with {:ok, merchant} <- Merchants.get_merchant(merchant_code),
         {:ok, recipient} <- find_recipient(public_id, merchant.id),
         {:ok, updated} <- Payouts.deactivate_recipient(recipient) do
      json(conn, recipient_json(updated))
    end
  end

  defp find_recipient(public_id, merchant_id) do
    case Repo.get_by(PayoutRecipient, public_id: public_id, merchant_id: merchant_id) do
      nil -> {:error, :not_found}
      r -> {:ok, r}
    end
  end

  defp build_attrs(params) do
    %{
      mode: params["mode"] || "live",
      kind: params["kind"],
      currency: params["currency"] || "GHS",
      recipient_name: params["recipient_name"],
      account_details: params["account_details"],
      label: params["label"]
    }
    |> Enum.reject(fn {_, v} -> is_nil(v) end)
    |> Map.new()
  end

  defp recipient_json(%PayoutRecipient{} = r) do
    %{
      id: r.public_id,
      kind: r.kind,
      currency: r.currency,
      recipient_name: r.recipient_name,
      label: r.label,
      fingerprint: r.fingerprint,
      active: r.active,
      inserted_at: r.inserted_at
    }
  end

  defp changeset_errors(%Ecto.Changeset{} = cs) do
    Ecto.Changeset.traverse_errors(cs, fn {msg, opts} ->
      Enum.reduce(opts, msg, fn {key, value}, acc ->
        String.replace(acc, "%{#{key}}", to_string(value))
      end)
    end)
    |> Enum.map_join("; ", fn {field, errors} -> "#{field}: #{Enum.join(errors, ", ")}" end)
  end
end
