defmodule YagyeCoreWeb.Controllers.Internal.WebhookEventsController do
  @moduledoc """
  Internal endpoint for ops: browse inbound provider webhooks.
  """

  use YagyeCoreWeb, :controller

  alias YagyeCore.Webhooks

  action_fallback YagyeCoreWeb.FallbackController

  def index(conn, params) do
    opts = [
      provider_code: params["provider_code"],
      event_type: params["event_type"],
      state: params["state"],
      mode: params["mode"],
      starting_after: params["after"],
      limit: parse_limit(params["limit"])
    ]

    page = Webhooks.list_webhook_events(opts)

    json(conn, %{
      object: "list",
      data: Enum.map(page.data, &serialize/1),
      has_more: page.has_more,
      next: page.next
    })
  end

  def show(conn, %{"id" => id}) do
    with {:ok, event} <- Webhooks.get_webhook_event(id) do
      json(conn, serialize(event))
    end
  end

  defp serialize(evt) do
    %{
      id: evt.id,
      provider_code: evt.provider_code,
      event_id: evt.event_id,
      event_type: evt.event_type,
      state: evt.state,
      mode: evt.mode,
      signature_valid: evt.signature_valid,
      attempt_count: evt.attempt_count,
      error: evt.error,
      raw_body: evt.raw_body,
      processed_at: evt.processed_at && DateTime.to_iso8601(evt.processed_at),
      inserted_at: evt.inserted_at && DateTime.to_iso8601(evt.inserted_at)
    }
  end

  defp parse_limit(nil), do: 50
  defp parse_limit(v), do: min(parse_int(v, 50), 100)

  defp parse_int(val, default) do
    case Integer.parse(to_string(val)) do
      {n, ""} -> n
      _ -> default
    end
  end
end
