# frozen_string_literal: true

class IncomingWebhookPolicy < ApplicationPolicy
  def index? = internal_staff?
  def show?  = internal_staff?
end
