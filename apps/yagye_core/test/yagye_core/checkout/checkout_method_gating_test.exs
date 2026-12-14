defmodule YagyeCore.Checkout.CheckoutMethodGatingTest do
  use YagyeCore.DataCase, async: true

  alias YagyeCore.CheckoutSessions
  alias YagyeCore.Fixtures
  alias YagyeCore.Merchants

  # ──────────────────────────────────────────────────────────────────────────
  # create_session — method validation
  # ──────────────────────────────────────────────────────────────────────────

  describe "create_session/2 method gating" do
    setup do
      merchant = Fixtures.approved_merchant_fixture()
      # Restrict to mobile_money only so we can test card/bank_transfer rejection.
      CheckoutSessions.update_checkout_config(merchant.id, %{
        display_name: "Test Merchant",
        default_locale: "en",
        allowed_methods: ["mobile_money"]
      })

      {:ok, merchant: merchant}
    end

    @session_base %{
      mode: "simulation",
      currency: "GHS",
      subtotal_amount: 1000,
      total_amount: 1000,
      success_url: "https://example.com/success",
      cancel_url: "https://example.com/cancel"
    }

    test "succeeds when requested methods are within allowed_methods", %{merchant: merchant} do
      assert {:ok, {session, _token}} =
               CheckoutSessions.create_session(
                 merchant.id,
                 Map.put(@session_base, :allowed_methods, ["mobile_money"])
               )

      assert session.allowed_methods == ["mobile_money"]
    end

    test "rejects session when a requested method is not in allowed_methods", %{
      merchant: merchant
    } do
      assert {:error, {:methods_not_enabled, ["card"]}} =
               CheckoutSessions.create_session(
                 merchant.id,
                 Map.put(@session_base, :allowed_methods, ["mobile_money", "card"])
               )
    end

    test "rejects session when all requested methods are disallowed", %{merchant: merchant} do
      assert {:error, {:methods_not_enabled, disallowed}} =
               CheckoutSessions.create_session(
                 merchant.id,
                 Map.put(@session_base, :allowed_methods, ["card", "bank_transfer"])
               )

      assert Enum.sort(disallowed) == ["bank_transfer", "card"]
    end

    test "falls back to config methods when no allowed_methods passed", %{merchant: merchant} do
      assert {:ok, {session, _token}} =
               CheckoutSessions.create_session(merchant.id, @session_base)

      assert session.allowed_methods == ["mobile_money"]
    end

    test "falls back to all methods when config has no row", %{merchant: _merchant} do
      new_merchant = Fixtures.approved_merchant_fixture()

      assert {:ok, {session, _token}} =
               CheckoutSessions.create_session(new_merchant.id, @session_base)

      assert Enum.sort(session.allowed_methods) ==
               ["bank_transfer", "card", "mobile_money"]
    end
  end

  # ──────────────────────────────────────────────────────────────────────────
  # approve — checkout methods unlocked on KYB approval
  # ──────────────────────────────────────────────────────────────────────────

  describe "Merchants.approve/2 method unlock" do
    test "sets allowed_methods to all three when merchant is approved" do
      merchant = Fixtures.merchant_fixture()

      # Simulate document submission to reach tier 2
      Merchants.submit_basic_info(merchant.public_id, "user:owner_001")
      Merchants.submit_documents(merchant.public_id, "user:owner_001")

      # Set up a checkout config with mobile_money only (new merchant default)
      CheckoutSessions.update_checkout_config(merchant.id, %{
        display_name: merchant.trading_name || "Test",
        default_locale: "en",
        allowed_methods: ["mobile_money"]
      })

      Merchants.start_review(merchant.public_id, "user:compliance_001")

      assert {:ok, {approved, _event}} =
               Merchants.approve(merchant.public_id, "user:director_001")

      assert approved.kyb_tier == 3

      {:ok, config} = CheckoutSessions.get_checkout_config(approved.id)
      assert Enum.sort(config.allowed_methods) == ["bank_transfer", "card", "mobile_money"]
    end
  end
end
