defmodule YagyeCore.Settlement.Workers.BankDispatchWorkerTest do
  use YagyeCore.DataCase, async: true

  alias YagyeCore.Fixtures
  alias YagyeCore.Ledger
  alias YagyeCore.Ledger.Schemas.Entry
  alias YagyeCore.Payments.Schemas.{Payment, PaymentAttempt}
  alias YagyeCore.Payouts.Schemas.PayoutDestination
  alias YagyeCore.Repo
  alias YagyeCore.Settlement
  alias YagyeCore.Settlement.Schemas.SettlementBatch
  alias YagyeCore.Settlement.Workers.BankDispatchWorker
  alias YagyeCore.Settlement.Workers.SettlementProcessorWorker

  # ── Helpers ───────────────────────────────────────────────────────────────────

  # Creates a payment attempt via the given provider and a pending settlement batch.
  defp batch_with_payment(merchant, provider) do
    payment = Fixtures.payment_fixture(merchant, %{currency: "GHS"})

    Repo.insert!(
      PaymentAttempt.changeset(%PaymentAttempt{}, %{
        payment_id: payment.id,
        provider_id: provider.id,
        attempt_number: 1,
        state: "succeeded",
        provider_reference: "chg_#{System.unique_integer([:positive])}",
        idempotency_token: Uniq.UUID.uuid7()
      })
    )

    {:ok, payment} = payment |> Payment.transition_changeset("succeeded") |> Repo.update()
    {:ok, batch} = Settlement.create_batch(merchant.id, provider.id, "GHS", "simulation")
    {Repo.reload!(batch), payment}
  end

  # Runs SettlementProcessorWorker on a pending batch, returning the settled batch.
  defp settled_batch(merchant, provider) do
    {batch, _} = batch_with_payment(merchant, provider)

    {:ok, settled} =
      SettlementProcessorWorker.perform(%Oban.Job{
        args: %{"settlement_batch_id" => batch.id}
      })

    Repo.reload!(settled)
  end

  # Builds period-based Oban.Job args from any batch belonging to the period.
  defp period_job(batch, opts) do
    %Oban.Job{
      args: %{
        "merchant_id" => Ecto.UUID.cast!(batch.merchant_id),
        "currency" => batch.currency,
        "mode" => batch.mode,
        "period_start" => DateTime.to_iso8601(batch.period_start),
        "period_end" => DateTime.to_iso8601(batch.period_end)
      },
      attempt: Keyword.get(opts, :attempt, 1),
      max_attempts: Keyword.get(opts, :max_attempts, 5)
    }
  end

  defp run_worker(batch, opts \\ []) do
    BankDispatchWorker.perform(period_job(batch, opts))
  end

  # Simulation dispatch ref is deterministic: always keyed on the FIRST batch by inserted_at.
  defp sim_ref(trigger_batch), do: "sim_disb_#{trigger_batch.id}"

  # Settles a batch and then forces its payment into disputed state, simulating a
  # post-settlement dispute that arrives before BankDispatchWorker fires.
  defp disputed_payment_in_settled_batch(merchant, provider) do
    {batch, payment} = batch_with_payment(merchant, provider)

    {:ok, settled} =
      SettlementProcessorWorker.perform(%Oban.Job{
        args: %{"settlement_batch_id" => batch.id}
      })

    Repo.update_all(
      from(p in Payment, where: p.id == ^payment.id),
      set: [state: "disputed"]
    )

    {Repo.reload!(settled), Repo.reload!(payment)}
  end

  # ── Single-provider dispatch ──────────────────────────────────────────────────

  describe "single-provider simulation dispatch" do
    setup do
      merchant = Fixtures.merchant_fixture()
      provider = Fixtures.simulator_provider_fixture()
      _cred = Fixtures.simulator_credential_fixture(provider)
      %{merchant: merchant, provider: provider}
    end

    test "stamps batch with bank_dispatch_ref and bank_dispatched_at", %{
      merchant: merchant,
      provider: provider
    } do
      batch = settled_batch(merchant, provider)

      assert :ok = run_worker(batch)

      updated = Repo.reload!(batch)
      assert updated.bank_dispatch_ref == sim_ref(batch)
      assert %DateTime{} = updated.bank_dispatched_at
    end

    test "posts batch_dispatched ledger entry", %{merchant: merchant, provider: provider} do
      batch = settled_batch(merchant, provider)

      run_worker(batch)

      entry =
        Repo.get_by(Entry,
          source_type: "settlement_batch",
          source_id: batch.id,
          entry_type: "batch_dispatched"
        )

      assert entry != nil
    end

    test "settlement_approved account closes to zero after dispatch", %{
      merchant: merchant,
      provider: provider
    } do
      batch = settled_batch(merchant, provider)

      run_worker(batch)

      {:ok, acct} =
        Ledger.get_account(
          "settlement_approved:#{batch.merchant_id}:#{batch.currency}:#{batch.mode}"
        )

      {:ok, balance} = Ledger.get_balance(acct.id)

      # batch_approved credits settlement_approved; batch_dispatched debits → net 0.
      assert balance == 0
    end
  end

  # ── Multi-provider period aggregation ─────────────────────────────────────────

  describe "multi-provider period aggregation" do
    setup do
      merchant = Fixtures.merchant_fixture()
      provider_a = Fixtures.simulator_provider_fixture()
      _cred_a = Fixtures.simulator_credential_fixture(provider_a)

      # A second provider (different code, same SimulatorAdapter so no HTTP stub needed).
      provider_b =
        Fixtures.provider_fixture(%{
          code: "simulator_b",
          adapter_module: "YagyeCore.Payments.Adapters.SimulatorAdapter",
          active: true
        })

      %{merchant: merchant, provider_a: provider_a, provider_b: provider_b}
    end

    test "stamps BOTH provider batches with the same dispatch ref", %{
      merchant: merchant,
      provider_a: provider_a,
      provider_b: provider_b
    } do
      batch_a = settled_batch(merchant, provider_a)
      batch_b = settled_batch(merchant, provider_b)

      # Both batches belong to the same period — one worker dispatches both.
      assert :ok = run_worker(batch_a)

      updated_a = Repo.reload!(batch_a)
      updated_b = Repo.reload!(batch_b)

      assert updated_a.bank_dispatch_ref != nil
      assert updated_a.bank_dispatch_ref == updated_b.bank_dispatch_ref
      assert %DateTime{} = updated_a.bank_dispatched_at
      assert %DateTime{} = updated_b.bank_dispatched_at
    end

    test "posts one ledger entry per batch", %{
      merchant: merchant,
      provider_a: provider_a,
      provider_b: provider_b
    } do
      batch_a = settled_batch(merchant, provider_a)
      batch_b = settled_batch(merchant, provider_b)

      run_worker(batch_a)

      entries =
        Repo.all(
          from e in Entry,
            where: e.source_type == "settlement_batch" and e.entry_type == "batch_dispatched"
        )

      dispatched_ids = Enum.map(entries, & &1.source_id)
      assert batch_a.id in dispatched_ids
      assert batch_b.id in dispatched_ids
    end

    test "ref is based on the earliest-inserted batch (trigger)", %{
      merchant: merchant,
      provider_a: provider_a,
      provider_b: provider_b
    } do
      # Insert provider_a batch first; it becomes the trigger.
      batch_a = settled_batch(merchant, provider_a)
      batch_b = settled_batch(merchant, provider_b)

      # run via batch_b's period args — same period
      run_worker(batch_b)

      updated_a = Repo.reload!(batch_a)
      updated_b = Repo.reload!(batch_b)

      # Ref is keyed on the trigger (first by inserted_at = batch_a).
      assert updated_a.bank_dispatch_ref == sim_ref(batch_a)
      assert updated_b.bank_dispatch_ref == sim_ref(batch_a)
    end

    test "settlement_approved account closes to zero across all batches", %{
      merchant: merchant,
      provider_a: provider_a,
      provider_b: provider_b
    } do
      batch_a = settled_batch(merchant, provider_a)
      _batch_b = settled_batch(merchant, provider_b)

      run_worker(batch_a)

      {:ok, acct} =
        Ledger.get_account(
          "settlement_approved:#{batch_a.merchant_id}:#{batch_a.currency}:#{batch_a.mode}"
        )

      {:ok, balance} = Ledger.get_balance(acct.id)

      assert balance == 0
    end
  end

  # ── Snooze: staggered provider settlement ─────────────────────────────────────

  describe "snooze while sibling batch is not yet settled" do
    setup do
      merchant = Fixtures.merchant_fixture()
      provider_a = Fixtures.simulator_provider_fixture()
      _cred_a = Fixtures.simulator_credential_fixture(provider_a)

      provider_b =
        Fixtures.provider_fixture(%{
          code: "simulator_b2",
          adapter_module: "YagyeCore.Payments.Adapters.SimulatorAdapter",
          active: true
        })

      %{merchant: merchant, provider_a: provider_a, provider_b: provider_b}
    end

    test "returns {:snooze, 60} when a sibling batch is still pending", %{
      merchant: merchant,
      provider_a: provider_a,
      provider_b: provider_b
    } do
      batch_a = settled_batch(merchant, provider_a)
      # batch_b exists in the period but is NOT settled yet (only created, not processed).
      {batch_b, _} = batch_with_payment(merchant, provider_b)
      assert batch_b.state == "pending"

      # batch_a is settled, batch_b is pending — not all ready.
      assert {:snooze, 60} = run_worker(batch_a)

      # batch_a must NOT have been dispatched.
      assert Repo.reload!(batch_a).bank_dispatch_ref == nil
    end

    test "dispatches once all sibling batches reach settled", %{
      merchant: merchant,
      provider_a: provider_a,
      provider_b: provider_b
    } do
      batch_a = settled_batch(merchant, provider_a)
      batch_b = settled_batch(merchant, provider_b)

      # Now both are settled — no snooze.
      assert :ok = run_worker(batch_a)
      assert Repo.reload!(batch_a).bank_dispatch_ref != nil
      assert Repo.reload!(batch_b).bank_dispatch_ref != nil
    end
  end

  # ── Idempotency ───────────────────────────────────────────────────────────────

  describe "idempotency" do
    setup do
      merchant = Fixtures.merchant_fixture()
      provider = Fixtures.simulator_provider_fixture()
      _cred = Fixtures.simulator_credential_fixture(provider)
      %{merchant: merchant, provider: provider}
    end

    test "does not re-dispatch if all batches already have a dispatch ref", %{
      merchant: merchant,
      provider: provider
    } do
      batch = settled_batch(merchant, provider)

      assert :ok = run_worker(batch)
      first_ref = Repo.reload!(batch).bank_dispatch_ref

      assert :ok = run_worker(batch)

      assert Repo.reload!(batch).bank_dispatch_ref == first_ref
    end

    test "stamps_remaining handles partial stampings idempotently", %{
      merchant: merchant,
      provider: provider
    } do
      batch = settled_batch(merchant, provider)

      # Simulate a partial stamp: set a ref on the batch directly without updating state.
      Repo.update_all(
        from(b in SettlementBatch, where: b.id == ^batch.id),
        set: [bank_dispatch_ref: "pre_existing_ref", bank_dispatched_at: DateTime.utc_now()]
      )

      # Running the worker again should exit via all_dispatched? → :ok, no duplicate ledger entries.
      assert :ok = run_worker(batch)
    end
  end

  # ── Approval gate ─────────────────────────────────────────────────────────────

  describe "approval gate" do
    setup do
      merchant = Fixtures.merchant_fixture()
      provider = Fixtures.simulator_provider_fixture()
      _cred = Fixtures.simulator_credential_fixture(provider)
      %{merchant: merchant, provider: provider}
    end

    test "enters awaiting_approval when aggregate net exceeds threshold", %{
      merchant: merchant,
      provider: provider
    } do
      {:ok, _} =
        Settlement.upsert_settlement_controls(merchant.id, %{
          approval_threshold: 1,
          approver_user_codes: ["ops_user"],
          updated_by: "test"
        })

      batch = settled_batch(merchant, provider)

      assert :ok = run_worker(batch)

      updated = Repo.reload!(batch)
      assert updated.state == "awaiting_approval"
      assert updated.bank_dispatch_ref == nil
    end

    test "dispatches after ops sets dispatch_approved_by", %{
      merchant: merchant,
      provider: provider
    } do
      {:ok, _} =
        Settlement.upsert_settlement_controls(merchant.id, %{
          approval_threshold: 1,
          approver_user_codes: ["ops_user"],
          updated_by: "test"
        })

      batch = settled_batch(merchant, provider)

      # First run → enters approval gate.
      assert :ok = run_worker(batch)
      assert Repo.reload!(batch).state == "awaiting_approval"

      # Ops approves.
      {:ok, _} = Settlement.approve_batch_dispatch(batch.id, "ops_user")

      # Second run (re-enqueued by approve_batch_dispatch) → clears gate, dispatches.
      assert :ok = run_worker(Repo.reload!(batch))

      updated = Repo.reload!(batch)
      assert updated.bank_dispatch_ref != nil
      assert updated.bank_dispatched_at != nil
    end
  end

  # ── provider_for_msisdn routing ───────────────────────────────────────────────

  describe "provider_for_msisdn: unknown prefix returns error" do
    # Uses live mode so the routing path is exercised (simulation bypasses provider_for_msisdn).
    # We DON'T need a real HTTP stub because the error is returned before any HTTP call is made.
    setup do
      merchant = Fixtures.merchant_fixture()
      # Use a live-mode provider for the settlement batch.
      provider =
        Fixtures.provider_fixture(%{
          code: "mtn_momo_gh",
          adapter_module: "YagyeCore.Payments.Adapters.SimulatorAdapter",
          active: true
        })

      # Insert a PayoutDestination with an MSISDN whose prefix is NOT in momo_network_config.
      {:ok, dest} =
        %PayoutDestination{}
        |> PayoutDestination.create_changeset(%{
          merchant_id: merchant.id,
          mode: "live",
          kind: "mobile_money",
          currency: "GHS",
          account_details: %{"msisdn" => "0990000001"},
          added_by: "test"
        })
        |> Repo.insert()

      Repo.update!(Ecto.Changeset.change(dest, verification_state: "verified", is_default: true))

      # Build a live-mode settled batch manually.
      payment = Fixtures.payment_fixture(merchant, %{currency: "GHS", mode: "live"})

      Repo.insert!(
        PaymentAttempt.changeset(%PaymentAttempt{}, %{
          payment_id: payment.id,
          provider_id: provider.id,
          attempt_number: 1,
          state: "succeeded",
          provider_reference: "chg_#{System.unique_integer([:positive])}",
          idempotency_token: Uniq.UUID.uuid7()
        })
      )

      {:ok, _payment} = payment |> Payment.transition_changeset("succeeded") |> Repo.update()
      {:ok, batch} = Settlement.create_batch(merchant.id, provider.id, "GHS", "live")

      {:ok, settled} =
        SettlementProcessorWorker.perform(%Oban.Job{
          args: %{"settlement_batch_id" => Repo.reload!(batch).id}
        })

      %{batch: Repo.reload!(settled)}
    end

    test "returns error when MSISDN prefix is not in momo_network_config", %{batch: batch} do
      result = run_worker(batch)
      assert {:error, {:unknown_msisdn_prefix, "099"}} = result
    end
  end

  # ── Post-settlement dispute hold ──────────────────────────────────────────────

  describe "post-settlement dispute hold" do
    setup do
      merchant = Fixtures.merchant_fixture()
      provider = Fixtures.simulator_provider_fixture()
      _cred = Fixtures.simulator_credential_fixture(provider)
      %{merchant: merchant, provider: provider}
    end

    test "snoozes when every payment in the batch became disputed after sweep", %{
      merchant: merchant,
      provider: provider
    } do
      {batch, _payment} = disputed_payment_in_settled_batch(merchant, provider)
      assert {:snooze, 300} = run_worker(batch)
    end

    test "snooze does not stamp a dispatch ref on the batch", %{
      merchant: merchant,
      provider: provider
    } do
      {batch, _payment} = disputed_payment_in_settled_batch(merchant, provider)
      run_worker(batch)
      assert Repo.reload!(batch).bank_dispatch_ref == nil
    end

    test "dispatches when only some payments are disputed (multi-provider period)", %{
      merchant: merchant,
      provider: provider
    } do
      provider_b =
        Fixtures.provider_fixture(%{
          code: "simulator_dispute_b",
          adapter_module: "YagyeCore.Payments.Adapters.SimulatorAdapter",
          active: true
        })

      {batch_a, _disputed} = disputed_payment_in_settled_batch(merchant, provider)
      batch_b = settled_batch(merchant, provider_b)

      # batch_b has an undisputed payment — dispatch_net > 0
      assert :ok = run_worker(batch_a)

      updated_a = Repo.reload!(batch_a)
      updated_b = Repo.reload!(batch_b)
      assert updated_a.bank_dispatch_ref != nil
      assert updated_b.bank_dispatch_ref != nil
    end
  end

  # ── SettlementProcessorWorker integration ─────────────────────────────────────

  describe "SettlementProcessorWorker integration" do
    test "enqueues a period-keyed BankDispatchWorker job when batch settles" do
      merchant = Fixtures.merchant_fixture()
      provider = Fixtures.simulator_provider_fixture()
      _cred = Fixtures.simulator_credential_fixture(provider)

      payment = Fixtures.payment_fixture(merchant, %{currency: "GHS"})

      Repo.insert!(
        PaymentAttempt.changeset(%PaymentAttempt{}, %{
          payment_id: payment.id,
          provider_id: provider.id,
          attempt_number: 1,
          state: "succeeded",
          provider_reference: "chg_#{System.unique_integer([:positive])}",
          idempotency_token: Uniq.UUID.uuid7()
        })
      )

      {:ok, _payment} = payment |> Payment.transition_changeset("succeeded") |> Repo.update()
      {:ok, batch} = Settlement.create_batch(merchant.id, provider.id, "GHS", "simulation")

      assert {:ok, _settled} =
               SettlementProcessorWorker.perform(%Oban.Job{
                 args: %{"settlement_batch_id" => batch.id}
               })

      batch = Repo.reload!(batch)

      job =
        Repo.one(
          from j in Oban.Job,
            where: j.worker == "YagyeCore.Settlement.Workers.BankDispatchWorker",
            where:
              fragment("(?)->>'merchant_id' = ?", j.args, ^Ecto.UUID.cast!(batch.merchant_id)),
            where: fragment("(?)->>'currency' = ?", j.args, ^batch.currency),
            where: fragment("(?)->>'mode' = ?", j.args, ^batch.mode)
        )

      assert job != nil
      assert job.queue == "settlement"
      # Must NOT use old batch_id key.
      refute Map.has_key?(job.args, "batch_id")
      assert Map.has_key?(job.args, "period_start")
      assert Map.has_key?(job.args, "period_end")
    end
  end
end
