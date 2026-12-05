# frozen_string_literal: true

module Payments
  class SettlementBatchesController < ApplicationController
    def index
      authorize :settlement_batch, :index?, policy_class: SettlementBatchPolicy
      return redirect_to(payouts_path) unless current_user.internal_staff?

      result   = core.list_settlement_batches(merchant_code: current_user.merchant_code)
      all      = result.success? ? (result.body["data"] || []) : []
      batches  = all
      dash     = core.get_merchant_settlement_dashboard(current_user.merchant_code)
      summary  = dash.success? ? dash.body : {}
      render Payments::SettlementBatches::IndexView.new(batches: batches, summary: summary)
    end

    def show
      authorize :settlement_batch, :index?, policy_class: SettlementBatchPolicy
      return redirect_to(payouts_path) unless current_user.internal_staff?

      result = core.get_settlement_batch(params[:id])
      return redirect_to(settlement_batches_path, alert: "Batch not found.") unless result.success?

      render Payments::SettlementBatches::ShowView.new(batch: result.body)
    end

    private

    def core
      @core ||= CoreApiClient.new
    end

    def filter_by_portal_mode(batches)
      if (Current.mode || "live") == "live"
        batches.select { |b| b["mode"] == "live" }
      else
        batches.select { |b| Payment::TEST_MODES.include?(b["mode"]) }
      end
    end
  end
end
