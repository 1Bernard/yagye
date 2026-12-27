# frozen_string_literal: true

class SavedFilter < ApplicationRecord
  belongs_to :user

  NAMESPACES = %w[Payments Settlements Payouts Disputes].freeze

  validates :namespace, inclusion: { in: NAMESPACES }
  validates :name, presence: true, length: { maximum: 80 }
  validates :filters, presence: true

  scope :for_user, ->(user) { where(user: user) }
  scope :shared, -> { where(shared_with_merchant: true) }

  def self.visible_to(user)
    own = where(user: user)

    return own unless user.merchant_code.present?

    teammate_ids = User.joins(:merchant_memberships)
                       .where.not(id: user.id)
                       .where(merchant_memberships: { merchant_code: user.merchant_code, state: "active" })
                       .select(:id)

    own.or(where(shared_with_merchant: true, user_id: teammate_ids))
  end
end
