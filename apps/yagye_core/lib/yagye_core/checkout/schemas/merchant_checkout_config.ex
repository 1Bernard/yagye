defmodule YagyeCore.Checkout.Schemas.MerchantCheckoutConfig do
  @moduledoc false

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:merchant_id, Uniq.UUID, autogenerate: false}
  @foreign_key_type Uniq.UUID

  schema "merchant_checkout_configs" do
    field :display_name, :string
    field :logo_url, :string
    field :brand_colour, :string
    field :support_email, :string
    field :support_phone, :string
    field :website_url, :string
    field :terms_url, :string
    field :privacy_url, :string
    field :refund_policy_url, :string
    field :default_locale, :string, default: "en"
    field :allowed_methods, {:array, :string}, default: ["mobile_money"]
    field :default_charge_bearer, :string, default: "merchant"

    # Escrow defaults (apply to API-created sessions without a payment link)
    field :escrow_enabled, :boolean, default: false
    field :escrow_auto_release_days, :integer, default: 7
    field :escrow_dispute_window_hours, :integer, default: 48

    # Refund policy
    field :refund_window_days, :integer, default: 180
    field :partial_refunds_enabled, :boolean, default: true
    field :requires_approval_above_pesewas, :integer

    field :updated_at, :utc_datetime_usec
  end

  @valid_methods ~w[mobile_money card bank_transfer]
  @required ~w[merchant_id display_name default_locale]a

  def changeset(config, attrs) do
    config
    |> cast(attrs, [
      :merchant_id,
      :display_name,
      :logo_url,
      :brand_colour,
      :support_email,
      :support_phone,
      :website_url,
      :terms_url,
      :privacy_url,
      :refund_policy_url,
      :default_locale,
      :allowed_methods,
      :default_charge_bearer,
      :escrow_enabled,
      :escrow_auto_release_days,
      :escrow_dispute_window_hours,
      :refund_window_days,
      :partial_refunds_enabled,
      :requires_approval_above_pesewas
    ])
    |> validate_inclusion(:default_charge_bearer, ~w[merchant customer])
    |> validate_number(:escrow_auto_release_days, greater_than: 0, less_than_or_equal_to: 90)
    |> validate_number(:escrow_dispute_window_hours, greater_than: 0, less_than_or_equal_to: 720)
    |> validate_number(:refund_window_days, greater_than: 0, less_than_or_equal_to: 365)
    |> validate_number(:requires_approval_above_pesewas, greater_than: 0)
    |> validate_subset(:allowed_methods, @valid_methods)
    |> validate_length(:allowed_methods,
      min: 1,
      message: "must enable at least one payment method"
    )
    |> validate_required(@required)
    |> validate_format(:brand_colour, ~r/\A#[0-9A-Fa-f]{6}\z/,
      message: "must be a valid hex colour e.g. #3D47F5"
    )
    |> put_updated_at()
    |> foreign_key_constraint(:merchant_id)
  end

  defp put_updated_at(changeset) do
    put_change(changeset, :updated_at, DateTime.utc_now(:microsecond))
  end
end
