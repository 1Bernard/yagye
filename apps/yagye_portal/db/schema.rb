# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_25_220001) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pgcrypto"

  create_table "active_storage_attachments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.uuid "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "ai_chat_messages", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "ai_chat_thread_id", null: false
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.text "role", null: false
    t.index ["ai_chat_thread_id", "created_at"], name: "idx_ai_messages_thread_order"
    t.index ["ai_chat_thread_id"], name: "index_ai_chat_messages_on_ai_chat_thread_id"
  end

  create_table "ai_chat_threads", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "archived_at"
    t.text "context", null: false
    t.datetime "created_at", null: false
    t.datetime "last_message_at"
    t.text "title"
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.index ["user_id", "context", "last_message_at"], name: "idx_ai_threads_active_user_context", order: { last_message_at: :desc }, where: "(archived_at IS NULL)"
    t.index ["user_id"], name: "index_ai_chat_threads_on_user_id"
  end

  create_table "audit_logs", force: :cascade do |t|
    t.text "action", null: false
    t.text "correlation_id", default: "", null: false
    t.datetime "created_at", null: false
    t.text "ip"
    t.text "merchant_code"
    t.jsonb "metadata", default: {}, null: false
    t.text "outcome", null: false
    t.text "reason"
    t.text "resource_code"
    t.text "resource_type", null: false
    t.text "user_agent_hash"
    t.text "user_code", null: false
    t.uuid "user_id"
    t.index ["action"], name: "index_audit_logs_on_action"
    t.index ["correlation_id"], name: "index_audit_logs_on_correlation_id"
    t.index ["created_at"], name: "index_audit_logs_on_created_at"
    t.index ["merchant_code"], name: "index_audit_logs_on_merchant_code"
    t.index ["user_id"], name: "index_audit_logs_on_user_id"
  end

  create_table "customer_ai_insights", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "merchant_code", null: false
    t.string "customer_id", null: false
    t.text "content", null: false
    t.jsonb "suggested_actions", default: []
    t.datetime "generated_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["merchant_code", "customer_id"], name: "index_customer_ai_insights_on_merchant_code_and_customer_id", unique: true
  end

  create_table "merchant_advisories", force: :cascade do |t|
    t.decimal "airteltigo_share", precision: 5, scale: 4
    t.integer "completed_live_weeks", default: 0, null: false
    t.datetime "created_at", null: false
    t.integer "failed_count", default: 0, null: false
    t.datetime "insight_generated_at"
    t.text "insight_text"
    t.integer "lapsed_customer_count", default: 0, null: false
    t.text "merchant_code", null: false
    t.decimal "mtn_share", precision: 5, scale: 4
    t.integer "new_customer_count", default: 0, null: false
    t.integer "payment_count", default: 0, null: false
    t.decimal "payment_delta_pct", precision: 7, scale: 2
    t.text "peak_day_name"
    t.text "peak_hour_label"
    t.integer "prev_payment_count", default: 0, null: false
    t.bigint "prev_revenue_minor", default: 0, null: false
    t.integer "returning_customer_count", default: 0, null: false
    t.decimal "revenue_delta_pct", precision: 7, scale: 2
    t.integer "success_count", default: 0, null: false
    t.decimal "success_rate", precision: 5, scale: 4
    t.bigint "total_revenue_minor", default: 0, null: false
    t.datetime "updated_at", null: false
    t.date "week_end", null: false
    t.date "week_start", null: false
    t.index ["merchant_code", "week_end"], name: "index_merchant_advisories_on_merchant_code_and_week_end", unique: true
    t.index ["merchant_code"], name: "index_merchant_advisories_on_merchant_code"
  end

  create_table "merchant_ai_insights", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "merchant_code", null: false
    t.jsonb "insights", default: [], null: false
    t.string "model_version"
    t.datetime "generated_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["merchant_code"], name: "index_merchant_ai_insights_on_merchant_code", unique: true
  end

  create_table "merchant_memberships", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "accepted_at"
    t.datetime "created_at", null: false
    t.datetime "invitation_expires_at"
    t.text "invitation_token_digest"
    t.uuid "invited_by_id"
    t.text "merchant_code", null: false
    t.text "merchant_name", null: false
    t.text "state", default: "invited", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.index ["invitation_token_digest"], name: "index_merchant_memberships_on_invitation_token_digest", unique: true, where: "(invitation_token_digest IS NOT NULL)"
    t.index ["invited_by_id"], name: "index_merchant_memberships_on_invited_by_id"
    t.index ["user_id", "merchant_code"], name: "merchant_memberships_one_active_per_user", unique: true, where: "(state = 'active'::text)"
    t.index ["user_id"], name: "index_merchant_memberships_on_user_id"
    t.check_constraint "state = ANY (ARRAY['invited'::text, 'active'::text, 'suspended'::text, 'removed'::text])", name: "valid_membership_state"
  end

  create_table "passkey_credentials", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "external_id", null: false
    t.datetime "last_used_at"
    t.string "nickname"
    t.text "public_key", null: false
    t.integer "sign_count", default: 0, null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.index ["external_id"], name: "index_passkey_credentials_on_external_id", unique: true
    t.index ["user_id"], name: "index_passkey_credentials_on_user_id"
  end

  create_table "permissions", primary_key: "key", id: :text, force: :cascade do |t|
    t.text "action", null: false
    t.datetime "created_at", null: false
    t.text "description", null: false
    t.text "resource", null: false
  end

  create_table "portal_adjustment_approvals", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "approved_at"
    t.text "approved_by"
    t.uuid "core_break_id", null: false
    t.datetime "created_at", null: false
    t.text "last_event_id"
    t.jsonb "proposed_action", default: {}, null: false
    t.datetime "proposed_at", null: false
    t.text "proposed_by", null: false
    t.datetime "rejected_at"
    t.text "rejected_by"
    t.text "rejected_reason"
    t.text "state", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["core_break_id"], name: "index_portal_adjustment_approvals_on_core_break_id", unique: true
    t.index ["last_event_id"], name: "index_portal_adjustment_approvals_on_last_event_id"
    t.index ["state"], name: "index_portal_adjustment_approvals_on_state"
  end

  create_table "portal_api_keys", primary_key: "key_id", id: :text, force: :cascade do |t|
    t.datetime "created_at", default: -> { "now()" }, null: false
    t.text "created_by"
    t.datetime "expires_at"
    t.text "key_prefix", null: false
    t.text "kind", null: false
    t.text "label", default: "", null: false
    t.datetime "last_applied_at", default: -> { "now()" }, null: false
    t.text "last_event_id", default: "", null: false
    t.datetime "last_used_at"
    t.text "merchant_code", null: false
    t.text "mode", null: false
    t.datetime "revoked_at"
    t.text "scopes", default: [], null: false, array: true
    t.index ["key_id"], name: "index_portal_api_keys_on_key_id"
    t.index ["last_event_id"], name: "index_portal_api_keys_on_last_event_id"
    t.index ["merchant_code", "mode", "created_at"], name: "index_portal_api_keys_on_merchant_code_mode_created_at", order: { created_at: :desc }
    t.index ["merchant_code"], name: "index_portal_api_keys_on_merchant_code"
    t.index ["revoked_at"], name: "index_portal_api_keys_on_revoked_at"
  end

  create_table "portal_daily_metrics", primary_key: ["merchant_code", "day", "currency", "mode"], force: :cascade do |t|
    t.integer "chargeback_count", default: 0, null: false
    t.string "currency", limit: 3, null: false
    t.date "day", null: false
    t.integer "failed_count", default: 0, null: false
    t.bigint "gross_volume", default: 0, null: false
    t.text "merchant_code", null: false
    t.text "mode", null: false
    t.integer "payment_count", default: 0, null: false
    t.bigint "refund_volume", default: 0, null: false
    t.integer "succeeded_count", default: 0, null: false
    t.index ["merchant_code", "day"], name: "index_portal_daily_metrics_on_merchant_code_and_day"
  end

  create_table "portal_disputes", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.bigint "amount", null: false
    t.text "core_dispute_id", null: false
    t.text "core_payment_id"
    t.datetime "created_at", null: false
    t.text "currency", default: "GHS", null: false
    t.text "customer_msisdn"
    t.text "evidence_approved_by"
    t.datetime "evidence_draft_at"
    t.text "evidence_draft_by"
    t.text "evidence_draft_text"
    t.datetime "evidence_submitted_at"
    t.text "evidence_text"
    t.datetime "last_applied_at", default: -> { "now()" }, null: false
    t.text "last_event_id", default: "", null: false
    t.text "merchant_code", null: false
    t.text "network_deadline"
    t.datetime "opened_at"
    t.text "payment_reference"
    t.text "reason", null: false
    t.text "reference", null: false
    t.datetime "resolved_at"
    t.text "status", null: false
    t.datetime "updated_at", null: false
    t.index ["core_dispute_id"], name: "index_portal_disputes_on_core_dispute_id", unique: true
    t.index ["core_payment_id"], name: "index_portal_disputes_on_core_payment_id"
    t.index ["last_event_id"], name: "index_portal_disputes_on_last_event_id"
    t.index ["merchant_code", "created_at"], name: "index_portal_disputes_on_merchant_code_and_created_at"
    t.index ["merchant_code", "status"], name: "index_portal_disputes_on_merchant_code_and_status"
    t.index ["merchant_code"], name: "index_portal_disputes_on_merchant_code"
    t.index ["reference"], name: "index_portal_disputes_on_reference", unique: true
    t.index ["status"], name: "index_portal_disputes_on_status"
  end

  create_table "portal_email_blocklists", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "created_by"
    t.datetime "deleted_at"
    t.text "email", null: false
    t.text "label"
    t.text "merchant_code", null: false
    t.text "reason"
    t.datetime "updated_at", null: false
    t.index ["deleted_at"], name: "index_portal_email_blocklists_on_deleted_at"
    t.index ["merchant_code", "email"], name: "idx_portal_email_blocklists_unique_active", unique: true, where: "(deleted_at IS NULL)"
    t.index ["merchant_code"], name: "index_portal_email_blocklists_on_merchant_code"
  end

  create_table "portal_exports", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.text "merchant_code", null: false
    t.text "namespace", default: "payments", null: false
    t.text "format", null: false
    t.text "status", default: "pending", null: false
    t.integer "row_count"
    t.text "error_message"
    t.jsonb "filters", default: {}, null: false
    t.datetime "expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["merchant_code", "created_at"], name: "index_portal_exports_on_merchant_code_and_created_at"
    t.index ["user_id", "status"], name: "index_portal_exports_on_user_id_and_status"
    t.index ["user_id"], name: "index_portal_exports_on_user_id"
  end

  create_table "portal_ip_allowlists", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.text "cidr", null: false
    t.datetime "created_at", null: false
    t.text "created_by"
    t.datetime "deleted_at"
    t.text "label"
    t.text "merchant_code", null: false
    t.datetime "updated_at", null: false
    t.index ["deleted_at"], name: "index_portal_ip_allowlists_on_deleted_at"
    t.index ["merchant_code", "cidr"], name: "idx_portal_ip_allowlists_unique_active", unique: true, where: "(deleted_at IS NULL)"
    t.index ["merchant_code"], name: "index_portal_ip_allowlists_on_merchant_code"
  end

  create_table "portal_ip_blocklists", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "cidr", null: false
    t.datetime "created_at", null: false
    t.string "created_by"
    t.datetime "deleted_at"
    t.string "label"
    t.string "merchant_code", null: false
    t.string "reason"
    t.datetime "updated_at", null: false
    t.index ["merchant_code", "cidr"], name: "index_portal_ip_blocklists_on_merchant_and_cidr_active", unique: true, where: "(deleted_at IS NULL)"
    t.index ["merchant_code"], name: "index_portal_ip_blocklists_on_merchant_code"
  end

  create_table "portal_merchant_applications", primary_key: "application_code", id: :text, force: :cascade do |t|
    t.integer "aggregate_version", default: 0, null: false
    t.text "approved_by"
    t.string "country", limit: 2, null: false
    t.text "employee_range"
    t.text "industry"
    t.timestamptz "last_applied_at", null: false
    t.text "last_event_id", null: false
    t.text "legal_name", null: false
    t.text "merchant_code"
    t.text "rejected_reason"
    t.text "reviewed_by"
    t.text "status", null: false
    t.text "submitted_by_email"
    t.text "trading_name"
    t.string "recommended_by"
    t.timestamptz "recommended_at"
    t.text "recommendation_note"
    t.index ["last_event_id"], name: "index_portal_merchant_applications_on_last_event_id"
    t.index ["merchant_code"], name: "index_portal_merchant_applications_on_merchant_code"
    t.index ["status"], name: "index_portal_merchant_applications_on_status"
  end

  create_table "portal_merchant_balances", primary_key: ["merchant_code", "currency", "mode"], force: :cascade do |t|
    t.bigint "available", default: 0, null: false
    t.string "currency", limit: 3, null: false
    t.bigint "in_transit", default: 0, null: false
    t.datetime "last_applied_at", null: false
    t.text "last_event_id"
    t.text "merchant_code", null: false
    t.text "mode", null: false
    t.bigint "pending", default: 0, null: false
    t.bigint "reserved", default: 0, null: false
    t.index ["merchant_code"], name: "index_portal_merchant_balances_on_merchant_code"
  end

  create_table "portal_merchant_brandings", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "display_name"
    t.text "merchant_code", null: false
    t.text "support_email"
    t.text "support_phone"
    t.datetime "updated_at", null: false
    t.index ["merchant_code"], name: "index_portal_merchant_brandings_on_merchant_code", unique: true
  end

  create_table "portal_merchants", id: false, force: :cascade do |t|
    t.text "activity_state", default: "inactive", null: false
    t.integer "aggregate_version", default: 0, null: false
    t.text "country", default: "", null: false
    t.text "default_currency", default: "GHS", null: false
    t.datetime "last_applied_at", default: -> { "now()" }, null: false
    t.text "last_event_id", default: "", null: false
    t.text "legal_name", default: "", null: false
    t.boolean "live_mode_enabled", default: false, null: false
    t.text "merchant_code", null: false
    t.text "onboarding_state", default: "not_started", null: false
    t.text "risk_rating"
    t.boolean "sandbox_enabled", default: false, null: false
    t.text "status", default: "registered", null: false
    t.text "trading_name", default: "", null: false
    t.index ["last_event_id"], name: "index_portal_merchants_on_last_event_id"
    t.index ["merchant_code"], name: "index_portal_merchants_on_merchant_code", unique: true
  end

  create_table "portal_msisdn_allowlists", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "created_by"
    t.datetime "deleted_at"
    t.text "label"
    t.text "merchant_code", null: false
    t.text "msisdn", null: false
    t.datetime "updated_at", null: false
    t.index ["deleted_at"], name: "index_portal_msisdn_allowlists_on_deleted_at"
    t.index ["merchant_code", "msisdn"], name: "idx_portal_msisdn_allowlists_unique_active", unique: true, where: "(deleted_at IS NULL)"
    t.index ["merchant_code"], name: "index_portal_msisdn_allowlists_on_merchant_code"
  end

  create_table "portal_msisdn_blocklists", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "created_by"
    t.datetime "deleted_at"
    t.text "label"
    t.text "merchant_code", null: false
    t.text "msisdn", null: false
    t.text "reason"
    t.datetime "updated_at", null: false
    t.index ["deleted_at"], name: "index_portal_msisdn_blocklists_on_deleted_at"
    t.index ["merchant_code", "msisdn"], name: "idx_portal_msisdn_blocklists_unique_active", unique: true, where: "(deleted_at IS NULL)"
    t.index ["merchant_code"], name: "index_portal_msisdn_blocklists_on_merchant_code"
  end

  create_table "portal_notifications", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.string "body", null: false
    t.datetime "created_at", null: false
    t.string "event_type", null: false
    t.string "link"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "read_at"
    t.string "source_event_id"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.string "urgency", default: "info", null: false
    t.uuid "user_id", null: false
    t.index ["urgency"], name: "index_portal_notifications_on_urgency"
    t.index ["user_id", "created_at"], name: "index_portal_notifications_on_user_id_and_created_at"
    t.index ["user_id", "read_at"], name: "index_portal_notifications_on_user_id_and_read_at"
    t.index ["user_id", "source_event_id"], name: "idx_portal_notifs_on_user_source_event_id", unique: true, where: "(source_event_id IS NOT NULL)"
    t.index ["user_id"], name: "index_portal_notifications_on_user_id"
  end

  create_table "portal_payments", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.bigint "amount", null: false
    t.boolean "billing_shipping_match"
    t.text "core_payment_id", null: false
    t.datetime "created_at", null: false
    t.text "currency", default: "GHS", null: false
    t.text "customer_email"
    t.text "customer_msisdn"
    t.text "description"
    t.bigint "fee_amount"
    t.text "fulfilment_type"
    t.text "merchant_code", null: false
    t.jsonb "metadata", default: {}, null: false
    t.text "mode", default: "test", null: false
    t.bigint "net_amount"
    t.datetime "paid_at"
    t.text "payment_method"
    t.text "provider"
    t.text "reference"
    t.text "risk_decision"
    t.datetime "risk_flagged_at"
    t.float "risk_score"
    t.datetime "settled_at"
    t.text "settlement_code"
    t.text "shipping_country"
    t.text "status", null: false
    t.datetime "updated_at", null: false
    t.text "fee_kind", default: "psp_margin"
    t.index ["core_payment_id"], name: "index_portal_payments_on_core_payment_id", unique: true
    t.index ["merchant_code", "created_at"], name: "index_portal_payments_on_merchant_code_and_created_at"
    t.index ["merchant_code", "mode"], name: "index_portal_payments_on_merchant_code_and_mode"
    t.index ["merchant_code"], name: "index_portal_payments_on_merchant_code"
    t.index ["mode"], name: "index_portal_payments_on_mode"
    t.index ["payment_method"], name: "index_portal_payments_on_payment_method"
    t.index ["reference"], name: "index_portal_payments_on_reference"
    t.index ["risk_decision"], name: "index_portal_payments_on_risk_decision"
    t.index ["settlement_code"], name: "index_portal_payments_on_settlement_code"
    t.index ["status"], name: "index_portal_payments_on_status"
  end

  create_table "portal_payout_requests", force: :cascade do |t|
    t.bigint "amount"
    t.datetime "created_at", null: false
    t.string "currency", limit: 3, default: "GHS", null: false
    t.text "merchant_code", null: false
    t.text "reason", null: false
    t.string "request_code", null: false
    t.text "requested_by", null: false
    t.datetime "reviewed_at"
    t.text "reviewed_by"
    t.text "reviewer_note"
    t.text "state", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["merchant_code", "state"], name: "index_portal_payout_requests_on_merchant_code_and_state"
    t.index ["merchant_code"], name: "index_portal_payout_requests_on_merchant_code"
    t.index ["request_code"], name: "index_portal_payout_requests_on_request_code", unique: true
    t.index ["state"], name: "index_portal_payout_requests_on_state"
  end

  create_table "portal_payouts", primary_key: "payout_code", id: :text, force: :cascade do |t|
    t.integer "aggregate_version", default: 1, null: false
    t.bigint "amount", null: false
    t.string "currency", limit: 3, null: false
    t.text "destination_fingerprint", null: false
    t.text "destination_type", null: false
    t.text "failure_code"
    t.datetime "last_applied_at", null: false
    t.text "last_event_id", null: false
    t.text "merchant_code", null: false
    t.text "mode", null: false
    t.date "scheduled_for", null: false
    t.text "state", null: false
    t.text "recipient_name"
    t.boolean "is_disbursement", default: false, null: false
    t.bigint "fee_amount", default: 0, null: false
    t.index ["last_event_id"], name: "index_portal_payouts_on_last_event_id"
    t.index ["merchant_code", "scheduled_for"], name: "index_portal_payouts_on_merchant_code_and_scheduled_for"
    t.index ["merchant_code"], name: "index_portal_payouts_on_merchant_code"
  end

  create_table "portal_sales_leads", primary_key: "lead_code", id: :string, force: :cascade do |t|
    t.string "assigned_to"
    t.datetime "contacted_at"
    t.string "converted_merchant_code"
    t.string "country", null: false
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.string "first_name", null: false
    t.string "job_function"
    t.string "job_level"
    t.datetime "last_applied_at"
    t.string "last_event_id"
    t.string "last_name", null: false
    t.boolean "marketing_opt_in", default: false, null: false
    t.text "notes"
    t.string "phone"
    t.datetime "qualified_at"
    t.string "revenue_band"
    t.string "source", default: "web_form", null: false
    t.string "status", default: "new", null: false
    t.datetime "updated_at", null: false
    t.string "use_case"
    t.string "website_url"
    t.index ["created_at"], name: "index_portal_sales_leads_on_created_at"
    t.index ["email"], name: "index_portal_sales_leads_on_email"
    t.index ["status"], name: "index_portal_sales_leads_on_status"
  end

  create_table "portal_settlements", primary_key: "settlement_code", id: :text, force: :cascade do |t|
    t.integer "aggregate_version", default: 1, null: false
    t.string "bank_dispatch_ref"
    t.datetime "bank_dispatched_at"
    t.string "currency", limit: 3, null: false
    t.string "dispatch_approved_by"
    t.string "dispatch_rejected_by"
    t.string "dispatch_rejection_reason"
    t.bigint "expected_net", null: false
    t.bigint "gross_amount"
    t.integer "item_count"
    t.datetime "last_applied_at", null: false
    t.text "last_event_id", null: false
    t.text "merchant_code", null: false
    t.text "mode", null: false
    t.datetime "period_end", null: false
    t.datetime "period_start", null: false
    t.bigint "platform_fees"
    t.text "provider_code", null: false
    t.bigint "reported_net"
    t.text "state", null: false
    t.date "value_date"
    t.bigint "variance"
    t.index ["last_event_id"], name: "index_portal_settlements_on_last_event_id"
    t.index ["merchant_code"], name: "index_portal_settlements_on_merchant_code"
  end

  create_table "portal_webhook_deliveries", primary_key: "delivery_id", id: :text, force: :cascade do |t|
    t.integer "attempt", default: 1, null: false
    t.datetime "delivered_at"
    t.integer "duration_ms"
    t.text "endpoint_id", null: false
    t.text "event_id"
    t.text "event_type", null: false
    t.datetime "last_applied_at", default: -> { "now()" }, null: false
    t.text "merchant_code", null: false
    t.jsonb "request_body"
    t.jsonb "request_headers"
    t.text "response_body"
    t.integer "response_status"
    t.text "state", null: false
    t.index ["delivery_id"], name: "index_portal_webhook_deliveries_on_delivery_id"
    t.index ["endpoint_id", "last_applied_at"], name: "idx_on_endpoint_id_last_applied_at_5426289cd1"
    t.index ["endpoint_id"], name: "index_portal_webhook_deliveries_on_endpoint_id"
    t.index ["event_id"], name: "index_portal_webhook_deliveries_on_event_id"
    t.index ["merchant_code"], name: "index_portal_webhook_deliveries_on_merchant_code"
  end

  create_table "portal_webhook_endpoints", primary_key: "endpoint_id", id: :text, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.integer "consecutive_failures", default: 0, null: false
    t.datetime "created_at", default: -> { "now()" }, null: false
    t.datetime "deleted_at"
    t.datetime "disabled_at"
    t.datetime "last_applied_at", default: -> { "now()" }, null: false
    t.text "last_event_id", default: "", null: false
    t.text "merchant_code", null: false
    t.text "mode", null: false
    t.text "subscribed_events", default: [], null: false, array: true
    t.text "url", null: false
    t.index ["deleted_at"], name: "index_portal_webhook_endpoints_on_deleted_at"
    t.index ["endpoint_id"], name: "index_portal_webhook_endpoints_on_endpoint_id"
    t.index ["last_event_id"], name: "index_portal_webhook_endpoints_on_last_event_id"
    t.index ["merchant_code", "mode", "created_at"], name: "index_portal_webhook_endpoints_on_merchant_code_mode_created_at", order: { created_at: :desc }
    t.index ["merchant_code"], name: "index_portal_webhook_endpoints_on_merchant_code"
  end

  create_table "processed_events", primary_key: ["event_id", "consumer"], force: :cascade do |t|
    t.text "consumer", null: false
    t.text "event_id", null: false
    t.datetime "processed_at", null: false
    t.index ["processed_at"], name: "index_processed_events_on_processed_at"
  end

  create_table "role_assignment_requests", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "current_role_keys", default: [], null: false, array: true
    t.text "rejection_reason"
    t.uuid "requested_by_id", null: false
    t.string "requested_role_keys", default: [], null: false, array: true
    t.timestamptz "reviewed_at"
    t.uuid "reviewed_by_id"
    t.string "status", default: "pending", null: false
    t.uuid "target_user_id", null: false
    t.datetime "updated_at", null: false
    t.index ["requested_by_id"], name: "index_role_assignment_requests_on_requested_by_id"
    t.index ["reviewed_by_id"], name: "index_role_assignment_requests_on_reviewed_by_id"
    t.index ["status"], name: "index_role_assignment_requests_on_status"
    t.index ["target_user_id", "status"], name: "index_role_assignment_requests_on_target_user_id_and_status"
    t.index ["target_user_id"], name: "index_role_assignment_requests_on_target_user_id"
    t.check_constraint "reviewed_by_id IS NULL OR reviewed_by_id <> requested_by_id", name: "no_self_approve"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying::text, 'approved'::character varying::text, 'rejected'::character varying::text, 'cancelled'::character varying::text])", name: "valid_status"
    t.check_constraint "target_user_id <> requested_by_id", name: "no_self_request"
  end

  create_table "role_permissions", primary_key: ["role_key", "permission_key"], force: :cascade do |t|
    t.datetime "granted_at", null: false
    t.text "permission_key", null: false
    t.text "role_key", null: false
  end

  create_table "roles", primary_key: "key", id: :text, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description", null: false
    t.text "name", null: false
    t.text "scope", null: false
    t.boolean "system_role", default: true, null: false
    t.datetime "updated_at", null: false
    t.check_constraint "scope = ANY (ARRAY['merchant'::text, 'internal'::text])", name: "valid_role_scope"
  end

  create_table "saved_filters", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.jsonb "filters", default: {}, null: false
    t.text "name", null: false
    t.text "namespace", null: false
    t.boolean "shared_with_merchant", default: false, null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.index ["user_id", "namespace"], name: "index_saved_filters_on_user_id_and_namespace"
    t.index ["user_id"], name: "index_saved_filters_on_user_id"
  end

  create_table "sso_configurations", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "deactivated_at"
    t.string "email_domain", null: false
    t.text "idp_cert", null: false
    t.string "idp_entity_id"
    t.string "idp_sso_target_url", null: false
    t.string "merchant_code", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["deactivated_at"], name: "index_sso_configurations_on_deactivated_at"
    t.index ["email_domain"], name: "index_sso_configurations_on_email_domain", unique: true
    t.index ["merchant_code"], name: "index_sso_configurations_on_merchant_code"
  end

  create_table "user_audit_events", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "event_type", null: false
    t.string "ip_address"
    t.jsonb "metadata", default: {}, null: false
    t.string "user_agent"
    t.uuid "user_id", null: false
    t.index ["user_id", "created_at"], name: "index_user_audit_events_on_user_id_and_created_at"
  end

  create_table "user_roles", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at"
    t.datetime "granted_at", null: false
    t.uuid "granted_by_id"
    t.text "merchant_code"
    t.datetime "revoked_at"
    t.text "role_key", null: false
    t.datetime "updated_at", null: false
    t.uuid "user_id", null: false
    t.index ["granted_by_id"], name: "index_user_roles_on_granted_by_id"
    t.index ["user_id", "role_key", "merchant_code"], name: "user_roles_active_unique", unique: true, where: "(revoked_at IS NULL)"
    t.index ["user_id"], name: "index_user_roles_on_user_id"
  end

  create_table "user_sessions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "device_fingerprint", null: false
    t.datetime "expires_at", null: false
    t.text "ip"
    t.datetime "mfa_satisfied_at"
    t.datetime "revoked_at"
    t.text "session_token_digest", null: false
    t.text "user_agent_hash"
    t.uuid "user_id", null: false
    t.index ["expires_at"], name: "index_user_sessions_on_expires_at"
    t.index ["session_token_digest"], name: "index_user_sessions_on_session_token_digest", unique: true
    t.index ["user_id", "revoked_at"], name: "index_user_sessions_on_user_id_and_revoked_at"
    t.index ["user_id"], name: "index_user_sessions_on_user_id"
  end

  create_table "users", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.integer "consumed_timestep"
    t.datetime "created_at", null: false
    t.datetime "current_sign_in_at"
    t.string "current_sign_in_ip"
    t.string "email", default: "", null: false
    t.integer "email_otp_attempts", default: 0, null: false
    t.string "email_otp_digest"
    t.datetime "email_otp_expires_at"
    t.string "encrypted_password", default: "", null: false
    t.integer "failed_attempts", default: 0, null: false
    t.string "first_name"
    t.datetime "invitation_expires_at"
    t.text "invitation_token_digest"
    t.uuid "invited_by_id"
    t.text "kind", default: "merchant_user", null: false
    t.string "language_preference", default: "en", null: false
    t.string "last_name"
    t.datetime "last_sign_in_at"
    t.string "last_sign_in_ip"
    t.datetime "locked_at"
    t.jsonb "notification_preferences", default: "{\"events\":{\"payment_success\":true,\"payment_failed\":true,\"dispute_opened\":true,\"dispute_resolved\":true,\"kyb_status\":true,\"new_team_member\":false,\"api_key_created\":false,\"login_new_device\":true},\"channels\":{\"email\":true,\"in_app\":true}}", null: false
    t.text "otp_recovery_codes"
    t.boolean "otp_required_for_login", default: false, null: false
    t.string "otp_secret"
    t.string "phone_number", comment: "E.164 format, e.g. +233201234567. Optional; SMS notifications sent only when present."
    t.string "provider"
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.integer "sign_in_count", default: 0, null: false
    t.string "theme_preference", default: "system", null: false
    t.string "uid"
    t.string "unlock_token"
    t.datetime "updated_at", null: false
    t.text "user_code"
    t.boolean "password_set_by_user", default: false, null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["invitation_token_digest"], name: "index_users_on_invitation_token_digest", unique: true, where: "(invitation_token_digest IS NOT NULL)"
    t.index ["phone_number"], name: "index_users_on_phone_number", unique: true, where: "(phone_number IS NOT NULL)"
    t.index ["provider", "uid"], name: "index_users_on_provider_and_uid", unique: true, where: "(uid IS NOT NULL)"
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["unlock_token"], name: "index_users_on_unlock_token", unique: true
    t.index ["user_code"], name: "index_users_on_user_code", unique: true
    t.check_constraint "kind = ANY (ARRAY['merchant_user'::text, 'internal_staff'::text])", name: "valid_user_kind"
  end

  create_table "versions", force: :cascade do |t|
    t.datetime "created_at"
    t.text "event", null: false
    t.text "item_id", null: false
    t.text "item_type", null: false
    t.jsonb "object"
    t.jsonb "object_changes"
    t.text "whodunnit"
    t.index ["created_at"], name: "index_versions_on_created_at"
    t.index ["item_type", "item_id"], name: "index_versions_on_item_type_and_item_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "ai_chat_messages", "ai_chat_threads"
  add_foreign_key "ai_chat_threads", "users"
  add_foreign_key "audit_logs", "users"
  add_foreign_key "merchant_memberships", "users"
  add_foreign_key "merchant_memberships", "users", column: "invited_by_id"
  add_foreign_key "passkey_credentials", "users"
  add_foreign_key "portal_exports", "users"
  add_foreign_key "portal_notifications", "users"
  add_foreign_key "portal_payments", "portal_settlements", column: "settlement_code", primary_key: "settlement_code", on_delete: :nullify
  add_foreign_key "role_assignment_requests", "users", column: "requested_by_id"
  add_foreign_key "role_assignment_requests", "users", column: "reviewed_by_id"
  add_foreign_key "role_assignment_requests", "users", column: "target_user_id"
  add_foreign_key "role_permissions", "permissions", column: "permission_key", primary_key: "key"
  add_foreign_key "role_permissions", "roles", column: "role_key", primary_key: "key"
  add_foreign_key "saved_filters", "users"
  add_foreign_key "user_audit_events", "users"
  add_foreign_key "user_roles", "roles", column: "role_key", primary_key: "key"
  add_foreign_key "user_roles", "users"
  add_foreign_key "user_roles", "users", column: "granted_by_id"
  add_foreign_key "user_sessions", "users"
  add_foreign_key "users", "users", column: "invited_by_id"
end
