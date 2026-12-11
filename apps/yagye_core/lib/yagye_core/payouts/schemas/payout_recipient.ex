defmodule YagyeCore.Payouts.Schemas.PayoutRecipient do
  @moduledoc false

  use YagyeCore.Shared.Schema
  import Ecto.Changeset

  alias YagyeCore.Merchants.Schemas.Merchant
  alias YagyeCore.Shared.Vault

  @valid_kinds ~w[bank mobile_money]
  @public_id_prefix "prc_"

  schema "payout_recipients" do
    field :public_id, :string
    field :mode, :string
    field :kind, :string
    field :currency, :string
    field :recipient_name, :string
    field :account_details_encrypted, :binary
    field :fingerprint, :string
    field :label, :string
    field :active, :boolean, default: true
    field :account_details, :map, virtual: true

    belongs_to :merchant, Merchant

    timestamps(type: :utc_datetime_usec)
  end

  def create_changeset(recipient, attrs) do
    attrs = Map.new(attrs, fn {k, v} -> {to_string(k), v} end)

    recipient
    |> cast(attrs, [
      :merchant_id,
      :mode,
      :kind,
      :currency,
      :recipient_name,
      :account_details,
      :label
    ])
    |> validate_required([
      :merchant_id,
      :mode,
      :kind,
      :currency,
      :recipient_name,
      :account_details
    ])
    |> validate_inclusion(:kind, @valid_kinds)
    |> validate_inclusion(:mode, ~w[simulation live])
    |> validate_length(:currency, is: 3)
    |> validate_length(:recipient_name, min: 1, max: 200)
    |> foreign_key_constraint(:merchant_id)
    |> put_encrypted_details()
    |> put_fingerprint()
    |> unique_constraint([:merchant_id, :mode, :fingerprint])
    |> unique_constraint(:public_id)
    |> put_public_id()
  end

  def update_changeset(recipient, attrs) do
    attrs = Map.new(attrs, fn {k, v} -> {to_string(k), v} end)

    recipient
    |> cast(attrs, [:recipient_name, :label])
    |> validate_required([:recipient_name])
    |> validate_length(:recipient_name, min: 1, max: 200)
  end

  def deactivate_changeset(recipient), do: change(recipient, active: false)

  def reactivate_changeset(recipient), do: change(recipient, active: true)

  def decrypt_details(%__MODULE__{account_details_encrypted: enc}) when not is_nil(enc) do
    case Vault.decrypt(enc) do
      {:ok, plaintext} -> Jason.decode(plaintext)
      error -> error
    end
  end

  def decrypt_details(_), do: {:error, :no_details}

  defp put_encrypted_details(%{valid?: false} = cs), do: cs

  defp put_encrypted_details(cs) do
    case get_change(cs, :account_details) do
      nil ->
        cs

      details ->
        ciphertext = details |> Jason.encode!() |> Vault.encrypt()
        put_change(cs, :account_details_encrypted, ciphertext)
    end
  end

  defp put_fingerprint(%{valid?: false} = cs), do: cs

  defp put_fingerprint(cs) do
    case get_change(cs, :account_details) do
      nil ->
        cs

      details ->
        canonical = details |> Map.to_list() |> Enum.sort() |> inspect()
        fingerprint = :crypto.hash(:sha256, canonical) |> Base.encode16(case: :lower)
        put_change(cs, :fingerprint, fingerprint)
    end
  end

  defp put_public_id(%Ecto.Changeset{valid?: true} = cs),
    do: put_change(cs, :public_id, @public_id_prefix <> Uniq.UUID.uuid7())

  defp put_public_id(cs), do: cs
end
