defmodule YagyeCore.Pricing.Schemas.PricingRule do
  @moduledoc false

  use YagyeCore.Shared.Schema
  import Ecto.Changeset

  alias YagyeCore.Pricing.Schemas.PricingPlan

  @valid_roundings ~w[half_up bankers]
  @valid_fee_kinds ~w[psp_margin orchestration_fee disbursement_fee]

  # Native rails are Yagye-owned infrastructure — a merchant on orchestration_fee
  # brings their own Stripe/Paystack/Flutterwave; they never route via native rails.
  @native_rail_providers ~w[mtn_momo_gh telecel_cash_gh airteltigo_money_gh]

  @type t :: %__MODULE__{}

  schema "pricing_rules" do
    field(:specificity, :integer)
    field(:method, :string)
    field(:provider_code, :string)
    field(:card_brand, :string)
    field(:region, :string)
    field(:amount_min, :integer)
    field(:amount_max, :integer)
    field(:percentage_bps, :integer, default: 0)
    field(:fixed_amount, :integer, default: 0)
    field(:minimum_fee, :integer)
    field(:maximum_fee, :integer)
    field(:fee_kind, :string, default: "psp_margin")
    field(:rounding, :string, default: "half_up")

    field(:created_by, :string)
    field(:approved_by, :string)
    field(:deleted_at, :utc_datetime_usec)

    belongs_to(:plan, PricingPlan)

    timestamps(inserted_at: :inserted_at, updated_at: false)
  end

  def create_changeset(rule, attrs) do
    rule
    |> cast(attrs, [
      :plan_id,
      :fee_kind,
      :method,
      :provider_code,
      :card_brand,
      :region,
      :amount_min,
      :amount_max,
      :percentage_bps,
      :fixed_amount,
      :minimum_fee,
      :maximum_fee,
      :rounding,
      :created_by
    ])
    |> validate_required([:plan_id, :percentage_bps, :fixed_amount])
    |> validate_number(:percentage_bps, greater_than_or_equal_to: 0)
    |> validate_number(:fixed_amount, greater_than_or_equal_to: 0)
    |> validate_rate_present()
    |> validate_inclusion(:fee_kind, @valid_fee_kinds)
    |> validate_inclusion(:rounding, @valid_roundings)
    |> validate_fee_kind_compatibility()
    |> foreign_key_constraint(:plan_id)
    |> unique_constraint(
      [:plan_id, :method, :provider_code, :card_brand, :region, :amount_min, :amount_max],
      name: :pricing_rules_unique_active_dimensions,
      message: "a rule with identical match dimensions already exists on this plan"
    )
    |> put_specificity()
  end

  def delete_changeset(rule) do
    change(rule, deleted_at: DateTime.utc_now())
  end

  def approve_changeset(rule, approved_by) do
    rule
    |> cast(%{approved_by: approved_by}, [:approved_by])
    |> validate_required([:approved_by])
    |> validate_sod(:created_by, :approved_by)
  end

  defp put_specificity(%Ecto.Changeset{valid?: true} = cs) do
    method = get_field(cs, :method)
    provider_code = get_field(cs, :provider_code)
    card_brand = get_field(cs, :card_brand)
    region = get_field(cs, :region)
    amount_min = get_field(cs, :amount_min)
    amount_max = get_field(cs, :amount_max)

    specificity =
      if(method, do: 1, else: 0) +
        if(provider_code, do: 2, else: 0) +
        if(card_brand, do: 4, else: 0) +
        if(region, do: 8, else: 0) +
        if amount_min || amount_max, do: 16, else: 0

    put_change(cs, :specificity, specificity)
  end

  defp put_specificity(cs), do: cs

  defp validate_fee_kind_compatibility(cs) do
    fee_kind = get_field(cs, :fee_kind)
    provider = get_field(cs, :provider_code)
    method = get_field(cs, :method)

    cs
    |> then(fn c ->
      if fee_kind == "orchestration_fee" && provider in @native_rail_providers do
        add_error(
          c,
          :provider_code,
          "native rail providers (MTN, Telecel, AirtelTigo) cannot be used with an orchestration fee rule — " <>
            "the merchant routes via their own PSP account"
        )
      else
        c
      end
    end)
    |> then(fn c ->
      if fee_kind == "orchestration_fee" && method == "bank_transfer" do
        add_error(
          c,
          :method,
          "bank transfer is not supported for orchestration fee rules — " <>
            "the merchant's PSP handles bank transfer settlement directly"
        )
      else
        c
      end
    end)
  end

  defp validate_rate_present(cs) do
    pct = get_field(cs, :percentage_bps) || 0
    fixed = get_field(cs, :fixed_amount) || 0

    if pct > 0 or fixed > 0 do
      cs
    else
      add_error(
        cs,
        :base,
        "at least one of percentage rate or fixed fee must be greater than zero"
      )
    end
  end

  defp validate_sod(cs, initiator_field, approver_field) do
    initiator = get_field(cs, initiator_field)
    approver = get_field(cs, approver_field)

    if initiator && approver && initiator == approver do
      add_error(cs, approver_field, "must differ from #{initiator_field}", validation: :sod)
    else
      cs
    end
  end
end
