# frozen_string_literal: true

module Users
  class OmniauthCallbacksController < Devise::OmniauthCallbacksController
    skip_before_action :authenticate_user!
    skip_after_action  :verify_authorized

    def google_oauth2
      auth  = request.env["omniauth.auth"]
      @user = User.from_google_omniauth(auth)

      unless @user.persisted?
        session["devise.google_data"] = auth.except("extra")
        return redirect_to new_merchant_registration_path,
                           alert: @user.errors.full_messages.join(", ")
      end

      if @user.previously_new_record?
        provision_merchant_for(@user, auth)
      else
        sign_in_and_redirect @user, event: :authentication
        set_flash_message(:notice, :success, kind: "Google") if is_navigational_format?
      end
    end

    def failure
      redirect_to new_merchant_registration_path,
                  alert: "Google sign-in failed: #{failure_message}"
    end

    private

    def provision_merchant_for(user, auth)
      business_name = auth.info.name.presence ||
                      "#{user.first_name} #{user.last_name}".strip.presence ||
                      user.email.split("@").first

      result = CoreApiClient.new.register_merchant(
        business_name: business_name,
        country:       "GH",
        owner_email:   user.email
      )

      unless result.success?
        user.destroy
        return redirect_to new_merchant_registration_path,
                           alert: result.error_message.presence || "Could not provision your account. Please try again."
      end

      merchant_code = result.body["merchant_code"]
      merchant_name = result.body["merchant_name"].presence || business_name

      ActiveRecord::Base.transaction do
        MerchantMembership.create!(
          user:          user,
          merchant_code: merchant_code,
          merchant_name: merchant_name,
          state:         "active",
          accepted_at:   Time.current
        )
        UserRole.create!(
          user:          user,
          role_key:      "merchant_owner",
          merchant_code: merchant_code,
          granted_at:    Time.current
        )
      end

      sign_in user, event: :authentication
      session[:signup_secret_key]      = result.body["secret_key"]
      session[:signup_publishable_key] = result.body["publishable_key"]
      redirect_to welcome_path, notice: "Welcome to Yagye! Your sandbox is ready."
    rescue ActiveRecord::RecordInvalid => e
      user.destroy
      redirect_to new_merchant_registration_path,
                  alert: "Account setup failed: #{e.message}"
    end
  end
end
