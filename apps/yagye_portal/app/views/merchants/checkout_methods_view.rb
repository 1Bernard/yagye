# frozen_string_literal: true

module Merchants
  class CheckoutMethodsView < ApplicationComponent
    include UI::Theme

    METHODS = [
      { key: "mobile_money",  label: "Mobile Money",  icon: :smartphone,  desc: "MTN MoMo, Telecel Cash, AirtelTigo Money" },
      { key: "card",          label: "Card",           icon: :credit_card, desc: "gh-link domestic debit cards; international cards via BYOP PSP" },
      { key: "bank_transfer", label: "Bank Transfer",  icon: :bank,        desc: "GhIPSS Instant Pay (GIP) direct bank transfers" }
    ].freeze

    def initialize(application:, config: {}, error: nil)
      @app     = application
      @config  = config
      @error   = error
      @allowed = Array(@config["allowed_methods"])
      @allowed = %w[mobile_money card bank_transfer] if @allowed.empty?
    end

    def view_template
      render Layout::Shell.new(
        active_nav: :merchants,
        title:      "Payment Methods",
        breadcrumbs: [
          { label: "Merchants",    url: merchants_path },
          { label: @app.legal_name || @app.merchant_code, url: merchant_path(@app) },
          { label: "Payment Methods" }
        ]
      ) do
        render UI::Grid.new(columns: :sidebar) do
          left_column
          right_column
        end
      end
    end

    private

    def left_column
      div(class: "flex flex-col gap-5") do
        methods_card
      end
    end

    def right_column
      div(class: "flex flex-col gap-5") do
        how_it_works_card
      end
    end

    def methods_card
      render UI::Card.new do |c|
        c.header("Accepted Payment Methods")
        c.body(padding: false) do
          if @error
            div(class: "px-6 pt-4") do
              div(class: "text-[12.5px] text-red-600 font-medium") { plain @error }
            end
          end

          form(action: merchant_checkout_methods_path(@app), method: "post",
               data: { turbo: false }) do
            input(type: "hidden", name: "_method",            value: "patch")
            input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)

            div(class: "divide-y divide-gray-50") do
              METHODS.each { |m| method_row(m) }
            end

            div(class: "px-6 py-4 border-t border-gray-100 flex justify-end") do
              render UI::Button.new(variant: :primary, type: "submit") do
                render UI::Icon.new(:check, class: ICON_SM)
                plain "Save methods"
              end
            end
          end
        end
      end
    end

    def method_row(m)
      enabled = @allowed.include?(m[:key])

      div(class: "flex items-center gap-4 px-6 py-4") do
        label(class: "flex items-center gap-3 flex-1 cursor-pointer") do
          input(
            type:    "checkbox",
            name:    "allowed_methods[]",
            value:   m[:key],
            checked: enabled,
            class:   "w-4 h-4 rounded border-gray-300 accent-brand flex-shrink-0"
          )
          span(class: "flex w-[14px] h-[14px] flex-shrink-0 text-gray-400 mt-[1px]") do
            render UI::Icon.new(m[:icon], class: "w-full h-full")
          end
          div do
            p(class: "text-[13px] font-semibold text-gray-800 leading-tight") { plain m[:label] }
            p(class: "text-[11px] text-gray-400 leading-tight mt-[2px]") { plain m[:desc] }
          end
        end

        if enabled
          span(class: "#{BADGE_XS} #{STATUS_SUCCESS} flex-shrink-0") { plain "Enabled" }
        else
          span(class: "#{BADGE_XS} #{STATUS_NEUTRAL} flex-shrink-0") { plain "Disabled" }
        end
      end
    end

    def how_it_works_card
      render UI::Card.new do |c|
        c.header("How it works")
        c.body do
          div(class: "flex flex-col gap-4") do
            info_point(
              :smartphone,
              "Mobile Money",
              "Covers MTN MoMo, Telecel Cash, and AirtelTigo Money. Always enabled — available from tier 1 registration."
            )
            info_point(
              :credit_card,
              "Card",
              "gh-link domestic debit cards via GhIPSS. Enabled after KYB approval. " \
              "International Visa/Mastercard is handled through BYOP PSP connections."
            )
            info_point(
              :bank,
              "Bank Transfer",
              "GhIPSS Instant Pay (GIP) direct bank-to-bank transfers. " \
              "Requires settlement account verification. Enabled after KYB approval."
            )
          end
        end
      end
    end

    def info_point(icon, title, body)
      div(class: "flex items-start gap-3") do
        div(class: "w-7 h-7 rounded-lg bg-indigo-50 flex items-center justify-center flex-shrink-0 mt-[1px]") do
          span(class: "flex w-[13px] h-[13px] text-indigo-500") do
            render UI::Icon.new(icon, class: "w-full h-full")
          end
        end
        div do
          p(class: "text-[12.5px] font-semibold text-gray-800 leading-tight") { plain title }
          p(class: "#{TYPE_CAPTION} mt-[3px] leading-relaxed") { plain body }
        end
      end
    end
  end
end
