defmodule YagyeCore.Payouts.Schemas.PayoutRecipientTest do
  use YagyeCore.DataCase, async: true

  alias YagyeCore.Fixtures
  alias YagyeCore.Payouts
  alias YagyeCore.Payouts.Schemas.PayoutRecipient

  @valid_momo %{
    mode: "live",
    kind: "mobile_money",
    currency: "GHS",
    recipient_name: "Kwame Mensah",
    account_details: %{"msisdn" => "0241234567", "network" => "MTN"}
  }

  @valid_bank %{
    mode: "live",
    kind: "bank",
    currency: "GHS",
    recipient_name: "Ama Asante",
    account_details: %{
      "account_number" => "1234567890",
      "bank_code" => "GCB",
      "account_name" => "Ama Asante"
    }
  }

  setup do
    merchant = Fixtures.approved_merchant_fixture()
    %{merchant: merchant}
  end

  describe "create_changeset/2" do
    test "valid mobile_money attrs produces clean changeset", %{merchant: m} do
      cs =
        PayoutRecipient.create_changeset(
          %PayoutRecipient{},
          Map.put(@valid_momo, :merchant_id, m.id)
        )

      assert cs.valid?
      assert get_change(cs, :fingerprint) != nil
      assert get_change(cs, :account_details_encrypted) != nil
      assert String.starts_with?(get_change(cs, :public_id), "prc_")
    end

    test "valid bank attrs produces clean changeset", %{merchant: m} do
      cs =
        PayoutRecipient.create_changeset(
          %PayoutRecipient{},
          Map.put(@valid_bank, :merchant_id, m.id)
        )

      assert cs.valid?
    end

    test "missing recipient_name is invalid", %{merchant: m} do
      attrs = @valid_momo |> Map.put(:merchant_id, m.id) |> Map.delete(:recipient_name)
      cs = PayoutRecipient.create_changeset(%PayoutRecipient{}, attrs)
      refute cs.valid?
      assert Keyword.has_key?(cs.errors, :recipient_name)
    end

    test "missing account_details is invalid", %{merchant: m} do
      attrs = @valid_momo |> Map.put(:merchant_id, m.id) |> Map.delete(:account_details)
      cs = PayoutRecipient.create_changeset(%PayoutRecipient{}, attrs)
      refute cs.valid?
    end

    test "invalid kind is rejected", %{merchant: m} do
      attrs = @valid_momo |> Map.put(:merchant_id, m.id) |> Map.put(:kind, "crypto")
      cs = PayoutRecipient.create_changeset(%PayoutRecipient{}, attrs)
      refute cs.valid?
    end

    test "invalid mode is rejected", %{merchant: m} do
      attrs = @valid_momo |> Map.put(:merchant_id, m.id) |> Map.put(:mode, "sandbox")
      cs = PayoutRecipient.create_changeset(%PayoutRecipient{}, attrs)
      refute cs.valid?
    end
  end

  describe "decrypt_details/1" do
    test "roundtrip encrypt then decrypt", %{merchant: m} do
      {:ok, r} = Payouts.create_recipient(m.id, @valid_momo)
      assert {:ok, details} = PayoutRecipient.decrypt_details(r)
      assert details["msisdn"] == "0241234567"
    end
  end

  describe "deactivate_changeset/1" do
    test "sets active to false", %{merchant: m} do
      {:ok, r} = Payouts.create_recipient(m.id, @valid_momo)
      cs = PayoutRecipient.deactivate_changeset(r)
      assert get_change(cs, :active) == false
    end
  end

  describe "update_changeset/2" do
    test "updates name and label", %{merchant: m} do
      {:ok, r} = Payouts.create_recipient(m.id, @valid_momo)
      cs = PayoutRecipient.update_changeset(r, %{recipient_name: "New Name", label: "New Label"})
      assert cs.valid?
      assert get_change(cs, :recipient_name) == "New Name"
      assert get_change(cs, :label) == "New Label"
    end

    test "cannot change account_details via update_changeset", %{merchant: m} do
      {:ok, r} = Payouts.create_recipient(m.id, @valid_momo)
      cs = PayoutRecipient.update_changeset(r, %{account_details: %{"msisdn" => "9999999999"}})
      refute get_change(cs, :account_details)
    end

    test "requires recipient_name in update", %{merchant: m} do
      {:ok, r} = Payouts.create_recipient(m.id, @valid_momo)
      cs = PayoutRecipient.update_changeset(r, %{recipient_name: ""})
      refute cs.valid?
      assert Keyword.has_key?(cs.errors, :recipient_name)
    end
  end

  describe "reactivate_changeset/1" do
    test "sets active to true", %{merchant: m} do
      {:ok, r} = Payouts.create_recipient(m.id, @valid_momo)
      {:ok, deactivated} = Payouts.deactivate_recipient(r)
      cs = PayoutRecipient.reactivate_changeset(deactivated)
      assert get_change(cs, :active) == true
    end
  end
end
