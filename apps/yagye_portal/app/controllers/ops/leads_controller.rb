# frozen_string_literal: true

module Ops
  class LeadsController < ApplicationController
    before_action :require_internal_staff!

    def index
      authorize :portal_sales_lead, :index?, policy_class: PortalSalesLeadPolicy
      status = params[:status].presence
      leads  = PortalSalesLead.by_status(status || PortalSalesLead::STATUSES).recent

      render Ops::Leads::IndexView.new(leads: leads, status_filter: status)
    end

    def show
      @lead = PortalSalesLead.find_by!(lead_code: params[:id])
      authorize @lead, policy_class: PortalSalesLeadPolicy
      render Ops::Leads::ShowView.new(lead: @lead)
    end

    def update
      @lead = PortalSalesLead.find_by!(lead_code: params[:id])
      authorize @lead, policy_class: PortalSalesLeadPolicy

      if @lead.update(lead_update_params)
        redirect_to ops_lead_path(@lead.lead_code), notice: "Lead updated."
      else
        render Ops::Leads::ShowView.new(lead: @lead), status: :unprocessable_entity
      end
    end

    private

    def lead_update_params
      params.require(:portal_sales_lead).permit(:status, :assigned_to, :notes)
    end

    def require_internal_staff!
      redirect_to root_path, alert: "Not authorised." unless current_user&.internal_staff?
    end
  end
end
