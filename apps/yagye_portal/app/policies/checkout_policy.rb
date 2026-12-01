# frozen_string_literal: true

class CheckoutPolicy < ApplicationPolicy
  def index?         = permitted?("payments.manage")
  def create?        = permitted?("payments.manage")
  def new?           = permitted?("payments.manage")
  def manage_layout? = permitted?("payments.manage")
end
