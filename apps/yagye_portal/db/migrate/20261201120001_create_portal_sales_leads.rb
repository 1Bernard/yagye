class CreatePortalSalesLeads < ActiveRecord::Migration[8.0]
  def change
    create_table :portal_sales_leads, id: false, force: :cascade do |t|
      t.string  :lead_code, primary_key: true, null: false
      t.string  :status, null: false, default: "new"

      t.string  :email, null: false
      t.string  :first_name, null: false
      t.string  :last_name, null: false
      t.string  :phone
      t.string  :country, null: false

      t.string  :revenue_band
      t.string  :job_level
      t.string  :job_function
      t.string  :use_case
      t.string  :website_url
      t.text    :notes
      t.boolean :marketing_opt_in, null: false, default: false

      t.string  :source, null: false, default: "web_form"
      t.string  :assigned_to
      t.datetime :contacted_at
      t.datetime :qualified_at
      t.string  :converted_merchant_code

      t.string  :last_event_id
      t.datetime :last_applied_at

      t.timestamps
    end

    add_index :portal_sales_leads, :status
    add_index :portal_sales_leads, :email
    add_index :portal_sales_leads, :created_at
  end
end
