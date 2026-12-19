# frozen_string_literal: true

class MerchantAiInsight < ApplicationRecord
  validates :merchant_code, presence: true
  validates :insights, presence: true

  def stale?
    generated_at.nil? || generated_at < 23.hours.ago
  end
end
