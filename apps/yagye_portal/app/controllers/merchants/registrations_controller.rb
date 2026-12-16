# frozen_string_literal: true

module Merchants
  class RegistrationsController < ApplicationController
    protect_from_forgery with: :null_session, only: :create

    skip_before_action :authenticate_user!
    skip_after_action  :verify_authorized

    def new
      user = User.new(
        email:      params[:email].to_s.strip,
        first_name: params[:first_name].to_s.strip,
        last_name:  params[:last_name].to_s.strip
      )
      render Auth::SignUpView.new(
        user:          user,
        csrf_token:    form_authenticity_token,
        business_name: params[:business_name].to_s.strip,
        country:       params[:country].to_s.strip.presence || "GH"
      )
    end

    def create
      @business_name = params[:business_name].to_s.strip
      @country       = params[:country].to_s.strip

      @user = User.new(user_params)
      @user.kind = "merchant_user"
      @user.skip_confirmation! if @user.respond_to?(:skip_confirmation!)

      existing = User.find_by(email: @user.email)
      if existing&.provider.present?
        @user.errors.add(:email, "is already registered via #{existing.provider.humanize}. Sign in with that method instead.")
        return render signup_view, status: :unprocessable_entity
      end

      unless @user.valid?
        return render signup_view, status: :unprocessable_entity
      end

      result = CoreApiClient.new.register_merchant(
        business_name: @business_name,
        country:       @country,
        owner_email:   @user.email
      )

      unless result.success?
        @user.errors.add(:base, result.error_message.presence || "Could not provision your account. Please try again.")
        return render signup_view, status: :unprocessable_entity
      end

      merchant_code = result.body["merchant_code"]
      merchant_name = result.body["merchant_name"].presence || params[:business_name].to_s.strip

      ActiveRecord::Base.transaction do
        @user.save!
        MerchantMembership.create!(
          user:          @user,
          merchant_code: merchant_code,
          merchant_name: merchant_name,
          state:         "active",
          accepted_at:   Time.current
        )
        UserRole.create!(
          user:          @user,
          role_key:      "merchant_owner",
          merchant_code: merchant_code,
          granted_at:    Time.current
        )
        PortalMerchant.find_or_initialize_by(merchant_code: merchant_code).tap do |m|
          m.legal_name       = merchant_name
          m.trading_name     = merchant_name
          m.country          = @country.presence || "GH"
          m.status           = "registered"
          m.onboarding_state = "registered"
          m.last_event_id    = "signup:#{merchant_code}"
          m.last_applied_at  = Time.current
        end.save!
      end

      sign_in(:user, @user)
      session[:signup_secret_key]      = result.body["secret_key"]
      session[:signup_publishable_key] = result.body["publishable_key"]
      session[:signup_key_mode]        = result.body["mode"].presence || "test"
      redirect_to welcome_path
    rescue ActiveRecord::RecordInvalid => e
      @user.errors.add(:base, e.message)
      render signup_view, status: :unprocessable_entity
    end

    private

    def signup_view
      Auth::SignUpView.new(
        user:          @user || User.new,
        csrf_token:    form_authenticity_token,
        business_name: @business_name.to_s,
        country:       @country.to_s
      )
    end

    def user_params
      params.require(:user).permit(:email, :password, :first_name, :last_name)
    end
  end
end
