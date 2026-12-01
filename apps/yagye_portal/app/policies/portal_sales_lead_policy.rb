# frozen_string_literal: true

class PortalSalesLeadPolicy < ApplicationPolicy
  def index?  = internal_staff?
  def show?   = internal_staff?
  def update? = internal_staff?

  class Scope < Scope
    def resolve
      return scope.all if user.internal_staff?
      scope.none
    end
  end
end
