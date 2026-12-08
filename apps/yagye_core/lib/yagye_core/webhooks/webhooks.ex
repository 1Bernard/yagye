defmodule YagyeCore.Webhooks do
  @moduledoc false

  alias Ecto.Multi
  alias YagyeCore.Repo
  alias YagyeCore.Webhooks.Schemas.WebhookEvent
  alias YagyeCore.Webhooks.Workers.WebhookProcessorWorker

  # ── Public API ───────────────────────────────────────────────────────────────

  @doc """
  Receives and persists an inbound webhook. Idempotent on (provider_code, event_id).

  On first receipt: inserts a pending WebhookEvent and enqueues a
  WebhookProcessorWorker in the same transaction so delivery is atomic.

  On duplicate receipt: returns {:error, :already_received}.
  """
  def receive_webhook(provider_code, event_id, event_type, raw_body, opts \\ []) do
    changeset =
      WebhookEvent.changeset(%WebhookEvent{}, %{
        provider_code: provider_code,
        event_id: event_id,
        event_type: event_type,
        raw_body: raw_body,
        signature_valid: Keyword.get(opts, :signature_valid, true),
        attempt_count: Keyword.get(opts, :attempt_count, 1),
        mode: Keyword.get(opts, :mode, "simulation")
      })

    Multi.new()
    |> Multi.insert(:webhook, changeset)
    |> Multi.run(:job, fn _repo, %{webhook: webhook} ->
      {:ok, WebhookProcessorWorker.new(%{webhook_event_id: webhook.id}) |> Oban.insert!()}
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{webhook: webhook}} -> {:ok, webhook}
      {:error, :webhook, cs, _} -> {:error, unique_conflict_reason(cs)}
      {:error, _step, reason, _} -> {:error, reason}
    end
  end

  def mark_processed(%WebhookEvent{} = webhook) do
    webhook
    |> WebhookEvent.changeset(%{state: "processed", processed_at: DateTime.utc_now()})
    |> Repo.update()
  end

  def list_webhook_events(opts \\ []) do
    import Ecto.Query

    limit = Keyword.get(opts, :limit, 50)

    base =
      from(w in WebhookEvent,
        order_by: [desc: w.inserted_at],
        limit: ^(limit + 1)
      )

    base = apply_webhook_filters(base, opts)

    rows = Repo.all(base)
    has_more = length(rows) > limit
    data = Enum.take(rows, limit)
    next = if has_more, do: List.last(data) && List.last(data).id, else: nil

    %{data: data, has_more: has_more, next: next}
  end

  defp apply_webhook_filters(base, opts) do
    import Ecto.Query

    provider_code = Keyword.get(opts, :provider_code)
    event_type = Keyword.get(opts, :event_type)
    state = Keyword.get(opts, :state)
    mode = Keyword.get(opts, :mode)
    starting_after = Keyword.get(opts, :starting_after)

    base = if provider_code, do: where(base, [w], w.provider_code == ^provider_code), else: base
    base = if event_type, do: where(base, [w], w.event_type == ^event_type), else: base
    base = if state, do: where(base, [w], w.state == ^state), else: base
    base = if mode, do: where(base, [w], w.mode == ^mode), else: base
    apply_cursor_filter(base, starting_after)
  end

  defp apply_cursor_filter(base, nil), do: base

  defp apply_cursor_filter(base, starting_after) do
    import Ecto.Query

    case Repo.get(WebhookEvent, starting_after) do
      nil -> base
      cursor -> where(base, [w], w.inserted_at < ^cursor.inserted_at)
    end
  end

  def get_webhook_event(id) do
    case Repo.get(WebhookEvent, id) do
      nil -> {:error, :not_found}
      evt -> {:ok, evt}
    end
  end

  def mark_failed(%WebhookEvent{} = webhook, error) do
    webhook
    |> WebhookEvent.changeset(%{state: "failed", error: error})
    |> Repo.update()
  end

  # ── Private ──────────────────────────────────────────────────────────────────

  defp unique_conflict_reason(%Ecto.Changeset{errors: errors} = cs) do
    if Enum.any?(errors, fn {_field, {_, opts}} -> opts[:constraint] == :unique end),
      do: :already_received,
      else: cs
  end
end
