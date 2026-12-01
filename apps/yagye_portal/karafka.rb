# frozen_string_literal: true

class KarafkaApp < Karafka::App
  setup do |config|
    config.kafka = { 'bootstrap.servers': ENV.fetch("KAFKA_BOOTSTRAP_SERVERS", "127.0.0.1:9092") }
    config.client_id = "yagye-portal-#{Process.pid}-#{Socket.gethostname}"
    config.group_id  = "yagye_portal_consumer"
    # Recreate consumers with each batch. This will allow Rails code reload to work in the
    # development mode. Otherwise Karafka process would not be aware of code changes
    config.consumer_persistence = !Rails.env.development?
    config.strict_topics_namespacing = false
  end

  # Comment out this part if you are not using instrumentation and/or you are not
  # interested in logging events for certain environments. Since instrumentation
  # notifications add extra boilerplate, if you want to achieve max performance,
  # listen to only what you really need for given environment.
  Karafka.monitor.subscribe(
    Karafka::Instrumentation::LoggerListener.new(
      # Karafka, when the logger is set to info, produces logs each time it polls data from an
      # internal messages queue. This can be extensive, so you can turn it off by setting below
      # to false.
      log_polling: true
    )
  )
  # Karafka.monitor.subscribe(Karafka::Instrumentation::ProctitleListener.new)

  # This logger prints the producer development info using the Karafka logger.
  # It is similar to the consumer logger listener but producer oriented.
  Karafka.producer.monitor.subscribe(
    WaterDrop::Instrumentation::LoggerListener.new(
      # Log producer operations using the Karafka logger
      Karafka.logger,
      # If you set this to true, logs will contain each message details
      # Please note, that this can be extensive
      log_messages: false
    )
  )

  # You can subscribe to all consumer related errors and record/track them that way
  #
  # Karafka.monitor.subscribe 'error.occurred' do |event|
  #   type = event[:type]
  #   error = event[:error]
  #   details = (error.backtrace || []).join("\n")
  #   ErrorTracker.send_error(error, type, details)
  # end

  # You can subscribe to all producer related errors and record/track them that way
  # Please note, that producer and consumer have their own notifications pipeline so you need to
  # setup error tracking independently for each of them
  #
  # Karafka.producer.monitor.subscribe('error.occurred') do |event|
  #   type = event[:type]
  #   error = event[:error]
  #   details = (error.backtrace || []).join("\n")
  #   ErrorTracker.send_error(error, type, details)
  # end

  routes.draw do
    # max_retries: 3 means Karafka will attempt the message 4 times total before
    # moving it to the DLQ topic. The DLQ topic is append-only and can be replayed
    # once the root cause is fixed.

    topic "yagye.payments.v1" do
      consumer PaymentEventsConsumer
      dead_letter_queue(topic: "yagye.payments.v1.dlq", max_retries: 3)
    end

    topic "yagye.applications.v1" do
      consumer MerchantApplicationEventsConsumer
      dead_letter_queue(topic: "yagye.applications.v1.dlq", max_retries: 3)
    end

    topic "yagye.api_keys.v1" do
      consumer ApiKeyEventsConsumer
      dead_letter_queue(topic: "yagye.api_keys.v1.dlq", max_retries: 3)
    end

    topic "yagye.webhooks.v1" do
      consumer WebhookEventsConsumer
      dead_letter_queue(topic: "yagye.webhooks.v1.dlq", max_retries: 3)
    end

    topic "yagye.disputes.v1" do
      consumer DisputeEventsConsumer
      dead_letter_queue(topic: "yagye.disputes.v1.dlq", max_retries: 3)
    end

    topic "yagye.adjustment_approvals.v1" do
      consumer AdjustmentApprovalEventsConsumer
      dead_letter_queue(topic: "yagye.adjustment_approvals.v1.dlq", max_retries: 3)
    end

    topic "yagye.payouts.v1" do
      consumer PayoutEventsConsumer
      dead_letter_queue(topic: "yagye.payouts.v1.dlq", max_retries: 3)
    end

    topic "yagye.settlements.v1" do
      consumer SettlementEventsConsumer
      dead_letter_queue(topic: "yagye.settlements.v1.dlq", max_retries: 3)
    end

    topic "yagye.leads.v1" do
      consumer LeadEventsConsumer
      dead_letter_queue(topic: "yagye.leads.v1.dlq", max_retries: 3)
    end
  end

  # Uncomment this if you want Karafka to manage your topics configuration
  # Declarative topics allow you to ensure topic config consistency across multiple environments
  #
  # declaratives.draw do
  #   topic :example do
  #     partitions 2
  #     replication_factor 1
  #     config 'cleanup.policy': 'compact'
  #   end
  # end
end

# Karafka now features a Web UI!
# Visit the setup documentation to get started and enhance your experience.
#
# https://karafka.io/docs/Web-UI-Getting-Started
