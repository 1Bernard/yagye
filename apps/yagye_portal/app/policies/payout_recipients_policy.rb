# frozen_string_literal: true

class PayoutRecipientsPolicy < ApplicationPolicy
  def index?   = permitted?("payouts.view")
  def create?  = permitted?("payouts.view")
  def destroy? = permitted?("payouts.view")
end
