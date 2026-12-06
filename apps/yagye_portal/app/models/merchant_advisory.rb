# frozen_string_literal: true

class MerchantAdvisory < ApplicationRecord
  validates :merchant_code, :week_start, :week_end, presence: true

  scope :for_merchant, ->(code) { where(merchant_code: code) }

  def self.latest_for(merchant_code)
    for_merchant(merchant_code).order(week_end: :desc).first
  end

  def enough_live_weeks?
    completed_live_weeks.to_i >= 2
  end

end
