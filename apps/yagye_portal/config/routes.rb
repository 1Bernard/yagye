Rails.application.routes.draw do
  devise_for :users, controllers: {
    sessions:            "users/sessions",
    passwords:           "users/passwords",
    omniauth_callbacks:  "users/omniauth_callbacks"
  }

  # Public merchant self-service signup — no auth required
  get  "signup",  to: "merchants/registrations#new",    as: :new_merchant_registration
  post "signup",  to: "merchants/registrations#create", as: :merchant_registration
  get  "welcome",         to: "merchants/welcome#show",    as: :welcome
  post "welcome/confirm", to: "merchants/welcome#confirm", as: :welcome_confirm

  # Public sales lead capture — called from yagye_web contact/sales form (no auth)
  post "leads", to: "public/leads#create", as: :public_leads

  authenticated :user do
    root "dashboard#index", as: :authenticated_root
    get "dashboard/provider-split",   to: "dashboard#provider_split_breakdown", as: :dashboard_provider_split
    get "dashboard/business-digest",  to: "dashboard#business_digest_drawer",   as: :dashboard_business_digest
    get "dashboard/kyb-modal",        to: "dashboard#kyb_modal",                as: :dashboard_kyb_modal
  end

  # Team invitation acceptance — public, no auth required
  get   "invitations/:token", to: "account/invitations#show",   as: :accept_invitation
  patch "invitations/:token", to: "account/invitations#update"

  devise_scope :user do
    get  "users/otp-challenge",      to: "users/sessions#otp_challenge",          as: :users_otp_challenge
    post "users/otp-challenge",      to: "users/sessions#verify_otp",             as: :users_verify_otp
    post "users/request-email-otp",  to: "users/sessions#request_email_otp",      as: :users_request_email_otp
    get  "users/totp-enrollment",    to: "users/sessions#totp_enrollment",        as: :users_totp_enrollment
    post "users/totp-enrollment",    to: "users/sessions#complete_totp_enrollment", as: :users_complete_totp_enrollment
    root "users/sessions#new"

    # SSO / SAML
    get  "auth/sso/check",    to: "users/sso#check",    as: :sso_check
    get  "auth/sso/initiate", to: "users/sso#initiate", as: :sso_initiate
    post "auth/saml/callback", to: "users/sso#callback", as: :sso_callback
  end

  get  "up" => "rails/health#show", as: :rails_health_check
  post "session/keepalive", to: "sessions#keepalive", as: :session_keepalive
  get  "locale", to: "locale#set",         as: :locale
  post "portal/mode", to: "portal_mode#update", as: :portal_mode

  # ── Payments domain ──────────────────────────────────────────────────────
  scope module: "payments" do
    get  "payments",                       to: "transactions#index",  as: :payments
    get  "payments/filter",                to: "transactions#filter", as: :filter_payments
    get  "payments/exports/new",           to: "exports#new",         as: :new_payments_export
    post "payments/exports",               to: "exports#create",      as: :payments_exports
    get  "payments/exports/:id/download",  to: "exports#download",    as: :download_payments_export
    get  "payments/:id",                   to: "transactions#show",   as: :payment
    get   "disputes",                       to: "disputes#index",          as: :disputes
    get   "disputes/exports/new",          to: "disputes/exports#new",     as: :new_disputes_export
    post  "disputes/exports",              to: "disputes/exports#create",  as: :disputes_exports
    get   "disputes/exports/:id/download", to: "disputes/exports#download", as: :download_disputes_export
    get   "disputes/:id",                  to: "disputes#show",             as: :dispute
    post   "disputes/:id/evidence/draft",   to: "disputes#save_evidence_draft",    as: :dispute_evidence_draft
    delete "disputes/:id/evidence/draft",   to: "disputes#discard_evidence_draft", as: :discard_dispute_evidence_draft
    post   "disputes/:id/evidence/approve", to: "disputes#approve_evidence",       as: :approve_dispute_evidence
    post   "disputes/:id/resolve",          to: "disputes#resolve",                as: :resolve_dispute
    get    "disputes/:id/resolve/:outcome/confirm-modal", to: "disputes#resolve_confirm_modal", as: :resolve_confirm_modal_dispute

    get  "customers",                          to: "customers#index",             as: :customers
    get  "customers/exports/new",             to: "customers/exports#new",        as: :new_customers_export
    post "customers/exports",                 to: "customers/exports#create",     as: :customers_exports_create
    get  "customers/exports/:id/download",    to: "customers/exports#download",   as: :download_customers_export
    get  "customers/:id",                     to: "customers#show",               as: :customer
    get  "customers/:id/ai-insight",          to: "customers#ai_insight",         as: :ai_insight_customer

    get "settlement-batches",     to: "settlement_batches#index", as: :settlement_batches
    get "settlement-batches/:id", to: "settlement_batches#show",  as: :settlement_batch

    get  "reserves",                       to: "reserves#index",              as: :reserves
    get  "reserves/exports/new",           to: "reserves/exports#new",        as: :new_reserves_export
    post "reserves/exports",              to: "reserves/exports#create",     as: :reserves_exports_create
    get  "reserves/exports/:id/download", to: "reserves/exports#download",   as: :download_reserves_export
    post "reserves/:id/acknowledge",       to: "reserves#acknowledge",        as: :acknowledge_reserve

    # ── Escrow holds ─────────────────────────────────────────────────────────
    get  "escrow-holds",                    to: "escrow_holds#index",           as: :escrow_holds
    get  "escrow-holds/:id",                to: "escrow_holds#show",            as: :escrow_hold
    post "escrow-holds/:id/resolve-dispute", to: "escrow_holds#resolve_dispute", as: :resolve_dispute_escrow_hold
  end

  # ── Pricing plans (ops — policy-gated) ──────────────────────────────────
  scope module: "pricing_plans" do
    get  "pricing-plans",          to: "pricing_plans#index",       as: :pricing_plans
    get  "pricing-plans/new",      to: "pricing_plans#new",         as: :new_pricing_plan
    post "pricing-plans",          to: "pricing_plans#create"
    get  "pricing-plans/:id",      to: "pricing_plans#show",        as: :pricing_plan
    post "pricing-plans/:id/rules",    to: "pricing_plans#create_rule", as: :pricing_plan_rules
    get  "pricing-plans/:id/activate-modal",  to: "pricing_plans#activate_modal",   as: :activate_modal_pricing_plan
    post "pricing-plans/:id/activate",        to: "pricing_plans#activate",          as: :activate_pricing_plan
    get  "pricing-plans/:plan_id/request-default-modal", to: "pricing_plans#request_default_modal", as: :request_default_modal_pricing_plan
    post "pricing-plans/:plan_id/request-default",       to: "pricing_plans#request_default",        as: :request_default_pricing_plan
    get  "pricing-plans/default-requests/:id/approve-modal", to: "default_requests#approve_modal", as: :approve_modal_default_request
    post "pricing-plans/default-requests/:id/approve",        to: "default_requests#approve",        as: :approve_default_request
    get  "pricing-plans/default-requests/:id/reject-modal",   to: "default_requests#reject_modal",  as: :reject_modal_default_request
    post "pricing-plans/default-requests/:id/reject",         to: "default_requests#reject",         as: :reject_default_request
  end

  # ── Merchants domain (ops — policy-gated) ────────────────────────────────
  scope module: "merchants" do
    get   "merchants",                              to: "merchants#index",                as: :merchants
    get   "merchants/exports/new",                 to: "merchants/exports#new",         as: :new_merchants_export
    post  "merchants/exports",                     to: "merchants/exports#create",      as: :merchants_exports_create
    get   "merchants/exports/:id/download",        to: "merchants/exports#download",    as: :download_merchants_export
    get   "merchants/:id",                         to: "merchants#show",               as: :merchant
    patch "merchants/:id",                         to: "merchants#update"
    post  "merchants/:id/assign-reviewer",          to: "merchants#assign_reviewer",    as: :assign_reviewer_merchant
    get   "merchants/:id/approve-modal",           to: "merchants#approve_modal",      as: :approve_modal_merchant
    get   "merchants/:id/reject-modal",            to: "merchants#reject_modal",       as: :reject_modal_merchant
    get   "merchants/:id/suspend-modal",           to: "merchants#suspend_modal",      as: :suspend_modal_merchant
    get   "merchants/:id/reactivate-modal",        to: "merchants#reactivate_modal",   as: :reactivate_modal_merchant
    get   "merchants/:id/customers",               to: "customers#index",              as: :merchant_customers
    get   "merchants/:id/customers/:customer_id", to: "customers#show",               as: :merchant_customer
    get   "merchants/:id/settlement-controls",    to: "settlement_controls#show",     as: :merchant_settlement_controls
    patch "merchants/:id/settlement-controls",     to: "settlement_controls#update"
    get   "merchants/:id/refund-policy",           to: "refund_policies#show",         as: :merchant_refund_policy
    patch "merchants/:id/refund-policy",           to: "refund_policies#update"
    get   "merchants/:id/checkout-methods",        to: "checkout_methods#show",        as: :merchant_checkout_methods
    patch "merchants/:id/checkout-methods",        to: "checkout_methods#update"
    get   "merchants/:id/assign-pricing-plan-modal", to: "merchants#assign_pricing_plan_modal", as: :assign_pricing_plan_modal_merchant
    patch "merchants/:id/pricing-plan",            to: "merchants#assign_pricing_plan",       as: :assign_merchant_pricing_plan

    get  "merchants/:id/reserve-policy/new-modal",                              to: "reserve_policies#new_modal",        as: :new_modal_merchant_reserve_policy
    post "merchants/:id/reserve-policy",                                        to: "reserve_policies#create",           as: :merchant_reserve_policy
    get  "merchants/:id/reserve-policy/:policy_id/approve-modal",               to: "reserve_policies#approve_modal",    as: :approve_modal_merchant_reserve_policy
    post "merchants/:id/reserve-policy/:policy_id/approve",                     to: "reserve_policies#approve",          as: :approve_merchant_reserve_policy
    get  "merchants/:id/reserve-policy/:policy_id/deactivate-modal",            to: "reserve_policies#deactivate_modal", as: :deactivate_modal_merchant_reserve_policy
    post "merchants/:id/reserve-policy/:policy_id/deactivate",                  to: "reserve_policies#deactivate",       as: :deactivate_merchant_reserve_policy
  end

  # ── Compliance domain (ops — policy-gated) ───────────────────────────────
  scope module: "compliance" do
    get  "kyb-reviews",                                            to: "kyb_reviews#index",             as: :kyb_reviews
    get  "kyb-reviews/exports/new",                               to: "kyb_reviews/exports#new",       as: :new_kyb_reviews_export
    post "kyb-reviews/exports",                                   to: "kyb_reviews/exports#create",    as: :kyb_reviews_exports_create
    get  "kyb-reviews/exports/:id/download",                      to: "kyb_reviews/exports#download",  as: :download_kyb_reviews_export
    get  "kyb-reviews/:id",                                        to: "kyb_reviews#show",            as: :kyb_review
    post "kyb-reviews/:id/approve",                                to: "kyb_reviews#approve",         as: :approve_kyb_review
    post "kyb-reviews/:id/reject",                                 to: "kyb_reviews#reject",          as: :reject_kyb_review
    post "kyb-reviews/:id/assign",                                 to: "kyb_reviews#assign",          as: :assign_kyb_review
    post "kyb-reviews/:id/add-ubo",                                to: "kyb_reviews#add_ubo",         as: :add_ubo_kyb_review
    post "kyb-reviews/:id/grant-live",                             to: "kyb_reviews#grant_live",          as: :grant_live_kyb_review
    get "kyb-reviews/:id/grant-live-modal",                      to: "kyb_reviews#grant_live_modal",    as: :grant_live_modal_kyb_review
    post "kyb-reviews/:id/grant-sandbox",                          to: "kyb_reviews#grant_sandbox",       as: :grant_sandbox_kyb_review
    get   "kyb-reviews/:id/grant-sandbox-modal",                   to: "kyb_reviews#grant_sandbox_modal", as: :grant_sandbox_modal_kyb_review
    get   "kyb-reviews/:id/approve-modal",                         to: "kyb_reviews#approve_modal",     as: :approve_modal_kyb_review
    get   "kyb-reviews/:id/reject-modal",                          to: "kyb_reviews#reject_modal",      as: :reject_modal_kyb_review
    get   "kyb-reviews/:id/add-ubo-modal",                         to: "kyb_reviews#add_ubo_modal",     as: :add_ubo_modal_kyb_review
    post  "kyb-reviews/:id/recommend",                             to: "kyb_reviews#recommend",         as: :recommend_kyb_review
    get   "kyb-reviews/:id/recommend-modal",                       to: "kyb_reviews#recommend_modal",   as: :recommend_modal_kyb_review
    get   "kyb-reviews/:id/documents/:document_id/download",       to: "kyb_reviews#download_document", as: :kyb_review_document_download
    patch "kyb-reviews/:id/documents/:document_id/review",         to: "kyb_reviews#review_document",   as: :kyb_review_document_review
    get   "kyb-reviews/:id/documents/:document_id/reject-modal",  to: "kyb_reviews#reject_document_modal", as: :reject_document_modal_kyb_review

    get  "compliance/approvals",          to: "approvals#index",   as: :compliance_approvals
    post "compliance/approvals/:id/approve", to: "approvals#approve", as: :compliance_approve_approval
    post "compliance/approvals/:id/reject",  to: "approvals#reject",  as: :compliance_reject_approval
    get  "compliance/approvals/:id/approve-modal", to: "approvals#approve_modal", as: :approve_modal_compliance_approval
    get  "compliance/approvals/:id/reject-modal",  to: "approvals#reject_modal",  as: :reject_modal_compliance_approval
  end

  # ── Risk & Fraud (internal_staff only, compliance + ops roles) ──────────────
  scope module: "risk" do
    get  "risk/flagged-payments",             to: "flagged_payments#index",   as: :risk_flagged_payments
    get  "risk/flagged-payments/:id",         to: "flagged_payments#show",    as: :risk_flagged_payment
    post "risk/flagged-payments/:id/dispose", to: "flagged_payments#dispose", as: :dispose_risk_flagged_payment
    get  "risk/flagged-payments/:id/sar",     to: "flagged_payments#sar",     as: :sar_risk_flagged_payment

    get  "risk/screening-hits",              to: "screening_hits#index",     as: :risk_screening_hits
    post "risk/screening-hits/:id/dispose",  to: "screening_hits#dispose",   as: :dispose_risk_screening_hit
  end

  # ── Sales leads (internal_staff only) ───────────────────────────────────
  scope module: "ops" do
    get   "ops/leads",     to: "leads#index",  as: :ops_leads
    get   "ops/leads/:id", to: "leads#show",   as: :ops_lead
    patch "ops/leads/:id", to: "leads#update"
  end

  # ── Refund approvals (internal_staff only) ──────────────────────────────
  scope module: "ops" do
    get  "ops/refund-approvals",          to: "refund_approvals#index",   as: :ops_refund_approvals
    post "ops/refund-approvals/:id/approve", to: "refund_approvals#approve", as: :approve_ops_refund_approval
    post "ops/refund-approvals/:id/reject",  to: "refund_approvals#reject",  as: :reject_ops_refund_approval
    get  "ops/payout-ledger-audit",       to: "payout_ledger_audit#index", as: :ops_payout_ledger_audit

    # Incoming webhooks — index merged into Webhook Activity; show drawer kept here
    get  "ops/incoming-webhooks",    to: redirect("/developers/deliveries?tab=inbound"), as: :ops_incoming_webhooks
    get  "ops/incoming-webhooks/:id", to: "incoming_webhooks#show", as: :ops_incoming_webhook
  end

  # ── Bank statements (internal_staff only) ───────────────────────────────
  scope module: "payments" do
    get  "ops/bank-statements",               to: "bank_statements#index",         as: :payments_bank_statements
    get  "ops/bank-statements/upload/modal",  to: "bank_statements#upload_modal",  as: :upload_modal_payments_bank_statement
    get  "ops/bank-statements/new",           to: "bank_statements#new",           as: :new_payments_bank_statement
    post "ops/bank-statements",               to: "bank_statements#create"
    get  "ops/bank-statements/:id",           to: "bank_statements#show",          as: :payments_bank_statement
  end

  # ── Activity feed ────────────────────────────────────────────────────────
  get "activity", to: "activity#index", as: :activity

  # ── Developers domain ────────────────────────────────────────────────────
  scope module: "developers" do
    get "developers",                          to: "api_keys#index",              as: :developers
    get "developers/keys/new",                 to: "api_keys#new",                as: :new_developers_key
    get "developers/webhooks/new",                  to: "webhooks#new",                as: :new_developers_webhook
    get "developers/webhooks/:endpoint_id/edit",   to: "webhooks#edit",               as: :edit_developers_webhook
    get "developers/deliveries",                   to: "webhook_deliveries#index",    as: :developers_deliveries
    get "developers/deliveries/filter",            to: "webhook_deliveries#filter",   as: :filter_developers_deliveries
    get "developers/deliveries/:id",               to: "webhook_deliveries#show",     as: :developers_delivery
    get "developers/routing-rules",            to: "routing_rules#index",         as: :developers_routing_rules
    get "developers/routing-rules/new",        to: "routing_rules#new",           as: :new_developers_routing_rule
    get "developers/routing-rules/:id/edit",   to: "routing_rules#edit",          as: :edit_developers_routing_rule

    # PSP provider connections (Model B merchants — tier 3 only)
    get  "developers/providers",                 to: "providers#index",     as: :developers_providers
    get  "developers/providers/new",             to: "providers#new",       as: :new_developers_provider
    get  "developers/providers/:id/edit",        to: "providers#edit",      as: :edit_developers_provider

    # Merchant self-service routing graph (Model B, enterprise-gated)
    get  "developers/merchant-routing",          to: "merchant_routing#index",  as: :developers_merchant_routing_index
    get  "developers/merchant-routing/new",      to: "merchant_routing#new",    as: :new_developers_merchant_routing
    get  "developers/merchant-routing/:id/edit", to: "merchant_routing#edit",   as: :edit_developers_merchant_routing
  end

  # ── Payments — refund ────────────────────────────────────────────────────
  scope module: "payments" do
    get  "payouts",                           to: "payouts#index",                   as: :payouts
    get  "payouts/exports/new",              to: "payouts/exports#new",             as: :new_payouts_export
    post "payouts/exports",                  to: "payouts/exports#create",          as: :payouts_exports_create
    get  "payouts/exports/:id/download",     to: "payouts/exports#download",        as: :download_payouts_export
    get  "payouts/:id/statement",            to: "payouts#statement",               as: :payout_statement
    get  "payouts/:id",                      to: "payouts#show",                    as: :payout
    get  "payout-requests",                 to: "payout_requests#index",           as: :payout_requests
    get  "payout-requests/new",             to: "payout_requests#new",             as: :new_payout_request
    post "payout-requests",                 to: "payout_requests#create"
    get  "payout-requests/:id",             to: "payout_requests#show",            as: :payout_request
    post "payout-requests/:id/approve",     to: "payout_requests#approve",         as: :approve_payout_request
    post "payout-requests/:id/reject",      to: "payout_requests#reject",          as: :reject_payout_request
    get  "reconciliation",                                      to: "reconciliation#index",                      as: :reconciliation
    get  "reconciliation/exports/new",                         to: "reconciliation/exports#new",                 as: :new_reconciliation_export
    post "reconciliation/exports",                             to: "reconciliation/exports#create",              as: :reconciliation_exports_create
    get  "reconciliation/exports/:id/download",                to: "reconciliation/exports#download",            as: :download_reconciliation_export
    get  "reconciliation/upload-report/modal",                  to: "reconciliation#upload_report_modal",         as: :reconciliation_upload_report_modal
    post "reconciliation/upload-report",                        to: "reconciliation#upload_report",              as: :reconciliation_upload_report
    get  "reconciliation/:id",                                  to: "reconciliation#show",                       as: :reconciliation_break
    get  "reconciliation/:id/propose-adjustment/modal",         to: "reconciliation#propose_adjustment_modal",   as: :reconciliation_propose_adjustment_modal
    post "reconciliation/:id/propose-adjustment",               to: "reconciliation#propose_adjustment",         as: :reconciliation_propose_adjustment
    get  "settlements",                              to: "settlements#index",              as: :settlements
    get  "settlements/exports/new",                to: "settlements/exports#new",        as: :new_settlements_export
    post "settlements/exports",                    to: "settlements/exports#create",     as: :settlements_exports_create
    get  "settlements/exports/:id/download",       to: "settlements/exports#download",   as: :download_settlements_export
    get  "settlements/:id",                        to: "settlements#show",               as: :settlement
    post "settlements/:id/approve-dispatch",                    to: "settlement_dispatches#approve",              as: :approve_dispatch_settlement
    get  "settlements/:id/approve-dispatch/confirm-modal",   to: "settlement_dispatches#approve_confirm_modal", as: :approve_dispatch_confirm_modal_settlement
    post "settlements/:id/reject-dispatch",                  to: "settlement_dispatches#reject",               as: :reject_dispatch_settlement

    # Disbursements — third-party payouts initiated by marketplace merchants
    get  "disbursements/exports/new",             to: "disbursements/exports#new",      as: :new_disbursements_export
    post "disbursements/exports",                 to: "disbursements/exports#create",   as: :disbursements_exports_create
    get  "disbursements/exports/:id/download",    to: "disbursements/exports#download", as: :download_disbursements_export
    get  "disbursements",        to: "disbursements#index",  as: :disbursements
    get  "disbursements/new",    to: "disbursements#new",    as: :new_disbursement
    post "disbursements",        to: "disbursements#create"
    get  "disbursements/:id",    to: "disbursements#show",   as: :disbursement
  end

  scope module: "payments" do
    get  "payments/:id/refund-modal",             to: "transactions#refund_modal",             as: :refund_modal_payment
    post "payments/:id/refund",                   to: "transactions#refund",                   as: :payment_refund
    get  "payments/:id/simulate-dispute-modal",   to: "transactions#simulate_dispute_modal",   as: :simulate_dispute_modal_payment
    post "payments/:id/simulate-dispute",         to: "transactions#simulate_dispute",         as: :simulate_dispute_payment
  end

  # ── Developers — write actions ───────────────────────────────────────────
  scope module: "developers" do
    post  "developers/routing-rules",                    to: "routing_rules#create"
    patch "developers/routing-rules/:id",                to: "routing_rules#update",  as: :developers_routing_rule
    post  "developers/routing-rules/:id/publish",        to: "routing_rules#publish", as: :publish_developers_routing_rule

    # PSP provider connections write actions
    post  "developers/providers",                              to: "providers#create",            as: :developers_providers_create
    patch "developers/providers/:id",                         to: "providers#update",            as: :developers_provider
    get   "developers/providers/:id/deactivate-modal",        to: "providers#deactivate_modal",  as: :deactivate_modal_developers_provider
    post  "developers/providers/:id/deactivate",              to: "providers#deactivate",        as: :deactivate_developers_provider

    # Merchant routing write actions
    post  "developers/merchant-routing",                 to: "merchant_routing#create"
    patch "developers/merchant-routing/:id",             to: "merchant_routing#update",  as: :update_developers_merchant_routing
    post  "developers/merchant-routing/:id/publish",     to: "merchant_routing#publish", as: :publish_developers_merchant_routing
    post   "developers/keys",                      to: "api_keys#create",      as: :developers_keys
    delete "developers/keys/:key_id",              to: "api_keys#destroy",     as: :developers_key
    post   "developers/keys/:key_id/reveal",       to: "api_keys#reveal",      as: :reveal_developers_key
    get    "developers/keys/:key_id/revoke-modal", to: "api_keys#revoke_modal", as: :revoke_modal_developers_key
    post   "developers/webhooks",                to: "webhooks#create",   as: :developers_webhooks
    patch  "developers/webhooks/:endpoint_id",        to: "webhooks#update",  as: :developers_webhook
    delete "developers/webhooks/:endpoint_id",        to: "webhooks#destroy"
    post   "developers/webhooks/:endpoint_id/test",   to: "webhooks#test",    as: :test_developers_webhook
    post   "developers/sandbox-run",                  to: "sandbox_runs#create", as: :developers_sandbox_run
    post   "developers/deliveries/:id/retry",         to: "webhook_deliveries#retry",         as: :retry_developers_delivery
    patch  "developers/webhooks/:endpoint_id/toggle", to: "webhooks#toggle_active",            as: :toggle_developers_webhook
    get    "developers/webhooks/:endpoint_id/disable-modal", to: "webhooks#disable_modal", as: :disable_modal_developers_webhook
    get    "developers/webhooks/:endpoint_id/remove-modal",  to: "webhooks#remove_modal",  as: :remove_modal_developers_webhook
    post   "developers/webhooks/:endpoint_id/reveal",        to: "webhooks#reveal",        as: :reveal_developers_webhook
  end

  # ── Team domain ──────────────────────────────────────────────────────────
  scope module: "team" do
    get  "team",                        to: redirect("/team/users")
    get  "team/activity-log",           to: "users#activity_log", as: :team_activity_log
    get  "team/users",                       to: "users#index",           as: :team_users
    get  "team/users/exports/new",           to: "team/users/exports#new",      as: :new_team_users_export
    post "team/users/exports",               to: "team/users/exports#create",   as: :team_users_exports_create
    get  "team/users/exports/:id/download",  to: "team/users/exports#download", as: :download_team_users_export
    get  "team/users/new",              to: "users#new",        as: :new_team_user
    get  "team/users/:id",              to: "users#show",       as: :team_user
    get  "team/users/:id/edit-roles",   to: "users#edit_roles", as: :edit_roles_team_user
    post "team/users",                  to: "users#create",     as: :team_invite_user
    post "team/users/:id/suspend",      to: "users#suspend",     as: :suspend_team_user
    get  "team/users/:id/suspend-modal", to: "users#suspend_modal", as: :suspend_modal_team_user
    post "team/users/:id/roles",        to: "users#assign_role", as: :assign_team_user_role
    put  "team/users/:id/roles",        to: "users#set_roles",   as: :set_team_user_roles
    get  "team/role-requests",              to: "role_requests#index",   as: :team_role_requests
    post "team/role-requests/:id/approve", to: "role_requests#approve", as: :approve_team_role_request
    get  "team/role-requests/:id/approve-modal", to: "role_requests#approve_modal", as: :approve_modal_team_role_request
    post "team/role-requests/:id/reject",  to: "role_requests#reject",  as: :reject_team_role_request
    get  "team/role-requests/:id/reject-modal",  to: "role_requests#reject_modal",  as: :reject_modal_team_role_request
    get    "team/roles",          to: "roles#index",   as: :team_roles
    get    "team/roles/new",      to: "roles#new",     as: :new_team_role
    post   "team/roles",          to: "roles#create"
    get    "team/roles/:key/edit", to: "roles#edit",   as: :edit_team_role
    patch  "team/roles/:key",            to: "roles#update",       as: :team_role
    delete "team/roles/:key",            to: "roles#destroy"
    get    "team/roles/:key/delete-modal", to: "roles#delete_modal", as: :delete_modal_team_role
  end

  # ── Onboarding / KYB self-serve (merchant users only) ───────────────────
  scope module: "onboarding" do
    post   "onboarding/ai-assist",                       to: "ai_chat#create",         as: :onboarding_ai_chat
    get    "onboarding/ai-assist/threads",               to: "ai_chat#threads",        as: :onboarding_ai_chat_threads
    get    "onboarding/ai-assist/threads/:thread_id",    to: "ai_chat#messages",       as: :onboarding_ai_chat_thread_messages
    delete "onboarding/ai-assist/threads/:thread_id",    to: "ai_chat#destroy_thread", as: :onboarding_ai_chat_delete_thread

    get   "verify",                    to: "verify#index",             as: :verify
    get   "verify/:step",              to: "verify#show",              as: :verify_step
    patch "verify/profile",            to: "verify#update_profile",    as: :update_kyb_profile
    patch "verify/contact",            to: "verify#update_contact",    as: :update_kyb_contact
    patch "verify/settlement",         to: "verify#update_settlement", as: :update_kyb_settlement
    post  "verify/documents/upload-intent",            to: "verify#document_upload_intent",   as: :kyb_document_upload_intent
    post  "verify/documents/confirm",                 to: "verify#confirm_document_upload",  as: :confirm_kyb_document_upload
    post  "verify/documents",                         to: "verify#upload_document",          as: :upload_kyb_document
    delete "verify/documents/:document_id",           to: "verify#destroy_document",  as: :delete_kyb_document
    get   "verify/documents/:document_id/preview",    to: "verify#document_preview",  as: :kyb_document_preview
    post  "verify/agreement",          to: "verify#submit_agreement",  as: :submit_kyb_agreement
    post  "verify/resubmit",           to: "verify#resubmit",          as: :resubmit_kyb
    get   "onboarding/kyb-banner",     to: "verify#banner",            as: :kyb_banner
  end

  # ── Account domain ───────────────────────────────────────────────────────
  scope module: "account" do
    get   "onboarding/kyc",             to: "kyc#index",                as: :kyc_onboarding
    get   "settings",                   to: "settings#index",           as: :settings
    get   "settings/pricing",           to: "pricing#index",            as: :settings_pricing
    get   "settings/fee-invoices",      to: "pricing#fee_invoices",     as: :settings_fee_invoices
    patch "settings/profile",              to: "settings#update_profile",       as: :settings_profile
    patch "settings/password",             to: "settings#update_password",      as: :settings_password
    patch "settings/notifications",        to: "settings#update_notifications",  as: :settings_notifications
    get   "settings/receipt",              to: "settings#receipt_settings",       as: :settings_receipt
    patch "settings/receipt",              to: "settings#update_receipt_settings", as: :settings_update_receipt
    patch "settings/fee-policy",           to: "settings#update_fee_policy",       as: :settings_fee_policy
    patch "settings/escrow-policy",        to: "settings#update_escrow_policy",    as: :settings_escrow_policy

    # Payout destinations management (dedicated page, merchant-only)
    post   "settings/payout-destinations",              to: "payout_destinations#create",      as: :settings_payout_destinations
    post   "settings/payout-destinations/:id/default", to: "payout_destinations#set_default", as: :settings_payout_destination_default
    delete "settings/payout-destinations/:id",           to: "payout_destinations#destroy",      as: :settings_payout_destination_remove
    get    "settings/payout-destinations/:id/remove-modal", to: "payout_destinations#remove_modal", as: :remove_modal_settings_payout_destination
    get    "settings/payout-destinations/:id/verify-modal",  to: "payout_destinations#verify_modal",  as: :verify_modal_settings_payout_destination
    post   "settings/payout-destinations/:id/verify",        to: "payout_destinations#verify",         as: :verify_settings_payout_destination
    get    "settings/payout-destinations/:id/reject-modal",  to: "payout_destinations#reject_modal",  as: :reject_modal_settings_payout_destination
    post   "settings/payout-destinations/:id/reject",        to: "payout_destinations#reject",         as: :reject_settings_payout_destination
    post   "settings/allowlists/ip",              to: "allowlists#create_ip",           as: :settings_add_ip
    delete "settings/allowlists/ip/:id",              to: "allowlists#destroy_ip",               as: :settings_remove_ip
    get    "settings/allowlists/ip/:id/remove-modal", to: "allowlists#remove_ip_modal",          as: :remove_modal_settings_ip
    post   "settings/allowlists/msisdn",          to: "allowlists#create_msisdn",       as: :settings_add_msisdn
    delete "settings/allowlists/msisdn/:id",          to: "allowlists#destroy_msisdn",          as: :settings_remove_msisdn
    get    "settings/allowlists/msisdn/:id/remove-modal", to: "allowlists#remove_msisdn_modal",  as: :remove_modal_settings_msisdn
    post   "settings/blocklists/msisdn",          to: "allowlists#create_msisdn_block",     as: :settings_add_msisdn_block
    delete "settings/blocklists/msisdn/:id",          to: "allowlists#destroy_msisdn_block",    as: :settings_remove_msisdn_block
    get    "settings/blocklists/msisdn/:id/remove-modal", to: "allowlists#remove_msisdn_block_modal", as: :remove_modal_settings_msisdn_block
    post   "settings/blocklists/ip",              to: "allowlists#create_ip_block",         as: :settings_add_ip_block
    delete "settings/blocklists/ip/:id",              to: "allowlists#destroy_ip_block",        as: :settings_remove_ip_block
    get    "settings/blocklists/ip/:id/remove-modal", to: "allowlists#remove_ip_block_modal",   as: :remove_modal_settings_ip_block
    post   "settings/blocklists/email",           to: "allowlists#create_email_block",      as: :settings_add_email_block
    delete "settings/blocklists/email/:id",           to: "allowlists#destroy_email_block",     as: :settings_remove_email_block
    get    "settings/blocklists/email/:id/remove-modal", to: "allowlists#remove_email_block_modal", as: :remove_modal_settings_email_block

    patch  "settings/business/branding",          to: "merchant_branding#update",           as: :settings_merchant_branding
    delete "settings/business/branding/logo",         to: "merchant_branding#remove_logo",       as: :settings_remove_merchant_logo
    get    "settings/business/branding/logo/remove-modal", to: "merchant_branding#remove_logo_modal", as: :remove_logo_modal_settings

    get    "settings/totp/new",              to: "totp#new",           as: :settings_totp_new
    post   "settings/totp",                  to: "totp#create",        as: :settings_totp
    delete "settings/totp",                  to: "totp#destroy",       as: :settings_totp_delete
    get    "settings/totp/recovery-codes",             to: "totp#recovery_codes",             as: :settings_totp_recovery_codes
    post   "settings/totp/recovery-codes/acknowledge", to: "totp#acknowledge_recovery_codes",  as: :settings_totp_acknowledge

    post   "settings/passkeys/register-challenge", to: "passkeys#register_challenge", as: :settings_passkey_register_challenge
    post   "settings/passkeys",                    to: "passkeys#create",             as: :settings_passkeys
    delete "settings/passkeys/:id",                    to: "passkeys#destroy",              as: :settings_remove_passkey
    get    "settings/passkeys/:id/remove-modal",       to: "passkeys#remove_modal",          as: :remove_modal_settings_passkey

    # Active sessions management
    delete "settings/sessions/:id",  to: "user_sessions#revoke",      as: :settings_revoke_session
    delete "settings/sessions",      to: "user_sessions#revoke_all",  as: :settings_revoke_all_sessions

    # Saved filters
    post   "settings/saved-filters",     to: "saved_filters#create",  as: :settings_saved_filters
    delete "settings/saved-filters/:id", to: "saved_filters#destroy", as: :settings_remove_saved_filter

    # Split rules
    get  "settings/split-rules",                    to: "split_rules#index",      as: :split_rules
    get  "settings/split-rules/new",                to: "split_rules#new",        as: :new_split_rule
    post "settings/split-rules",                    to: "split_rules#create"
    get  "settings/split-rules/:id",                to: "split_rules#show",       as: :split_rule
    post "settings/split-rules/:id/deactivate",     to: "split_rules#deactivate", as: :deactivate_split_rule

    # Payout recipients (merchant marketplace disbursements)
    get    "payout-recipients",                        to: "payout_recipients#index",        as: :payout_recipients
    get    "payout-recipients/new",                   to: "payout_recipients#new",          as: :new_payout_recipient
    post   "payout-recipients",                        to: "payout_recipients#create"
    patch  "payout-recipients/:id",                   to: "payout_recipients#update",       as: :payout_recipient
    delete "payout-recipients/:id",                   to: "payout_recipients#destroy"
    post   "payout-recipients/:id/enable",            to: "payout_recipients#enable",       as: :enable_payout_recipient
    post   "payout-recipients/:id/disable",           to: "payout_recipients#disable",      as: :disable_payout_recipient
    get    "payout-recipients/:id/disable-modal",     to: "payout_recipients#disable_modal", as: :disable_modal_payout_recipient
  end

  devise_scope :user do
    post "users/passkey-challenge", to: "users/passkey_sessions#challenge",    as: :users_passkey_challenge
    post "users/passkey-auth",      to: "users/passkey_sessions#authenticate", as: :users_passkey_auth
  end

  # ── Checkout / Payment links (P16) ──────────────────────────────────────────
  scope module: "checkout" do
    get  "payment-links",                    to: "payment_links#index",      as: :payment_links
    get  "payment-links/new",                to: "payment_links#new",        as: :new_payment_link
    post "payment-links",                    to: "payment_links#create"
    get  "payment-links/:id",                to: "payment_links#show",       as: :payment_link
    get  "payment-links/:id/layout",         to: "payment_links#layout",     as: :payment_link_layout
    get  "payment-links/:id/display",        to: "payment_links#display",    as: :payment_link_display
    patch "payment-links/:id/layout",        to: "payment_links#update_layout"
    patch "payment-links/:id/settings",      to: "payment_links#update_settings", as: :payment_link_settings
    post "payment-links/:id/deactivate",     to: "payment_links#deactivate", as: :deactivate_payment_link
  end

  # ── Invoices (P13) ───────────────────────────────────────────────────────────
  scope module: "checkout" do
    get   "invoices",              to: "invoices#index",  as: :invoices
    get   "invoices/new",          to: "invoices#new",    as: :new_invoice
    post  "invoices",              to: "invoices#create"
    post  "invoices/extract-pdf",  to: "invoices#extract_pdf", as: :extract_pdf_invoice
    get   "invoices/:id/edit",     to: "invoices#edit",   as: :edit_invoice
    patch "invoices/:id",          to: "invoices#update"
    get   "invoices/:id",          to: "invoices#show",   as: :invoice
    post  "invoices/:id/issue",    to: "invoices#issue",  as: :issue_invoice
    post  "invoices/:id/void",      to: "invoices#void",      as: :void_invoice
    get   "invoices/:id/duplicate", to: "invoices#duplicate", as: :duplicate_invoice
  end

  # ── Checkout Sessions (P16) ───────────────────────────────────────────────────
  scope module: "checkout" do
    get "checkout-sessions",      to: "checkout_sessions#index", as: :checkout_sessions
    get "checkout-sessions/:id",  to: "checkout_sessions#show",  as: :checkout_session
  end

  # ── Notifications ─────────────────────────────────────────────────────────
  get   "notifications",          to: "notifications#index",    as: :notifications
  get   "notifications/:id/open", to: "notifications#open",    as: :notification_open
  patch "notifications/read-all", to: "notifications#read_all", as: :notifications_read_all

  # Ops-only SSO configuration CRUD (top-level controller, settings URL namespace)
  resources "settings/sso",
            controller: "sso_configurations",
            only:       %i[new create edit update destroy],
            as:         :settings_sso

  # ── Analytics (merchant + ops) ──────────────────────────────────────────
  scope module: "analytics" do
    get "analytics/fee-statement",               to: "analytics#fee_statement",               as: :analytics_fee_statement
    get "analytics/provider-performance",        to: "analytics#provider_performance",        as: :analytics_provider_performance
  end

  # ── AI Analytics Chatbot ──────────────────────────────────────────────────
  scope module: "ai" do
    # Ops chatbot — internal_staff only (enforced in controller)
    get    "ai/ops-chat",                            to: "ops_chat#index",          as: :ai_ops_chat
    post   "ai/ops-chat",                            to: "ops_chat#create"
    get    "ai/ops-chat/threads",                    to: "ops_chat#threads",        as: :ai_ops_chat_threads
    get    "ai/ops-chat/threads/:thread_id",         to: "ops_chat#messages",       as: :ai_ops_chat_thread_messages
    delete "ai/ops-chat/threads/:thread_id",         to: "ops_chat#destroy_thread", as: :ai_ops_chat_delete_thread

    # Merchant chatbot — merchant scope enforced in controller
    get    "ai/chat",                                to: "merchant_chat#index",          as: :ai_merchant_chat
    post   "ai/chat",                                to: "merchant_chat#create"
    get    "ai/chat/threads",                        to: "merchant_chat#threads",        as: :ai_merchant_chat_threads
    get    "ai/chat/threads/:thread_id",             to: "merchant_chat#messages",       as: :ai_merchant_chat_thread_messages
    delete "ai/chat/threads/:thread_id",             to: "merchant_chat#destroy_thread", as: :ai_merchant_chat_delete_thread
  end
end
