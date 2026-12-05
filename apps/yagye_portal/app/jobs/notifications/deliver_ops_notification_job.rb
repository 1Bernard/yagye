# frozen_string_literal: true

module Notifications
  class DeliverOpsNotificationJob < ApplicationJob
    queue_as :notifications

    def perform(user_ids:, event_type:, title:, body:, link: nil, metadata: {},
                urgency: "info", source_event_id: nil)
      users = User.where(id: user_ids)
      Notifications::DeliveryService.deliver_to_users(
        users:           users,
        event_type:      event_type,
        title:           title,
        body:            body,
        link:            link,
        metadata:        metadata,
        urgency:         urgency,
        source_event_id: source_event_id
      )
    end
  end
end
