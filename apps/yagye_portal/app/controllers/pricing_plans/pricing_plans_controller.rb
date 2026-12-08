# frozen_string_literal: true

module PricingPlans
  class PricingPlansController < ApplicationController
    def index
      authorize :pricing_plans, :index?
      response.set_header("Cache-Control", "no-store")
      result    = CoreApiClient.new.list_pricing_plans
      all_plans = result.success? ? (result.body["data"] || []) : []

      stats = {
        total:    all_plans.size,
        active:   all_plans.count { |p| p["status"] == "active" },
        draft:    all_plans.count { |p| p["status"] == "draft" || p["status"].nil? },
        archived: all_plans.count { |p| p["status"] == "archived" }
      }

      tab   = params[:tab].presence_in(%w[all draft active archived]) || "all"
      query = params[:q].presence

      plans = tab == "all" ? all_plans : all_plans.select { |p| (p["status"] || "draft") == tab }
      plans = plans.select { |p| p["name"]&.downcase&.include?(query.downcase) } if query

      pending_result = CoreApiClient.new.list_default_requests
      pending_requests = pending_result.success? ? (pending_result.body["data"] || []) : []

      activation_pending = all_plans.select do |p|
        p["status"] == "draft" && p["created_by"] != current_user.user_code
      end

      plan_codes    = all_plans.filter_map { |p| p["created_by"] }.uniq
      request_codes = pending_requests.filter_map { |r| r["requested_by"] }.uniq
      all_codes     = (plan_codes + request_codes).uniq
      name_map = User.where(user_code: all_codes).pluck(:user_code, :first_name, :last_name)
                     .to_h { |code, first, last| [ code, "#{first} #{last}".strip ] }
      all_plans.each { |p| p["created_by"] = name_map[p["created_by"]] || p["created_by"] }
      pending_requests.each do |r|
        r["requested_by_code"] = r["requested_by"]
        r["requested_by_name"] = name_map[r["requested_by"]] || r["requested_by"]
      end

      render PricingPlans::IndexView.new(plans: plans, tab: tab, query: query, stats: stats,
                                         pending_requests: pending_requests,
                                         activation_pending: activation_pending)
    end

    def new
      authorize :pricing_plans, :create?
      if turbo_frame_request?
        render PricingPlans::NewDrawerView.new
      else
        render PricingPlans::NewView.new
      end
    end

    def create
      authorize :pricing_plans, :create?
      attrs = plan_params
      api_attrs = attrs.merge(
        effective_from: attrs[:effective_from]&.then { |d| "#{d}T00:00:00Z" }
      ).compact

      result = CoreApiClient.new.create_pricing_plan(api_attrs)
      if result.success?
        plan_id = result.body["id"]
        notify_ops_peers_plan_created(result.body)
        if turbo_frame_request?
          redirect_to pricing_plans_path, notice: "Pricing plan created."
        else
          redirect_to pricing_plan_path(plan_id), notice: "Pricing plan created."
        end
      else
        errors = result.body&.dig("details") || {}
        view_class = turbo_frame_request? ? PricingPlans::NewDrawerView : PricingPlans::NewView
        render view_class.new(errors: errors, params: attrs), status: :unprocessable_entity
      end
    end

    def show
      authorize :pricing_plans, :show?
      result = CoreApiClient.new.get_pricing_plan(params[:id])
      return redirect_to pricing_plans_path, alert: "Plan not found." unless result.success?

      plan = result.body
      plan["created_by"]    = resolve_user_display(plan["created_by"])
      plan["activated_by"]  = resolve_user_display(plan["activated_by"])
      plan["set_default_by"] = resolve_user_display(plan["set_default_by"])
      render PricingPlans::ShowView.new(plan: plan)
    end

    def create_rule
      authorize :pricing_plans, :update?
      plan_id = params[:id]
      attrs   = rule_params

      pct   = attrs[:percentage_bps].to_i
      fixed = attrs[:fixed_amount].to_i
      unless pct > 0 || fixed > 0
        return redirect_to pricing_plan_path(plan_id),
                            alert: "A rule needs at least a percentage rate or a fixed fee."
      end

      result = CoreApiClient.new.create_pricing_rule(plan_id, attrs)
      if result.success?
        redirect_to pricing_plan_path(plan_id), notice: "Rule added."
      else
        redirect_to pricing_plan_path(plan_id), alert: rule_error_message(result)
      end
    end

    def activate
      authorize :pricing_plans, :update?
      plan_id = params[:id]

      result = CoreApiClient.new.activate_pricing_plan(plan_id)
      if result.success?
        notify_ops_peers_activation(result.body)
        redirect_to pricing_plan_path(plan_id), notice: "Plan activated."
      else
        details = result.body&.dig("details") || {}
        msg = details.values.flatten.first || "Could not activate plan."
        redirect_to pricing_plan_path(plan_id), alert: msg
      end
    end

    def activate_modal
      authorize :pricing_plans, :update?
      result = CoreApiClient.new.get_pricing_plan(params[:id])
      return redirect_to pricing_plans_path, alert: "Plan not found." unless result.success?

      render UI::ConfirmModal.new(
        title:         "Activate pricing plan",
        body:          "\"#{result.body["name"]}\" will be activated. A different ops member must approve before it can be set as the platform default.",
        confirm_path:  activate_pricing_plan_path(params[:id]),
        confirm_label: "Activate plan",
        warning_note:  "Maker-checker: you cannot approve your own activation request."
      )
    end

    def request_default_modal
      authorize :pricing_plans, :update?
      result = CoreApiClient.new.get_pricing_plan(params[:plan_id])
      return redirect_to pricing_plans_path, alert: "Plan not found." unless result.success?

      render UI::ConfirmModal.new(
        title:         "Request platform default",
        body:          "\"#{result.body["name"]}\" will be submitted for peer approval as the new platform rate.",
        confirm_path:  request_default_pricing_plan_path(params[:plan_id]),
        confirm_label: "Submit for approval",
        warning_note:  "A second ops member must approve before this takes effect. The change is not immediate."
      )
    end

    def request_default
      authorize :pricing_plans, :update?
      plan_id = params[:plan_id]

      result = CoreApiClient.new.request_default_plan(plan_id, current_user.user_code)
      if result.success?
        notify_ops_peers_default_request(result.body)
        redirect_to pricing_plan_path(plan_id), notice: "Default change submitted — a peer ops member must approve before it takes effect."
      else
        error = result.body&.dig("error") || "unknown"
        msg = case error
        when "already_pending" then "There is already a pending approval request for this plan."
        when "plan_not_active" then "Only active plans can be set as the platform default."
        when "plan_not_found"  then "Plan not found."
        else "Could not submit the request."
        end
        redirect_to pricing_plan_path(plan_id), alert: msg
      end
    end

    private

    def plan_params
      {
        name:           params[:name].to_s.strip,
        version:        params[:version].to_s.strip,
        currency:       params[:currency].to_s.strip.upcase,
        fee_mode:       params[:fee_mode].to_s.strip,
        monthly_fee:    params[:monthly_fee].presence&.to_i || 0,
        effective_from: params[:effective_from].presence
      }.compact
    end

    def rule_params
      pct_str = params[:percentage_pct].to_s.strip
      pct_bps = pct_str.blank? ? nil : (pct_str.to_f * 100).round

      {
        method:         params[:method].presence,
        provider_code:  params[:provider_code].presence,
        percentage_bps: pct_bps,
        fixed_amount:   params[:fixed_amount].presence&.then { |v| (v.to_f * 100).round },
        minimum_fee:    params[:minimum_fee].presence&.then { |v| (v.to_f * 100).round },
        maximum_fee:    params[:maximum_fee].presence&.then { |v| (v.to_f * 100).round }
      }.compact
    end

    def resolve_user_display(user_code)
      return nil if user_code.blank?
      User.find_by(user_code: user_code)&.full_name || user_code
    end

    def rule_error_message(result)
      details = result.body&.dig("details")
      return "Could not add rule." unless details

      details.flat_map { |field, msgs| msgs.map { |m| "#{field.humanize}: #{m}" } }.first || "Could not add rule."
    end

    def notify_ops_peers_plan_created(plan)
      peers = other_ops_users
      return if peers.empty?

      plan_name = plan["name"] || "Pricing plan"
      plan_id   = plan["id"]
      Notifications::DeliveryService.schedule_to_users(
        users:           peers,
        event_type:      "pricing_plan_created",
        title:           "New pricing plan awaiting activation",
        body:            "#{current_user.full_name} created \"#{plan_name}\" (draft). " \
                         "Review and activate it when ready.",
        link:            pricing_plan_path(plan_id),
        urgency:         "info",
        source_event_id: "plan_created_#{plan_id}"
      )
    end

    def notify_ops_peers_activation(plan)
      peers = other_ops_users
      return if peers.empty?

      plan_name = plan["name"] || "Pricing plan"
      plan_id   = plan["id"]
      Notifications::DeliveryService.schedule_to_users(
        users:           peers,
        event_type:      "pricing_plan_activated",
        title:           "Pricing plan awaiting default approval",
        body:            "\"#{plan_name}\" was activated by #{current_user.full_name}. " \
                         "Review the plan and request it as the platform default if appropriate.",
        link:            pricing_plan_path(plan_id),
        urgency:         "warning",
        source_event_id: "plan_activated_#{plan_id}"
      )
    end

    def notify_ops_peers_default_request(request)
      peers = other_ops_users
      return if peers.empty?

      plan_name  = request["plan_name"] || "Pricing plan"
      plan_id    = request["plan_id"]
      request_id = request["id"]
      Notifications::DeliveryService.schedule_to_users(
        users:           peers,
        event_type:      "pricing_default_request",
        title:           "Platform default change needs your approval",
        body:            "#{current_user.full_name} requested \"#{plan_name}\" as the new platform default. " \
                         "Open the plan to approve or reject.",
        link:            pricing_plan_path(plan_id),
        urgency:         "warning",
        source_event_id: "default_request_#{request_id}"
      )
    end

    def other_ops_users
      User.where(kind: "internal_staff").where.not(user_code: current_user.user_code)
    end
  end
end
