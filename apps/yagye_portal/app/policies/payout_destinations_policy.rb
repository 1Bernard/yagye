# frozen_string_literal: true

class PayoutDestinationsPolicy < ApplicationPolicy
  def create?      = permitted?("account.manage_payout_destinations")
  def set_default? = permitted?("account.manage_payout_destinations")
  def destroy?     = permitted?("account.manage_payout_destinations")
  def verify?      = user.internal_staff?
end
