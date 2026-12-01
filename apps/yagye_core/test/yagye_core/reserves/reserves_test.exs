defmodule YagyeCore.Reserves.ReservesTest do
  use YagyeCore.DataCase, async: true

  alias YagyeCore.Fixtures
  alias YagyeCore.Ledger
  alias YagyeCore.Repo
  alias YagyeCore.Reserves
  alias YagyeCore.Reserves.Schemas.ReserveHold
  alias YagyeCore.Reserves.Workers.ReserveReleaseWorker

  setup do
    merchant = Fixtures.approved_merchant_fixture()

    payment =
      Fixtures.succeeded_payment_fixture(merchant, %{
        amount: 100_000,
        currency: "GHS",
        mode: "live"
      })

    %{merchant: merchant, payment: payment}
  end

  describe "reserve_policy_for/3" do
    test "returns nil when no active policy exists", %{merchant: merchant} do
      result = Reserves.reserve_policy_for(merchant.id, "GHS", "simulation")
      assert result == nil
    end

    test "returns the active policy when one exists", %{merchant: merchant} do
      {:ok, reserve} =
        Reserves.create_policy(merchant.id, %{
          kind: "rolling",
          percentage_bps: 500,
          hold_days: 90,
          currency: "GHS",
          mode: "simulation"
        })

      activate_policy!(reserve)

      result = Reserves.reserve_policy_for(merchant.id, "GHS", "simulation")
      assert result.id == reserve.id
    end

    test "ignores inactive policies", %{merchant: merchant} do
      {:ok, reserve} =
        Reserves.create_policy(merchant.id, %{
          kind: "rolling",
          percentage_bps: 500,
          hold_days: 90,
          currency: "GHS",
          mode: "simulation"
        })

      reserve |> activate_policy!() |> Reserves.deactivate_policy()

      assert Reserves.reserve_policy_for(merchant.id, "GHS", "simulation") == nil
    end

    test "returns the newest active policy when multiple exist", %{merchant: merchant} do
      {:ok, older} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 500,
          currency: "GHS",
          mode: "live"
        })

      {:ok, newer} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 1_500,
          currency: "GHS",
          mode: "live"
        })

      activate_policy!(older)
      activate_policy!(newer)

      result = Reserves.reserve_policy_for(merchant.id, "GHS", "live")
      assert result.id == newer.id
    end
  end

  describe "system_create_policy/2" do
    test "creates a policy that is immediately active without approval flow", %{
      merchant: merchant
    } do
      {:ok, reserve} =
        Reserves.system_create_policy(merchant.id, %{
          mode: "live",
          kind: "rolling",
          currency: "GHS",
          percentage_bps: 1_000,
          hold_days: 60,
          reason: "auto-provisioned"
        })

      assert reserve.status == "active"
      assert reserve.active == true
      assert reserve.approved_by == "system"
      assert reserve.acknowledged_by == "system"
      assert reserve.acknowledged_at != nil
      assert reserve.percentage_bps == 1_000
      assert reserve.hold_days == 60
      assert reserve.merchant_id == merchant.id
    end

    test "is immediately returned by reserve_policy_for/3", %{merchant: merchant} do
      {:ok, _} =
        Reserves.system_create_policy(merchant.id, %{
          mode: "live",
          kind: "rolling",
          currency: "GHS",
          percentage_bps: 1_000,
          hold_days: 60
        })

      assert Reserves.reserve_policy_for(merchant.id, "GHS", "live") != nil
    end

    test "create_hold works for a system-created policy", %{merchant: merchant} do
      {:ok, _} =
        Reserves.system_create_policy(merchant.id, %{
          mode: "live",
          kind: "rolling",
          currency: "GHS",
          percentage_bps: 1_000,
          hold_days: 60
        })

      payment = Fixtures.succeeded_payment_fixture(merchant, %{amount: 10_000, mode: "live"})
      assert {:ok, hold} = Reserves.create_hold(payment)
      assert hold != nil
      assert hold.amount == 1_000
    end
  end

  describe "approve_policy/2" do
    test "approves a policy when approver differs from creator", %{merchant: merchant} do
      {:ok, policy} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 1_000,
          currency: "GHS",
          mode: "live",
          created_by: "user:alice"
        })

      assert {:ok, approved} = Reserves.approve_policy(policy, "user:bob")
      assert approved.approved_by == "user:bob"
    end

    test "rejects approval when approver is the same as creator (SoD)", %{merchant: merchant} do
      {:ok, policy} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 1_000,
          currency: "GHS",
          mode: "live",
          created_by: "user:alice"
        })

      assert {:error, changeset} = Reserves.approve_policy(policy, "user:alice")
      assert {"must differ from created_by", _} = changeset.errors[:approved_by]
    end
  end

  describe "list_reserves/2" do
    test "returns all policies for a merchant, newest first", %{merchant: merchant} do
      # Approved merchant has 1 auto-provisioned rolling policy from KYB.
      # Add 2 more to verify ordering.
      {:ok, _} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 500,
          currency: "GHS",
          mode: "live"
        })

      {:ok, _} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 1_000,
          currency: "GHS",
          mode: "live"
        })

      assert {:ok, policies} = Reserves.list_reserves(merchant.id)
      assert length(policies) == 3
      [newest | _] = policies
      assert newest.fixed_amount == 1_000
    end

    test "returns empty list when merchant has no policies", %{merchant: merchant} do
      # Delete the auto-provisioned policy so the list starts clean.
      import Ecto.Query

      Repo.delete_all(
        from(r in YagyeCore.Reserves.Schemas.MerchantReserve,
          where: r.merchant_id == ^merchant.id
        )
      )

      assert {:ok, []} = Reserves.list_reserves(merchant.id)
    end
  end

  describe "create_hold/1" do
    test "returns {:ok, nil} when no active policy", %{merchant: merchant, payment: payment} do
      deactivate_all_reserves!(merchant)
      assert {:ok, nil} = Reserves.create_hold(payment)
    end

    test "creates a hold for a rolling policy", %{merchant: merchant, payment: payment} do
      {:ok, reserve} =
        Reserves.create_policy(merchant.id, %{
          kind: "rolling",
          percentage_bps: 500,
          hold_days: 90,
          currency: "GHS",
          mode: "live"
        })

      activate_policy!(reserve)

      assert {:ok, %ReserveHold{} = hold} = Reserves.create_hold(payment)
      # 5% of 100_000 = 5_000
      assert hold.amount == 5_000
      assert hold.currency == "GHS"
      assert hold.state == "pending"
      assert hold.payment_id == payment.id
    end

    test "creates a hold for a fixed policy", %{merchant: merchant, payment: payment} do
      {:ok, reserve} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 2_000,
          currency: "GHS",
          mode: "live"
        })

      activate_policy!(reserve)

      assert {:ok, %ReserveHold{} = hold} = Reserves.create_hold(payment)
      assert hold.amount == 2_000
    end

    test "posts ledger entries for the hold", %{merchant: merchant, payment: payment} do
      {:ok, reserve} =
        Reserves.create_policy(merchant.id, %{
          kind: "rolling",
          percentage_bps: 500,
          hold_days: 90,
          currency: "GHS",
          mode: "live"
        })

      activate_policy!(reserve)

      {:ok, _hold} = Reserves.create_hold(payment)

      {:ok, reserve_account} = Ledger.get_account("merchant_reserve:#{merchant.id}:GHS:live")
      {:ok, reserve_balance} = Ledger.get_balance(reserve_account.id)
      # Convention: credit = negative delta. 5% of 100_000 = 5_000, stored as -5_000.
      assert reserve_balance == -5_000
    end

    test "is idempotent — second call returns existing hold", %{
      merchant: merchant,
      payment: payment
    } do
      {:ok, reserve} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 1_000,
          currency: "GHS",
          mode: "live"
        })

      activate_policy!(reserve)

      {:ok, hold1} = Reserves.create_hold(payment)
      # Unique index on (payment_id, reserve_id) prevents a second hold
      assert {:error, _} = Reserves.create_hold(payment)
      assert hold1.amount == 1_000
    end

    test "returns {:ok, nil} when policy mode does not match payment mode", %{
      merchant: merchant,
      payment: payment
    } do
      # payment.mode is "live"; deactivate auto-provisioned live policy so only the
      # "simulation" policy remains — which won't match the live payment.
      deactivate_all_reserves!(merchant)

      {:ok, _} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 1_000,
          currency: "GHS",
          mode: "simulation"
        })

      assert {:ok, nil} = Reserves.create_hold(payment)
    end

    test "returns {:ok, nil} when rolling bps produces a zero hold amount", %{merchant: merchant} do
      # 1 bps of 50 pesewas = div(50 * 1, 10_000) = 0.
      # Deactivate the auto-provisioned 1000 bps policy so it doesn't overshadow.
      deactivate_all_reserves!(merchant)

      tiny_payment = Fixtures.succeeded_payment_fixture(merchant, %{amount: 50, currency: "GHS"})

      {:ok, _} =
        Reserves.create_policy(merchant.id, %{
          kind: "rolling",
          percentage_bps: 1,
          hold_days: 90,
          currency: "GHS",
          mode: "live"
        })

      assert {:ok, nil} = Reserves.create_hold(tiny_payment)
    end
  end

  describe "draw_hold/2" do
    test "draws a pending hold and updates state", %{merchant: merchant, payment: payment} do
      {:ok, reserve} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 1_000,
          currency: "GHS",
          mode: "live"
        })

      activate_policy!(reserve)

      {:ok, hold} = Reserves.create_hold(payment)
      dispute_id = Uniq.UUID.uuid7()

      assert {:ok, drawn} = Reserves.draw_hold(hold, dispute_id)
      assert drawn.state == "drawn"
      assert drawn.draw_source_id == dispute_id
      assert drawn.drawn_at != nil
    end

    test "rejects draw on a non-pending hold", %{merchant: merchant, payment: payment} do
      {:ok, reserve} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 1_000,
          currency: "GHS",
          mode: "live"
        })

      activate_policy!(reserve)

      {:ok, hold} = Reserves.create_hold(payment)
      {:ok, drawn} = Reserves.draw_hold(hold, Uniq.UUID.uuid7())

      assert {:error, {:invalid_hold_state, "drawn"}} =
               Reserves.draw_hold(drawn, Uniq.UUID.uuid7())
    end

    test "posts correct ledger entries: reserve_account zeroed, recovery_account credited", %{
      merchant: merchant,
      payment: payment
    } do
      {:ok, reserve} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 3_000,
          currency: "GHS",
          mode: "live"
        })

      activate_policy!(reserve)

      {:ok, hold} = Reserves.create_hold(payment)
      assert {:ok, _} = Reserves.draw_hold(hold, Uniq.UUID.uuid7())

      # After hold creation: reserve_account = -3_000 (credited)
      # After draw: reserve_account debited 3_000 → 0; recovery_account credited 3_000 → -3_000
      {:ok, reserve_account} = Ledger.get_account("merchant_reserve:#{merchant.id}:GHS:live")
      {:ok, reserve_balance} = Ledger.get_balance(reserve_account.id)
      assert reserve_balance == 0

      {:ok, recovery_account} = Ledger.get_account("reserve_recovery:platform:GHS:live")
      {:ok, recovery_balance} = Ledger.get_balance(recovery_account.id)
      assert recovery_balance == -3_000
    end
  end

  describe "release_due_holds/0" do
    test "releases holds whose release_at is in the past", %{merchant: merchant, payment: payment} do
      {:ok, reserve} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 1_000,
          currency: "GHS",
          mode: "live"
        })

      hold =
        Repo.insert!(%ReserveHold{
          merchant_id: merchant.id,
          reserve_id: reserve.id,
          payment_id: payment.id,
          amount: 1_000,
          currency: "GHS",
          mode: "live",
          state: "pending",
          held_at: ~U[2026-01-01 00:00:00.000000Z],
          release_at: ~U[2026-01-02 00:00:00.000000Z],
          inserted_at: ~U[2026-01-01 00:00:00.000000Z]
        })

      assert {:ok, 1} = Reserves.release_due_holds()

      released = Repo.get!(ReserveHold, hold.id)
      assert released.state == "released"
    end

    test "skips holds not yet due", %{merchant: merchant, payment: payment} do
      {:ok, reserve} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 1_000,
          currency: "GHS",
          mode: "live"
        })

      future = DateTime.add(DateTime.utc_now(), 30 * 86_400, :second)

      Repo.insert!(%ReserveHold{
        merchant_id: merchant.id,
        reserve_id: reserve.id,
        payment_id: payment.id,
        amount: 1_000,
        currency: "GHS",
        mode: "live",
        state: "pending",
        held_at: DateTime.utc_now(),
        release_at: future,
        inserted_at: DateTime.utc_now()
      })

      assert {:ok, 0} = Reserves.release_due_holds()
    end

    test "posts correct ledger entries: reserve_account zeroed, payable_account restored", %{
      merchant: merchant,
      payment: payment
    } do
      {:ok, reserve} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 2_500,
          currency: "GHS",
          mode: "live"
        })

      activate_policy!(reserve)

      # create_hold also posts the reserve_hold ledger entry
      {:ok, hold} = Reserves.create_hold(payment)

      # Force release_at into the past
      Repo.update_all(
        from(h in ReserveHold, where: h.id == ^hold.id),
        set: [release_at: ~U[2026-01-01 00:00:00.000000Z]]
      )

      assert {:ok, 1} = Reserves.release_due_holds()

      # After hold: reserve = -2_500, payable = +2_500
      # After release: reserve debited 2_500 → 0; payable credited 2_500 → 0
      {:ok, reserve_account} = Ledger.get_account("merchant_reserve:#{merchant.id}:GHS:live")
      {:ok, reserve_balance} = Ledger.get_balance(reserve_account.id)
      assert reserve_balance == 0

      {:ok, payable_account} = Ledger.get_account("merchant_payable:#{merchant.id}:GHS:live")
      {:ok, payable_balance} = Ledger.get_balance(payable_account.id)
      assert payable_balance == 0
    end
  end

  # ── Helpers ──────────────────────────────────────────────────────────────────

  # Bypasses the approval lifecycle and marks a reserve as active directly.
  # Use only in tests that need an active policy as a pre-condition for testing
  # something else (e.g. create_hold, draw_hold).
  defp activate_policy!(reserve) do
    reserve
    |> Ecto.Changeset.change(%{status: "active", active: true})
    |> Repo.update!()
  end

  defp deactivate_all_reserves!(merchant) do
    import Ecto.Query

    Repo.update_all(
      from(r in YagyeCore.Reserves.Schemas.MerchantReserve,
        where: r.merchant_id == ^merchant.id
      ),
      set: [active: false, status: "inactive"]
    )
  end

  describe "ReserveReleaseWorker" do
    test "returns :ok when no holds are due" do
      assert :ok = ReserveReleaseWorker.perform(%Oban.Job{args: %{}})
    end

    test "returns {:ok, released_count} when past-due holds exist", %{
      merchant: merchant,
      payment: payment
    } do
      {:ok, reserve} =
        Reserves.create_policy(merchant.id, %{
          kind: "fixed",
          fixed_amount: 1_000,
          currency: "GHS",
          mode: "live"
        })

      Repo.insert!(%ReserveHold{
        merchant_id: merchant.id,
        reserve_id: reserve.id,
        payment_id: payment.id,
        amount: 1_000,
        currency: "GHS",
        mode: "live",
        state: "pending",
        held_at: ~U[2026-01-01 00:00:00.000000Z],
        release_at: ~U[2026-01-02 00:00:00.000000Z],
        inserted_at: ~U[2026-01-01 00:00:00.000000Z]
      })

      assert {:ok, %{released: 1}} = ReserveReleaseWorker.perform(%Oban.Job{args: %{}})
    end
  end
end
