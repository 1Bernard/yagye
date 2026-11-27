defmodule YagyeCoreWeb.Plugs.CorrelationId do
  @moduledoc """
  Reads the request ID assigned by Plug.RequestId and puts it into Logger
  metadata so every log line emitted during the request carries it.

  Must be placed after Plug.RequestId in the endpoint pipeline.
  """

  import Plug.Conn

  @behaviour Plug

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    started = System.monotonic_time()
    request_id = get_resp_header(conn, "x-request-id") |> List.first()

    conn =
      case extract_traceparent(conn) do
        {trace_id, span_id} ->
          Logger.metadata(
            request_id: request_id,
            trace: trace_id,
            span: span_id,
            method: conn.method,
            path: conn.request_path
          )

          assign(conn, :trace_id, trace_id)

        nil ->
          Logger.metadata(request_id: request_id, method: conn.method, path: conn.request_path)
          assign(conn, :trace_id, request_id)
      end

    register_before_send(conn, fn c ->
      duration_ms =
        ((System.monotonic_time() - started)
         |> System.convert_time_unit(:native, :microsecond)) / 1000.0

      merchant_code =
        c.assigns[:merchant_code] ||
          c.params["merchant_code"] ||
          List.first(get_req_header(c, "x-merchant-code"))

      mode =
        c.assigns[:mode] ||
          c.params["mode"] ||
          List.first(get_req_header(c, "x-portal-mode"))

      Logger.metadata(
        method: c.method,
        path: c.request_path,
        status: c.status,
        duration_ms: Float.round(duration_ms, 2),
        controller: format_controller(c.private[:phoenix_controller]),
        action: format_action(c.private[:phoenix_action]),
        merchant_code: merchant_code,
        mode: mode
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

  defp extract_traceparent(conn) do
    case get_req_header(conn, "traceparent") |> List.first() do
      "00-" <> rest ->
        case String.split(rest, "-") do
          [trace_id, span_id | _] when byte_size(trace_id) == 32 and byte_size(span_id) == 16 ->
            {trace_id, span_id}

          _ ->
            nil
        end

      _ ->
        nil
    end
  end
end
