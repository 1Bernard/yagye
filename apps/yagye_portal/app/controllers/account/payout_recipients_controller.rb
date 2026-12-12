# frozen_string_literal: true

module Account
  class PayoutRecipientsController < ApplicationController
    before_action :require_merchant_user!

    def index
      authorize :payout_recipients, :index?
      result = CoreApiClient.new.list_payout_recipients(current_user.merchant_code)
      @recipients = result.success? ? Array(result.body["data"]) : []
      render Account::PayoutRecipients::IndexView.new(recipients: @recipients, current_user: current_user)
    end

    def new
      authorize :payout_recipients, :create?
      render Account::PayoutRecipients::NewView.new(in_drawer: turbo_frame_request?)
    end

    def create
      authorize :payout_recipients, :create?

      kind = params[:kind].presence_in(%w[mobile_money bank]) || "mobile_money"

      account_details =
        if kind == "mobile_money"
          { msisdn: params[:msisdn].to_s.strip, network: params[:network].to_s.strip }
        else
          {
            account_number: params[:account_number].to_s.strip,
            account_name:   params[:account_name].to_s.strip,
            bank_code:      params[:bank_code].to_s.strip
          }
        end

      result = CoreApiClient.new.create_payout_recipient(
        current_user.merchant_code,
        {
          kind:            kind,
          currency:        "GHS",
          mode:            Current.mode == "live" ? "live" : "simulation",
          recipient_name:  params[:recipient_name].to_s.strip,
          label:           params[:label].to_s.strip.presence,
          account_details: account_details
        }.compact
      )

      if result.success?
        audit(
          action:        "payout_recipient.created",
          resource_type: "payout_recipient",
          outcome:       "succeeded",
          metadata:      { kind: kind }
        )
        redirect_to payout_recipients_path, notice: "Recipient added."
      else
        msg = result.body.dig("error", "message").presence || "Could not add recipient."
        redirect_to new_payout_recipient_path, alert: msg
      end
    end

    def update
      authorize :payout_recipients, :create?

      result = CoreApiClient.new.update_payout_recipient(
        current_user.merchant_code,
        params[:id],
        {
          recipient_name: params[:recipient_name].to_s.strip,
          label:          params[:label].to_s.strip.presence
        }.compact
      )

      if result.success?
        audit(
          action:        "payout_recipient.updated",
          resource_type: "payout_recipient",
          outcome:       "succeeded"
        )
        redirect_to payout_recipients_path, notice: "Recipient updated."
      else
        redirect_to payout_recipients_path, alert: "Could not update recipient."
      end
    end

    def destroy
      authorize :payout_recipients, :destroy?

      result = CoreApiClient.new.deactivate_payout_recipient(
        current_user.merchant_code,
        params[:id]
      )

      if result.success?
        audit(
          action:        "payout_recipient.removed",
          resource_type: "payout_recipient",
          outcome:       "succeeded"
        )
        redirect_to payout_recipients_path, notice: "Recipient removed."
      else
        redirect_to payout_recipients_path, alert: "Could not remove recipient."
      end
    end

    def disable
      authorize :payout_recipients, :destroy?
      CoreApiClient.new.disable_payout_recipient(current_user.merchant_code, params[:id])
      audit(action: "payout_recipient.disabled", resource_type: "payout_recipient", outcome: "succeeded")
      redirect_to payout_recipients_path, notice: "Recipient disabled."
    end

    def enable
      authorize :payout_recipients, :destroy?
      CoreApiClient.new.enable_payout_recipient(current_user.merchant_code, params[:id])
      audit(action: "payout_recipient.enabled", resource_type: "payout_recipient", outcome: "succeeded")
      redirect_to payout_recipients_path, notice: "Recipient re-enabled."
    end

    def disable_modal
      authorize :payout_recipients, :destroy?
      render Account::PayoutRecipients::DisableModalView.new(
        recipient_id:   params[:id],
        recipient_name: params[:name].to_s.presence || "This recipient",
        kind:           params[:kind].to_s.presence || "mobile_money"
      )
    end

    private

    def require_merchant_user!
      redirect_to settings_path unless current_user.merchant_user?
    end
  end
end
