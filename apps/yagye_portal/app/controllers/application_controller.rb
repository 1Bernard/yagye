class ApplicationController < ActionController::Base
  include Pundit::Authorization
  include Pagy::Method
  include PaperTrail::Rails::Controller
  include PortalAuditable

  allow_browser versions: :modern
  stale_when_importmap_changes

  around_action :log_request_json

  before_action :authenticate_user!
  before_action :verify_user_session
  before_action :set_current_user
  before_action :set_portal_mode
  before_action :set_locale
  before_action :set_paper_trail_whodunnit
  before_action :load_kyb_banner_progress
  before_action :load_setup_guide_progress
  before_action :enforce_ip_rules

  helper_method :kyb_banner_progress
  helper_method :setup_guide_progress

  after_action :verify_authorized, unless: :devise_controller?

  rescue_from Pundit::NotAuthorizedError,          with: :user_not_authorized
  rescue_from ActionController::InvalidAuthenticityToken, with: :handle_csrf_expiry

  # Enforces DB-backed session validity. A revoked or expired session token
  # results in an immediate sign-out, even if Devise's cookie is still valid.
  # Skipped for Devise controllers (sign-in, OTP challenge, etc.).
  def verify_user_session
    return unless user_signed_in? && !devise_controller?

    raw_token = session[:user_session_token]
    return unless raw_token.present?

    unless UserSession.find_active_by_token(raw_token)
      session.delete(:user_session_token)
      sign_out current_user
      redirect_to new_user_session_path, alert: "Your session has expired or been revoked. Please sign in again.",
                  status: :see_other
    end
  end

  private

  def set_locale
    db_locale  = user_signed_in? ? current_user.language_preference.presence_in(%w[en fr]) : nil
    I18n.locale = db_locale || session[:locale].presence_in(%w[en fr]) || I18n.default_locale
  end

  def set_current_user
    Current.user         = current_user
    Current.request_id   = request.request_id
    Current.ip_address   = request.remote_ip
    Current.user_agent   = request.user_agent
  end

  # Ops/internal_staff users see all modes (Current.mode = nil → no mode scope).
  # Merchant users are mode-scoped: session defaults to "test" on first visit.
  def set_portal_mode
    return unless current_user

    if current_user.internal_staff?
      Current.mode = nil
    else
      default_mode = (current_user.merchant_tier.to_i >= 3) ? "live" : "test"
      Current.mode = session[:portal_mode].presence_in(%w[test live]) || default_mode
      session[:portal_mode] = Current.mode
    end
  end

  # One structured JSON line per request → STDOUT → Docker log driver → Loki.
  # Uses around_action instead of a process_action.action_controller subscriber
  # because Rails 8.1 Evented subscribers are not reliably dispatched in Puma
  # worker threads (subscriber is registered but block never fires).
  def log_request_json
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
  ensure
    if Rails.env.production?
      begin
        unless request.path == "/up"
          duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round(2)
          status      = response.status rescue 500
          severity    = if status >= 500
            "error"
          elsif status >= 400
            "warning"
          else
            "info"
          end
          trace_id    = CorrelationId.current
          span_ctx    = OpenTelemetry::Trace.current_span.context
          span_id     = span_ctx.valid? ? span_ctx.hex_span_id : nil

          entry = {
            time:     Time.now.utc.iso8601(3),
            severity: severity,
            message:  "#{request.method} #{request.path} -> #{status} in #{duration_ms}ms",
            trace:    trace_id,
            trace_id: trace_id,
            span:     span_id,
            metadata: {
              service:       "yagye_portal",
              environment:   "prod",
              release:       ENV.fetch("RELEASE_SHA", "local"),
              host:          Socket.gethostname,
              request_id:    request.request_id,
              method:        request.method,
              path:          request.path,
              status:        status,
              duration_ms:   duration_ms,
              format:        request.format.symbol&.to_s,
              controller:    self.class.name,
              action:        action_name,
              merchant_code: current_user&.merchant_code,
              mode:          Current.mode,
              user_id:       current_user&.id
            }.compact
          }.compact

          STDOUT.write(entry.to_json + "\n")
        end
      rescue StandardError => e
        STDERR.write("REQ_LOG_ERR pid=#{$$}: #{e.class}: #{e.message}\n") rescue nil
      end
    end
  end

  # Stamps lograge JSON lines with user/merchant context so log entries
  # can be joined to audit_logs by user_id or merchant_code.
  def append_info_to_payload(payload)
    super
    payload[:merchant_code] = current_user&.merchant_code
    payload[:user_id]       = current_user&.id
    payload[:mode]          = Current.mode
  end

  def user_for_paper_trail
    current_user&.user_code
  end

  def after_sign_in_path_for(resource)
    UserAuditEvents::Record.call(user: resource, event_type: :signed_in, request: request)
    super
  end

  def user_not_authorized
    if request.headers["Turbo-Frame"].present?
      render Shared::NotAuthorizedFrameComponent.new(frame_id: request.headers["Turbo-Frame"]),
             layout: false, status: :forbidden
    else
      flash[:alert] = t("pundit.not_authorized")
      redirect_back_or_to root_path, status: :see_other
    end
  end

  # CSRF token mismatch — most likely the session expired (Devise timeoutable
  # resets the session, invalidating the token embedded in the open page).
  # A full redirect to sign_in with 303 tells Turbo Drive to do a top-level
  # GET navigation, clearing the stale page state entirely.
  def handle_csrf_expiry
    sign_out current_user if user_signed_in?
    redirect_to new_user_session_path, status: :see_other,
                alert: "Your session expired. Please sign in again."
  end

  # Decodes a SecureId-encoded param and raises RecordNotFound if invalid.
  # Use for integer-PK models whose IDs are exposed in URLs.
  def decode_id(model_class, param = params[:id])
    record = SecureId.decode(model_class, param)
    raise ActiveRecord::RecordNotFound unless record
    record
  end

  # Looks up a record by its primary key (UUID or string code) and verifies
  # merchant ownership. Raises RecordNotFound on missing or cross-merchant records.
  # Internal staff bypass the ownership check and see all records.
  def find_owned!(model_class, param = params[:id])
    pk  = model_class.primary_key
    record = model_class.find_by(pk => param)
    raise ActiveRecord::RecordNotFound unless record
    raise ActiveRecord::RecordNotFound unless merchant_owns?(record)

    record
  end

  def merchant_owns?(record)
    return true if current_user.internal_staff?
    return true unless record.respond_to?(:merchant_code)

    record.merchant_code == current_user.merchant_code
  end

  def not_implemented
    skip_authorization
    head :not_implemented
  end

  def load_kyb_banner_progress
    return unless current_user&.merchant_user?

    cached = session[:kyb_progress_cache]
    if cached && Time.at(cached["at"].to_i) > 5.minutes.ago
      @_kyb_banner_progress = KybProgress.new(cached["data"] || {})
      return
    end

    result = CoreApiClient.new.get_kyb_status(current_user.merchant_code)
    return if result.error_code == "network_error"

    data = result.success? ? result.body : {}
    session[:kyb_progress_cache] = { "data" => data, "at" => Time.current.to_i }
    @_kyb_banner_progress = KybProgress.new(data)
  rescue StandardError
    # Silently suppress — a missing banner is less harmful than a broken page.
  end

  def kyb_banner_progress = @_kyb_banner_progress

  def load_setup_guide_progress
    return unless current_user&.merchant_user?
    return unless Current.mode == "test"

    kyb_ok = kyb_banner_progress&.approved? || false
    @_setup_guide_progress = SetupGuideProgress.new(
      merchant_code: current_user.merchant_code,
      kyb_approved:  kyb_ok
    )
  rescue StandardError
    # Suppress — a missing guide is harmless.
  end

  def setup_guide_progress = @_setup_guide_progress

  def enforce_ip_rules
    return unless user_signed_in? && !devise_controller?
    return unless current_user.merchant_user?

    code = current_user.merchant_code
    return if code.blank?

    ip = request.remote_ip

    if PortalIpBlocklist.kept.for_merchant(code).any? { |r| ip_in_cidr?(ip, r.cidr) }
      sign_out current_user
      redirect_to new_user_session_path, alert: "Access denied.", status: :see_other and return
    end

    allowlist = PortalIpAllowlist.kept.for_merchant(code)
    if allowlist.any? && allowlist.none? { |r| ip_in_cidr?(ip, r.cidr) }
      sign_out current_user
      redirect_to new_user_session_path, alert: "Access denied.", status: :see_other
    end
  end

  def ip_in_cidr?(ip, cidr)
    IPAddr.new(cidr).include?(IPAddr.new(ip))
  rescue IPAddr::InvalidAddressError, IPAddr::AddressFamilyError
    false
  end

  def invalidate_kyb_banner_cache
    session.delete(:kyb_progress_cache)
  end

  # In dev, Core issues presigned URLs with its internal Docker hostname (e.g. floci:4566).
  # S3_PRESIGNED_URL_HOST rewrites that to a host the portal process can actually reach.
  # Filters an array of Core API hashes to only those matching the current portal mode.
  # Test mode shows simulation/sandbox records; live mode shows live records only.
  def filter_by_portal_mode(items)
    portal_mode = Current.mode || "live"
    if portal_mode == "live"
      items.select { |i| i["mode"] == "live" }
    else
      items.select { |i| Payment::TEST_MODES.include?(i["mode"]) }
    end
  end

  def merchant_balance_summary(merchant_code)
    Payouts::BalanceSummaryQuery.new(
      Payment.for_merchant(merchant_code),
      PortalPayout.for_merchant(merchant_code),
      settlement_relation: PortalSettlement.for_merchant(merchant_code)
    ).call
  end

  # Rewrites a presigned URL host for browser-facing redirects/client-side PUTs.
  # Uses S3_PRESIGNED_URL_HOST (must be reachable from the browser, e.g. localhost:4566).
  def rewrite_presigned_url(url)
    _rewrite_s3_host(url, ENV["S3_PRESIGNED_URL_HOST"].presence)
  end

  # Rewrites a presigned URL host for server-to-server PUTs (portal → Floci/S3).
  # Uses S3_SERVER_UPLOAD_HOST if set, falls back to S3_PRESIGNED_URL_HOST.
  def rewrite_server_presigned_url(url)
    override = ENV["S3_SERVER_UPLOAD_HOST"].presence || ENV["S3_PRESIGNED_URL_HOST"].presence
    _rewrite_s3_host(url, override)
  end

  private

  def _rewrite_s3_host(url, override)
    return url unless override

    uri          = URI.parse(url)
    override_uri = URI.parse(override.start_with?("http") ? override : "http://#{override}")
    uri.scheme   = override_uri.scheme
    uri.host     = override_uri.host
    uri.port     = override_uri.port
    uri.to_s
  end
end
