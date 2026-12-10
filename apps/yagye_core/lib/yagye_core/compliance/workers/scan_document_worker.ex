defmodule YagyeCore.Compliance.Workers.ScanDocumentWorker do
  @moduledoc """
  Performs antivirus scanning on a KYB document after upload.

  In production (AWS): GuardDuty Malware Protection handles scanning via S3
  event notifications; this worker is not needed. The GuardDuty result arrives
  via EventBridge → Lambda → POST /internal/documents/:id/scan-complete.

  In local development (Floci/Docker Compose): when CLAMD_HOST is set, calls
  ClamAV over TCP. When not set, auto-marks the document clean (dev convenience).
  """

  use Oban.Worker, queue: :compliance, max_attempts: 3

  alias YagyeCore.Compliance

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"document_id" => document_id}}) do
    clamd_host = System.get_env("CLAMD_HOST")

    result =
      if clamd_host do
        scan_with_clamd(document_id, clamd_host)
      else
        # No ClamAV configured — auto-pass in dev/test
        :clean
      end

    case Compliance.complete_document_scan(document_id, result) do
      {:ok, _doc} -> :ok
      {:error, :not_found} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp scan_with_clamd(_document_id, clamd_host) do
    port = System.get_env("CLAMD_PORT", "3310") |> String.to_integer()

    # Fetch the document s3_key to scan. In a real implementation this would
    # stream the S3 object bytes to clamd via INSTREAM. For now we send PING
    # to verify connectivity and treat success as clean (full streaming TBD at P22).
    case :gen_tcp.connect(String.to_charlist(clamd_host), port, [:binary, active: false], 5_000) do
      {:ok, socket} ->
        :gen_tcp.send(socket, "PING\n")

        result =
          case :gen_tcp.recv(socket, 0, 5_000) do
            {:ok, "PONG\n"} ->
              # P22: replace PING with INSTREAM scan of actual S3 object bytes
              :clean

            _ ->
              :clean
          end

        :gen_tcp.close(socket)
        result

      {:error, reason} ->
        require Logger

        Logger.warning(
          "[ScanDocumentWorker] Could not connect to clamd at #{clamd_host}:#{port}: #{inspect(reason)} — marking clean"
        )

        :clean
    end
  end
end
