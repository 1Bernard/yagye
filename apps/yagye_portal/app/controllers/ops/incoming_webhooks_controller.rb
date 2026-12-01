# frozen_string_literal: true

module Ops
  class IncomingWebhooksController < ApplicationController
    before_action :require_internal_staff!

    def index
      authorize :incoming_webhook, :index?, policy_class: IncomingWebhookPolicy

      fp     = filter_params
      result = CoreApiClient.new.list_incoming_webhooks(
        provider_code: fp[:provider_code].presence,
        event_type:    fp[:event_type].presence,
        state:         fp[:state].presence,
        after:         fp[:after].presence,
        limit:         50
      )

      @events   = result.success? ? (result.body["data"] || [])     : []
      @has_more = result.success? ? result.body["has_more"]          : false
      @next     = result.success? ? result.body["next"]              : nil

      render Ops::IncomingWebhooks::IndexView.new(
        events:        @events,
        has_more:      @has_more,
        next_cursor:   @next,
        provider_code: fp[:provider_code],
        event_type:    fp[:event_type],
        state:         fp[:state]
      )
    end

    def show
      authorize :incoming_webhook, :show?, policy_class: IncomingWebhookPolicy
      result = CoreApiClient.new.get_incoming_webhook(params[:id])

      if result.success?
        render Ops::IncomingWebhooks::ShowView.new(event: result.body)
      else
        redirect_to ops_incoming_webhooks_path, alert: "Webhook event not found."
      end
    end

    private

    def filter_params
      params.permit(:provider_code, :event_type, :state, :after).to_h.symbolize_keys
    end

    def require_internal_staff!
      redirect_to root_path, alert: "Not authorised." unless current_user&.internal_staff?
    end
  end
end
