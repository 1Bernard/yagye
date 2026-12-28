# frozen_string_literal: true

module Payments
  class CustomersController < ApplicationController
    def index
      authorize :customer, :index?, policy_class: CustomerPolicy

      if current_user.internal_staff?
        redirect_to merchants_path,
          alert: "Select a merchant to view their customers."
        return
      end

      result    = core.list_customers(merchant_code: current_user.merchant_code)
      customers = result.success? ? (result.body["data"] || []) : []
      customers = filter_customers(customers)
      customers = filter_by_via(customers)
      customers = filter_by_kyc_tier(customers)

      # merchant_customer_ref is the MoMo MSISDN for mobile-money customers —
      # the same value stored as payment.customer_msisdn. c["msisdn"] is the
      # separately-collected contact phone, which can differ.
      refs     = customers.filter_map { |c| c["merchant_customer_ref"] }.uniq
      query    = Payments::CustomerStatsQuery.new(payment_scope)
      stats    = query.call(refs: refs)
      networks = query.primary_networks(refs: refs)

      render Payments::Customers::IndexView.new(
        customers: customers,
        query:     params[:q],
        via:       params[:via],
        kyc_tier:  params[:kyc_tier],
        stats:     stats,
        networks:  networks
      )
    end

    def show
      authorize :customer, :show?, policy_class: CustomerPolicy
      result = core.get_customer(params[:id])
      return redirect_to(customers_path, alert: "Customer not found.") unless result.success?

      customer  = result.body
      ref       = customer["merchant_customer_ref"]
      query     = Payments::CustomerStatsQuery.new(payment_scope)
      stat      = ref.present? ? query.call(refs: [ ref ])[ref] : nil
      network   = ref.present? ? query.primary_networks(refs: [ ref ])[ref] : nil
      beh_res   = core.get_customer_behaviour(params[:id])
      behaviour = beh_res.success? ? beh_res.body : nil

      render Payments::Customers::ShowView.new(
        customer:  customer,
        stat:      stat,
        network:   network,
        behaviour: behaviour
      )
    end

    def ai_insight
      authorize :customer, :show?, policy_class: CustomerPolicy

      result = core.get_customer(params[:id])
      return head :not_found unless result.success?

      customer = result.body
      beh_res  = core.get_customer_behaviour(params[:id])
      behaviour = beh_res.success? ? beh_res.body : nil

      merchant_code = current_user.merchant_code
      insight = CustomerAiInsight.find_or_initialize_by(
        merchant_code: merchant_code,
        customer_id:   params[:id]
      )

      if insight.new_record? || insight.stale?
        query = Payments::CustomerStatsQuery.new(payment_scope)
        ref   = customer["merchant_customer_ref"]
        stat  = ref.present? ? query.call(refs: [ ref ])[ref] : nil

        insight = ::Customers::InsightService.new(
          merchant_code: merchant_code,
          customer:      customer.merge("behaviour" => behaviour),
          behaviour:     behaviour,
          stat:          stat
        ).call
      end

      customer_with_behaviour = customer.merge("behaviour" => behaviour)

      render Payments::Customers::AiInsightDrawerView.new(
        customer: customer_with_behaviour,
        insight:  insight
      )
    end

    private

    def payment_scope
      if current_user.internal_staff?
        Payment.all
      else
        Payment.for_merchant(current_user.merchant_code)
               .for_portal_mode(Current.mode || "live")
      end
    end

    def customers_from_payments
      seen = {}
      payment_scope
        .where("(customer_email IS NOT NULL AND customer_email <> '') OR (customer_msisdn IS NOT NULL AND customer_msisdn <> '')")
        .select(:customer_email, :customer_msisdn)
        .order(created_at: :desc)
        .each_with_object([]) do |p, arr|
          ref = p.customer_email.presence || p.customer_msisdn.presence
          next unless ref
          next if seen.key?(ref)
          seen[ref] = true
          arr << {
            "id"                    => nil,
            "object"                => "customer",
            "merchant_customer_ref" => ref,
            "first_seen_via"        => "api",
            "name"                  => nil,
            "email"                 => p.customer_email.presence,
            "msisdn"                => p.customer_msisdn.presence,
            "kyc_tier"              => "tier_1",
            "kyc_verified_at"       => nil,
            "inserted_at"           => nil
          }
        end
    end

    def filter_customers(customers)
      return customers if params[:q].blank?

      q = params[:q].to_s.downcase
      customers.select do |c|
        [ c["merchant_customer_ref"], c["id"], c["name"], c["msisdn"], c["email"] ]
          .any? { |v| v.to_s.downcase.include?(q) }
      end
    end

    def filter_by_via(customers)
      via = params[:via].presence
      return customers unless %w[payment_link api invoice].include?(via)

      customers.select { |c| (c["first_seen_via"] || "api") == via }
    end

    def filter_by_kyc_tier(customers)
      tier = params[:kyc_tier].presence
      return customers unless %w[tier_1 tier_2 tier_3].include?(tier)

      customers.select { |c| c["kyc_tier"] == tier }
    end

    def core
      @core ||= CoreApiClient.new
    end
  end
end

