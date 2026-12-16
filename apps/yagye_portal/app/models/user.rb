# frozen_string_literal: true

require "bcrypt"

class User < ApplicationRecord
  devise :database_authenticatable,
         :two_factor_authenticatable,
         :recoverable,
         :rememberable,
         :validatable,
         :trackable,
         :lockable,
         :timeoutable,
         :omniauthable, omniauth_providers: [:google_oauth2]

  encrypts :otp_secret
  encrypts :otp_recovery_codes

  has_paper_trail only: %i[first_name last_name otp_required_for_login theme_preference language_preference]
  has_many :user_audit_events, dependent: :destroy

  before_create :generate_user_code

  has_many :user_roles, dependent: :destroy
  has_many :active_user_roles, -> { active }, class_name: "UserRole"
  has_many :roles, through: :active_user_roles
  has_many :merchant_memberships, dependent: :destroy
  has_one :active_membership, -> { active }, class_name: "MerchantMembership"
  belongs_to :invited_by, class_name: "User", optional: true
  has_many :passkey_credentials, dependent: :destroy
  has_many :portal_notifications, dependent: :destroy
  has_many :user_sessions, dependent: :destroy
  has_many :saved_filters, dependent: :destroy

  attribute :notification_preferences, :json, default: {}

  validates :kind, inclusion: { in: %w[merchant_user internal_staff] }

  NOTIFICATION_EVENT_KEYS   = %w[payment_success payment_failed dispute_opened dispute_resolved
                                  kyb_status new_team_member api_key_created login_new_device].freeze
  NOTIFICATION_CHANNEL_KEYS = %w[email in_app sms].freeze

  PHONE_E164_REGEX = /\A\+[1-9]\d{6,14}\z/

  validates :phone_number,
            format:      { with: PHONE_E164_REGEX, message: "must be in E.164 format (e.g. +233201234567)" },
            uniqueness:  { allow_blank: true },
            allow_blank: true

  def notification_pref(scope, key)
    prefs = notification_preferences
    prefs = JSON.parse(prefs) if prefs.is_a?(String)
    (prefs&.dig(scope.to_s, key.to_s) != false)
  rescue JSON::ParserError
    true
  end

  RECOVERY_CODE_COUNT = 10

  def generate_recovery_codes!
    plain = Array.new(RECOVERY_CODE_COUNT) do
      raw = SecureRandom.hex(5).upcase
      "#{raw[0, 5]}-#{raw[5, 5]}"
    end
    hashes = plain.map { |c| BCrypt::Password.create(c) }
    update!(otp_recovery_codes: hashes.to_json)
    plain
  end

  def consume_recovery_code!(input)
    return false unless otp_recovery_codes.present?

    normalized = input.to_s.upcase.delete("-")
    hashes = JSON.parse(otp_recovery_codes)
    match = hashes.find { |h| BCrypt::Password.new(h) == normalized }
    return false unless match

    update!(otp_recovery_codes: (hashes - [ match ]).to_json)
    true
  end

  # PCI DSS 4.0 §8.2.8: privileged sessions must time out after at most 15 min.
  # Devise reads this method if present, falling back to config.timeout_in.
  def timeout_in
    internal_staff? ? 15.minutes : 30.minutes
  end

  def full_name
    [ first_name, last_name ].compact.join(" ").presence || email
  end

  def internal_staff?
    kind == "internal_staff"
  end

  def merchant_user?
    kind == "merchant_user"
  end

  EMAIL_OTP_EXPIRY   = 10.minutes
  MAX_OTP_ATTEMPTS   = 5

  def generate_email_otp!
    code = SecureRandom.random_number(10**6).to_s.rjust(6, "0")
    update!(
      email_otp_digest:     BCrypt::Password.create(code),
      email_otp_expires_at: EMAIL_OTP_EXPIRY.from_now,
      email_otp_attempts:   0
    )
    code
  end

  # Returns true on success, :locked when brute-force limit hit, false on bad/expired code.
  def verify_email_otp!(code)
    return false if email_otp_digest.blank?
    return false if email_otp_expires_at.blank? || Time.current > email_otp_expires_at

    if email_otp_attempts >= MAX_OTP_ATTEMPTS
      update!(email_otp_digest: nil, email_otp_expires_at: nil, email_otp_attempts: 0)
      return :locked
    end

    if BCrypt::Password.new(email_otp_digest) == code
      update!(email_otp_digest: nil, email_otp_expires_at: nil, email_otp_attempts: 0)
      true
    else
      increment!(:email_otp_attempts)
      if email_otp_attempts >= MAX_OTP_ATTEMPTS
        update!(email_otp_digest: nil, email_otp_expires_at: nil)
        :locked
      else
        false
      end
    end
  end

  def email_otp_recently_sent?
    email_otp_expires_at.present? && email_otp_expires_at > (EMAIL_OTP_EXPIRY - 1.minute).from_now
  end

  # Dynamic permission check.
  # Results are cached per-request in Current.permissions (a Set).
  # Cost: 1 SQL query on first call, zero thereafter for that request.
  def permitted?(permission_key)
    permissions_cache.include?(permission_key.to_s)
  end

  def merchant_code
    active_membership&.merchant_code
  end

  # ── Staff invitation token (mirrors MerchantMembership pattern) ───────────

  def self.from_google_omniauth(auth)
    find_or_initialize_by(email: auth.info.email).tap do |user|
      # Refuse to overwrite an existing email/password account via Google OAuth.
      # Without this, anyone with a Google account sharing the same email could
      # silently take over a portal account without knowing the password.
      if user.persisted? && user.provider.blank?
        user.errors.add(:base, "An account with this email already exists. Sign in with your email and password instead.")
        next
      end

      user.first_name  ||= auth.info.first_name.presence || auth.info.name.to_s.split.first
      user.last_name   ||= auth.info.last_name.presence  || auth.info.name.to_s.split.last
      user.uid           = auth.uid
      user.provider      = auth.provider
      if user.new_record?
        user.password = Devise.friendly_token[0, 20]
        user.kind     = "merchant_user"
      end
      user.save
    end
  end

  def self.generate_invitation_token!
    raw    = SecureRandom.urlsafe_base64(32)
    digest = Digest::SHA256.hexdigest(raw)
    [ raw, digest ]
  end

  def self.find_by_staff_invitation_token(raw_token)
    digest = Digest::SHA256.hexdigest(raw_token.to_s)
    find_by(invitation_token_digest: digest)
  end

  def staff_invitation_valid?
    invitation_token_digest.present? &&
      invitation_expires_at.present? &&
      invitation_expires_at > Time.current
  end

  def accept_staff_invitation!
    update!(invitation_token_digest: nil, invitation_expires_at: nil)
  end

  # Returns 1, 2, or 3 for merchant users; nil for internal staff.
  # Tier is derived from KYB application status until a dedicated tier column lands (P13+).
  def merchant_tier
    return nil if internal_staff?
    app = PortalMerchantApplication.find_by(merchant_code: merchant_code)
    case app&.status
    when "approved"                        then 3
    when "under_review", "submitted"       then 2
    else                                        1
    end
  end

  private

  def permissions_cache
    if Current.permissions && Current.permissions_user_id == id
      Current.permissions
    else
      perms = load_permissions_set
      if Current.user.nil? || Current.user.id == id
        Current.permissions = perms
        Current.permissions_user_id = id
      end
      perms
    end
  end

  def load_permissions_set
    scope = UserRole.active.where(user_id: id)
    if merchant_user? && merchant_code.present?
      scope = scope.where(merchant_code: [ merchant_code, nil ])
    end
    Set.new(
      scope.joins(role: :role_permissions)
        .pluck("role_permissions.permission_key")
    )
  end

  def generate_user_code
    loop do
      code = "USR-#{SecureRandom.alphanumeric(8).upcase}"
      unless User.exists?(user_code: code)
        self.user_code = code
        break
      end
    end
  end
end
