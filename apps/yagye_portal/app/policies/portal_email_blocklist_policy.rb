# frozen_string_literal: true

class PortalEmailBlocklistPolicy < ApplicationPolicy
  def create?  = permitted?("developers.manage_allowlists") || internal_staff?
  def destroy? = permitted?("developers.manage_allowlists") || internal_staff?
end
