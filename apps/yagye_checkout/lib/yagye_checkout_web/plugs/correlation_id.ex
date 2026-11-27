defmodule YagyeCheckoutWeb.Plugs.CorrelationId do
  import Plug.Conn

  @behaviour Plug

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    started = System.monotonic_time()
    request_id = get_resp_header(conn, "x-request-id") |> List.first()

    Logger.metadata(request_id: request_id, method: conn.method, path: conn.request_path)

    conn
    |> assign(:trace_id, request_id)
    |> register_before_send(fn c ->
      duration_ms =
        ((System.monotonic_time() - started)
         |> System.convert_time_unit(:native, :microsecond)) / 1000.0

      Logger.metadata(
        method: c.method,
        path: c.request_path,
        status: c.status,
        duration_ms: Float.round(duration_ms, 2),
        controller: format_controller(c.private[:phoenix_controller]),
        action: format_action(c.private[:phoenix_action])
      )

      c
    end)
  end

  defp format_controller(nil), do: nil
  defp format_controller(mod) when is_atom(mod), do: inspect(mod)
  defp format_controller(other), do: to_string(other)

  defp format_action(nil), do: nil
  defp format_action(act) when is_atom(act), do: Atom.to_string(act)
  defp format_action(other), do: to_string(other)
end
