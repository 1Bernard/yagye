defmodule YagyeCore.CheckoutSessions do
  @moduledoc false

  import Ecto.Query

  alias Ecto.Multi

  alias YagyeCore.Checkout.Schemas.{
    CheckoutEvent,
    CheckoutLineItem,
    CheckoutSession,
    CheckoutTemplate,
    CheckoutTemplateComponent,
    MerchantCheckoutConfig
  }

  alias YagyeCore.Merchants.Schemas.Merchant
  alias YagyeCore.Outbox
  alias YagyeCore.PaymentLinks
  alias YagyeCore.PaymentLinks.Schemas.PaymentLink
  alias YagyeCore.Repo
  alias YagyeCore.Shared.Pagination

  @token_bytes 32
  # Sessions expire after 30 minutes by default; links can set their own expiry.
  @default_ttl_seconds 1_800

  # ── Public API ───────────────────────────────────────────────────────────────

  @doc """
  Creates a CheckoutSession from a PaymentLink slug.
  Validates the link is active and not expired/exhausted before creating.
  Returns {:ok, {session, url_token}} — the raw url_token is returned ONCE
  for embedding in the hosted checkout URL; only its hash is stored.
  """
  def create_from_link(slug, opts \\ []) do
    preview = Keyword.get(opts, :preview, false)
    attrs = Keyword.get(opts, :attrs, %{})

    with {:ok, link} <- PaymentLinks.get_link_by_slug(slug),
         :ok <- validate_link_usable(link) do
      {url_token, url_token_hash} = generate_token_pair()
      line_items = attrs[:line_items] || []

      session_attrs =
        build_link_session_attrs(link, attrs, url_token_hash)
        |> Map.put(:is_preview, preview)

      multi =
        Multi.new()
        |> Multi.insert(:session, CheckoutSession.changeset(%CheckoutSession{}, session_attrs))
        |> Multi.run(:line_items, fn _repo, %{session: session} ->
          insert_line_items(session, line_items)
        end)

      multi = maybe_add_viewed_event(multi, preview)

      multi
      |> Repo.transaction()
      |> case do
        {:ok, %{session: session}} ->
          {:ok, {Repo.preload(session, :line_items), url_token}}

        {:error, _step, reason, _} ->
          {:error, reason}
      end
    end
  end

  @doc """
  Creates a CheckoutSession directly (API-first, not from a payment link).
  Intended for server-side checkout where the merchant builds the session.
  Returns {:ok, {session, url_token}}.
  """
  def create_session(merchant_id, attrs) do
    {url_token, url_token_hash} = generate_token_pair()
    expires_at = DateTime.add(DateTime.utc_now(), @default_ttl_seconds, :second)
    mode = Map.get(attrs, :mode, "live")

    base_attrs =
      attrs
      |> Map.put(:merchant_id, merchant_id)
      |> Map.put(:template_id, find_published_template_id(merchant_id, mode))
      |> Map.put(:url_token_hash, url_token_hash)
      |> Map.put_new(:expires_at, expires_at)
      |> Map.put_new(:merchant_reference, generate_reference())

    base_attrs =
      Map.put_new(base_attrs, :charge_bearer, merchant_default_charge_bearer(merchant_id))

    with {:ok, session_attrs} <- resolve_api_session_methods(base_attrs, merchant_id) do
      line_items = Map.pop(session_attrs, :line_items) |> elem(0) || []
      session_attrs = Map.delete(session_attrs, :line_items)

      Multi.new()
      |> Multi.insert(:session, CheckoutSession.changeset(%CheckoutSession{}, session_attrs))
      |> Multi.run(:line_items, fn _repo, %{session: session} ->
        insert_line_items(session, line_items)
      end)
      |> Repo.transaction()
      |> case do
        {:ok, %{session: session}} ->
          {:ok, {Repo.preload(session, :line_items), url_token}}

        {:error, _step, reason, _} ->
          {:error, reason}
      end
    end
  end

  @doc """
  Looks up a session by its url_token (hashed for comparison).
  Used by the LiveView checkout page on every load.
  """
  def get_session_by_token(url_token) do
    hash = hash_token(url_token)

    case Repo.get_by(CheckoutSession, url_token_hash: hash) do
      nil -> {:error, :not_found}
      session -> {:ok, Repo.preload(session, [:line_items, :payment])}
    end
  end

  def get_session(public_id, merchant_id) do
    case Repo.get_by(CheckoutSession, public_id: public_id, merchant_id: merchant_id) do
      nil -> {:error, :not_found}
      session -> {:ok, Repo.preload(session, [:line_items, :payment])}
    end
  end

  def get_session_by_public_id(public_id) do
    case Repo.get_by(CheckoutSession, public_id: public_id) do
      nil -> {:error, :not_found}
      session -> {:ok, Repo.preload(session, [:line_items, :payment])}
    end
  end

  def session_stats(merchant_id) do
    rows =
      from(cs in CheckoutSession,
        where: cs.merchant_id == ^merchant_id,
        where: not cs.is_preview,
        group_by: cs.state,
        select: {cs.state, count(cs.id)}
      )
      |> Repo.all()

    counts = Map.new(rows)

    %{
      total: Enum.sum(Map.values(counts)),
      completed: Map.get(counts, "completed", 0),
      expired: Map.get(counts, "expired", 0),
      open: Map.get(counts, "open", 0),
      processing: Map.get(counts, "processing", 0)
    }
  end

  def list_sessions(merchant_id, opts \\ []) do
    state = Keyword.get(opts, :state)
    payment_link_id = Keyword.get(opts, :payment_link_id)

    base =
      from(cs in CheckoutSession,
        where: cs.merchant_id == ^merchant_id,
        where: not cs.is_preview
      )

    base = if state, do: where(base, [cs], cs.state == ^state), else: base

    base =
      case resolve_payment_link_id(payment_link_id) do
        nil -> base
        uuid -> where(base, [cs], cs.payment_link_id == ^uuid)
      end

    {:ok, Pagination.paginate(base, :public_id, opts)}
  end

  defp resolve_payment_link_id(nil), do: nil

  defp resolve_payment_link_id(value) do
    case Ecto.UUID.cast(value) do
      {:ok, uuid} ->
        uuid

      :error ->
        case Repo.get_by(PaymentLink, public_id: value) do
          nil -> nil
          link -> link.id
        end
    end
  end

  # ── State transitions ────────────────────────────────────────────────────────

  def record_method_selected(%CheckoutSession{} = session, method) do
    changeset =
      CheckoutEvent.changeset(%CheckoutEvent{}, %{
        session_id: session.id,
        event_type: "method_selected",
        method_selected: method,
        payload: %{method: method},
        occurred_at: DateTime.utc_now()
      })

    Multi.new()
    |> Multi.insert(:event, changeset)
    |> Repo.transaction()
    |> case do
      {:ok, _} -> {:ok, session}
      {:error, _, reason, _} -> {:error, reason}
    end
  end

  def begin_processing(%CheckoutSession{} = session, payment_id, user_agent_hash \\ nil) do
    extra = if user_agent_hash, do: %{user_agent_hash: user_agent_hash}, else: %{}

    Multi.new()
    |> Multi.update(
      :session,
      CheckoutSession.state_changeset(session, "processing", %{payment_id: payment_id})
    )
    |> Multi.insert(:event, fn %{session: s} ->
      event_changeset(s, "submitted", %{payment_id: payment_id}, extra)
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{session: s}} -> {:ok, s}
      {:error, _, reason, _} -> {:error, reason}
    end
  end

  def complete_session(%CheckoutSession{} = session, payment_id) do
    now = DateTime.utc_now()

    Multi.new()
    |> Multi.update(
      :session,
      CheckoutSession.state_changeset(session, "completed", %{
        payment_id: payment_id,
        completed_at: now
      })
    )
    |> Multi.insert(:outbox, fn %{session: s} ->
      Outbox.build_changeset(s, "checkout_session.completed", %{
        session_id: s.public_id,
        merchant_id: s.merchant_id,
        payment_id: payment_id,
        total_amount: s.total_amount,
        currency: s.currency,
        mode: s.mode
      })
    end)
    |> Multi.run(:increment_use_count, fn _repo, %{session: s} ->
      maybe_increment_link_use_count(s.payment_link_id)
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{session: s}} -> {:ok, s}
      {:error, _, reason, _} -> {:error, reason}
    end
  end

  def expire_session(%CheckoutSession{} = session) do
    Multi.new()
    |> Multi.update(:session, CheckoutSession.state_changeset(session, "expired"))
    |> Multi.insert(:event, fn %{session: s} ->
      event_changeset(s, "abandoned", %{})
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{session: s}} -> {:ok, s}
      {:error, _, reason, _} -> {:error, reason}
    end
  end

  @doc """
  Expires all `open` sessions for a payment link, excluding the one that just
  completed. Called after an invoice is fully paid so stale sessions don't
  mislead the merchant's checkout funnel metrics.
  """
  def expire_stale_link_sessions(payment_link_id, completed_session_id) do
    base =
      from(cs in CheckoutSession,
        where: cs.payment_link_id == ^payment_link_id and cs.state == "open"
      )

    stale =
      if is_binary(completed_session_id) do
        where(base, [cs], cs.id != ^completed_session_id)
      else
        base
      end
      |> Repo.all()

    Enum.each(stale, &expire_session/1)
    :ok
  end

  @doc """
  Transitions a session from `processing` back to `open` so the customer can
  retry after a failed payment.  Clears `payment_id` so the next `pay` call
  can set a fresh one.
  """
  def reopen_session(%CheckoutSession{} = session) do
    Multi.new()
    |> Multi.update(
      :session,
      CheckoutSession.state_changeset(session, "open", %{payment_id: nil})
    )
    |> Multi.insert(:event, fn %{session: s} ->
      event_changeset(s, "payment_failed_reopened", %{})
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{session: s}} -> {:ok, s}
      {:error, _, reason, _} -> {:error, reason}
    end
  end

  def cancel_session(%CheckoutSession{} = session) do
    Multi.new()
    |> Multi.update(:session, CheckoutSession.state_changeset(session, "cancelled"))
    |> Repo.transaction()
    |> case do
      {:ok, %{session: s}} -> {:ok, s}
      {:error, _, reason, _} -> {:error, reason}
    end
  end

  @doc "Append a raw checkout event (e.g. validation_failed, redirected_3ds, returned)."
  def record_event(%CheckoutSession{} = session, event_type, payload \\ %{}) do
    changeset = event_changeset(session, event_type, payload)

    case Repo.insert(changeset) do
      {:ok, event} -> {:ok, event}
      {:error, cs} -> {:error, cs}
    end
  end

  # ── Checkout config ──────────────────────────────────────────────────────────

  def get_checkout_config(merchant_id) do
    case Repo.get(MerchantCheckoutConfig, merchant_id) do
      nil -> {:error, :not_found}
      config -> {:ok, config}
    end
  end

  @doc """
  Returns the escrow settings for a session's payment link.
  Used to include escrow metadata in the session JSON response.
  """
  def fetch_escrow_meta(%CheckoutSession{payment_link_id: nil, merchant_id: merchant_id}) do
    case get_checkout_config(merchant_id) do
      {:ok, config} ->
        %{
          escrow_enabled: config.escrow_enabled,
          escrow_auto_release_days: config.escrow_auto_release_days,
          escrow_dispute_window_hours: config.escrow_dispute_window_hours
        }

      _ ->
        %{escrow_enabled: false, escrow_auto_release_days: 7, escrow_dispute_window_hours: 48}
    end
  end

  def fetch_escrow_meta(%CheckoutSession{payment_link_id: link_id, merchant_id: merchant_id}) do
    case Repo.get(PaymentLink, link_id) do
      %PaymentLink{escrow_enabled: true} = link ->
        %{
          escrow_enabled: true,
          escrow_auto_release_days: link.escrow_auto_release_days || 7,
          escrow_dispute_window_hours: link.escrow_dispute_window_hours || 48
        }

      _ ->
        case get_checkout_config(merchant_id) do
          {:ok, config} ->
            %{
              escrow_enabled: config.escrow_enabled,
              escrow_auto_release_days: config.escrow_auto_release_days,
              escrow_dispute_window_hours: config.escrow_dispute_window_hours
            }

          _ ->
            %{escrow_enabled: false, escrow_auto_release_days: 7, escrow_dispute_window_hours: 48}
        end
    end
  end

  @doc """
  Assembles the checkout display context for a session.
  Branding (brand_color, logo_url, display_name) comes from merchant_checkout_configs.
  Font family comes from the merchant's published checkout template.
  Per-link overrides (headline, cta_text, terms, methods) come from payment_link.checkout_layout.
  """
  def fetch_session_display_context(%CheckoutSession{} = session) do
    mcc = fetch_mcc(session.merchant_id)

    {template_theme, components} =
      fetch_template_data(session.template_id, session.merchant_id, session.mode)

    link_layout = fetch_link_layout(session.payment_link_id)
    merchant_name = fetch_merchant_name(session.merchant_id)

    checkout_layout =
      %{}
      |> put_if_present(:brand_color, mcc && mcc.brand_colour)
      |> put_if_present(:logo_url, mcc && mcc.logo_url)
      |> put_if_present(:business_name, mcc && mcc.display_name)
      |> put_if_present(:font_family, template_theme["font_family"])
      |> put_if_present(:components, components)
      |> merge_link_overrides(link_layout)

    {checkout_layout, merchant_name}
  end

  defp fetch_mcc(merchant_id) do
    case get_checkout_config(merchant_id) do
      {:ok, config} -> config
      _ -> nil
    end
  end

  defp fetch_link_layout(nil), do: %{}

  defp fetch_link_layout(link_id) do
    case Repo.get(PaymentLink, link_id) do
      nil -> %{}
      link -> link.checkout_layout || %{}
    end
  end

  defp fetch_merchant_name(merchant_id) do
    case Repo.get(Merchant, merchant_id) do
      nil -> nil
      merchant -> merchant.trading_name
    end
  end

  # Loads theme and component visibility for the snapped template_id.
  # Falls back to querying the published template for pre-snap sessions (template_id nil).
  defp fetch_template_data(nil, merchant_id, mode) do
    find_published_template(merchant_id, mode) |> load_template_data()
  end

  defp fetch_template_data(template_id, _merchant_id, _mode) do
    Repo.get(CheckoutTemplate, template_id) |> load_template_data()
  end

  defp load_template_data(nil), do: {%{}, nil}

  defp load_template_data(%CheckoutTemplate{} = template) do
    components =
      from(c in CheckoutTemplateComponent,
        where: c.template_id == ^template.id,
        order_by: [asc: c.position]
      )
      |> Repo.all()
      |> Map.new(fn c -> {c.component_type, %{"visible" => c.visible, "config" => c.config}} end)

    {template.theme || %{}, if(map_size(components) > 0, do: components, else: nil)}
  end

  defp find_published_template(merchant_id, mode) do
    Repo.one(
      from t in CheckoutTemplate,
        where: t.merchant_id == ^merchant_id and t.mode == ^mode and t.status == "published",
        limit: 1
    )
  end

  defp find_published_template_id(merchant_id, mode) do
    Repo.one(
      from t in CheckoutTemplate,
        where: t.merchant_id == ^merchant_id and t.mode == ^mode and t.status == "published",
        select: t.id,
        limit: 1
    )
  end

  defp put_if_present(map, _key, nil), do: map
  defp put_if_present(map, _key, ""), do: map
  defp put_if_present(map, key, value), do: Map.put(map, to_string(key), value)

  # Carry through per-link display overrides from the link's checkout_layout JSONB.
  defp merge_link_overrides(base, link_layout) do
    ~w[logo_url headline cta_text terms methods business_name]
    |> Enum.reduce(base, fn key, acc ->
      case Map.fetch(link_layout, key) do
        {:ok, v} when not is_nil(v) and v != "" -> Map.put(acc, key, v)
        _ -> acc
      end
    end)
  end

  def update_checkout_config(merchant_id, attrs) do
    config =
      Repo.get(MerchantCheckoutConfig, merchant_id) ||
        %MerchantCheckoutConfig{
          merchant_id: merchant_id,
          allowed_methods: ["mobile_money", "card", "bank_transfer"]
        }

    config
    |> MerchantCheckoutConfig.changeset(Map.put(attrs, :merchant_id, merchant_id))
    |> Repo.insert_or_update()
  end

  def update_checkout_logo(merchant_id, logo_url, display_name \\ nil) do
    now = DateTime.utc_now(:microsecond)

    case Repo.get(MerchantCheckoutConfig, merchant_id) do
      nil ->
        name = display_name || "Merchant"

        %MerchantCheckoutConfig{
          merchant_id: merchant_id,
          allowed_methods: ["mobile_money", "card", "bank_transfer"]
        }
        |> MerchantCheckoutConfig.changeset(%{
          merchant_id: merchant_id,
          display_name: name,
          logo_url: logo_url
        })
        |> Repo.insert()

      config ->
        config
        |> Ecto.Changeset.change(logo_url: logo_url, updated_at: now)
        |> Repo.update()
    end
  end

  # ── Analytics ────────────────────────────────────────────────────────────────

  def analytics(merchant_id, opts \\ []) do
    from_dt = Keyword.get(opts, :from, DateTime.add(DateTime.utc_now(), -30 * 86_400, :second))
    to_dt = Keyword.get(opts, :to, DateTime.utc_now())

    session_base =
      from(cs in CheckoutSession,
        where: cs.merchant_id == ^merchant_id,
        where: not cs.is_preview,
        where: cs.inserted_at >= ^from_dt,
        where: cs.inserted_at <= ^to_dt
      )

    started = Repo.aggregate(session_base, :count, :id) || 0

    attempted =
      Repo.aggregate(
        where(session_base, [cs], cs.state in ["processing", "completed", "cancelled"]),
        :count,
        :id
      ) || 0

    completed =
      Repo.aggregate(where(session_base, [cs], cs.state == "completed"), :count, :id) || 0

    method_selected_count =
      Repo.one(
        from(ce in CheckoutEvent,
          join: cs in CheckoutSession,
          on: ce.session_id == cs.id,
          where: cs.merchant_id == ^merchant_id,
          where: cs.inserted_at >= ^from_dt,
          where: cs.inserted_at <= ^to_dt,
          where: ce.event_type == "method_selected",
          select: count(cs.id, :distinct)
        )
      ) || 0

    breakdown =
      Repo.all(
        from(ce in CheckoutEvent,
          join: cs in CheckoutSession,
          on: ce.session_id == cs.id,
          where: cs.merchant_id == ^merchant_id,
          where: cs.inserted_at >= ^from_dt,
          where: cs.inserted_at <= ^to_dt,
          where: ce.event_type == "method_selected",
          where: not is_nil(ce.method_selected),
          group_by: ce.method_selected,
          select: {ce.method_selected, count(ce.id)}
        )
      )
      |> Enum.map(fn {method, cnt} -> %{method: method, count: cnt} end)

    conversion_rate =
      if started > 0,
        do: Float.round(completed / started * 100, 1),
        else: 0.0

    %{
      sessions_started: started,
      method_selected: method_selected_count,
      payment_attempted: attempted,
      completed: completed,
      conversion_rate: conversion_rate,
      method_breakdown: breakdown
    }
  end

  # ── Expiry sweep ─────────────────────────────────────────────────────────────

  @doc "Marks all open/processing sessions past their expiry as expired. Called by a worker."
  def expire_stale_sessions do
    now = DateTime.utc_now()

    {count, _} =
      Repo.update_all(
        from(cs in CheckoutSession,
          where: cs.state in ["open", "processing"],
          where: cs.expires_at <= ^now
        ),
        set: [state: "expired"]
      )

    {:ok, count}
  end

  # ── Private ──────────────────────────────────────────────────────────────────

  defp build_link_session_attrs(link, attrs, url_token_hash) do
    n = normalize_attrs(link, attrs)

    %{
      merchant_id: link.merchant_id,
      mode: link.mode,
      template_id: find_published_template_id(link.merchant_id, link.mode),
      url_token_hash: url_token_hash,
      subtotal_amount: n.subtotal_amount,
      tax_amount: n.tax_amount,
      shipping_amount: n.shipping_amount,
      discount_amount: n.discount_amount,
      total_amount: n.total_amount,
      currency: link.currency,
      description: link.description,
      merchant_reference: n.merchant_reference,
      collect_email: link.collect_email,
      collect_phone: link.collect_phone,
      collect_name: link.collect_name,
      allowed_methods: effective_methods(link),
      payment_link_id: link.id,
      charge_bearer: link.charge_bearer || merchant_default_charge_bearer(link.merchant_id),
      success_url: n.success_url,
      cancel_url: n.cancel_url,
      metadata: maybe_merge_invoice_billing(link.metadata, link),
      expires_at: resolve_expires_at(link, attrs)
    }
  end

  defp normalize_attrs(link, attrs) do
    amount = resolve_effective_link_amount(link)
    tax = Map.get(attrs, :tax_amount, 0)
    shipping = Map.get(attrs, :shipping_amount, 0)
    discount = (link.discount_amount || 0) + Map.get(attrs, :discount_amount, 0)
    subtotal = amount || Map.get(attrs, :subtotal_amount, 0)
    base_total = (amount || Map.get(attrs, :total_amount, subtotal)) + tax + shipping
    total = max(base_total - discount, 0)

    %{
      subtotal_amount: subtotal,
      total_amount: total,
      tax_amount: tax,
      shipping_amount: shipping,
      discount_amount: discount,
      merchant_reference: Map.get(attrs, :merchant_reference) || generate_reference(),
      success_url: Map.get(attrs, :success_url) || checkout_base_url(),
      cancel_url: Map.get(attrs, :cancel_url) || checkout_base_url()
    }
  end

  defp maybe_merge_invoice_billing(metadata, %PaymentLink{kind: "invoice", id: link_id}) do
    query =
      from(i in YagyeCore.Invoices.Schemas.Invoice,
        where: i.payment_link_id == ^link_id,
        join: c in assoc(i, :customer),
        select: c.merchant_customer_ref,
        limit: 1
      )

    case Repo.one(query) do
      ref when is_binary(ref) -> Map.put(metadata, "invoice_billing_customer_ref", ref)
      _ -> metadata
    end
  end

  defp maybe_merge_invoice_billing(metadata, _link), do: metadata

  defp resolve_effective_link_amount(%PaymentLink{kind: "invoice", id: link_id, amount: fallback}) do
    case Repo.get_by(YagyeCore.Invoices.Schemas.Invoice, payment_link_id: link_id) do
      %YagyeCore.Invoices.Schemas.Invoice{amount_due: due} when is_integer(due) and due > 0 ->
        due

      _ ->
        fallback
    end
  end

  defp resolve_effective_link_amount(%PaymentLink{amount: amount}), do: amount

  defp resolve_expires_at(%PaymentLink{expires_at: exp}, attrs) when not is_nil(exp) do
    now = DateTime.utc_now()

    if DateTime.compare(exp, now) != :gt do
      exp
    else
      DateTime.add(now, attrs[:ttl_seconds] || @default_ttl_seconds, :second)
    end
  end

  defp resolve_expires_at(_link, attrs) do
    DateTime.add(DateTime.utc_now(), attrs[:ttl_seconds] || @default_ttl_seconds, :second)
  end

  defp merchant_default_charge_bearer(merchant_id) do
    case Repo.get(MerchantCheckoutConfig, merchant_id) do
      %MerchantCheckoutConfig{default_charge_bearer: v} when v in ["merchant", "customer"] -> v
      _ -> "merchant"
    end
  end

  defp generate_token_pair do
    token = Base.url_encode64(:crypto.strong_rand_bytes(@token_bytes), padding: false)
    {token, hash_token(token)}
  end

  defp validate_link_usable(%PaymentLink{active: false}), do: {:error, :link_inactive}

  defp validate_link_usable(%PaymentLink{reusable: false, use_count: use_count})
       when is_integer(use_count) and use_count >= 1 do
    {:error, :link_inactive}
  end

  defp validate_link_usable(%PaymentLink{max_uses: max_uses, use_count: use_count})
       when is_integer(max_uses) and is_integer(use_count) and use_count >= max_uses do
    {:error, :link_inactive}
  end

  defp validate_link_usable(%PaymentLink{expires_at: nil}), do: :ok

  defp validate_link_usable(%PaymentLink{expires_at: exp}) do
    if DateTime.compare(exp, DateTime.utc_now()) == :gt, do: :ok, else: {:error, :link_expired}
  end

  defp hash_token(token) do
    token
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.url_encode64(padding: false)
  end

  defp generate_reference do
    raw = :crypto.strong_rand_bytes(6)
    "REF-" <> Base.hex_encode32(raw, padding: false)
  end

  defp effective_methods(%PaymentLink{allowed_methods: [_ | _] = methods}), do: methods

  defp effective_methods(%PaymentLink{merchant_id: merchant_id}),
    do: merchant_default_methods(merchant_id)

  # Resolves allowed_methods for API-created sessions.
  # If the caller explicitly passes methods, validates they are all within the
  # merchant's configured allowed_methods and rejects the session if not.
  # If no methods are passed, falls back to the merchant's config.
  defp resolve_api_session_methods(%{allowed_methods: [_ | _] = requested} = attrs, merchant_id) do
    allowed = merchant_default_methods(merchant_id)
    disallowed = Enum.reject(requested, &(&1 in allowed))

    if disallowed == [] do
      {:ok, attrs}
    else
      {:error, {:methods_not_enabled, disallowed}}
    end
  end

  defp resolve_api_session_methods(attrs, merchant_id) do
    {:ok, Map.put(attrs, :allowed_methods, merchant_default_methods(merchant_id))}
  end

  defp merchant_default_methods(merchant_id) do
    case Repo.get(MerchantCheckoutConfig, merchant_id) do
      %MerchantCheckoutConfig{allowed_methods: [_ | _] = methods} -> methods
      _ -> ["mobile_money", "card", "bank_transfer"]
    end
  end

  defp insert_line_items(_session, []), do: {:ok, []}

  defp insert_line_items(session, items) do
    changesets =
      items
      |> Enum.with_index(1)
      |> Enum.map(fn {item, pos} ->
        attrs =
          item
          |> ensure_map()
          |> Map.put(:session_id, session.id)
          |> Map.put(:position, pos)

        CheckoutLineItem.changeset(%CheckoutLineItem{}, attrs)
      end)

    invalid = Enum.find(changesets, &(!&1.valid?))

    if invalid do
      {:error, invalid}
    else
      results = Enum.map(changesets, &Repo.insert/1)
      errors = Enum.filter(results, &match?({:error, _}, &1))

      if Enum.empty?(errors) do
        {:ok, Enum.map(results, fn {:ok, item} -> item end)}
      else
        {:error, hd(errors) |> elem(1)}
      end
    end
  end

  defp ensure_map(m) when is_struct(m), do: Map.from_struct(m)
  defp ensure_map(m), do: m

  defp maybe_add_viewed_event(multi, true), do: multi

  defp maybe_add_viewed_event(multi, false) do
    Multi.insert(multi, :created_event, fn %{session: session} ->
      event_changeset(session, "viewed", %{source: "payment_link"})
    end)
  end

  defp event_changeset(%CheckoutSession{} = session, event_type, payload, extra \\ %{}) do
    base = %{
      session_id: session.id,
      event_type: event_type,
      payload: payload,
      occurred_at: DateTime.utc_now()
    }

    CheckoutEvent.changeset(%CheckoutEvent{}, Map.merge(base, extra))
  end

  defp maybe_increment_link_use_count(nil), do: {:ok, nil}

  defp maybe_increment_link_use_count(link_id) do
    case Repo.get(PaymentLink, link_id) do
      %PaymentLink{} = link -> PaymentLinks.increment_use_count(link)
      nil -> {:ok, nil}
    end
  end

  defp checkout_base_url,
    do: Application.get_env(:yagye_core, :checkout_base_url, "https://pay.yagye.com")
end
