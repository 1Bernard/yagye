# frozen_string_literal: true

class DashboardPolicy < ApplicationPolicy
  # All authenticated users may view the dashboard.
  # The content adapts based on their permission set.
  def index?
    user.present?
  end

  # Only merchant users have a business digest; ops never do.
  def business_digest?
    user.present? && !user.internal_staff?
  end
end
