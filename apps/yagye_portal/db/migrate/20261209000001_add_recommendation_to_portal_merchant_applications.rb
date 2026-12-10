# frozen_string_literal: true

class AddRecommendationToPortalMerchantApplications < ActiveRecord::Migration[8.0]
  def change
    add_column :portal_merchant_applications, :recommended_by,   :string
    add_column :portal_merchant_applications, :recommended_at,   :timestamptz
    add_column :portal_merchant_applications, :recommendation_note, :text
  end
end
