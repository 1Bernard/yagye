# frozen_string_literal: true

module Developers
  class WebhookDeliveriesController < ApplicationController
    def index
      authorize :portal_webhook_delivery, :index?, policy_class: PortalWebhookDeliveryPolicy

      unless current_user.internal_staff?
        return redirect_to developers_path(tab: "deliveries")
      end

      active_tab  = params[:tab].presence_in(%w[outbound inbound]) || "outbound"
      fp          = filter_params
      mode_filter = fp[:mode].presence_in(%w[live simulation all]) || "live"

      @pagy, @deliveries = pagy(
        Developers::WebhookDeliveriesQuery.new(policy_scope(PortalWebhookDelivery)).call(fp.merge(mode: mode_filter)),
        limit: 50
      )

      events = []; has_more = false; next_cursor = nil
      if active_tab == "inbound"
        result = CoreApiClient.new.list_incoming_webhooks(
          provider_code: fp[:provider_code].presence,
          event_type:    fp[:event_type].presence,
          state:         fp[:state].presence,
          mode:          mode_filter == "all" ? nil : mode_filter,
          after:         fp[:after].presence,
          limit:         50
        )
        if result.success?
          events      = result.body["data"] || []
          has_more    = result.body["has_more"]
          next_cursor = result.body["next"]
        end
      end

      render Developers::DeliveriesIndexView.new(
        deliveries:    @deliveries,
        pagy:          @pagy,
        state:         fp[:state],
        event_type:    fp[:event_type],
        from:          fp[:from],
        to:            fp[:to],
        mode_filter:   mode_filter,
        active_tab:    active_tab,
        events:        events,
        has_more:      has_more,
        next_cursor:   next_cursor,
        provider_code: fp[:provider_code]
      )
    end

    def show
      delivery = find_owned!(PortalWebhookDelivery)
      authorize delivery, :show?
      render Developers::DeliveryDrawerView.new(delivery: delivery)
    end

    private

    def filter_params
      params.permit(:state, :event_type, :endpoint_id, :merchant_code, :q, :from, :to, :mode,
                    :provider_code, :after, :tab).to_h.symbolize_keys
    end

    public

    def filter
      authorize :portal_webhook_delivery, :index?, policy_class: PortalWebhookDeliveryPolicy
      render Developers::DeliveriesFilterView.new(
        state:      params[:state],
        event_type: params[:event_type],
        from:       params[:from],
        to:         params[:to]
      )
    end

    def retry
      delivery = find_owned!(PortalWebhookDelivery)
      authorize delivery, :show?
      result = CoreApiClient.new.retry_webhook_delivery(
        endpoint_id: delivery.endpoint_id,
        event_id:    delivery.event_id,
        event_type:  delivery.event_type,
        attempt:     delivery.attempt + 1,
        body:        delivery.request_body.is_a?(Hash) ? delivery.request_body.dig("data", "object") || delivery.request_body : {}
      )
      if result.success?
        redirect_to developers_path(tab: "logs"), notice: "Delivery queued for retry."
      else
        redirect_to developers_path(tab: "logs"), alert: result.error_message
      end
    end
  end
end
