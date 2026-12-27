# Bootstrap seed — safe to re-run. Skips any record that already exists.
# Keys are printed once at creation time and cannot be retrieved again.
#
# Usage:
#   mix ecto.setup                  (migrations + seeds)
#   mix run priv/repo/seeds.exs     (seeds only, after migrations)

alias YagyeCore.Merchants
alias YagyeCore.Merchants.Schemas.{Merchant, MerchantApplication, MerchantMode}
alias YagyeCore.Providers.Schemas.{Provider, ProviderCredential, MerchantProviderConnection}
alias YagyeCore.Shared.Vault
alias YagyeCore.Customers
alias YagyeCore.Invoices
alias YagyeCore.Payouts
alias YagyeCore.Repo
import Ecto.Query, only: [from: 2]

IO.puts("\n=== Yagye bootstrap ===\n")

# ── 1. Simulator provider ──────────────────────────────────────────────────────

case Repo.get_by(Provider, code: "simulator") do
  %Provider{} = p ->
    IO.puts("Simulator provider    : already exists (#{p.id})")

  nil ->
    {:ok, p} =
      %Provider{}
      |> Provider.changeset(%{
        code: "simulator",
        display_name: "Gateway Simulator",
        adapter_module: "YagyeCore.Payments.Adapters.SimulatorAdapter",
        active: true
      })
      |> Repo.insert()

    IO.puts("Simulator provider    : created (#{p.id})")
end

# ── 2. Simulator platform credential ──────────────────────────────────────────

simulator = Repo.get_by!(Provider, code: "simulator")

case Repo.get_by(ProviderCredential, provider_id: simulator.id, mode: "simulation") do
  %ProviderCredential{} = c ->
    IO.puts("Simulator credential  : already exists (#{c.id})")

  nil ->
    payload =
      Vault.encrypt_map(%{
        "api_key" => "sim_dev_key",
        "webhook_secret" => "sim_webhook_secret_dev"
      })

    {:ok, c} =
      %ProviderCredential{}
      |> ProviderCredential.changeset(%{
        provider_id: simulator.id,
        merchant_id: nil,
        mode: "simulation",
        base_url: "http://yagye_simulator:4001",
        encrypted_payload: payload,
        active: true
      })
      |> Repo.insert()

    IO.puts("Simulator credential  : created (#{c.id})")
end

# ── 4. Admin merchant (live mode, platform ops) ────────────────────────────────

case Repo.get_by(Merchant, legal_name: "Yagye Admin") do
  %Merchant{} = m ->
    IO.puts("Admin merchant        : already exists (#{m.public_id})")
    IO.puts("                        Cannot reprint key — issue a new one via the API.")

  nil ->
    {:ok, {m, _}} =
      Merchants.create_merchant(%{
        legal_name: "Yagye Admin",
        trading_name: "Yagye",
        country: "GB",
        default_currency: "GBP"
      })

    # Fast-track through KYB state machine — seeds bypass the self-serve steps
    m = Repo.update!(Ecto.Changeset.change(m, onboarding_state: "under_review"))
    {:ok, {m, _}} = Merchants.approve(m.public_id, "seed:ops")

    {:ok, {key, raw_key, _}} =
      Merchants.issue_api_key(m.public_id, %{
        kind: "secret",
        mode: "simulation",
        scopes: ["*"],
        created_by: m.id
      })

    IO.puts("Admin merchant        : created (#{m.public_id})")
    IO.puts("Issued admin key      : #{key.public_id}")

    IO.puts("""

    ┌──────────────────────────────────────────────────────────────┐
    │  ADMIN API KEY — store this now, it will never appear again  │
    ├──────────────────────────────────────────────────────────────┤
    │  Merchant : #{String.pad_trailing(m.public_id, 48)}│
    │  Key      : #{String.pad_trailing(raw_key, 48)}│
    └──────────────────────────────────────────────────────────────┘
    """)
end

# ── 7. External PSP providers ─────────────────────────────────────────────────
# External PSPs are used in two distinct ways:
#
#   A. PLATFORM-LEVEL (Model A — Yagye is the PSP)
#      Yagye holds its own account with the external PSP (provider_credentials.merchant_id = nil).
#      Money flows: Customer → PSP → Yagye's settlement account → Yagye distributes to merchant.
#      Yagye is responsible for settlement. Fee kind = "psp_margin".
#
#      How to add: store credentials with merchant_id: nil via the ops portal, Seeds, or
#      Secrets Manager. Update routing_rules so these providers have priority.
#
#   B. MERCHANT-LEVEL (Model B — merchant brings their own PSP)
#      An enterprise merchant connects their own Stripe/Paystack/Flutterwave account
#      (provider_credentials.merchant_id = that merchant's ID).
#      Money flows: Customer → Merchant's PSP → Merchant's bank (Yagye not in money flow).
#      Yagye charges orchestration_fee only; no settlement entry in the ledger.
#
# credential_source on payment_attempts captures which path was taken at dispatch time:
#   "platform"  → provider_credentials.merchant_id IS NULL
#   "merchant"  → provider_credentials.merchant_id IS NOT NULL
#
# TRANSITION PATH (future, no code changes needed):
# When Yagye acquires a direct bank acquiring relationship, add a new provider
# with kind: "direct_acquirer", store platform-level credentials, raise its routing
# priority above Paystack/Stripe, and the system automatically shifts card volume.
#
# Provider records are seeded below; platform-level credentials are NOT seeded here
# because they contain real API keys that belong in Secrets Manager (live) or the
# ops portal credential form (sandbox). Merchant-level credentials are always entered
# by the merchant themselves via the portal.

[
  %{
    code: "flutterwave",
    display_name: "Flutterwave",
    adapter_module: "YagyeCore.Payments.Adapters.FlutterwaveAdapter",
    kind: "external_psp",
    capabilities: %{"mobile_money_gh" => true, "card" => true, "settlement_currencies" => ["GHS"]}
  },
  %{
    code: "paystack",
    display_name: "Paystack",
    adapter_module: "YagyeCore.Payments.Adapters.PaystackAdapter",
    kind: "external_psp",
    capabilities: %{"mobile_money_gh" => true, "card" => true, "settlement_currencies" => ["GHS"]}
  },
  %{
    code: "stripe",
    display_name: "Stripe",
    adapter_module: "YagyeCore.Payments.Adapters.StripeAdapter",
    kind: "external_psp",
    capabilities: %{
      "mobile_money_gh" => false,
      "card" => true,
      "settlement_currencies" => ["USD"]
    }
  },
  %{
    code: "cybersource",
    display_name: "CyberSource",
    adapter_module: "YagyeCore.Payments.Adapters.CyberSourceAdapter",
    kind: "external_psp",
    capabilities: %{
      "mobile_money_gh" => false,
      "card" => true,
      "settlement_currencies" => ["USD", "GHS"]
    }
  }
]
|> Enum.each(fn attrs ->
  p = Repo.get_by(Provider, code: attrs.code) || %Provider{}
  {:ok, p} = p |> Provider.changeset(attrs) |> Repo.insert_or_update()
  IO.puts("#{String.pad_trailing(attrs.display_name, 22)}: upserted (#{p.id})")
end)

# ── 6b. MTN MoMo native-rail provider + sandbox credentials ───────────────────
# MTN is Yagye's primary direct rail. Yagye holds the MTN Collections API
# credentials at the platform level (merchant_id: nil), unlike external PSPs
# where each merchant brings their own API keys.
#
# Sandbox credentials come from momodeveloper.mtn.com (free, no approval):
#   1. Subscribe to "Collections" product → copy Subscription Key
#   2. POST /v1_0/apiuser  (X-Reference-Id: <new-uuid>, body: {"providerCallbackHost": "..."})
#   3. POST /v1_0/apiuser/<uuid>/apikey  → copy api_key
#   4. Replace the placeholder values below before running seeds in your environment.

mtn_provider =
  case Repo.get_by(Provider, code: "mtn_momo_gh") do
    %Provider{} = p ->
      IO.puts("MTN MoMo provider     : already exists (#{p.id})")
      p

    nil ->
      {:ok, p} =
        %Provider{}
        |> Provider.changeset(%{
          code: "mtn_momo_gh",
          display_name: "MTN Mobile Money",
          adapter_module: "YagyeCore.Payments.Adapters.MTNMomoAdapter",
          kind: "native_rail",
          active: true,
          capabilities: %{"mobile_money_gh" => true}
        })
        |> Repo.insert()

      IO.puts("MTN MoMo provider     : created (#{p.id})")
      p
  end

# Sandbox credential (mode: "sandbox") — stored in Secrets Manager, not encrypted in DB.
# The DB row holds only a pointer (secret_name); yagye.secrets.setup populates the secret.
# NOTE: "simulation" mode is exclusively for the simulator app.
# "sandbox" = MTN sandbox API; "live" = MTN production API (set at go-live).
mtn_sandbox_secret_name = "yagye/dev/providers/mtn_momo_gh/sandbox"

case Repo.get_by(ProviderCredential, provider_id: mtn_provider.id, mode: "sandbox") do
  %ProviderCredential{} = c ->
    IO.puts("MTN sandbox credential: already exists (#{c.id})")

  nil ->
    {:ok, c} =
      %ProviderCredential{}
      |> ProviderCredential.changeset(%{
        provider_id: mtn_provider.id,
        merchant_id: nil,
        mode: "sandbox",
        base_url: "https://sandbox.momodeveloper.mtn.com",
        secret_name: mtn_sandbox_secret_name,
        active: true
      })
      |> Repo.insert()

    IO.puts("MTN sandbox credential: created (#{c.id}) → SM: #{mtn_sandbox_secret_name}")
end

# Simulation credential for MTN MoMo — points to the MTN account in the simulator.
# The api_key must match the simulator seed (acct_mtn_momo_gh → sim_mtn_key).
case Repo.one(
       from(c in ProviderCredential,
         where:
           c.provider_id == ^mtn_provider.id and c.mode == "simulation" and is_nil(c.merchant_id)
       )
     ) do
  %ProviderCredential{} = c ->
    IO.puts("MTN sim credential    : already exists (#{c.id})")

  nil ->
    payload =
      Vault.encrypt_map(%{
        "api_key" => "sim_mtn_key",
        "webhook_secret" => "sim_webhook_secret_dev"
      })

    {:ok, c} =
      %ProviderCredential{}
      |> ProviderCredential.changeset(%{
        provider_id: mtn_provider.id,
        merchant_id: nil,
        mode: "simulation",
        base_url: "http://yagye_simulator:4001",
        encrypted_payload: payload,
        active: true
      })
      |> Repo.insert()

    IO.puts("MTN sim credential    : created (#{c.id}) → key=sim_mtn_key")
end

# ── 6b-iii. Telecel Cash native-rail provider ────────────────────────────────
# Telecel (formerly Vodafone Ghana) direct rail. Adapter TBD at P-Telecel.
# Active now so simulation routing resolves correctly.

telecel_provider =
  case Repo.get_by(Provider, code: "telecel_cash_gh") do
    %Provider{} = p ->
      IO.puts("Telecel provider      : already exists (#{p.id})")
      p

    nil ->
      {:ok, p} =
        %Provider{}
        |> Provider.changeset(%{
          code: "telecel_cash_gh",
          display_name: "Telecel Cash",
          adapter_module: "YagyeCore.Payments.Adapters.SimulatorAdapter",
          kind: "native_rail",
          active: true,
          capabilities: %{"mobile_money_gh" => true}
        })
        |> Repo.insert()

      IO.puts("Telecel provider      : created (#{p.id})")
      p
  end

case Repo.one(
       from(c in ProviderCredential,
         where:
           c.provider_id == ^telecel_provider.id and c.mode == "simulation" and
             is_nil(c.merchant_id)
       )
     ) do
  %ProviderCredential{} = c ->
    IO.puts("Telecel sim credential: already exists (#{c.id})")

  nil ->
    payload =
      Vault.encrypt_map(%{
        "api_key" => "sim_telecel_key",
        "webhook_secret" => "sim_webhook_secret_dev"
      })

    {:ok, c} =
      %ProviderCredential{}
      |> ProviderCredential.changeset(%{
        provider_id: telecel_provider.id,
        merchant_id: nil,
        mode: "simulation",
        base_url: "http://yagye_simulator:4001",
        encrypted_payload: payload,
        active: true
      })
      |> Repo.insert()

    IO.puts("Telecel sim credential: created (#{c.id}) → key=sim_telecel_key")
end

# ── 6b-iv. AirtelTigo Money native-rail provider ─────────────────────────────
# AirtelTigo direct rail. Adapter TBD at P-AirtelTigo.
# Active now so simulation routing resolves correctly.

airteltigo_provider =
  case Repo.get_by(Provider, code: "airteltigo_money_gh") do
    %Provider{} = p ->
      IO.puts("AirtelTigo provider   : already exists (#{p.id})")
      p

    nil ->
      {:ok, p} =
        %Provider{}
        |> Provider.changeset(%{
          code: "airteltigo_money_gh",
          display_name: "AirtelTigo Money",
          adapter_module: "YagyeCore.Payments.Adapters.SimulatorAdapter",
          kind: "native_rail",
          active: true,
          capabilities: %{"mobile_money_gh" => true}
        })
        |> Repo.insert()

      IO.puts("AirtelTigo provider   : created (#{p.id})")
      p
  end

case Repo.one(
       from(c in ProviderCredential,
         where:
           c.provider_id == ^airteltigo_provider.id and c.mode == "simulation" and
             is_nil(c.merchant_id)
       )
     ) do
  %ProviderCredential{} = c ->
    IO.puts("AirtelTigo sim cred   : already exists (#{c.id})")

  nil ->
    payload =
      Vault.encrypt_map(%{
        "api_key" => "sim_airteltigo_key",
        "webhook_secret" => "sim_webhook_secret_dev"
      })

    {:ok, c} =
      %ProviderCredential{}
      |> ProviderCredential.changeset(%{
        provider_id: airteltigo_provider.id,
        merchant_id: nil,
        mode: "simulation",
        base_url: "http://yagye_simulator:4001",
        encrypted_payload: payload,
        active: true
      })
      |> Repo.insert()

    IO.puts("AirtelTigo sim cred   : created (#{c.id}) → key=sim_airteltigo_key")
end

# ── 6b-ii. Paystack platform credential (for bank account disbursements) ────────
# Paystack is used as the bank transfer rail for settlement disbursements when
# a merchant has configured a bank account (not mobile money) as settlement target.
# Yagye holds the platform-level Paystack key (merchant_id: nil), allowing
# BankDispatchWorker and PayoutSagaWorker to disburse to any GH bank account.
#
# Sandbox credentials: create at dashboard.paystack.com → Settings → API Keys.
# Replace the secret_name pointer; the actual key lives in Secrets Manager.
# For local dev: set PAYSTACK_SANDBOX_SK=sk_test_... in your environment and
# run `mix yagye.secrets.setup` to push it to Floci/Localstack.

paystack_provider = Repo.get_by!(Provider, code: "paystack")

paystack_sandbox_secret_name = "yagye/dev/providers/paystack/sandbox"

case Repo.one(
       from(c in ProviderCredential,
         where:
           c.provider_id == ^paystack_provider.id and c.mode == "sandbox" and
             is_nil(c.merchant_id)
       )
     ) do
  %ProviderCredential{} = c ->
    IO.puts("Paystack platform cred: already exists (#{c.id})")

  nil ->
    {:ok, c} =
      %ProviderCredential{}
      |> ProviderCredential.changeset(%{
        provider_id: paystack_provider.id,
        merchant_id: nil,
        mode: "sandbox",
        base_url: "https://api.paystack.co",
        secret_name: paystack_sandbox_secret_name,
        active: true
      })
      |> Repo.insert()

    IO.puts("Paystack platform cred: created (#{c.id}) → SM: #{paystack_sandbox_secret_name}")
end

# ── 6c. Platform routing rules — native rail (MTN MoMo) ───────────────────────
# Platform-scope rules apply to ALL merchants. These are the baseline routing
# rules that direct mobile_money payments to the MTN native rail.
# Merchant-scope rules (from the routing graph editor) take priority over these.
#
# Two rules: one for sandbox mode (MTN sandbox), one for live mode (MTN production).
# A rule with no conditions is an unconditional catch-all for that mode.

alias YagyeCore.Routing.Schemas.{RoutingRule, RoutingRuleAction, RoutingRuleCondition}

# Priority 9999 ensures these rules are always last — ops-published rules from
# the routing graph editor start at priority 0 and are checked first. If any
# ops rule matches, the seed rule is never reached. If no ops rule matches,
# the seed catches the payment as a last resort.
# routing_configuration_id is intentionally nil — these rules survive
# publish_configuration's deactivation sweep (which only clears rules with a
# non-nil routing_configuration_id).
[{"sandbox", 9999}, {"live", 9999}]
|> Enum.each(fn {mode, priority} ->
  existing =
    Repo.get_by(RoutingRule,
      scope: "platform",
      mode: mode,
      priority: priority,
      active: true
    )

  case existing do
    %RoutingRule{} = r ->
      IO.puts(
        "Platform routing rule  : already exists (#{mode} priority=#{priority}, id=#{r.id})"
      )

    nil ->
      {:ok, rule} =
        %RoutingRule{}
        |> RoutingRule.changeset(%{
          scope: "platform",
          mode: mode,
          name: "default_mtn_momo_#{mode}",
          priority: priority,
          active: true
        })
        |> Repo.insert()

      {:ok, _action} =
        %RoutingRuleAction{}
        |> RoutingRuleAction.changeset(%{
          rule_id: rule.id,
          provider_id: mtn_provider.id,
          priority: 0
        })
        |> Repo.insert()

      IO.puts("Platform routing rule  : created (#{mode} priority=#{priority}, id=#{rule.id})")
  end
end)

# ── 6d. Platform routing rules — CyberSource card ─────────────────────────────
# Platform-scope card rule: routes method=card payments to CyberSource.
# Priority 100 — fires before the MTN catch-all (9999) but after any ops-published
# merchant routing rules (priority 0). routing_configuration_id intentionally nil.

cybersource_provider = Repo.get_by(Provider, code: "cybersource")

if cybersource_provider do
  [{"sandbox", 100}, {"live", 100}]
  |> Enum.each(fn {mode, priority} ->
    existing =
      Repo.one(
        from(r in RoutingRule,
          where:
            r.scope == "platform" and r.mode == ^mode and r.priority == ^priority and
              r.active == true and r.name == ^"default_cybersource_card_#{mode}"
        )
      )

    case existing do
      %RoutingRule{} = r ->
        IO.puts(
          "Card routing rule      : already exists (#{mode} priority=#{priority}, id=#{r.id})"
        )

      nil ->
        {:ok, rule} =
          %RoutingRule{}
          |> RoutingRule.changeset(%{
            scope: "platform",
            mode: mode,
            name: "default_cybersource_card_#{mode}",
            priority: priority,
            active: true
          })
          |> Repo.insert()

        {:ok, _cond} =
          %RoutingRuleCondition{}
          |> RoutingRuleCondition.changeset(%{
            rule_id: rule.id,
            field: "method",
            operator: "eq",
            value: %{"v" => "card"},
            position: 0
          })
          |> Repo.insert()

        {:ok, _action} =
          %RoutingRuleAction{}
          |> RoutingRuleAction.changeset(%{
            rule_id: rule.id,
            provider_id: cybersource_provider.id,
            priority: 0
          })
          |> Repo.insert()

        IO.puts("Card routing rule      : created (#{mode} priority=#{priority}, id=#{rule.id})")
    end
  end)
else
  IO.puts("Card routing rule      : skipped (cybersource provider not found)")
end

IO.puts("=== Done ===\n")
