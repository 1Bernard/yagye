# frozen_string_literal: true

class CustomerAiInsight < ApplicationRecord
  validates :merchant_code, :customer_id, :content, presence: true

  def stale?
    generated_at.nil? || generated_at < 23.hours.ago
  end
end
