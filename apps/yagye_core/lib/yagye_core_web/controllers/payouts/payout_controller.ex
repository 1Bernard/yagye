defmodule YagyeCoreWeb.Controllers.Payouts.PayoutController do
  @moduledoc false

  use YagyeCoreWeb, :controller

  alias OpenApiSpex.Plug.CastAndValidate
  alias YagyeCore.Payouts
  alias YagyeCoreWeb.ApiSpecs.PayoutSpec
  alias YagyeCoreWeb.Controllers.Payouts.PayoutJSON
  alias YagyeCoreWeb.Plugs.{Authorize, ValidationErrorRenderer}
  alias YagyeCoreWeb.Response

  action_fallback YagyeCoreWeb.FallbackController

  plug CastAndValidate, render_error: ValidationErrorRenderer

  plug Authorize,
       [scope: "payouts:write"]
       when action in [
              :create,
              :create_destination,
              :create_recipient,
              :update_recipient,
              :enable_recipient,
              :disable_recipient
            ]

  plug Authorize,
       [scope: "payouts:read"]
       when action in [
              :index,
              :show,
              :destinations_index,
              :destinations_show,
              :recipients_index,
              :recipients_show
            ]

  def open_api_operation(action), do: PayoutSpec.operation(action)

  def create(conn, _params) do
    merchant_id = conn.assigns.merchant_id
    mode = to_string(conn.assigns.mode)
    raw = body_to_map(conn.body_params)

    base_attrs = %{
      mode: mode,
      amount: raw["amount"],
      currency: raw["currency"] || "GHS",
      scheduled_for: raw["scheduled_for"],
      requested_by: raw["requested_by"]
    }

    result =
      cond do
        raw["recipient_id"] ->
          {:ok, Map.put(base_attrs, :recipient_id, raw["recipient_id"])}

        raw["destination_id"] ->
          case resolve_destination(merchant_id, raw["destination_id"]) do
            {:ok, dest} ->
              {:ok,
               base_attrs
               |> Map.put(:destination_id, dest.id)
               |> Map.put(:destination_type, dest.kind)
               |> Map.put(:destination_fingerprint, dest.fingerprint)}

            err ->
              err
          end

        true ->
          {:error, :destination_required}
      end

    with {:ok, attrs} <- result,
         {:ok, payout} <- Payouts.create_payout(merchant_id, attrs) do
      Response.created(conn, PayoutJSON.data(payout))
    end
  end

  defp resolve_destination(_merchant_id, nil), do: {:error, :destination_required}

  defp resolve_destination(merchant_id, public_id) do
    case Payouts.get_destination_by_public_id(public_id) do
      {:ok, dest} when dest.merchant_id == merchant_id -> {:ok, dest}
      {:ok, _} -> {:error, :not_found}
      err -> err
    end
  end

  def index(conn, params) do
    merchant_id = conn.assigns.merchant_id

    with {:ok, page} <- Payouts.list_payouts(merchant_id, cursor_opts(params)) do
      Response.ok(conn, PayoutJSON.list(page))
    end
  end

  def show(conn, %{id: id}) do
    with {:ok, payout} <- Payouts.get_payout_by_public_id(id),
         :ok <- ensure_owner(conn, payout) do
      Response.ok(conn, PayoutJSON.data(payout))
    end
  end

  def create_destination(conn, _params) do
    merchant_id = conn.assigns.merchant_id
    attrs = body_to_map(conn.body_params)

    with {:ok, destination} <- Payouts.create_destination(merchant_id, attrs) do
      Response.created(conn, PayoutJSON.destination_data(destination))
    end
  end

  def destinations_index(conn, _params) do
    merchant_id = conn.assigns.merchant_id
    destinations = Payouts.list_destinations(merchant_id)
    Response.ok(conn, PayoutJSON.destination_list(destinations))
  end

  defp cursor_opts(params) do
    [
      limit: params["limit"] || params[:limit],
      starting_after: params["starting_after"] || params[:starting_after],
      ending_before: params["ending_before"] || params[:ending_before]
    ]
    |> Keyword.reject(fn {_, v} -> is_nil(v) end)
  end

  def destinations_show(conn, %{id: id}) do
    with {:ok, destination} <- Payouts.get_destination(id),
         :ok <- ensure_owner(conn, destination) do
      Response.ok(conn, PayoutJSON.destination_data(destination))
    end
  end

  def create_recipient(conn, _params) do
    merchant_id = conn.assigns.merchant_id
    mode = to_string(conn.assigns.mode)
    attrs = body_to_map(conn.body_params) |> Map.put("mode", mode)

    with {:ok, recipient} <- Payouts.create_recipient(merchant_id, attrs) do
      Response.created(conn, PayoutJSON.recipient_data(recipient))
    end
  end

  def recipients_index(conn, _params) do
    merchant_id = conn.assigns.merchant_id
    recipients = Payouts.list_recipients(merchant_id)
    Response.ok(conn, PayoutJSON.recipient_list(recipients))
  end

  def recipients_show(conn, %{id: id}) do
    with {:ok, recipient} <- Payouts.get_recipient_by_public_id(id),
         :ok <- ensure_owner(conn, recipient) do
      Response.ok(conn, PayoutJSON.recipient_data(recipient))
    end
  end

  def update_recipient(conn, %{id: id}) do
    merchant_id = conn.assigns.merchant_id
    attrs = body_to_map(conn.body_params)

    with {:ok, recipient} <- Payouts.get_recipient_by_public_id_for_merchant(id, merchant_id),
         {:ok, updated} <- Payouts.update_recipient(recipient, attrs) do
      Response.ok(conn, PayoutJSON.recipient_data(updated))
    end
  end

  def enable_recipient(conn, %{id: id}) do
    merchant_id = conn.assigns.merchant_id

    with {:ok, recipient} <- Payouts.get_recipient_by_public_id_for_merchant(id, merchant_id),
         {:ok, updated} <- Payouts.reactivate_recipient(recipient) do
      Response.ok(conn, PayoutJSON.recipient_data(updated))
    end
  end

  def disable_recipient(conn, %{id: id}) do
    merchant_id = conn.assigns.merchant_id

    with {:ok, recipient} <- Payouts.get_recipient_by_public_id_for_merchant(id, merchant_id),
         {:ok, updated} <- Payouts.deactivate_recipient(recipient) do
      Response.ok(conn, PayoutJSON.recipient_data(updated))
    end
  end

  defp ensure_owner(conn, %{merchant_id: merchant_id}) do
    if merchant_id == conn.assigns.merchant_id, do: :ok, else: {:error, :not_found}
  end

  # OpenApiSpex casts body_params to a struct only when the spec defines a named schema.
  # The payout spec uses a generic object schema, so body_params stays a plain map.
  defp body_to_map(%{__struct__: _} = struct), do: Map.from_struct(struct)
  defp body_to_map(map) when is_map(map), do: map
end
