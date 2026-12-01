# frozen_string_literal: true

class PortalIpAllowlistPolicy < ApplicationPolicy
  def create?  = permitted?("developers.manage_allowlists") || internal_staff?
  def destroy? = permitted?("developers.manage_allowlists") || internal_staff?
end
