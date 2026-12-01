# frozen_string_literal: true

module Notifications
  class IndexView < ApplicationComponent
    include UI::Theme

    def initialize(notifications:, next_cursor: nil)
      @notifications = notifications
      @next_cursor   = next_cursor
    end

    def view_template
      render Layout::Shell.new(
        active_nav:  :notifications,
        title:       "Notifications",
        breadcrumbs: [ { label: "Notifications" } ]
      ) do
        page_header
        notifications_list
        pagination_footer if @next_cursor
      end
    end

    private

    def page_header
      div(class: "flex items-center justify-between mb-6") do
        h1(class: TYPE_DISPLAY) { plain "Notifications" }
        if @notifications.any? { |n| !n.read? }
          a(href: notifications_read_all_path,
            data: { turbo_method: :patch },
            class: "text-[12px] font-medium text-blue-600 hover:text-blue-700 transition-colors") do
            plain "Mark all as read"
          end
        end
      end
    end

    def notifications_list
      if @notifications.empty?
        div(class: "#{SURFACE_CARD} rounded-2xl p-12 text-center") do
          div(class: "flex justify-center mb-3") do
            span(class: "flex w-8 h-8 text-gray-300") do
              render UI::Icon.new(:bell, class: "w-full h-full")
            end
          end
          p(class: TYPE_BODY) { plain "You're all caught up — no notifications." }
        end
      else
        grouped = @notifications.group_by { |n| date_group_label(n.created_at) }
        grouped.each do |label, group|
          div(class: "mb-5") do
            p(class: "text-[11px] font-semibold tracking-wider uppercase text-gray-400 mb-2 px-1") do
              plain label
            end
            div(class: "#{SURFACE_CARD} rounded-2xl overflow-hidden") do
              group.each { |n| render Notifications::RowComponent.new(notification: n) }
            end
          end
        end
      end
    end

    def date_group_label(time)
      date = time.to_date
      today     = Date.current
      yesterday = Date.yesterday
      if date == today
        "Today"
      elsif date == yesterday
        "Yesterday"
      elsif date >= today - 7
        date.strftime("%A")
      elsif date.year == today.year
        date.strftime("%-d %B")
      else
        date.strftime("%-d %B %Y")
      end
    end

    def pagination_footer
      div(class: "mt-4 flex justify-center") do
        a(href: notifications_path(
                  before_created_at: @next_cursor[:created_at],
                  before_id:         @next_cursor[:id]
                ),
          class: "text-[12.5px] text-gray-500 hover:text-gray-700 transition-colors py-2 px-4") do
          plain "Load older notifications"
        end
      end
    end
  end
end
