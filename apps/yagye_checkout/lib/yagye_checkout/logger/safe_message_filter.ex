defmodule YagyeCheckout.Logger.SafeMessageFilter do
  @moduledoc false

  # OTP :logger filter — sanitises non-UTF8 message binaries before they
  # reach LoggerJSON. Without this, protobuf response bodies logged by the
  # OTLP exporter on 4xx/5xx errors would appear as <<101, 114, ...>> in
  # structured logs because Jason cannot encode non-UTF8 binaries as strings.

  def filter(%{msg: {:string, data}} = event, _extra) do
    string = data |> IO.chardata_to_string() |> ensure_utf8()
    %{event | msg: {:string, string}}
  end

  def filter(event, _extra), do: event

  defp ensure_utf8(binary) do
    if String.valid?(binary) do
      binary
    else
      # Transcode from latin-1 (treat each byte as a codepoint), then drop
      # any remaining invalid sequences. Never lose the message entirely.
      case :unicode.characters_to_binary(binary, :latin1) do
        result when is_binary(result) -> result
        _ -> inspect(binary)
      end
    end
  end
end
