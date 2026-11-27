# frozen_string_literal: true

module Developers
  class WebhookFormView < ApplicationComponent
    include UI::Theme

    ALL_EVENTS = %w[
      payment.paid payment.failed payment.refunded
      dispute.opened dispute.resolved
      merchant.kyb.approved merchant.kyb.rejected
    ].freeze

    def initialize(mode: "test", endpoint: nil)
      @mode     = mode
      @endpoint = endpoint
    end

    def view_template
      editing  = @endpoint.present?
      form_url = editing ? developers_webhook_path(@endpoint.endpoint_id) : developers_webhooks_path
      method   = editing ? "patch" : "post"

      turbo_frame_tag "drawer-frame", class: "flex flex-col h-full overflow-hidden" do
        render UI::Drawer::Header.new(
          title:    editing ? "Edit webhook endpoint" : "Add webhook endpoint",
          subtitle: "Yagye will send signed POST requests to this URL.",
          category: "Webhooks",
          icon:     :link,
          palette:  "brand"
        )

        form(action: form_url, method: "post",
             id: "webhook-endpoint-form",
             class: "flex-1 overflow-y-auto",
             data: { turbo_frame: "_top" }) do
          input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
          input(type: "hidden", name: "_method", value: method) if editing

          # Endpoint URL
          render UI::Drawer::Section.new(
            title:   "Endpoint URL",
            icon:    :link,
            palette: "brand",
            hint:    "Must be a publicly accessible HTTPS URL able to receive JSON payloads.",
            border:  true
          ) do
            render UI::InputField.new(
              name:        "url",
              label:       nil,
              type:        "url",
              placeholder: "https://your-server.com/webhooks/yagye",
              value:       @endpoint&.url,
              required:    true
            )
          end

          # Events
          render UI::Drawer::Section.new(
            title:   "Events to receive",
            icon:    :bell,
            palette: "purple",
            hint:    "Select which domain events trigger a webhook delivery to this endpoint.",
            border:  false
          ) do
            div(class: "flex flex-col gap-1.5") do
              subscribed = @endpoint ? Array(@endpoint.subscribed_events) : ALL_EVENTS
              ALL_EVENTS.each do |event|
                label(class: "flex items-center gap-3 px-3 py-2.5 rounded-xl border border-gray-100 " \
                             "hover:bg-gray-50/70 cursor-pointer transition-colors") do
                  input(type: "checkbox", name: "subscribed_events[]", value: event,
                        checked: subscribed.include?(event),
                        class: "w-[13px] h-[13px] flex-shrink-0 cursor-pointer",
                        style: "accent-color:#{BRAND}")
                  span(class: TYPE_MONO) { plain event }
                end
              end
            end
          end
        end

        div(class: "mt-auto flex-shrink-0 sticky bottom-0 z-10 border-t border-gray-100 bg-white px-6 py-4 flex items-center justify-between") do
          button(type: "button",
                 data: { action: "click->drawer#close" },
                 class: "text-[12.5px] text-gray-400 hover:text-gray-700 transition-colors bg-transparent border-0 cursor-pointer p-0") do
            plain "Cancel"
          end

          render UI::Button.new(variant: :primary, type: "submit", form: "webhook-endpoint-form") do
            render UI::Icon.new(editing ? :check : :plus, class: ICON_SM)
            plain(editing ? "Save changes" : "Add endpoint")
          end
        end
      end
    end
  end
end
