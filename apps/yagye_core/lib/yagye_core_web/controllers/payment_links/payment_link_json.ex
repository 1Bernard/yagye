defmodule YagyeCoreWeb.Controllers.PaymentLinks.PaymentLinkJSON do
  @moduledoc false

  alias YagyeCore.PaymentLinks.Schemas.PaymentLink

  def data(%PaymentLink{} = link) do
    %{
      id: link.public_id,
      object: "payment_link",
      mode: link.mode,
      url_slug: link.url_slug,
      checkout_url: "#{checkout_base_url()}/#{link.url_slug}",
      kind: link.kind,
      amount: link.amount,
      currency: link.currency,
      description: link.description,
      image_url: link.image_url,
      allowed_methods: link.allowed_methods,
      collect_email: link.collect_email,
      collect_phone: link.collect_phone,
      collect_name: link.collect_name,
      reusable: link.reusable,
      max_uses: link.max_uses,
      use_count: link.use_count,
      active: link.active,
      expires_at: link.expires_at,
      discount_amount: link.discount_amount || 0,
      metadata: link.metadata,
      checkout_layout: link.checkout_layout,
      escrow_enabled: link.escrow_enabled || false,
      escrow_auto_release_days: link.escrow_auto_release_days,
      escrow_dispute_window_hours: link.escrow_dispute_window_hours,
      charge_bearer: link.charge_bearer || "merchant",
      inserted_at: link.inserted_at
    }
  end

  def list(%{data: links, has_more: has_more}) do
    %{object: "list", data: Enum.map(links, &data/1), has_more: has_more}
  end

  defp checkout_base_url,
    do: Application.get_env(:yagye_core, :checkout_base_url, "https://pay.yagye.com")
end
