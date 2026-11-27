defmodule YagyeCore.Payments.Adapters.PspHttp do
  @moduledoc false

  # Thin wrappers around Req that attach OpentelemetryReq and ensure W3C
  # traceparent propagation so every outbound PSP call carries the active trace
  # (even when dispatched asynchronously from an Oban worker).

  require OpenTelemetry.Tracer

  def post(url, opts \\ []) do
    Req.new(url: url)
    |> OpentelemetryReq.attach()
    |> Req.post(inject_trace_headers(opts))
  end

  def get(url, opts \\ []) do
    Req.new(url: url)
    |> OpentelemetryReq.attach()
    |> Req.get(inject_trace_headers(opts))
  end

  defp inject_trace_headers(opts) do
    headers = Keyword.get(opts, :headers, [])

    has_traceparent? =
      Enum.any?(headers, fn {k, _v} -> String.downcase(to_string(k)) == "traceparent" end)

    if has_traceparent? do
      opts
    else
      case current_traceparent() do
        nil -> opts
        tp -> Keyword.put(opts, :headers, [{"traceparent", tp} | headers])
      end
    end
  end

  defp current_traceparent do
    trace_id =
      case OpenTelemetry.Tracer.current_span_ctx() do
        :undefined ->
          Logger.metadata()[:trace]

        span_ctx ->
          tid = :otel_span.trace_id(span_ctx)

          if tid == 0 do
            Logger.metadata()[:trace]
          else
            tid |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(32, "0")
          end
      end

    trace_str = to_string(trace_id || "")

    if byte_size(trace_str) == 32 do
      span_hex = :crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower)
      "00-#{trace_str}-#{span_hex}-01"
    else
      nil
    end
  end
end
