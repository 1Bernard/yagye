# frozen_string_literal: true

module Payments
  class SettlementsController < ApplicationController
    def index
      authorize PortalSettlement, :index?
      base = policy_scope(PortalSettlement)

      # Ops: explicit mode dropdown (live/simulation/all); merchant: locked to portal mode
      mode_filter = current_user.internal_staff? ? params[:mode].presence_in(%w[live simulation all]) || "live" : nil
      if current_user.internal_staff?
        query_mode = mode_filter == "all" ? nil : mode_filter
      else
        base = base.for_portal_mode(Current.mode || "live")
        query_mode = nil
      end

      base_scope = Payments::SettlementsQuery.with_merchant_name(base)
      filtered   = Payments::SettlementsQuery.new(base_scope).call(
        state: params[:state], from: params[:from], to: params[:to], mode: query_mode, q: params[:q]
      )
      pagy, settlements = pagy(filtered, limit: 25)
      core_result   = CoreApiClient.new.get_ops_settlement_dashboard
      ops_dashboard = core_result.success? ? core_result.body : {}
      stats_scope   = Payments::SettlementsQuery.new(base).call(mode: query_mode)
      render Payments::Settlements::IndexView.new(
        settlements:   settlements,
        pagy:          pagy,
        state_filter:  params[:state],
        mode_filter:   mode_filter,
        query:         params[:q],
        from:          params[:from],
        to:            params[:to],
        stats:         settlement_stats(stats_scope),
        ops_dashboard: ops_dashboard
      )
    end

    def filter
      authorize PortalSettlement, :index?
      render Payments::Settlements::FilterView.new(
        state: params[:state],
        query: params[:q],
        from:  params[:from],
        to:    params[:to]
      )
    end

    def show
      settlement = find_owned!(PortalSettlement)
      authorize settlement
      merchant = PortalMerchant.find_by(merchant_code: settlement.merchant_code)
      breaks = []
      if settlement.merchant_code.present? && merchant
        result = CoreApiClient.new.list_reconciliation_breaks(settlement.merchant_code)
        breaks = result.success? ? (result.body["data"] || []) : []
      end
      render Payments::Settlements::ShowView.new(settlement: settlement, breaks: breaks, merchant: merchant)
    end

    private

    def settlement_stats(scope)
      mtd_start = Time.current.beginning_of_month
      {
        settled_mtd: scope.where(state: "reconciled")
                          .where("period_end >= ?", mtd_start)
                          .sum(:expected_net),
        pending:     scope.where(state: %w[pending processing]).count,
        reconciled:  scope.where(state: "reconciled").count,
        disputed:    scope.where(state: "disputed").count
      }
    end
  end
end
