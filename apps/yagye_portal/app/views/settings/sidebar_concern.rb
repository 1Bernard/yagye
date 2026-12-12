# frozen_string_literal: true

module Settings
  module SidebarConcern
    include UI::Theme

    # The active key used to highlight the current settings tab.
    # Override in the including view if needed.
    def settings_active_tab = nil

    def nav_groups
      account_items = [
        { key: "profile",       label: "Profile",       icon: :user   },
        { key: "security",      label: "Security",      icon: :shield },
        { key: "notifications", label: "Notifications", icon: :bell   }
      ]
      account_items << { key: "verification", label: "Verification", icon: :check_circle } if @current_user&.merchant_user?

      groups = [
        { label: "Account", items: account_items },
        { label: "Access",  items: [ { key: "allowlists", label: "Allowlists", icon: :lock } ] }
      ]

      if @current_user&.merchant_user?
        groups << {
          label: "Finance",
          items: [
            { key: "payouts",         label: "Payouts",          icon: :trending_up },
            { key: "payment_methods", label: "Payment Methods",  icon: :credit_card },
            { key: "receipt",         label: "Receipts",         icon: :file }
          ]
        }
        groups << {
          label: "Marketplace",
          items: [
            { key: "payout_recipients", label: "Payout Recipients", icon: :arrow_up,
              href: payout_recipients_path }
          ]
        }
      end

      show_sso = @current_user.internal_staff? ||
                 SsoConfiguration.active_for_email_domain?(@current_user.email.to_s)
      groups << { label: "Enterprise", items: [ { key: "sso", label: "Single Sign-On", icon: :building } ] } if show_sso

      groups
    end

    def settings_sidebar
      nav(class: "w-[172px] flex-shrink-0 sticky top-6 flex flex-col gap-5") do
        nav_groups.each { |group| settings_sidebar_group(group) }
      end
    end

    def settings_sidebar_group(group)
      div do
        p(class: "text-[10.5px] font-semibold text-gray-400 uppercase tracking-[0.07em] mb-[6px] px-3") do
          plain group[:label]
        end
        div(class: "flex flex-col gap-[2px]") do
          group[:items].each { |item| settings_sidebar_link(item) }
        end
      end
    end

    def settings_sidebar_link(item)
      href   = item[:href] || settings_path(tab: item[:key])
      active = item[:href] ? request.path == item[:href] : settings_active_tab == item[:key]

      if active
        a(href: href,
          class: "flex items-center gap-[10px] px-3 py-[8px] rounded-[10px] text-[13px] font-semibold no-underline transition-colors",
          style: "background:rgba(61,71,245,0.09);color:#{BRAND}") do
          span(class: "flex w-[14px] h-[14px] flex-shrink-0", style: "color:#{BRAND}") do
            render UI::Icon.new(item[:icon], class: "w-full h-full")
          end
          plain item[:label]
        end
      else
        a(href: href,
          class: "flex items-center gap-[10px] px-3 py-[8px] rounded-[10px] text-[13px] font-medium " \
                 "text-gray-500 hover:bg-gray-50 hover:text-gray-700 no-underline transition-colors") do
          span(class: "flex w-[14px] h-[14px] flex-shrink-0 text-gray-400") do
            render UI::Icon.new(item[:icon], class: "w-full h-full")
          end
          plain item[:label]
        end
      end
    end
  end
end
