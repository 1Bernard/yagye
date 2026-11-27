defmodule YagyeCore.MerchantWebhooks do
  @moduledoc """
  Domain context for outbound merchant webhook endpoints and delivery dispatch.
  """

  import Ecto.Query

  alias Ecto.Multi
  alias YagyeCore.Merchants.Schemas.Merchant
  alias YagyeCore.MerchantWebhooks.RabbitMQ.Publisher
  alias YagyeCore.MerchantWebhooks.Schemas.MerchantWebhookEndpoint
  alias YagyeCore.Outbox
  alias YagyeCore.Repo
  alias YagyeCore.Shared.Vault

  # ── Endpoint CRUD ─────────────────────────────────────────────────────────────

  def register_endpoint(merchant, attrs) do
    signing_secret = :crypto.strong_rand_bytes(32)
    encrypted = Vault.encrypt(signing_secret)

    changeset =
      MerchantWebhookEndpoint.changeset(%MerchantWebhookEndpoint{}, %{
        public_id: "whe_#{Uniq.UUID.uuid7()}",
        merchant_id: merchant.id,
        mode: attrs["mode"] || "test",
        url: attrs["url"],
        subscribed_events: attrs["subscribed_events"] || [],
        secret_encrypted: encrypted
      })

    outbox_fn = fn %{endpoint: endpoint} ->
      payload = %{
        "event_type" => "webhook.endpoint.registered",
        "endpoint_id" => endpoint.public_id,
        "merchant_code" => merchant.public_id,
        "url" => endpoint.url,
        "mode" => endpoint.mode,
        "active" => true,
        "subscribed_events" => endpoint.subscribed_events,
        "consecutive_failures" => 0
      }

      {:ok,
       Outbox.build_changeset(
         endpoint,
         "webhook.endpoint.registered",
         payload,
         destination: "kafka:yagye.webhooks.v1"
       )}
    end

    Multi.new()
    |> Multi.insert(:endpoint, changeset)
    |> Multi.run(:outbox, fn _repo, ctx -> outbox_fn.(ctx) end)
    |> Multi.insert(:outbox_msg, fn %{outbox: cs} -> cs end)
    |> Repo.transaction()
    |> case do
      {:ok, %{endpoint: endpoint}} -> {:ok, endpoint, signing_secret}
      {:error, :endpoint, cs, _} -> {:error, cs}
      {:error, _, reason, _} -> {:error, reason}
    end
  end

  def deregister_endpoint(endpoint) do
    merchant = Repo.get!(Merchant, endpoint.merchant_id)

    outbox_cs =
      Outbox.build_changeset(
        endpoint,
        "webhook.endpoint.deregistered",
        %{
          "event_type" => "webhook.endpoint.deregistered",
          "endpoint_id" => endpoint.public_id,
          "merchant_code" => merchant.public_id
        },
        destination: "kafka:yagye.webhooks.v1"
      )

    Multi.new()
    |> Multi.update(:endpoint, MerchantWebhookEndpoint.deregister_changeset(endpoint))
    |> Multi.insert(:outbox_msg, outbox_cs)
    |> Repo.transaction()
    |> case do
      {:ok, %{endpoint: ep}} -> {:ok, ep}
      {:error, _, reason, _} -> {:error, reason}
    end
  end

  def list_endpoints(merchant_id, mode \\ nil) do
    MerchantWebhookEndpoint
    |> where([e], e.merchant_id == ^merchant_id)
    |> where([e], is_nil(e.deregistered_at))
    |> then(fn q -> if mode, do: where(q, [e], e.mode == ^mode), else: q end)
    |> order_by([e], desc: e.inserted_at)
    |> Repo.all()
  end

  def get_endpoint_by_public_id(public_id) do
    query =
      from e in MerchantWebhookEndpoint,
        where: e.public_id == ^public_id and is_nil(e.deregistered_at)

    case Repo.one(query) do
      nil -> {:error, :not_found}
      ep -> {:ok, ep}
    end
  end

  # Merchant must wait 1 hour after auto-suspension before re-enabling.
  @reenable_cooldown_seconds 3_600

  def update_endpoint(endpoint, attrs) do
    requesting_enable = Map.get(attrs, "active") == true
    auto_suspended = endpoint.active == false and not is_nil(endpoint.disabled_at)

    if requesting_enable and auto_suspended do
      cooldown_until = DateTime.add(endpoint.disabled_at, @reenable_cooldown_seconds, :second)

      if DateTime.compare(DateTime.utc_now(), cooldown_until) == :lt do
        {:error, {:cooldown, cooldown_until}}
      else
        do_update_endpoint(
          endpoint,
          Map.merge(attrs, %{
            "consecutive_failures" => 0,
            "disabled_at" => nil
          })
        )
      end
    else
      do_update_endpoint(endpoint, attrs)
    end
  end

  defp do_update_endpoint(endpoint, attrs) do
    merchant = Repo.get!(Merchant, endpoint.merchant_id)

    changeset =
      MerchantWebhookEndpoint.changeset(endpoint, %{
        url: attrs["url"] || endpoint.url,
        subscribed_events: attrs["subscribed_events"] || endpoint.subscribed_events,
        active: Map.get(attrs, "active", endpoint.active),
        consecutive_failures:
          Map.get(attrs, "consecutive_failures", endpoint.consecutive_failures),
        disabled_at: Map.get(attrs, "disabled_at", endpoint.disabled_at)
      })

    outbox_fn = fn %{endpoint: ep} ->
      payload = %{
        "event_type" => "webhook.endpoint.updated",
        "endpoint_id" => ep.public_id,
        "merchant_code" => merchant.public_id,
        "url" => ep.url,
        "mode" => ep.mode,
        "active" => ep.active,
        "subscribed_events" => ep.subscribed_events,
        "consecutive_failures" => ep.consecutive_failures
      }

      {:ok,
       Outbox.build_changeset(
         ep,
         "webhook.endpoint.updated",
         payload,
         destination: "kafka:yagye.webhooks.v1"
       )}
    end

    Multi.new()
    |> Multi.update(:endpoint, changeset)
    |> Multi.run(:outbox, fn _repo, ctx -> outbox_fn.(ctx) end)
    |> Multi.insert(:outbox_msg, fn %{outbox: cs} -> cs end)
    |> Repo.transaction()
    |> case do
      {:ok, %{endpoint: endpoint}} -> {:ok, endpoint}
      {:error, :endpoint, cs, _} -> {:error, cs}
      {:error, _, reason, _} -> {:error, reason}
    end
  end

  def publish_delivery_task(task) do
    Publisher.publish(task)
  end

  # ── Dispatch: fan-out an event to all matching endpoints ──────────────────────

  @doc """
  For a fired domain event, look up which merchant webhook endpoints subscribe
  to that event type and publish a delivery task to RabbitMQ for each one.
  """
  def dispatch_event(merchant_id, merchant_code, event_type, event_id, mode, payload) do
    # Core payments use "simulation" for non-live; endpoint schema uses "test".
    endpoint_mode = if mode == "simulation", do: "test", else: mode

    endpoints =
      MerchantWebhookEndpoint
      |> where([e], e.merchant_id == ^merchant_id)
      |> where([e], e.mode == ^endpoint_mode)
      |> where([e], e.active == true)
      |> where([e], is_nil(e.deregistered_at))
      |> where([e], ^event_type in e.subscribed_events or [] == e.subscribed_events)
      |> Repo.all()

    Enum.each(endpoints, fn ep ->
      task = %{
        "endpoint_id" => ep.id,
        "endpoint_public_id" => ep.public_id,
        "url" => ep.url,
        # Hex-encode binary so JSON-serialisable; producer decodes back to binary
        "secret_encrypted" => Base.encode16(ep.secret_encrypted, case: :lower),
        "event_id" => event_id,
        "event_type" => event_type,
        "merchant_id" => merchant_id,
        "merchant_code" => merchant_code,
        "body" => payload,
        "attempt" => 1
      }

      case Publisher.publish(task) do
        :ok ->
          :ok

        {:error, reason} ->
          require Logger

          Logger.error("Failed to publish webhook delivery task",
            endpoint_id: ep.id,
            event_id: event_id,
            reason: inspect(reason)
          )
      end
    end)

    :ok
  end
end
