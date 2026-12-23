# frozen_string_literal: true

module Onboarding
  class VerifyController < ApplicationController
    before_action :ensure_merchant_user

    VALID_STEPS = %w[profile contact settlement documents agreement].freeze

    def index
      authorize :onboarding, :index?
      redirect_to verify_step_path(kyb_progress.current_step.key)
    end

    def show
      authorize :onboarding, :show?
      step = params[:step]
      return redirect_to verify_path unless VALID_STEPS.include?(step)

      render Onboarding::VerifyView.new(step: step, progress: kyb_progress)
    end

    def update_profile
      authorize :onboarding, :update?
      result = CoreApiClient.new.update_kyb_profile(
        merchant_code,
        {
          business_type:       params[:business_type].presence,
          registration_type:   params[:registration_type].presence,
          category:            params[:category].presence,
          tin:                 params[:tin].presence,
          registration_number: params[:registration_number].presence
        }.compact
      )
      handle_step_result(result, current_step: "profile", next_step: "contact")
    end

    def update_contact
      authorize :onboarding, :update?
      result = CoreApiClient.new.update_merchant_contact(merchant_code, contact_params)
      if result.success?
        reg_params = registered_address_params
        CoreApiClient.new.update_merchant_address(merchant_code, "registered", reg_params) if reg_params.any?

        office_params =
          if params[:office_same_as_registered] == "1"
            reg_params
          else
            office_address_params
          end
        CoreApiClient.new.update_merchant_address(merchant_code, "office", office_params) if office_params.any?
      end
      handle_step_result(result, current_step: "contact", next_step: "settlement")
    end

    def update_settlement
      authorize :onboarding, :update?

      kind = params[:kind].presence_in(%w[mobile_money bank]) || "mobile_money"

      unless params[:owner_attestation] == "1"
        return redirect_to verify_step_path("settlement"),
                            alert: "You must confirm ownership of the account before adding it."
      end

      if kind == "bank" &&
         params[:account_number].to_s.strip != params[:account_number_confirmation].to_s.strip
        return redirect_to verify_step_path("settlement"),
                            alert: "Account numbers do not match — please re-enter."
      end

      account_details =
        if kind == "mobile_money"
          { msisdn: params[:msisdn].presence, network: params[:network].presence }.compact
        else
          {
            account_number: params[:account_number].presence,
            account_name:   params[:account_name].presence,
            bank_code:      params[:bank_code].presence
          }.compact
        end

      attrs = {
        kind:            kind,
        mode:            Current.mode == "live" ? "live" : "simulation",
        currency:        "GHS",
        account_details: account_details,
        added_by:        current_user.user_code
      }

      result = CoreApiClient.new.create_payout_destination(merchant_code, attrs)
      handle_step_result(result, current_step: "settlement", next_step: "documents")
    end

    def upload_document
      authorize :onboarding, :create?

      file = params[:document]
      unless file.is_a?(ActionDispatch::Http::UploadedFile)
        return redirect_to verify_step_path("documents"), alert: "Please select a file to upload."
      end

      if file.size > 10.megabytes
        return redirect_to verify_step_path("documents"), alert: "File must be under 10 MB."
      end

      allowed_types = %w[application/pdf image/jpeg image/png image/webp]
      detected_type = Marcel::MimeType.for(file.tempfile, name: file.original_filename)
      unless allowed_types.include?(detected_type)
        return redirect_to verify_step_path("documents"),
                           alert: "Unsupported file type. Upload PDF, JPEG, PNG, or WebP."
      end

      # Step 1: request presigned upload URL from Core
      intent = CoreApiClient.new.create_document_upload_intent(
        merchant_code,
        kind:         params[:kind].presence || "id",
        filename:     file.original_filename,
        content_type: file.content_type,
        size_bytes:   file.size,
        uploaded_by:  "merchant:#{current_user.id}",
        label:        params[:label].presence
      )

      unless intent.success?
        return redirect_to verify_step_path("documents"),
                           alert: "Could not initiate upload. Please try again."
      end

      presigned_url = rewrite_presigned_url(intent.body["presigned_url"])
      document_id   = intent.body["document_id"]

      # Step 2: read file, compute checksum, upload to S3 via presigned PUT URL
      file_content = file.read
      checksum     = Digest::SHA256.hexdigest(file_content)

      begin
        require "net/http"
        require "uri"

        uri  = URI.parse(presigned_url)
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl       = uri.scheme == "https"
        http.read_timeout  = 30
        http.open_timeout  = 10

        req = Net::HTTP::Put.new(uri.request_uri)
        req["Content-Type"]   = file.content_type
        req["Content-Length"] = file_content.bytesize.to_s
        req.body = file_content

        response = http.request(req)

        unless response.is_a?(Net::HTTPSuccess)
          Rails.logger.error("S3 PUT failed: #{response.code} #{response.message}")
          return redirect_to verify_step_path("documents"), alert: "Upload failed. Please try again."
        end
      rescue => e
        Rails.logger.error("S3 upload error: #{e.class} — #{e.message}")
        return redirect_to verify_step_path("documents"), alert: "Upload failed. Please try again."
      end

      # Step 3: confirm upload with Core
      result = CoreApiClient.new.update_document_upload(document_id, checksum: checksum)
      handle_step_result(result, current_step: "documents", next_step: "documents")
    end

    def document_upload_intent
      authorize :onboarding, :create?

      kind         = params[:kind].presence || "id"
      filename     = params[:filename].presence
      content_type = params[:content_type].presence
      size_bytes   = params[:size_bytes].to_i

      allowed_types = %w[application/pdf image/jpeg image/png image/webp]
      unless allowed_types.include?(content_type)
        return render json: { error: "Unsupported file type." }, status: :unprocessable_entity
      end

      if size_bytes > 10.megabytes
        return render json: { error: "File must be under 10 MB." }, status: :unprocessable_entity
      end

      intent = CoreApiClient.new.create_document_upload_intent(
        merchant_code,
        kind:         kind,
        filename:     filename,
        content_type: content_type,
        size_bytes:   size_bytes,
        uploaded_by:  "merchant:#{current_user.id}",
        label:        nil
      )

      unless intent.success?
        return render json: { error: "Could not initiate upload. Please try again." },
                      status: :unprocessable_entity
      end

      render json: {
        presigned_url: rewrite_presigned_url(intent.body["presigned_url"]),
        document_id:   intent.body["document_id"]
      }
    end

    def confirm_document_upload
      authorize :onboarding, :create?

      document_id = params[:document_id].presence
      checksum    = params[:checksum].presence

      unless document_id && checksum
        return render json: { error: "Missing document_id or checksum." }, status: :unprocessable_entity
      end

      result = CoreApiClient.new.update_document_upload(document_id, checksum: checksum)
      if result.success?
        invalidate_kyb_banner_cache
        render json: { ok: true }
      else
        render json: { error: result.error_message || "Could not confirm upload." },
               status: :unprocessable_entity
      end
    end

    def destroy_document
      authorize :onboarding, :create?
      result = CoreApiClient.new.delete_kyb_document(merchant_code, params[:document_id])
      if result.success?
        redirect_to verify_step_path("documents"), notice: "Document removed."
      else
        redirect_to verify_step_path("documents"),
                    alert: result.error_message || "Could not remove document."
      end
    end

    def document_preview
      authorize :onboarding, :show?
      # Verify the document belongs to this merchant before proxying
      doc = kyb_progress.documents.find { |d| d["id"] == params[:document_id] }
      return head :not_found unless doc

      result = CoreApiClient.new.get_document_download_url(params[:document_id])
      if result.success?
        redirect_to rewrite_presigned_url(result.body["url"]), allow_other_host: true, status: :found
      else
        head :not_found
      end
    end

    def submit_agreement
      authorize :onboarding, :create?
      progress = kyb_progress
      unless progress.steps.reject { |s| s.key == "agreement" }.all?(&:complete)
        return redirect_to verify_step_path("agreement"),
                           alert: "Please complete all required steps before signing the agreement."
      end

      result = CoreApiClient.new.create_service_agreement(
        merchant_code,
        {
          agreement_version:  "v1.0",
          signatory_name:     params[:signatory_name].presence,
          signatory_email:    params[:signatory_email].presence,
          signatory_phone:    params[:signatory_phone].presence,
          signatory_job_title: params[:signatory_job_title].presence,
          ip_address:         request.remote_ip,
          user_agent:         request.user_agent
        }.compact
      )
      if result.success?
        sync_submitted_application!(progress)
        invalidate_kyb_banner_cache
        redirect_to verify_step_path("agreement"),
                    notice: "Agreement accepted. Your account is under review — we'll be in touch within 1–3 business days."
      else
        redirect_to verify_step_path("agreement"),
                    alert: result.error_message || "Could not submit agreement."
      end
    end

    def resubmit
      authorize :onboarding, :create?
      result = CoreApiClient.new.resubmit_kyb(
        merchant_code,
        resubmitted_by: "merchant:#{current_user.id}"
      )
      if result.success?
        invalidate_kyb_banner_cache
        redirect_to verify_step_path("documents"),
                    notice: "Application resubmitted. You can update your documents before we re-review."
      else
        redirect_to verify_step_path("agreement"),
                    alert: result.error_message || "Could not resubmit. Please try again."
      end
    end

    # GET /onboarding/kyb-banner — lazy-loaded Turbo Frame from Layout::Shell
    def banner
      skip_authorization
      return head(:no_content) unless current_user&.merchant_user?

      result = CoreApiClient.new.get_kyb_status(merchant_code)

      # When Core is unreachable, silently suppress the banner rather than showing
      # a misleading "complete KYB" prompt driven by empty fallback data.
      return head(:no_content) if result.error_code == "network_error"

      progress = KybProgress.new(result.success? ? result.body : {})
      return head(:no_content) if progress.all_complete? && !progress.rejected?

      render Shared::KybBanner.new(progress: progress)
    end

    private

    def kyb_progress
      @kyb_progress ||= begin
        result = CoreApiClient.new.get_kyb_status(merchant_code)
        KybProgress.new(result.success? ? result.body : {})
      end
    end

    def merchant_code = current_user.merchant_code

    def ensure_merchant_user
      redirect_to authenticated_root_path unless current_user&.merchant_user?
    end

    def contact_params
      {
        general_email:     params[:general_email].presence,
        support_email:     params[:support_email].presence,
        disputes_email:    params[:disputes_email].presence,
        phone_number:      params[:phone_number].presence,
        whatsapp_number:   params[:whatsapp_number].presence,
        website_url:       params[:website_url].presence,
        twitter_handle:    params[:twitter_handle].presence,
        facebook_username: params[:facebook_username].presence,
        instagram_handle:  params[:instagram_handle].presence
      }.compact
    end

    def registered_address_params
      {
        country:        params[:registered_country].presence,
        region:         params[:registered_region].presence,
        city:           params[:registered_city].presence,
        street_address: params[:registered_street_address].presence,
        gps_address:    params[:registered_gps_address].presence
      }.compact
    end

    def office_address_params
      {
        country:        params[:office_country].presence,
        region:         params[:office_region].presence,
        city:           params[:office_city].presence,
        street_address: params[:office_street_address].presence,
        gps_address:    params[:office_gps_address].presence
      }.compact
    end

    def handle_step_result(result, current_step:, next_step:)
      if result.success?
        invalidate_kyb_banner_cache
        redirect_to verify_step_path(next_step), notice: "Saved successfully."
      else
        redirect_to verify_step_path(current_step),
                    alert: result.error_message || "Could not save. Please try again."
      end
    end

    def sync_submitted_application!(progress)
      m_data   = progress.merchant
      app_code = progress.application["public_id"].presence || "app_#{merchant_code.delete_prefix('mch_')}"
      name     = m_data["legal_name"].presence || m_data["trading_name"].presence || current_user.active_membership&.merchant_name || "Merchant"

      app = PortalMerchantApplication.find_by(merchant_code: merchant_code) ||
            PortalMerchantApplication.find_or_initialize_by(application_code: app_code)

      app.merchant_code      = merchant_code
      app.legal_name         = name
      app.trading_name       = m_data["trading_name"].presence || name
      app.country            = m_data["country"].presence || "GH"
      app.industry           = m_data["category"].presence || m_data["industry"]
      app.submitted_by_email = current_user.email
      app.status             = "submitted" unless app.status == "approved"
      app.last_event_id      = "kyb_submitted:#{merchant_code}"
      app.last_applied_at    = Time.current
      app.save!
    rescue StandardError => e
      Rails.logger.warn("[Onboarding::VerifyController] sync_submitted_application! failed: #{e.message}")
    end
  end
end
