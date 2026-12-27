# frozen_string_literal: true

module Payments
  class TransactionsController < ApplicationController
    XLSX_TYPE = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"

    def index
      authorize Payment, :index?
      base_scope    = policy_scope(Payment)
      @is_ops       = current_user.internal_staff?
      @can_export   = policy(Payment).export?
      @can_view_pii = policy(Payment).view_customer_pii?

      query_scope = @is_ops ? Payments::TransactionsQuery.with_merchant_name(base_scope) : base_scope

      f = filters
      base_filtered = Payments::TransactionsQuery.new(query_scope).call(f)
      @filtered = Payments::PaymentFilterTranslator.apply(
        base_filtered, f[:vqb_conditions], merchant: !@is_ops
      )

      respond_to do |format|
        format.html do
          pagy, payments = pagy(@filtered, limit: 25)
          saved = SavedFilter.visible_to(current_user).where(namespace: "Payments").order(created_at: :desc).to_a
          render Payments::IndexView.new(
            payments:           payments,
            pagy:               pagy,
            stats:              payment_stats(mode_scoped_base),
            show_merchant:      @is_ops,
            can_view_pii:       @can_view_pii,
            can_export:         @can_export,
            status_filter:      params[:status],
            method_filter:      params[:method],
            provider_filter:    params[:provider],
            mode_filter:        @is_ops ? normalize_ops_mode(params[:mode]) : nil,
            from:               params[:from],
            to:                 params[:to],
            date_op:            params[:date_op],
            date_last_n:        params[:date_last_n],
            date_last_unit:     params[:date_last_unit],
            currency_filter:    params[:currency],
            risk_filter:        params[:risk],
            amount_min:         params[:amount_min],
            amount_max:         params[:amount_max],
            query:               params[:q],
            payments_stream_key: payments_stream_key,
            filters_conditions:  f[:vqb_conditions],
            saved_filters:       saved
          )
        end
        format.csv do
          return redirect_to payments_path, alert: "Export not permitted." unless @can_export
          stream_csv_export(@filtered)
        end
        format.xlsx do
          return redirect_to payments_path, alert: "Export not permitted." unless @can_export
          send_export_data(Exports::ExcelExport, @filtered, XLSX_TYPE, "xlsx")
        end
      end
    end

    def filter
      authorize Payment, :index?
      saved = current_user.saved_filters.where(namespace: "Payments").order(created_at: :desc).to_a
      vqb  = params[:filters].present? ? params[:filters].map { |f| f.permit(:field, :op, :value).to_h } : []
      render Payments::FilterView.new(
        query:         params[:q],
        status:        params[:status],
        method:        params[:method],
        provider:      params[:provider],
        from:          params[:from],
        to:            params[:to],
        currency:      params[:currency],
        saved_filters: saved,
        conditions:    vqb,
        merchant:      !current_user.internal_staff?
      )
    end

    def show
      payment = find_payment!
      authorize payment

      events      = []
      reserve_hold = nil

      if payment.core_payment_id.present?
        client       = CoreApiClient.new
        events_r     = client.get_payment_events(payment.core_payment_id)
        hold_r       = client.get_payment_reserve_hold(payment.core_payment_id)
        events       = events_r.body["data"] || [] if events_r.success?
        reserve_hold = hold_r.body if hold_r.success? && hold_r.body.present?
      end

      dispute = payment.core_payment_id.present? \
        ? Dispute.for_merchant(current_user.merchant_code).find_by(core_payment_id: payment.core_payment_id)
        : nil

      render Payments::ShowView.new(
        payment:              payment,
        events:               events,
        can_refund:           policy(payment).refund?,
        can_view_pii:         policy(payment).view_customer_pii?,
        other_payments:       customer_other_payments(payment),
        dispute:              dispute,
        reserve_hold:         reserve_hold,
        can_simulate_dispute: policy(payment).simulate_dispute? && payment.status == "paid" && dispute.nil?
      )
    end

    def refund_modal
      payment = find_payment!
      authorize payment, :refund?
      render Payments::RefundModalView.new(payment: payment)
    end

    def simulate_dispute_modal
      payment = find_payment!
      authorize payment, :simulate_dispute?
      render Payments::SimulateDisputeModalView.new(payment: payment)
    end

    def simulate_dispute
      payment = find_payment!
      authorize payment, :simulate_dispute?

      reason = params[:reason].presence_in(%w[fraud duplicate not_received unrecognised]) || "fraud"
      result = CoreApiClient.new.create_dispute(payment.core_payment_id, reason: reason, network: "simulator")

      if result.success?
        audit(action: "dispute.simulated", resource_type: "payment",
              outcome: "succeeded", resource_code: payment.core_payment_id,
              metadata: { reason: reason })
        redirect_to payment_path(payment),
                    notice: "Dispute simulated. It will appear in Disputes shortly once the event pipeline processes it."
      else
        redirect_to payment_path(payment), alert: "Could not simulate the dispute. Please try again."
      end
    end

    REFUND_ERROR_MESSAGES = {
      "payment_not_found"         => "Payment not found.",
      "not_refundable"            => "This payment cannot be refunded in its current state.",
      "amount_exceeds_original"   => "Refund amount cannot exceed the remaining refundable amount.",
      "insufficient_balance"      => "Insufficient merchant balance to cover this refund. Contact support.",
      "amount_required"           => "A refund amount is required.",
      "window_expired"            => "This payment is outside the refund window. Contact support to proceed.",
      "partial_refunds_disabled"  => "Partial refunds are not enabled for this merchant.",
      "refund_failed"             => "Refund could not be processed. Please try again."
    }.freeze

    def refund
      payment = find_payment!
      authorize payment, :refund?
      amount = params[:amount].present? ? (params[:amount].to_f * 100).round : payment.amount
      result = CoreApiClient.new.create_refund(
        payment.core_payment_id,
        amount:       amount,
        reason:       params[:reason].to_s.strip.presence || "requested_by_merchant",
        initiated_by: current_user.user_code
      )
      if result.success?
        refund_state = result.body["state"]
        new_payment_status = if refund_state == "pending_approval"
          payment.status  # portal status unchanged — payment not yet refunded
        elsif amount < payment.amount
          "partially_refunded"
        else
          "refunded"
        end
        payment.update_columns(status: new_payment_status)
        audit(action: "refund.initiated", resource_type: "payment",
              outcome: "succeeded", resource_code: payment.core_payment_id,
              metadata: { amount: amount, reason: params[:reason].to_s.strip.presence,
                          pending_approval: refund_state == "pending_approval" })
        if refund_state == "pending_approval"
          redirect_to payment_path(payment),
            notice: "Refund submitted for ops approval. It will be processed once approved."
        else
          redirect_to payment_path(payment), notice: "Refund initiated successfully."
        end
      else
        audit(action: "refund.initiated", resource_type: "payment",
              outcome: "failed", resource_code: payment.core_payment_id)
        error_code = result.body&.dig("error", "code") || result.error_code.to_s
        message = REFUND_ERROR_MESSAGES.fetch(error_code, result.error_message.presence || "Refund could not be processed.")
        redirect_to payment_path(payment), alert: message
      end
    end

    private

    def find_payment!
      scope = current_user.internal_staff? ? Payment.all : Payment.for_merchant(current_user.merchant_code)
      record = scope.find_by(id: params[:id]) || scope.find_by(core_payment_id: params[:id])
      raise ActiveRecord::RecordNotFound unless record
      record
    end

    def stream_csv_export(scope)
      filename = "payments-#{Date.current.iso8601}.csv"
      headers["Content-Type"]        = "text/csv; charset=utf-8"
      headers["Content-Disposition"] = "attachment; filename=\"#{filename}\""
      headers["X-Accel-Buffering"]   = "no"  # prevent Nginx from buffering the whole response

      exporter = Exports::CsvExport.new(records: scope, columns: export_columns)
      self.response_body = Enumerator.new { |y| exporter.stream { |line| y << line } }
    end

    def send_export_data(exporter_class, records, content_type, extension)
      opts = { records: records, columns: export_columns }
      opts[:title] = "Payments" if exporter_class.instance_method(:initialize).parameters.any? { |_, n| n == :title }
      data = exporter_class.new(**opts).call
      send_data data,
                type:        content_type,
                filename:    "payments-#{Date.current.iso8601}.#{extension}",
                disposition: "attachment"
    end

    def export_columns
      cols = {}
      cols["Merchant"]        = ->(p) { p.try(:merchant_name) || p.merchant_code } if @is_ops
      cols["Reference"]       = :reference
      cols["Date"]            = ->(p) { p.created_at.strftime("%Y-%m-%d %H:%M") }
      cols["Amount (GHS)"]    = ->(p) { "%.2f" % (p.amount / 100.0) }
      cols["Fee (GHS)"]       = ->(p) { p.fee_amount ? ("%.2f" % (p.fee_amount / 100.0)) : "" }
      cols["Net (GHS)"]       = ->(p) { p.net_amount ? ("%.2f" % (p.net_amount / 100.0)) : "" }
      cols["Currency"]        = :currency
      cols["Status"]          = :status
      cols["Provider"]        = :provider
      cols["Payment Method"]  = :payment_method
      if @can_view_pii
        cols["Customer MSISDN"] = :customer_msisdn
        cols["Customer Email"]  = :customer_email
      end
      cols["Mode"]            = :mode
      cols["Payment ID"]      = :core_payment_id
      cols
    end

    def filters
      base = params.permit(:status, :q, :from, :to, :provider, :method, :mode, :currency,
                           :date_op, :date_last_n, :date_last_unit, :risk, :amount_min, :amount_max)
                   .to_h.symbolize_keys
      vqb  = params[:filters].present? ? params[:filters].map { |f| f.permit(:field, :op, :value).to_h } : []
      base.merge(vqb_conditions: vqb)
    end

    def customer_other_payments(payment)
      return [] if payment.customer_msisdn.blank?
      scope = current_user.internal_staff? ? Payment.all : Payment.for_merchant(current_user.merchant_code)
      scope.where(customer_msisdn: payment.customer_msisdn)
           .where.not(id: payment.id)
           .order(created_at: :desc)
           .limit(5)
    rescue StandardError
      []
    end

    def payments_stream_key
      return nil if current_user.internal_staff?
      mode = Current.mode.presence || "live"
      "payments_#{current_user.merchant_code}_#{mode}"
    end

    def mode_scoped_base
      if @is_ops
        case normalize_ops_mode(params[:mode])
        when "live"       then policy_scope(Payment).where(mode: "live")
        when "simulation" then policy_scope(Payment).where(mode: Payment::TEST_MODES)
        else                   policy_scope(Payment)
        end
      else
        policy_scope(Payment).for_portal_mode(Current.mode || "live")
      end
    end

    def normalize_ops_mode(raw)
      return "simulation" if raw == "test"
      raw.presence_in(%w[live simulation all]) || "live"
    end

    def payment_stats(scope)
      currency = params[:currency].to_s.upcase
      currency = "GHS" unless %w[GHS USD EUR GBP].include?(currency)
      Payments::TransactionStatsQuery.new(scope, currency: currency).call
    end
  end
end
