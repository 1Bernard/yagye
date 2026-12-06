defmodule Simulator.Web.Router do
  use Phoenix.Router, helpers: false

  import Phoenix.Controller
  import Phoenix.LiveView.Router

  pipeline :api do
    plug(:accepts, ["json"])
    plug(Simulator.Web.Plugs.AuthenticateAccount)
  end

  pipeline :browser do
    plug(:accepts, ["html"])
    plug(:fetch_session)
    plug(:fetch_live_flash)
    plug(:put_root_layout, html: {Simulator.Web.Layouts, :admin})
    plug(:protect_from_forgery)

    plug(:put_secure_browser_headers, %{
      "content-security-policy" =>
        "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self' ws: wss:; font-src 'self';"
    })
  end

  pipeline :admin_auth do
    plug(Simulator.Web.Plugs.AuthenticateAdmin)
  end

  # ── Health check (unauthenticated — used by blackbox probe and Docker healthcheck) ──

  scope "/", Simulator.Web.Controllers do
    get("/health", HealthController, :check)
  end

  # ── Provider API (authenticated with x-api-key) ───────────────────────────────

  scope "/", Simulator.Web.Controllers do
    pipe_through(:api)

    post("/charges", ChargeController, :create)
    get("/charges/:ref", ChargeController, :show)

    post("/charges/:ref/refunds", RefundController, :create)
    get("/refunds/:ref", RefundController, :show)

    post("/charges/:ref/dispute", DisputeController, :create)
    post("/charges/:ref/dispute/retract", DisputeController, :retract)

    post("/charges/:ref/escrow/confirm", EscrowController, :confirm)
    post("/charges/:ref/escrow/dispute", EscrowController, :dispute)

    post("/name-enquiry", NameEnquiryController, :create)

    post("/transfers", TransferController, :create)

    get("/settlement-reports", SettlementReportController, :show)
    get("/bank-statements", BankStatementController, :show)

    post("/disbursements", DisbursementController, :create)
  end

  # ── OpenAPI spec (unauthenticated — it's a dev tool) ─────────────────────────

  scope "/api" do
    pipe_through([:browser])

    get("/openapi", OpenApiSpex.Plug.RenderSpec, spec: Simulator.Web.ApiSpec)
    get("/swaggerui", OpenApiSpex.Plug.SwaggerUI, path: "/api/openapi")
  end

  # ── LiveView admin (protected by SIMULATOR_ADMIN_SECRET HTTP Basic Auth) ─────

  scope "/admin", Simulator.Web do
    pipe_through([:browser, :admin_auth])

    live("/scenarios", Live.ScenarioLive, :index)
    live("/charges", Live.ChargeLive, :index)
    live("/disbursements", Live.DisbursementLive, :index)
    live("/simulate", Live.SimulationLive, :index)
    live("/test-data", Live.TestDataLive, :index)

    # Unauthenticated CSV download — used by the admin UI bank statement button
    get("/bank-statements/csv", Controllers.BankStatementController, :admin_csv)
  end

  scope "/", Simulator.Web do
    pipe_through(:browser)

    get("/", Controllers.RootController, :index)
  end
end
