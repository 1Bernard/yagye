# frozen_string_literal: true

class DashboardController < ApplicationController
  def kyb_modal
    skip_authorization
    return head :not_found unless current_user&.merchant_user?

    render Dashboard::KybModalFrameView.new
  end

  def business_digest_drawer
    authorize :dashboard, :business_digest?

    code = current_user.merchant_code
    mode = Current.mode.presence || "live"
    return head :not_found unless mode == "live"

    advisory = MerchantAdvisory.latest_for(code)
    return head :not_found if advisory.nil?

    render Dashboard::BusinessDigestDrawerView.new(advisory: advisory)
  end

  def provider_split_breakdown
    authorize :dashboard, :index?
    provider_code = params[:provider_code].to_s
    return head :bad_request if provider_code.blank?

    rows = Payments::ProviderSplitQuery.new(payment_scope).call(provider_code: provider_code)

    total         = rows.sum { |r| r.total_volume.to_i }
    provider_name = Payment::PROVIDERS.fetch(provider_code, provider_code.humanize)
    color         = Payments::VolumeSummaryQuery::PROVIDER_COLORS.fetch(provider_code, "#9ca3af")

    render Dashboard::ProviderSplitDrawerView.new(
      provider_code: provider_code,
      provider_name: provider_name,
      color:         color,
      rows:          rows,
      total:         total
    )
  end

  VALID_PERIODS = %w[mtd 7d 30d 90d custom].freeze

  def index
    authorize :dashboard, :index?

    period     = resolve_period
    show_modal = show_kyb_onboarding_modal?

    scope        = payment_scope
    fx_currency  = resolve_fx_currency
    fx_corridor  = fetch_corridor_rates
    cookies[:fx_currency] = fx_currency

    summary      = Payments::VolumeSummaryQuery.new(scope, from: period[:from], to: period[:to], currency: fx_currency).call
    chart    = merchant_chart_data(period, currency: fx_currency) || { dates: summary[:chart_dates], values: summary[:chart_values] }
    advisory    = merchant_advisory_data
    ai_insight  = current_user.merchant_user? ? merchant_ai_insight_data : nil

    render Dashboard::IndexView.new(
      volume:             summary[:volume],
      net_volume:         summary[:net_volume],
      refunded_volume:    summary[:refunded_volume],
      refunded_count:     summary[:refunded_count],
      prev_volume:        summary[:prev_volume],
      tx_count:           summary[:tx_count],
      prev_tx_count:      summary[:prev_tx_count],
      success_count:      summary[:success_count],
      success_rate:       summary[:success_rate],
      pending_count:      summary[:pending_count],
      failed_count:       summary[:failed_count],
      disputes_count:     disputes_count,
      kyb_pending_count:  current_user.internal_staff? ? kyb_pending_count : nil,
      active_merchant_count: current_user.internal_staff? ? active_merchant_count(from: period[:from], to: period[:to]) : nil,
      chart_dates:        chart[:dates],
      chart_values:       chart[:values],
      provider_data:      summary[:provider_data],
      momo_provider_data: summary[:momo_provider_data],
      method_data:        summary[:method_data],
      recent_payments:    scope.recent.limit(8),
      fx_currency:        fx_currency,
      fx_rate:            fx_corridor.find { |r| r[:currency] == fx_currency },
      fx_corridor:        fx_corridor,
      is_ops:             current_user.internal_staff?,
      network_health:     network_health_data(scope),
      upcoming_payout:    upcoming_payout_data,
      payout_balance:     payout_balance_data,
      wallet_balance:     wallet_balance_data,
      feed_stream_key:    merchant_feed_stream_key,
      dashboard_api_keys: load_dashboard_api_keys,
      advisory_mode:      advisory&.dig(:mode),
      advisory:           advisory&.dig(:advisory),
      ai_insight:         ai_insight,
      show_kyb_modal:     show_modal,
      period:             period[:key],
      period_from:        period[:from].to_date,
      period_to:          period[:to].to_date
    )
  end

  private

  FX_CURRENCIES = %w[GHS USD EUR GBP].freeze

  def resolve_period
    key = params[:period].to_s
    key = "mtd" unless VALID_PERIODS.include?(key)
    now = Time.current

    if key == "custom"
      to   = parse_date_param(params[:to])   || Date.current
      from = parse_date_param(params[:from]) || (to - 30)
      to   = [to,   Date.current].min
      from = [from, to - 180].max
      from = from < to ? from : to - 1
      return { key: "custom", from: from.beginning_of_day, to: to.end_of_day }
    end

    from = case key
           when "7d"  then 7.days.ago
           when "30d" then 30.days.ago
           when "90d" then 90.days.ago
           else now.beginning_of_month
           end
    { key: key, from: from, to: now }
  end

  def parse_date_param(val)
    Date.parse(val.to_s)
  rescue ArgumentError, TypeError
    nil
  end

  def resolve_fx_currency
    requested = params[:fx_currency].to_s.upcase
    return requested if FX_CURRENCIES.include?(requested)

    stored = cookies[:fx_currency].to_s.upcase
    return stored if FX_CURRENCIES.include?(stored)

    "GHS"
  end

  def fetch_corridor_rates
    result = CoreApiClient.new.list_fx_rates
    return [] unless result.success?

    (result.body["data"] || [])
      .select { |r| r["base"] == "GHS" }
      .map { |r| { currency: r["quote"], rate: r["rate"].to_f } }
  rescue StandardError
    []
  end

  def payment_scope
    if current_user.internal_staff?
      Payment.where(mode: "live")
    else
      Payment.for_merchant(current_user.merchant_code)
             .for_portal_mode(Current.mode || "live")
    end
  end

  def disputes_count
    scope = current_user.internal_staff? ? Dispute.all : Dispute.for_merchant(current_user.merchant_code)
    scope.open.count
  rescue StandardError
    0
  end

  def kyb_pending_count
    PortalMerchantApplication.pending_review.count
  rescue StandardError
    0
  end

  def active_merchant_count(from:, to:)
    Payment.where(mode: "live", status: "paid")
           .where(paid_at: from..to)
           .distinct
           .count(:merchant_code)
  rescue StandardError
    0
  end

  def network_health_data(scope)
    Payments::NetworkHealthQuery.new(scope).call
  rescue StandardError
    []
  end

  def upcoming_payout_data
    payout_rel = current_user.internal_staff? ? PortalPayout.all : PortalPayout.for_merchant(current_user.merchant_code)
    Payouts::UpcomingPayoutQuery.new(payout_rel, is_ops: current_user.internal_staff?).call
  rescue StandardError
    nil
  end

  def payout_balance_data
    return nil if current_user.internal_staff?
    code = current_user.merchant_code
    merchant_balance_summary(code)
  rescue StandardError
    nil
  end

  def merchant_feed_stream_key
    return nil if current_user.internal_staff?
    mode = Current.mode.presence || "live"
    "dashboard_feed_#{current_user.merchant_code}_#{mode}"
  end

  # Returns pre-aggregated chart data from portal_daily_metrics when available.
  # Falls back to nil so the caller uses VolumeSummaryQuery's live aggregation.
  def merchant_chart_data(period, currency: "GHS")
    return nil if current_user.internal_staff?

    code  = current_user.merchant_code
    modes = (Current.mode || "live") == "live" ? [ "live" ] : Payment::TEST_MODES
    from  = period[:from].to_date
    to    = period[:to].to_date
    rows  = PortalDailyMetric.where(merchant_code: code, mode: modes, currency: currency)
                              .where(day: from..to)
                              .order(:day)
    return nil unless rows.any?

    by_day = rows.group_by(&:day)
    days   = (to - from).to_i + 1
    dates  = (0...days).map { |i| (from + i).strftime("%-d %b") }
    values = (0...days).map { |i| (by_day[from + i]&.sum(&:gross_volume) || 0) / 100.0 }
    { dates: dates, values: values }
  rescue StandardError
    nil
  end

  # Loads the merchant's active test/simulation API keys for the dashboard widget.
  # Only called in non-live mode so it never adds latency for live merchants.
  # Returns at most 2 keys (one public, one secret) ordered by kind asc.
  def load_dashboard_api_keys
    return [] if current_user.internal_staff?
    mode = Current.mode.presence || "live"
    return [] if mode == "live"

    PortalApiKey.where(merchant_code: current_user.merchant_code, mode: mode)
                .active
                .order(kind: :asc) # "publishable" sorts before "secret" alphabetically
                .limit(4)
  rescue StandardError
    []
  end

  def show_kyb_onboarding_modal?
    return false unless current_user.merchant_user?
    return false unless current_user.sign_in_count == 1

    mc = current_user.merchant_code
    return false unless mc.present?

    app = PortalMerchantApplication.find_by(merchant_code: mc)
    app.nil? || (!app.approved? && !app.pending?)
  end

  def merchant_ai_insight_data
    code = current_user.merchant_code
    return nil unless code.present?

    MerchantAiInsight.find_by(merchant_code: code)
  rescue StandardError
    nil
  end

  def merchant_advisory_data
    return nil if current_user.internal_staff?

    mode     = Current.mode.presence || "live"
    advisory = mode == "live" ? MerchantAdvisory.latest_for(current_user.merchant_code) : nil
    { mode: mode, advisory: advisory }
  rescue StandardError
    nil
  end

  def wallet_balance_data
    return nil if current_user.internal_staff?

    code  = current_user.merchant_code
    modes = (Current.mode || "live") == "live" ? [ "live" ] : Payment::TEST_MODES
    rows  = PortalMerchantBalance.for_merchant(code, mode: modes).to_a
    return nil if rows.empty?

    currency  = rows.first.currency
    available = rows.sum(&:available)
    pending   = rows.sum(&:pending)
    in_transit = rows.sum(&:in_transit)
    reserved  = rows.sum(&:reserved)
    return nil if (available + pending + in_transit + reserved).zero?

    { available: available, pending: pending, in_transit: in_transit,
      reserved: reserved, currency: currency }
  rescue StandardError
    nil
  end
end
