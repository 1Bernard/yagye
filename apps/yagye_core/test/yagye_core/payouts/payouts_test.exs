defmodule YagyeCore.Payouts.PayoutsTest do
  use YagyeCore.DataCase, async: true

  alias YagyeCore.Fixtures
  alias YagyeCore.Payouts
  alias YagyeCore.Payouts.Schemas.Payout
  alias YagyeCore.Payouts.Workers.PayoutSagaWorker
  alias YagyeCore.Repo

  setup do
    merchant = Fixtures.approved_merchant_fixture()
    %{merchant: merchant}
  end

  defp destination_fixture(merchant, attrs \\ %{}) do
    create_attrs =
      Map.merge(
        %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          account_details: %{"msisdn" => "0241234567", "network" => "MTN"}
        },
        Map.drop(attrs, [:verification_state])
      )

    {:ok, dest} = Payouts.create_destination(merchant.id, create_attrs)

    # create_changeset doesn't cast verification_state; set it directly
    verification_state = Map.get(attrs, :verification_state, "verified")
    Ecto.Changeset.change(dest, verification_state: verification_state) |> Repo.update!()
  end

  defp payout_fixture(merchant, destination, attrs \\ %{}) do
    {:ok, payout} =
      Payouts.create_payout(
        merchant.id,
        Map.merge(
          %{
            destination_id: destination.id,
            mode: "live",
            amount: 50_000,
            currency: "GHS",
            destination_type: destination.kind,
            destination_fingerprint: destination.fingerprint,
            scheduled_for: Date.utc_today()
          },
          attrs
        )
      )

    payout
  end

  describe "create_payout/2" do
    test "inserts a payout in scheduled state and enqueues the saga worker", %{merchant: merchant} do
      dest = destination_fixture(merchant)

      assert {:ok, %Payout{} = payout} =
               Payouts.create_payout(merchant.id, %{
                 destination_id: dest.id,
                 mode: "live",
                 amount: 50_000,
                 currency: "GHS",
                 destination_type: dest.kind,
                 destination_fingerprint: dest.fingerprint,
                 scheduled_for: Date.utc_today()
               })

      assert payout.state == "scheduled"
      assert payout.public_id =~ "pot_"
      assert_enqueued(worker: PayoutSagaWorker, args: %{"payout_id" => payout.id})
    end
  end

  describe "create_destination/2" do
    test "encrypts account_details and produces a fingerprint", %{merchant: merchant} do
      {:ok, dest} =
        Payouts.create_destination(merchant.id, %{
          mode: "live",
          kind: "bank",
          currency: "GHS",
          account_details: %{"account_number" => "1234567890", "bank_code" => "GCB"}
        })

      assert dest.account_details_encrypted != nil
      assert dest.fingerprint != nil
      assert dest.verification_state == "unverified"
    end

    test "prevents duplicate destinations via fingerprint uniqueness", %{merchant: merchant} do
      attrs = %{
        mode: "live",
        kind: "bank",
        currency: "GHS",
        account_details: %{"account_number" => "1234567890", "bank_code" => "GCB"}
      }

      {:ok, _first} = Payouts.create_destination(merchant.id, attrs)
      assert {:error, %Ecto.Changeset{}} = Payouts.create_destination(merchant.id, attrs)
    end
  end

  describe "recipient management" do
    test "create_recipient/2 inserts recipient", %{merchant: merchant} do
      attrs = %{
        mode: "live",
        kind: "mobile_money",
        currency: "GHS",
        recipient_name: "Kofi Driver",
        account_details: %{"msisdn" => "0551234567", "network" => "MTN"}
      }

      assert {:ok, r} = Payouts.create_recipient(merchant.id, attrs)
      assert r.recipient_name == "Kofi Driver"
      assert String.starts_with?(r.public_id, "prc_")
      assert r.active
    end

    test "create_recipient/2 returns error on duplicate fingerprint for same merchant+mode",
         %{merchant: merchant} do
      attrs = %{
        mode: "live",
        kind: "mobile_money",
        currency: "GHS",
        recipient_name: "Kofi Driver",
        account_details: %{"msisdn" => "0551234567", "network" => "MTN"}
      }

      {:ok, _} = Payouts.create_recipient(merchant.id, attrs)
      assert {:error, %Ecto.Changeset{}} = Payouts.create_recipient(merchant.id, attrs)
    end

    test "create_recipient/2 allows same fingerprint for different merchants", %{merchant: m1} do
      m2 = Fixtures.approved_merchant_fixture()

      attrs = %{
        mode: "live",
        kind: "mobile_money",
        currency: "GHS",
        recipient_name: "Shared Driver",
        account_details: %{"msisdn" => "0551234567", "network" => "MTN"}
      }

      assert {:ok, _} = Payouts.create_recipient(m1.id, attrs)
      assert {:ok, _} = Payouts.create_recipient(m2.id, attrs)
    end

    test "list_recipients/1 returns active recipients for merchant", %{merchant: merchant} do
      attrs = %{
        mode: "live",
        kind: "mobile_money",
        currency: "GHS",
        recipient_name: "Driver A",
        account_details: %{"msisdn" => "0241000001", "network" => "MTN"}
      }

      {:ok, r} = Payouts.create_recipient(merchant.id, attrs)
      assert Payouts.list_recipients(merchant.id) |> Enum.any?(&(&1.id == r.id))
    end

    test "deactivate_recipient/1 sets active false", %{merchant: merchant} do
      attrs = %{
        mode: "live",
        kind: "mobile_money",
        currency: "GHS",
        recipient_name: "Ex Driver",
        account_details: %{"msisdn" => "0241000002", "network" => "MTN"}
      }

      {:ok, r} = Payouts.create_recipient(merchant.id, attrs)
      assert {:ok, updated} = Payouts.deactivate_recipient(r)
      refute updated.active
    end

    test "update_recipient/2 updates name and label", %{merchant: merchant} do
      {:ok, r} =
        Payouts.create_recipient(merchant.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Old Name",
          account_details: %{"msisdn" => "0241000050", "network" => "MTN"}
        })

      assert {:ok, updated} =
               Payouts.update_recipient(r, %{recipient_name: "New Name", label: "Updated"})

      assert updated.recipient_name == "New Name"
      assert updated.label == "Updated"
    end

    test "update_recipient/2 cannot change fingerprint", %{merchant: merchant} do
      {:ok, r} =
        Payouts.create_recipient(merchant.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Driver",
          account_details: %{"msisdn" => "0241000051", "network" => "MTN"}
        })

      original_fp = r.fingerprint
      {:ok, updated} = Payouts.update_recipient(r, %{recipient_name: "New Name"})
      assert updated.fingerprint == original_fp
    end

    test "reactivate_recipient/1 re-enables a deactivated recipient", %{merchant: merchant} do
      {:ok, r} =
        Payouts.create_recipient(merchant.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Driver",
          account_details: %{"msisdn" => "0241000052", "network" => "MTN"}
        })

      {:ok, deactivated} = Payouts.deactivate_recipient(r)
      refute deactivated.active
      assert {:ok, reactivated} = Payouts.reactivate_recipient(deactivated)
      assert reactivated.active
    end

    test "list_recipients/1 includes inactive recipients", %{merchant: merchant} do
      {:ok, r} =
        Payouts.create_recipient(merchant.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Driver",
          account_details: %{"msisdn" => "0241000053", "network" => "MTN"}
        })

      {:ok, _} = Payouts.deactivate_recipient(r)
      all = Payouts.list_recipients(merchant.id)
      assert Enum.any?(all, &(&1.id == r.id))
    end
  end

  describe "create_payout/2 with recipient" do
    test "creates payout with recipient_id as public_id string", %{merchant: merchant} do
      {:ok, r} =
        Payouts.create_recipient(merchant.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Market Seller",
          account_details: %{"msisdn" => "0241000003", "network" => "MTN"}
        })

      assert {:ok, payout} =
               Payouts.create_payout(merchant.id, %{
                 "recipient_id" => r.public_id,
                 mode: "live",
                 amount: 10_000,
                 currency: "GHS",
                 scheduled_for: Date.utc_today()
               })

      assert payout.recipient_id == r.id
      assert payout.recipient_name == "Market Seller"
      assert payout.destination_type == "mobile_money"
      assert payout.is_disbursement == true
      assert is_nil(payout.destination_id)
    end

    test "returns :recipient_not_found when recipient does not belong to merchant",
         %{merchant: m1} do
      m2 = Fixtures.approved_merchant_fixture()

      {:ok, r} =
        Payouts.create_recipient(m2.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Other Merchant Recipient",
          account_details: %{"msisdn" => "0241000004", "network" => "MTN"}
        })

      assert {:error, :recipient_not_found} =
               Payouts.create_payout(m1.id, %{
                 "recipient_id" => r.public_id,
                 mode: "live",
                 amount: 5_000,
                 currency: "GHS",
                 scheduled_for: Date.utc_today()
               })
    end

    test "returns error when neither destination_id nor recipient_id provided",
         %{merchant: merchant} do
      assert {:error, %Ecto.Changeset{} = cs} =
               Payouts.create_payout(merchant.id, %{
                 mode: "live",
                 amount: 5_000,
                 currency: "GHS",
                 scheduled_for: Date.utc_today()
               })

      assert Keyword.has_key?(cs.errors, :destination_id)
    end
  end

  describe "PayoutSagaWorker — state machine" do
    test "fails payout when destination is inactive", %{merchant: merchant} do
      dest = destination_fixture(merchant)
      Payouts.deactivate_destination(dest)

      payout = payout_fixture(merchant, dest)

      perform_job(PayoutSagaWorker, %{"payout_id" => payout.id})

      assert Repo.get!(Payout, payout.id).state == "failed"
      assert Repo.get!(Payout, payout.id).failure_code == "destination_inactive"
    end

    test "fails payout when destination is unverified", %{merchant: merchant} do
      dest = destination_fixture(merchant, %{verification_state: "unverified"})

      payout = payout_fixture(merchant, dest)

      perform_job(PayoutSagaWorker, %{"payout_id" => payout.id})

      assert Repo.get!(Payout, payout.id).failure_code == "destination_unverified"
    end

    test "fails payout when merchant has insufficient payable balance", %{merchant: merchant} do
      dest = destination_fixture(merchant)
      payout = payout_fixture(merchant, dest)

      # No ledger entries created → payable balance is 0 < 50_000
      perform_job(PayoutSagaWorker, %{"payout_id" => payout.id})

      assert Repo.get!(Payout, payout.id).failure_code == "insufficient_payable_balance"
    end

    test "fails payout when recipient is inactive", %{merchant: merchant} do
      {:ok, r} =
        Payouts.create_recipient(merchant.id, %{
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          recipient_name: "Inactive Payee",
          account_details: %{"msisdn" => "0241000050", "network" => "MTN"}
        })

      Payouts.deactivate_recipient(r)

      {:ok, payout} =
        Payouts.create_payout(merchant.id, %{
          recipient_id: r.id,
          mode: "live",
          amount: 5_000,
          currency: "GHS",
          destination_type: r.kind,
          destination_fingerprint: r.fingerprint,
          recipient_name: r.recipient_name,
          is_disbursement: true,
          scheduled_for: Date.utc_today()
        })

      perform_job(PayoutSagaWorker, %{"payout_id" => payout.id})

      assert Repo.get!(YagyeCore.Payouts.Schemas.Payout, payout.id).failure_code ==
               "destination_inactive"
    end

    test "mark_returned/2 reverses payout_committed and restores merchant_payable", %{
      merchant: merchant
    } do
      dest = destination_fixture(merchant)
      payout = payout_fixture(merchant, dest, %{amount: 20_000})

      # Commit payout to transit
      {:ok, _} = YagyeCore.Ledger.post_payout_committed(payout)

      transit_code = "payout_transit:#{merchant.id}:GHS:live"
      {:ok, transit_acct} = YagyeCore.Ledger.get_account(transit_code)
      assert {:ok, -20_000} = YagyeCore.Ledger.get_balance(transit_acct.id)

      # Mark returned — must clear payout_transit back to 0 and restore merchant_payable
      {:ok, returned} = Payouts.mark_returned(payout, "account_closed")
      assert returned.state == "returned"
      assert {:ok, 0} = YagyeCore.Ledger.get_balance(transit_acct.id)
    end
  end
end
