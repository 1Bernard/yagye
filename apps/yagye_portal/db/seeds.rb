now = Time.current

# ── Roles ──────────────────────────────────────────────────────────────────────
# RBAC design note — two-track access control:
#
#   Track 1 (internal_staff? gate in policies): ops-exclusive actions that no merchant role
#   should ever have — verify payout destinations, resolve disputes, approve KYB, view bank
#   statements, manage routing rules, etc. These never need a permission row; any internal_staff
#   user passes. Equivalent to CanCan's `can :manage, :all` for ops-only features.
#
#   Track 2 (permitted?() gate in policies): actions shared between merchant and ops users,
#   e.g. view payments, view settlements. Both merchant roles and ops roles hold these
#   permissions explicitly in the grant matrix so access is auditable.
#
# When adding a new feature: ops-exclusive → gate on internal_staff? only (no seeds change).
# Both merchant and ops use it → add a permission, update grant matrix for all relevant roles.
ROLE_DEFS = [
  { key: "merchant_owner",     name: "Merchant Owner",       scope: "merchant", description: "Full access including payout account management, team, API keys, and dispute approval." },
  { key: "merchant_finance",   name: "Finance Manager",      scope: "merchant", description: "Payments, payouts, settlements, invoices and payment links. Can request early payouts." },
  { key: "merchant_developer", name: "Developer",            scope: "merchant", description: "API keys, webhooks, payment view, and allowlist management. No financial actions." },
  { key: "merchant_support",   name: "Support Agent",        scope: "merchant", description: "View payments with full customer details. Submit dispute evidence drafts." },
  { key: "ops_analyst",        name: "Ops Analyst",          scope: "internal", description: "Yagye ops read access — view payments, merchants, KYB, and settlements." },
  { key: "ops_manager",        name: "Ops Manager",          scope: "internal", description: "Full ops access including merchant approvals, suspensions, and platform finance." },
  { key: "compliance_analyst", name: "Compliance Analyst",   scope: "internal", description: "AML screening review, KYB document review, merchant profile read access." },
  { key: "compliance_manager", name: "Compliance Manager",   scope: "internal", description: "Full compliance access including hit dispositions and KYB approvals." }
].freeze

ROLE_DEFS.each do |attrs|
  Role.find_or_create_by!(key: attrs[:key]) do |r|
    r.name        = attrs[:name]
    r.scope       = attrs[:scope]
    r.description = attrs[:description]
    r.system_role = true
  end
end

# ── Permissions ────────────────────────────────────────────────────────────────
PERMISSION_DEFS = [
  # payments
  { key: "payments.view",             resource: "payments",        action: "view",             description: "View payment list and individual payment details." },
  { key: "payments.view_customer_pii", resource: "payments",        action: "view_customer_pii", description: "View unmasked customer MSISDN and email on payment records." },
  { key: "payments.refund",           resource: "payments",        action: "refund",            description: "Initiate a refund on a completed payment." },
  { key: "payments.export",           resource: "payments",        action: "export",            description: "Export payment data as CSV." },
  # disputes
  { key: "disputes.view",             resource: "disputes",        action: "view",              description: "View dispute list and individual dispute details." },
  { key: "disputes.submit_evidence",  resource: "disputes",        action: "submit_evidence",   description: "Prepare and save a draft evidence submission for an open dispute." },
  { key: "disputes.approve_evidence", resource: "disputes",        action: "approve_evidence",  description: "Review and approve drafted evidence before it is submitted to the network." },
  # payouts
  { key: "payouts.view",              resource: "payouts",         action: "view",              description: "View payout list and payout details." },
  { key: "payouts.request",           resource: "payouts",         action: "request",           description: "Submit an early payout request for ops review." },
  { key: "payouts.review_requests",   resource: "payouts",         action: "review_requests",   description: "Approve or reject merchant early payout requests." },
  # settlements
  { key: "settlements.view",             resource: "settlements", action: "view",             description: "View settlement runs and reconciliation break details." },
  { key: "settlements.approve_dispatch", resource: "settlements", action: "approve_dispatch", description: "Approve or reject a settlement batch before bank dispatch." },
  # refunds (ops approval queue)
  { key: "refunds.approve_dispatch",     resource: "refunds",     action: "approve_dispatch", description: "Approve or reject a pending refund from the ops refund approvals queue." },
  # merchants (ops)
  { key: "merchants.view",            resource: "merchants",       action: "view",              description: "View merchant list and merchant profile pages." },
  { key: "merchants.approve",         resource: "merchants",       action: "approve",           description: "Approve a merchant for live mode processing." },
  { key: "merchants.suspend",         resource: "merchants",       action: "suspend",           description: "Suspend or terminate a merchant account." },
  { key: "merchants.impersonate",     resource: "merchants",       action: "impersonate",       description: "View the portal as a merchant (read-only support impersonation)." },
  # KYB / compliance
  { key: "kyb.view",                  resource: "kyb",             action: "view",              description: "View KYB documents, beneficial owners, and screening subjects." },
  { key: "kyb.disposition",           resource: "kyb",             action: "disposition",       description: "Disposition a screening hit as false positive or true match." },
  { key: "kyb.approve_merchant",      resource: "kyb",             action: "approve_merchant",  description: "Approve a merchant's KYB application after review." },
  # account management (merchant-side)
  { key: "account.manage_payout_destinations", resource: "account",    action: "manage_payout_destinations", description: "Add, remove, and set the default payout destination. Owner only — prevents any team member from redirecting where settlement funds are sent." },
  # payments — commercial actions
  { key: "payments.manage",           resource: "payments",        action: "manage",            description: "Create and manage payment links, invoices, and split rules." },
  # developers
  { key: "developers.view_api_keys",  resource: "developers",      action: "view_api_keys",     description: "View API key list (prefix only, never the full key)." },
  { key: "developers.manage_api_keys", resource: "developers",      action: "manage_api_keys",   description: "Create and revoke API keys." },
  { key: "developers.manage_webhooks", resource: "developers",      action: "manage_webhooks",   description: "Create, update, and delete webhook endpoints." },
  { key: "developers.manage_allowlists", resource: "developers",    action: "manage_allowlists", description: "Manage IP, MSISDN, and email allowlists and blocklists." },
  # team
  { key: "team.view",                 resource: "team",            action: "view",              description: "View team member list and their roles." },
  { key: "team.manage",               resource: "team",            action: "manage",            description: "Invite new members, update roles, and remove members." },
  # reserves (Yagye ops only)
  { key: "reserves.manage",           resource: "reserves",         action: "manage",            description: "Create and deactivate reserve policies for merchants." },
  { key: "reserves.approve",          resource: "reserves",         action: "approve",           description: "Approve pending reserve policies (SoD: must differ from creator)." },
  # platform finance (Yagye ops only)
  { key: "platform_finance.view",     resource: "platform_finance", action: "view",              description: "View Yagye P&L dashboard, provider costs, and fee invoices." },
  # risk & ML (compliance / ops internal only)
  { key: "risk.view",                 resource: "risk",             action: "view",              description: "View flagged payments, risk scores, and screening hit queue." },
  { key: "risk.disposition",          resource: "risk",             action: "disposition",       description: "Disposition flagged payment cases and add feedback labels for model retraining." }
].freeze

PERMISSION_DEFS.each do |attrs|
  Permission.find_or_create_by!(key: attrs[:key]) do |p|
    p.resource    = attrs[:resource]
    p.action      = attrs[:action]
    p.description = attrs[:description]
    p.created_at  = now
  end
end

# ── Grant matrix ───────────────────────────────────────────────────────────────
# Maps each role key to the permission keys it is granted.
# This is the single source of truth for the access control policy.
GRANT_MATRIX = {
  "merchant_owner" => %w[
    payments.view payments.view_customer_pii payments.refund payments.export payments.manage
    disputes.view disputes.submit_evidence disputes.approve_evidence
    payouts.view payouts.request
    settlements.view
    account.manage_payout_destinations
    developers.view_api_keys developers.manage_api_keys developers.manage_webhooks developers.manage_allowlists
    team.view team.manage
  ],
  "merchant_finance" => %w[
    payments.view payments.export payments.manage
    disputes.view disputes.submit_evidence
    payouts.view payouts.request
    settlements.view
    team.view
  ],
  "merchant_developer" => %w[
    payments.view
    developers.view_api_keys developers.manage_api_keys developers.manage_webhooks developers.manage_allowlists
    team.view
  ],
  "merchant_support" => %w[
    payments.view payments.view_customer_pii
    disputes.view disputes.submit_evidence
    team.view
  ],
  "ops_analyst" => %w[
    payments.view payments.view_customer_pii payments.export
    disputes.view
    payouts.view
    settlements.view
    refunds.approve_dispatch
    merchants.view
    kyb.view
    risk.view
  ],
  "ops_manager" => %w[
    payments.view payments.view_customer_pii payments.refund payments.export
    disputes.view
    payouts.view payouts.review_requests
    settlements.view settlements.approve_dispatch
    refunds.approve_dispatch
    merchants.view merchants.approve merchants.suspend merchants.impersonate
    kyb.view
    reserves.manage reserves.approve
    team.view team.manage
    platform_finance.view
    risk.view risk.disposition
  ],
  "compliance_analyst" => %w[
    payments.view
    merchants.view
    kyb.view
    risk.view
  ],
  "compliance_manager" => %w[
    payments.view payments.view_customer_pii
    merchants.view merchants.approve merchants.suspend
    kyb.view kyb.disposition kyb.approve_merchant
    reserves.approve
    risk.view risk.disposition
  ]
}.freeze

GRANT_MATRIX.each do |role_key, permission_keys|
  permission_keys.each do |perm_key|
    RolePermission.find_or_create_by!(role_key: role_key, permission_key: perm_key) do |rp|
      rp.granted_at = now
    end
  end
end

puts "Seeded #{Role.count} roles, #{Permission.count} permissions, #{RolePermission.count} grants."

# ── Development users ───────────────────────────────────────────────────────────
if Rails.env.development? || Rails.env.test? || ENV["SEED_DEV_DATA"]
  # Internal ops admin
  admin = User.find_or_create_by!(email: "admin@yagye.com") do |u|
    u.password               = "Yagye2026!gh"
    u.first_name             = "Yagye"
    u.last_name              = "Admin"
    u.kind                   = "internal_staff"
    u.otp_required_for_login = false
  end

  UserRole.find_or_create_by!(user_id: admin.id, role_key: "ops_manager") do |ur|
    ur.granted_by = admin
    ur.granted_at = now
  end

  puts "Dev admin: admin@yagye.com / Yagye2026!gh (ops_manager)"

  # Compliance manager — separate user to preserve SoD in development.
  # KYB approvals require reviewed_by ≠ approved_by at the core record level;
  # giving a single user both roles would bypass that boundary in testing.
  compliance = User.find_or_create_by!(email: "compliance@yagye.com") do |u|
    u.password               = "Yagye2026!gh"
    u.first_name             = "Yagye"
    u.last_name              = "Compliance"
    u.kind                   = "internal_staff"
    u.otp_required_for_login = false
  end

  UserRole.find_or_create_by!(user_id: compliance.id, role_key: "compliance_manager") do |ur|
    ur.granted_by = admin
    ur.granted_at = now
  end

  puts "Dev compliance: compliance@yagye.com / Yagye2026!gh (compliance_manager)"

  # Ops analyst — second team manager for testing the maker/checker role change flow.
  # admin@yagye.com creates role change requests; ops@yagye.com approves them.
  ops = User.find_or_create_by!(email: "ops@yagye.com") do |u|
    u.password               = "Yagye2026!gh"
    u.first_name             = "Yagye"
    u.last_name              = "Ops"
    u.kind                   = "internal_staff"
    u.otp_required_for_login = false
  end

  UserRole.find_or_create_by!(user_id: ops.id, role_key: "ops_manager") do |ur|
    ur.granted_by = admin
    ur.granted_at = now
  end

  puts "Dev ops: ops@yagye.com / Yagye2026!gh (ops_manager)"

  # ── Merchant application — awaiting ops review ────────────────────────────
  # "Kofi Builds Ltd" has submitted their application. The real-world flow:
  #   1. Ops (admin@yagye.com) reviews → approves application in portal
  #   2. Ops invites the merchant owner → email sent → owner accepts → sets password
  #   3. Merchant owner fills KYB via /verify (profile → contact → documents → agreement)
  #   4. Compliance (compliance@yagye.com) reviews KYB → approves → email sent
  #   5. Ops grants sandbox mode via KYB Reviews page
  #   6. Merchant owner creates API keys in Developers page (portal → Core)
  #   7. Merchant uses keys to create checkout sessions and make real payments
  DEMO_MERCHANT_CODE = "MCH_DEMO_001"
  DEMO_MERCHANT_NAME = "Kofi Builds Ltd"
  DEMO_APP_CODE      = "APP_DEMO_001"

  PortalMerchantApplication.find_or_create_by!(application_code: DEMO_APP_CODE) do |a|
    a.merchant_code      = DEMO_MERCHANT_CODE
    a.status             = "submitted"
    a.legal_name         = DEMO_MERCHANT_NAME
    a.trading_name       = "KofiBuild"
    a.country            = "GH"
    a.industry           = "technology"
    a.employee_range     = "11-50"
    a.submitted_by_email = "owner@kofibuilds.com"
    a.last_applied_at    = 1.day.ago
    a.last_event_id      = "evt_app_demo_001"
    a.aggregate_version  = 1
  end

  puts "Merchant application: #{DEMO_APP_CODE} (submitted — ops must approve and invite the merchant owner)"

  PortalMerchant.find_or_create_by!(merchant_code: DEMO_MERCHANT_CODE) do |m|
    m.trading_name     = "KofiBuild"
    m.legal_name       = DEMO_MERCHANT_NAME
    m.country          = "GH"
    m.status           = "active"
    m.activity_state   = "active"
    m.onboarding_state = "approved"
    m.sandbox_enabled  = true
    m.last_event_id    = "evt_merchant_demo_001"
    m.aggregate_version = 1
  end

  puts "Demo merchant: #{DEMO_MERCHANT_CODE} (KofiBuild)"

  # ── Kofi Builds merchant owner user ──────────────────────────────────────
  # Represents the state after ops has approved the application and invited
  # the merchant owner, who has accepted and set up their account.
  kofi = User.find_or_initialize_by(email: "owner@kofibuilds.com")
  kofi.assign_attributes(
    password:               "Yagye2026!gh",
    first_name:             "Kofi",
    last_name:              "Mensah",
    kind:                   "merchant_user",
    otp_required_for_login: false
  )
  kofi.save!

  UserRole.find_or_create_by!(user_id: kofi.id, role_key: "merchant_owner") do |ur|
    ur.granted_by = admin
    ur.granted_at = now
  end

  MerchantMembership.find_or_create_by!(user_id: kofi.id, merchant_code: DEMO_MERCHANT_CODE) do |m|
    m.merchant_name = DEMO_MERCHANT_NAME
    m.state         = "active"
    m.invited_by    = admin
    m.accepted_at   = 2.days.ago
  end

  puts "Merchant owner: owner@kofibuilds.com / Yagye2026!gh (merchant_owner for #{DEMO_MERCHANT_CODE})"

  # ── Demo payments ─────────────────────────────────────────────────────────
  # Three email-only customers (no MSISDN) linked to MCH_DEMO_001.
  # customer_email matches Core's merchant_customer_ref so CustomerStatsQuery
  # resolves velocity / network / total-spent on the Customers page.
  DEMO_PAYMENTS = [
    { id: "pay_risk_001", customer_email: "sefa@techstartup.io",    provider: "mtn",         amount: 175_000, fee: 2_625,  net: 172_375, days_ago: 14 },
    { id: "pay_risk_002", customer_email: "nana@buildersgh.com",    provider: "vodafone",    amount: 220_000, fee: 3_300,  net: 216_700, days_ago: 13 },
    { id: "pay_risk_003", customer_email: "acme@globaltrading.com", provider: "mtn",         amount: 310_000, fee: 4_650,  net: 305_350, days_ago: 13 },
    { id: "pay_risk_004", customer_email: "sefa@techstartup.io",    provider: "mtn",         amount: 890_000, fee: 13_350, net: 876_650, days_ago: 12 },
    { id: "pay_risk_005", customer_email: "nana@buildersgh.com",    provider: "airtel_tigo", amount: 540_000, fee: 8_100,  net: 531_900, days_ago: 12 },
  ].freeze

  DEMO_PAYMENTS.each do |p|
    ts = p[:days_ago].days.ago
    Payment.find_or_create_by!(core_payment_id: p[:id]) do |pay|
      pay.merchant_code   = DEMO_MERCHANT_CODE
      pay.amount          = p[:amount]
      pay.fee_amount      = p[:fee]
      pay.net_amount      = p[:net]
      pay.currency        = "GHS"
      pay.status          = "paid"
      pay.mode            = "test"
      pay.payment_method  = "mobile_money"
      pay.provider        = p[:provider]
      pay.customer_email  = p[:customer_email]
      pay.paid_at         = ts
      pay.created_at      = ts
      pay.updated_at      = ts
    end
  end

  puts "Demo payments: #{DEMO_PAYMENTS.size} payments for #{DEMO_MERCHANT_CODE}"
end
