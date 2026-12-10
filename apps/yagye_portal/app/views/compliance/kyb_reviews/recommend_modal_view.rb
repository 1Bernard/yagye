# frozen_string_literal: true

module Compliance
  module KybReviews
  class RecommendModalView < ApplicationComponent
    include UI::Theme

    def initialize(application:)
      @app = application
    end

    def view_template
      turbo_frame(id: "modal-frame") do
        div(class: MODAL_HEAD) do
          h2(class: TEXT_H2) { plain "Submit recommendation" }
          button(type: "button", class: XBTN, data: { action: "click->modal#close" }) do
            render UI::Icon.new(:x, class: ICON_SM)
          end
        end

        form(action: recommend_kyb_review_path(@app), method: "post", data: { turbo_frame: "_top" }) do
          div(class: MODAL_BODY) do
            div(class: "flex flex-col gap-4") do
              div(class: "rounded-lg bg-indigo-50 border border-indigo-100 px-3 py-2.5") do
                p(class: "text-[12px] text-indigo-800 leading-snug") do
                  plain "You are recommending approval for "
                  span(class: "font-semibold") { plain @app.legal_name }
                  plain ". A compliance manager will review your recommendation before final approval. " \
                        "You cannot approve an application you have recommended."
                end
              end

              div do
                label(class: "#{TYPE_LABEL} block mb-1.5", for: "recommendation_note") do
                  plain "Review notes"
                end
                p(class: "#{TYPE_CAPTION} mb-2") do
                  plain "Summarise your findings: documents verified, UBOs confirmed, " \
                        "screening outcome, and any risk factors noted."
                end
                textarea(
                  id:          "recommendation_note",
                  name:        "recommendation_note",
                  rows:        "5",
                  class:       "#{INPUT_FIELD} resize-none",
                  placeholder: "e.g. All required documents verified and approved. " \
                               "Two UBOs registered (Kwame Mensah 60%, Ama Boateng 25%), " \
                               "both screened clean. No open hits. Recommend approval.",
                  required:    true
                )
              end
            end
          end

          div(class: MODAL_FOOT) do
            input(type: "hidden", name: "authenticity_token", value: form_authenticity_token)
            button(type: "button", class: BTN_SECONDARY,
                   data: { action: "click->modal#close" }) { plain "Cancel" }
            button(type: "submit", class: BTN_PRIMARY) do
              render UI::Icon.new(:check, class: ICON_SM)
              plain "Submit recommendation"
            end
          end
        end
      end
    end
  end
  end
end
