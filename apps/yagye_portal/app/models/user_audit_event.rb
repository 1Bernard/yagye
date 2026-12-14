# frozen_string_literal: true

class UserAuditEvent < ApplicationRecord
  belongs_to :user

  EVENTS = %w[
    signed_in signed_out
    password_changed password_set
    totp_enabled totp_disabled totp_enrollment_failed
    email_otp_sent email_otp_verified email_otp_failed email_otp_locked
    profile_updated
    api_key_created api_key_revoked
    webhook_added webhook_removed
    ip_allowlisted ip_removed
    ip_blocked ip_unblocked
    msisdn_allowlisted msisdn_removed
    msisdn_blocked msisdn_unblocked
    session_revoked
  ].freeze

  validates :event_type, inclusion: { in: EVENTS }

  scope :recent, -> { order(created_at: :desc) }

  LABELS = {
    "signed_in"          => "Signed in",
    "signed_out"         => "Signed out",
    "password_changed"   => "Password changed",
    "password_set"       => "Password set",
    "totp_enabled"           => "2FA enabled",
    "totp_disabled"          => "2FA disabled",
    "totp_enrollment_failed" => "2FA enrollment failed",
    "email_otp_sent"     => "Email code sent",
    "email_otp_verified" => "Signed in via email code",
    "email_otp_failed"   => "Email code failed",
    "email_otp_locked"   => "Email code locked (too many attempts)",
    "profile_updated"    => "Profile updated",
    "api_key_created"   => "API key created",
    "api_key_revoked"   => "API key revoked",
    "webhook_added"     => "Webhook added",
    "webhook_removed"   => "Webhook removed",
    "ip_allowlisted"    => "IP address added",
    "ip_removed"        => "IP address removed",
    "ip_blocked"        => "IP address blocked",
    "ip_unblocked"      => "IP address unblocked",
    "msisdn_allowlisted" => "Phone number added to allowlist",
    "msisdn_removed"    => "Phone number removed from allowlist",
    "msisdn_blocked"    => "Phone number blocked",
    "msisdn_unblocked"  => "Phone number unblocked",
    "session_revoked"   => "Session revoked"
  }.freeze

  ICONS = {
    "signed_in"          => :check_circle,
    "signed_out"         => :logout,
    "password_changed"   => :lock,
    "password_set"       => :lock,
    "totp_enabled"           => :shield,
    "totp_disabled"          => :shield,
    "totp_enrollment_failed" => :shield_off,
    "email_otp_sent"     => :mail,
    "email_otp_verified" => :check_circle,
    "email_otp_failed"   => :x,
    "email_otp_locked"   => :shield_off,
    "profile_updated"    => :edit,
    "api_key_created"   => :key,
    "api_key_revoked"   => :key,
    "webhook_added"     => :link,
    "webhook_removed"   => :link,
    "ip_allowlisted"    => :globe,
    "ip_removed"        => :globe,
    "ip_blocked"        => :shield_off,
    "ip_unblocked"      => :shield,
    "msisdn_allowlisted" => :phone,
    "msisdn_removed"    => :phone,
    "msisdn_blocked"    => :shield_off,
    "msisdn_unblocked"  => :shield,
    "session_revoked"   => :x
  }.freeze

  def label
    LABELS.fetch(event_type, event_type.humanize)
  end

  def icon
    ICONS.fetch(event_type, :clock)
  end
end
