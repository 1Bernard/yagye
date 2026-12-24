defmodule YagyeCoreWeb.Router do
  use YagyeCoreWeb, :router

  pipeline :api do
    plug(:accepts, ["json"])
    plug(OpenApiSpex.Plug.PutApiSpec, module: YagyeCoreWeb.ApiSpec)
  end

  # Full auth + idempotency pipeline for merchant-facing v1 endpoints.
  # Authorize is applied per-controller-action (different scopes per route).
  # CORS: add corsica here in P2 when browser-callable publishable-key routes exist.
  pipeline :v1 do
    plug(:accepts, ["json"])
    plug(OpenApiSpex.Plug.PutApiSpec, module: YagyeCoreWeb.ApiSpec)
    plug(YagyeCoreWeb.Plugs.AuditLog)
    plug(YagyeCoreWeb.Plugs.RateLimit)
    plug(YagyeCoreWeb.Plugs.Authenticate)
    plug(YagyeCoreWeb.Plugs.VerifyMode)
    plug(YagyeCoreWeb.Plugs.Idempotency)
  end

  alias YagyeCoreWeb.Controllers.ApiKeys.ApiKeyController
  alias YagyeCoreWeb.Controllers.CheckoutSessions.CheckoutSessionController
  alias YagyeCoreWeb.Controllers.Compliance.ComplianceController
  alias YagyeCoreWeb.Controllers.Customers.CustomerController
  alias YagyeCoreWeb.Controllers.Disputes.{DisputeController, RefundController}
  alias YagyeCoreWeb.Controllers.Internal.ApiKeysController, as: InternalApiKeysController
  alias YagyeCoreWeb.Controllers.Internal.ApplicationsController
  alias YagyeCoreWeb.Controllers.Internal.CheckoutController
  alias YagyeCoreWeb.Controllers.Internal.ComplianceController, as: InternalComplianceController
  alias YagyeCoreWeb.Controllers.Internal.MerchantRegistrationsController
  alias YagyeCoreWeb.Controllers.Internal.MerchantsController, as: InternalMerchantsController

  alias YagyeCoreWeb.Controllers.Internal.ReconciliationController,
    as: InternalReconciliationController

  alias YagyeCoreWeb.Controllers.Internal.LeadsController, as: InternalLeadsController
  alias YagyeCoreWeb.Controllers.Internal.PayoutDestinationsController

  alias YagyeCoreWeb.Controllers.Internal.PayoutRecipientsController,
    as: InternalPayoutRecipientsController

  alias YagyeCoreWeb.Controllers.Internal.PayoutsController, as: InternalPayoutsController
  alias YagyeCoreWeb.Controllers.Internal.RefundApprovalsController
  alias YagyeCoreWeb.Controllers.Internal.SettlementBatchApprovalsController
  alias YagyeCoreWeb.Controllers.Internal.SettlementControlsController

  alias YagyeCoreWeb.Controllers.Internal.PaymentLinksController,
    as: InternalPaymentLinksController

  alias YagyeCoreWeb.Controllers.Internal.InvoicesController, as: InternalInvoicesController
  alias YagyeCoreWeb.Controllers.Internal.InvoiceViewController
  alias YagyeCoreWeb.Controllers.Internal.ReceiptViewController

  alias YagyeCoreWeb.Controllers.Internal.CheckoutSessionsController,
    as: InternalCheckoutSessionsController

  alias YagyeCoreWeb.Controllers.Internal.CheckoutAnalyticsController
  alias YagyeCoreWeb.Controllers.Internal.CheckoutConfigController
  alias YagyeCoreWeb.Controllers.Internal.CheckoutTemplateController

  alias YagyeCoreWeb.Controllers.Internal.CustomersController, as: InternalCustomersController

  alias YagyeCoreWeb.Controllers.Internal.DashboardController, as: InternalDashboardController
  alias YagyeCoreWeb.Controllers.Internal.PricingController, as: InternalPricingController
  alias YagyeCoreWeb.Controllers.Internal.ProviderConnectionsController
  alias YagyeCoreWeb.Controllers.Internal.ReceiptSettingsController

  alias YagyeCoreWeb.Controllers.Internal.SettlementBatchesController,
    as: InternalSettlementBatchesController

  alias YagyeCoreWeb.Controllers.Internal.ActivityController, as: InternalActivityController
  alias YagyeCoreWeb.Controllers.Internal.BankStatementsController
  alias YagyeCoreWeb.Controllers.Internal.DisputesController, as: InternalDisputesController
  alias YagyeCoreWeb.Controllers.Internal.EscrowController
  alias YagyeCoreWeb.Controllers.Internal.KybController
  alias YagyeCoreWeb.Controllers.Internal.PayoutLedgerAuditController
  alias YagyeCoreWeb.Controllers.Internal.RefundsController, as: InternalRefundsController
  alias YagyeCoreWeb.Controllers.Internal.ReservesController, as: InternalReservesController
  alias YagyeCoreWeb.Controllers.Internal.SplitRulesController
  alias YagyeCoreWeb.Controllers.Internal.WebhookEventsController

  alias YagyeCoreWeb.Controllers.Fx.FxRateController
  alias YagyeCoreWeb.Controllers.Invoices.InvoiceController
  alias YagyeCoreWeb.Controllers.Merchants.MerchantController
  alias YagyeCoreWeb.Controllers.PaymentLinks.PaymentLinkController
  alias YagyeCoreWeb.Controllers.Payments.PaymentController
  alias YagyeCoreWeb.Controllers.Payouts.PayoutController
  alias YagyeCoreWeb.Controllers.Routing.RoutingConfigurationsController
  alias YagyeCoreWeb.Controllers.Routing.RoutingController
  alias YagyeCoreWeb.Controllers.Settlement.SettlementController

  alias YagyeCoreWeb.Controllers.Webhooks.{
    InternalWebhookEndpointsController,
    ProviderWebhookController,
    WebhookDeliveriesController,
    WebhookEndpointsController
  }

  # Internal service-to-service pipeline — portal → core ops actions.
  # Authenticated by X-Service-Token shared secret (see AuthenticateInternal plug).
  # Never exposed to merchants or the public internet (firewall rule in production).
  pipeline :internal do
    plug(:accepts, ["json"])
    plug(YagyeCoreWeb.Plugs.AuthenticateInternal)
  end

  # Provider-to-core inbound webhooks (no merchant auth, HMAC-verified in controller)
  pipeline :provider_webhooks do
    plug(:accepts, ["json"])
  end

  scope "/" do
    get("/health", YagyeCoreWeb.HealthController, :check)
    get("/metrics", YagyeCoreWeb.MetricsController, :index)
  end

  scope "/provider-webhooks" do
    pipe_through(:provider_webhooks)
    # Native rail + simulator: platform-level credential, HMAC-SHA256
    post("/:provider_code", ProviderWebhookController, :receive)
    # External PSPs (Model B): merchant-scoped credential, PSP-specific signature
    post("/:provider_code/merchant/:merchant_id", ProviderWebhookController, :receive_external)
  end

  # Spec and interactive docs (unauthenticated)
  scope "/api" do
    pipe_through(:api)
    get("/openapi", OpenApiSpex.Plug.RenderSpec, [])
  end

  scope "/" do
    get("/swaggerui", OpenApiSpex.Plug.SwaggerUI, path: "/api/openapi")
  end

  # Internal ops endpoints — portal → core (KYB disposition, etc.)
  scope "/internal" do
    pipe_through(:internal)

    post("/applications/:application_id/approve", ApplicationsController, :approve)
    post("/applications/:application_id/reject", ApplicationsController, :reject)
    post("/applications/:application_id/start-review", ApplicationsController, :start_review)

    # Self-service merchant signup — creates merchant + issues first test key atomically
    post("/merchant-registrations", MerchantRegistrationsController, :create)

    # Sales lead capture — called by Portal on form submission
    post("/leads", InternalLeadsController, :create)
    get("/leads", InternalLeadsController, :index)

    # Internal key provisioning — portal uses service token, not merchant API key
    post("/merchants/:code/keys", InternalApiKeysController, :create)
    delete("/merchants/:code/keys/:key_id", InternalApiKeysController, :delete)
    get("/merchants/:code/keys/:key_id/reveal", InternalApiKeysController, :reveal)

    # Ops-initiated payouts — portal approve action calls this after maker-checker
    post("/merchants/:merchant_code/payouts", InternalPayoutsController, :create)

    # Ledger integrity — paid payouts with no payout_completed entry
    get("/payouts/ledger-gaps", PayoutLedgerAuditController, :index)

    # Ops — inbound provider webhooks (MoMo, Paystack, Stripe, Simulator, …)
    get("/webhook-events", WebhookEventsController, :index)
    get("/webhook-events/:id", WebhookEventsController, :show)

    # P13 — Routing rules management (Yagye ops + enterprise merchants at P16)
    get("/routing-rules", RoutingController, :index)
    post("/routing-rules", RoutingController, :create)
    get("/routing-rules/:id", RoutingController, :show)
    post("/routing-rules/:id/deactivate", RoutingController, :deactivate)

    # P13 — Routing configurations (graph-based editor)
    get("/routing-configurations", RoutingConfigurationsController, :index)
    post("/routing-configurations", RoutingConfigurationsController, :create)
    get("/routing-configurations/:id", RoutingConfigurationsController, :show)
    patch("/routing-configurations/:id", RoutingConfigurationsController, :update)
    post("/routing-configurations/:id/publish", RoutingConfigurationsController, :publish)

    # Provider connections — merchant links to external PSPs (Model B)
    get("/merchants/:merchant_code/provider-connections", ProviderConnectionsController, :index)
    post("/merchants/:merchant_code/provider-connections", ProviderConnectionsController, :create)
    patch("/provider-connections/:id", ProviderConnectionsController, :update)
    post("/provider-connections/:id/deactivate", ProviderConnectionsController, :deactivate)

    # Receipt settings — merchant controls what appears on public receipts
    get("/merchants/:merchant_code/receipt-settings", ReceiptSettingsController, :show)
    put("/merchants/:merchant_code/receipt-settings", ReceiptSettingsController, :update)

    # P16 — Hosted checkout (called by yagye_checkout service)
    post("/checkout/sessions/from-link", CheckoutController, :create_from_link)
    get("/checkout/sessions/by-token", CheckoutController, :session_by_token)
    get("/checkout/sessions/:public_id/fee", CheckoutController, :fee_estimate)
    post("/checkout/sessions/:public_id/pay", CheckoutController, :pay)
    get("/checkout/payments/:payment_public_id/state", CheckoutController, :payment_state)

    post(
      "/checkout/payments/:payment_public_id/simulate_transfer",
      CheckoutController,
      :simulate_transfer
    )

    post("/checkout/sessions/:public_id/complete", CheckoutController, :complete)

    get(
      "/checkout/sessions/:public_id/card-capture-context",
      CheckoutController,
      :card_capture_context
    )

    # Compliance — portal ops view (read and write via service token)
    get(
      "/merchants/:merchant_id/beneficial-owners",
      InternalComplianceController,
      :list_beneficial_owners
    )

    post(
      "/merchants/:merchant_id/beneficial-owners",
      InternalComplianceController,
      :add_beneficial_owner
    )

    get("/merchants/:merchant_id/documents", InternalComplianceController, :list_documents)

    patch(
      "/merchants/:merchant_id/documents/:document_id/review",
      InternalComplianceController,
      :review_document
    )

    get(
      "/merchants/:merchant_id/screening-status",
      InternalComplianceController,
      :screening_status
    )

    # KYB merchant self-service (portal → core, called on merchant's behalf)
    get("/merchants/:merchant_code/kyb-status", KybController, :show_kyb_status)
    patch("/merchants/:merchant_code/kyb-profile", KybController, :update_kyb_profile)
    put("/merchants/:merchant_code/contacts", KybController, :upsert_contact)
    put("/merchants/:merchant_code/addresses/:address_type", KybController, :upsert_address)
    post("/merchants/:merchant_code/documents", KybController, :upload_document)
    post("/merchants/:merchant_code/documents/upload-intent", KybController, :upload_intent)
    patch("/documents/:id/confirm-upload", KybController, :confirm_upload)
    post("/documents/:id/scan-complete", KybController, :scan_complete)
    get("/documents/:id/download-url", KybController, :download_url)
    delete("/merchants/:merchant_code/documents/:document_id", KybController, :delete_document)
    post("/merchants/:merchant_code/service-agreements", KybController, :accept_agreement)

    # Ops-initiated full KYB approval (enforces 25% UBO screening threshold)
    post("/merchants/:merchant_code/kyb-approve", InternalMerchantsController, :kyb_approve)

    post(
      "/merchants/:merchant_code/kyb-start-review",
      InternalMerchantsController,
      :kyb_start_review
    )

    post(
      "/merchants/:merchant_code/enable-sandbox",
      InternalMerchantsController,
      :enable_sandbox
    )

    post("/merchants/:merchant_code/suspend", InternalMerchantsController, :suspend)
    post("/merchants/:merchant_code/reactivate", InternalMerchantsController, :reactivate)
    get("/payments/:id/events", InternalMerchantsController, :payment_events)

    post("/merchants/:merchant_code/kyb-resubmit", KybController, :resubmit)

    # Reconciliation — ops view of breaks per merchant and cross-merchant
    get(
      "/merchants/:merchant_id/reconciliation-breaks",
      InternalReconciliationController,
      :list_breaks
    )

    get("/reconciliation-breaks/:id", InternalReconciliationController, :get_break)

    post(
      "/reconciliation-breaks/:id/propose-adjustment",
      InternalReconciliationController,
      :propose_adjustment
    )

    post(
      "/adjustment_approvals/:break_id/approve",
      InternalReconciliationController,
      :approve_adjustment
    )

    post(
      "/adjustment_approvals/:break_id/reject",
      InternalReconciliationController,
      :reject_adjustment
    )

    get("/reconciliation-breaks", InternalReconciliationController, :list_all_breaks)

    # Bank statement ingestion — ops uploads CSV-parsed lines for reconciliation
    get("/bank-statements", BankStatementsController, :index)
    post("/bank-statements", BankStatementsController, :create)
    get("/bank-statements/:id", BankStatementsController, :show)

    # MNO settlement report upload — ops uploads CSV from a real MNO, triggers recon run
    post("/settlement-reports/upload", InternalReconciliationController, :upload_report)

    # Settlement controls + dispatch approvals (portal → core)
    get("/merchants/:merchant_id/settlement-controls", SettlementControlsController, :show)
    put("/merchants/:merchant_id/settlement-controls", SettlementControlsController, :upsert)

    # Disputes — evidence submission + ops resolution (portal → core)
    post("/payments/:payment_id/disputes", InternalDisputesController, :create)
    post("/disputes/:id/evidence", InternalDisputesController, :submit_evidence)
    post("/disputes/:id/resolve", InternalDisputesController, :resolve)

    # Refunds — merchant-initiated via portal (service-token auth)
    post("/payments/:payment_id/refunds", InternalRefundsController, :create)
    get("/refunds/pending", RefundApprovalsController, :pending)
    post("/refunds/:id/approve", RefundApprovalsController, :approve)
    post("/refunds/:id/reject", RefundApprovalsController, :reject)

    # Payout recipients (portal → core, service-token authenticated)
    get("/merchants/:merchant_code/payout-recipients", InternalPayoutRecipientsController, :index)

    post(
      "/merchants/:merchant_code/payout-recipients",
      InternalPayoutRecipientsController,
      :create
    )

    delete(
      "/merchants/:merchant_code/payout-recipients/:id",
      InternalPayoutRecipientsController,
      :destroy
    )

    patch(
      "/merchants/:merchant_code/payout-recipients/:id",
      InternalPayoutRecipientsController,
      :update
    )

    post(
      "/merchants/:merchant_code/payout-recipients/:id/enable",
      InternalPayoutRecipientsController,
      :enable
    )

    post(
      "/merchants/:merchant_code/payout-recipients/:id/disable",
      InternalPayoutRecipientsController,
      :disable
    )

    # Payout destinations (portal → core, service-token authenticated)
    get("/merchants/:merchant_code/payout-destinations", PayoutDestinationsController, :index)
    post("/merchants/:merchant_code/payout-destinations", PayoutDestinationsController, :create)

    post(
      "/merchants/:merchant_code/payout-destinations/:id/set-default",
      PayoutDestinationsController,
      :set_default
    )

    delete(
      "/merchants/:merchant_code/payout-destinations/:id",
      PayoutDestinationsController,
      :deactivate
    )

    post(
      "/merchants/:merchant_code/payout-destinations/:id/reject",
      PayoutDestinationsController,
      :reject
    )

    post(
      "/merchants/:merchant_code/payout-destinations/:id/verify",
      PayoutDestinationsController,
      :verify
    )

    # Dashboard KPIs (portal ops view + merchant settlement summary)
    get("/dashboard/ops", InternalDashboardController, :ops_summary)

    get(
      "/merchants/:merchant_code/dashboard/settlement",
      InternalDashboardController,
      :merchant_settlement
    )

    post(
      "/settlement-batches/:batch_id/approve-dispatch",
      SettlementBatchApprovalsController,
      :approve
    )

    post(
      "/settlement-batches/:batch_id/reject-dispatch",
      SettlementBatchApprovalsController,
      :reject
    )

    # P16 — Payment links management (called by portal)
    get("/payment-links", InternalPaymentLinksController, :index)
    post("/payment-links", InternalPaymentLinksController, :create)
    get("/payment-links/:public_id", InternalPaymentLinksController, :show)
    patch("/payment-links/:public_id", InternalPaymentLinksController, :update)
    post("/payment-links/:public_id/deactivate", InternalPaymentLinksController, :deactivate)

    patch(
      "/payment-links/:public_id/checkout-layout",
      InternalPaymentLinksController,
      :update_checkout_layout
    )

    # P13 — Invoices (portal read/write via service token)
    get("/merchants/:merchant_code/invoices", InternalInvoicesController, :index)
    post("/invoices", InternalInvoicesController, :create)
    post("/invoices/presign-pdf", InternalInvoicesController, :presign_pdf)
    post("/invoices/pdf-view-url", InternalInvoicesController, :pdf_view_url)
    get("/invoices/:id", InternalInvoicesController, :show)
    get("/invoices/:public_id/view", InvoiceViewController, :show)
    get("/payments/:public_id/receipt", ReceiptViewController, :show)
    patch("/invoices/:id", InternalInvoicesController, :update)
    post("/invoices/:id/issue", InternalInvoicesController, :issue)
    post("/invoices/:id/void", InternalInvoicesController, :void)

    # P16 — Checkout Sessions (portal read-only via service token)
    get(
      "/merchants/:merchant_code/checkout-sessions/stats",
      InternalCheckoutSessionsController,
      :stats
    )

    get("/merchants/:merchant_code/checkout-sessions", InternalCheckoutSessionsController, :index)
    get("/checkout-sessions/:id", InternalCheckoutSessionsController, :show)

    # Checkout config — merchant-level payment method toggles + branding
    get("/merchants/:merchant_code/checkout-config", CheckoutConfigController, :show)
    patch("/merchants/:merchant_code/checkout-config", CheckoutConfigController, :update)

    patch(
      "/merchants/:merchant_code/checkout-config/logo",
      CheckoutConfigController,
      :update_logo
    )

    # Checkout template — merchant-level theme + component layout
    get("/merchants/:merchant_code/checkout-template", CheckoutTemplateController, :show)
    patch("/merchants/:merchant_code/checkout-template", CheckoutTemplateController, :update)

    # Checkout analytics — conversion funnel metrics
    get("/merchants/:merchant_code/checkout-analytics", CheckoutAnalyticsController, :show)

    # P11 — Customers (portal read-only via service token)
    get("/merchants/:merchant_code/customers", InternalCustomersController, :index)
    get("/customers/:id", InternalCustomersController, :show)
    get("/customers/:id/behaviour", InternalCustomersController, :behaviour)

    # Cross-domain activity feed
    get("/merchants/:merchant_code/activity", InternalActivityController, :index)

    # P9 — Settlement Batches (portal read-only via service token)
    get(
      "/merchants/:merchant_code/settlement-batches",
      InternalSettlementBatchesController,
      :index
    )

    get("/settlement-batches-info/:id", InternalSettlementBatchesController, :show)

    # Pricing — plan management and merchant assignment
    get("/pricing-plans", InternalPricingController, :list_plans)
    post("/pricing-plans", InternalPricingController, :create_plan)

    # Literal sub-paths must come before the /:plan_id wildcard or Phoenix will
    # match "default-requests" / "scheduled-default" as a plan_id.
    get("/pricing-plans/default-requests", InternalPricingController, :list_default_requests)

    get(
      "/pricing-plans/default-requests/:request_id",
      InternalPricingController,
      :get_default_request
    )

    post(
      "/pricing-plans/default-requests/:request_id/approve",
      InternalPricingController,
      :approve_default_request
    )

    post(
      "/pricing-plans/default-requests/:request_id/reject",
      InternalPricingController,
      :reject_default_request
    )

    # Approved-but-not-yet-applied default change (for merchant upcoming-change notice)
    get("/pricing-plans/scheduled-default", InternalPricingController, :get_scheduled_default)

    get("/pricing-plans/:plan_id", InternalPricingController, :get_plan)
    post("/pricing-plans/:plan_id/rules", InternalPricingController, :create_rule)
    post("/pricing-plans/:plan_id/activate", InternalPricingController, :activate_plan)
    # Maker-checker: request → peer approves/rejects → default applied (optionally scheduled)
    post(
      "/pricing-plans/:plan_id/request-default",
      InternalPricingController,
      :request_default_plan
    )

    get("/merchants/:merchant_code/pricing-plan", InternalPricingController, :get_merchant_plan)
    patch("/merchants/:merchant_code/pricing-plan", InternalPricingController, :assign_plan)
    get("/merchants/:merchant_code/fee-invoices", InternalPricingController, :list_fee_invoices)

    # Reserves — active policy + holds (portal read-only)
    get("/merchants/:merchant_code/reserves", InternalReservesController, :index)
    get("/merchants/:merchant_code/reserves/forecast", InternalReservesController, :forecast)
    post("/merchants/:merchant_code/reserves", InternalReservesController, :create_policy)
    post("/reserves/:id/approve", InternalReservesController, :approve_policy)
    post("/reserves/:id/deactivate", InternalReservesController, :deactivate_policy)
    post("/reserves/:id/acknowledge", InternalReservesController, :acknowledge_policy)
    get("/payments/:payment_id/reserve-hold", InternalReservesController, :payment_hold)

    # FX rates — no merchant context needed, read-only reference data
    get("/fx-rates", YagyeCoreWeb.Controllers.Fx.FxRateController, :index)

    # P15 — Webhook endpoints (portal → core via service token)
    post(
      "/merchants/:merchant_code/webhook-endpoints",
      InternalWebhookEndpointsController,
      :create
    )

    patch(
      "/merchants/:merchant_code/webhook-endpoints/:endpoint_id",
      InternalWebhookEndpointsController,
      :update
    )

    delete(
      "/merchants/:merchant_code/webhook-endpoints/:endpoint_id",
      InternalWebhookEndpointsController,
      :delete
    )

    post(
      "/merchants/:merchant_code/webhook-endpoints/:endpoint_id/test",
      InternalWebhookEndpointsController,
      :test
    )

    get(
      "/merchants/:merchant_code/webhook-endpoints/:endpoint_id/reveal",
      InternalWebhookEndpointsController,
      :reveal
    )

    post("/webhook-deliveries/retry", InternalWebhookEndpointsController, :retry_delivery)

    # P20 — Risk & ML: flagged payment case management
    alias YagyeCoreWeb.Controllers.Internal.RiskController
    get("/risk/flagged-payments", RiskController, :list_flagged)
    get("/risk/flagged-payments/:payment_id", RiskController, :show_case)
    post("/risk/flagged-payments/:payment_id/flag", RiskController, :flag)
    post("/risk/flagged-payments/:payment_id/dispose", RiskController, :dispose)

    # P20 — Screening hits cross-merchant view (ops compliance queue)
    get("/risk/screening-hits", RiskController, :list_screening_hits)
    post("/risk/screening-hits/:id/dispose", RiskController, :dispose_hit)

    # Escrow holds — buyer trust checkout management
    get("/escrow/holds", EscrowController, :index)
    get("/escrow/holds/:public_id", EscrowController, :show)
    post("/escrow/holds/:public_id/confirm-release", EscrowController, :confirm_release)
    post("/escrow/holds/:public_id/open-dispute", EscrowController, :open_dispute)
    post("/escrow/holds/:public_id/resolve-dispute", EscrowController, :resolve_dispute)

    # P16.6 — Split rules (portal + ops)
    get("/split-rules", SplitRulesController, :index)
    post("/split-rules", SplitRulesController, :create)
    get("/split-rules/:id", SplitRulesController, :show)
    post("/split-rules/:id/deactivate", SplitRulesController, :deactivate)
  end

  # v1 merchant-facing API
  scope "/v1" do
    pipe_through(:v1)

    resources "/payments", PaymentController, only: [:create, :show], param: "id" do
      get("/events", PaymentController, :events)
      post("/disputes", DisputeController, :create)
      post("/refunds", RefundController, :create)
    end

    get("/disputes/:id", DisputeController, :show)
    get("/refunds/:id", RefundController, :show)

    resources "/merchants", MerchantController, only: [:create, :show] do
      post("/approve", MerchantController, :approve)

      resources("/keys", ApiKeyController, only: [:create, :delete])

      post("/onboarding", ComplianceController, :submit_onboarding)
      post("/beneficial-owners", ComplianceController, :add_beneficial_owner)
      get("/beneficial-owners", ComplianceController, :list_beneficial_owners)
      put("/beneficial-owners/:id", ComplianceController, :update_beneficial_owner)
      delete("/beneficial-owners/:id", ComplianceController, :delete_beneficial_owner)
      post("/documents", ComplianceController, :upload_document)
      get("/documents", ComplianceController, :list_documents)
      get("/screening-status", ComplianceController, :screening_status)
    end

    # P11 — Customers & Account Verifications
    get("/customers", CustomerController, :index)
    get("/customers/:id", CustomerController, :show)
    get("/account-verifications", CustomerController, :verifications_index)
    get("/account-verifications/:id", CustomerController, :verifications_show)

    # P9 — Settlement Batches
    get("/settlement-batches", SettlementController, :batch_index)
    get("/settlement-batches/:id", SettlementController, :batch_show)

    # P12 — Settlements & Payouts
    get("/settlements", SettlementController, :index)
    get("/settlements/:id", SettlementController, :show)

    post("/payout-destinations", PayoutController, :create_destination)
    get("/payout-destinations", PayoutController, :destinations_index)
    get("/payout-destinations/:id", PayoutController, :destinations_show)

    post("/payout-recipients", PayoutController, :create_recipient)
    get("/payout-recipients", PayoutController, :recipients_index)
    get("/payout-recipients/:id", PayoutController, :recipients_show)
    patch("/payout-recipients/:id", PayoutController, :update_recipient)
    post("/payout-recipients/:id/enable", PayoutController, :enable_recipient)
    post("/payout-recipients/:id/disable", PayoutController, :disable_recipient)

    post("/payouts", PayoutController, :create)
    get("/payouts", PayoutController, :index)
    get("/payouts/:id", PayoutController, :show)

    # P15 — Outbound webhook endpoints (merchant self-service via their API key)
    post("/webhook-endpoints", WebhookEndpointsController, :create)
    patch("/webhook-endpoints/:endpoint_id", WebhookEndpointsController, :update)
    delete("/webhook-endpoints/:endpoint_id", WebhookEndpointsController, :delete)
    post("/webhook-endpoints/:endpoint_id/test", WebhookEndpointsController, :test)
    post("/webhook-deliveries/retry", WebhookDeliveriesController, :retry)

    # P13 — Invoices
    resources "/invoices", InvoiceController, only: [:create, :index, :show], param: "id" do
      post("/issue", InvoiceController, :issue)
      post("/void", InvoiceController, :void)
    end

    # P16 — Payment Links
    resources "/payment-links", PaymentLinkController,
      only: [:create, :index, :show],
      param: "id" do
      post("/deactivate", PaymentLinkController, :deactivate)
    end

    # P16 — Checkout Sessions (server-side create / read / expire)
    resources "/checkout-sessions", CheckoutSessionController,
      only: [:create, :index, :show],
      param: "id" do
      post("/expire", CheckoutSessionController, :expire)
    end

    # FX rates — current non-expired rates for display currency conversion
    get("/fx-rates", FxRateController, :index)
  end

  scope "/api", YagyeCoreWeb do
    pipe_through(:api)
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:yagye_core, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through([:fetch_session, :protect_from_forgery])

      live_dashboard("/dashboard", metrics: YagyeCoreWeb.Telemetry)
      forward("/mailbox", Plug.Swoosh.MailboxPreview)
    end
  end
end
