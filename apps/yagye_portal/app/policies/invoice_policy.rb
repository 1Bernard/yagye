# frozen_string_literal: true

class InvoicePolicy < ApplicationPolicy
  def index?  = permitted?("payments.manage")
  def show?   = permitted?("payments.manage")
  def new?    = permitted?("payments.manage")
  def create? = permitted?("payments.manage")
  def update? = permitted?("payments.manage")
  def issue?  = permitted?("payments.manage")
  def void?   = permitted?("payments.manage")
end
