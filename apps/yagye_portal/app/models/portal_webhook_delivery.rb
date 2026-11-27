# frozen_string_literal: true

# Read model populated by Karafka consumers on webhook.delivery.* events from Core.
# Aged out after 30 days — Core is the record of truth for delivery history.
class PortalWebhookDelivery < ApplicationRecord
  self.primary_key = "delivery_id"

  belongs_to :portal_webhook_endpoint,
             foreign_key: :endpoint_id, primary_key: :endpoint_id, optional: true

  belongs_to :portal_merchant,
             foreign_key: :merchant_code, primary_key: :merchant_code, optional: true

  def success?
    response_status&.between?(200, 299)
  end

  def formatted_duration
    duration_ms ? "#{duration_ms} ms" : "—"
  end

  def formatted_headers
    return "{}" if request_headers.blank?
    JSON.pretty_generate(request_headers)
  end

  def formatted_request_body
    return "{}" if request_body.blank?
    JSON.pretty_generate(request_body)
  end

  def formatted_response_body
    return "(empty response)" if response_body.blank?

    if (clean = humanize_transport_error(response_body))
      return clean
    end

    parsed = JSON.parse(response_body)
    JSON.pretty_generate(parsed)
  rescue JSON::ParserError
    response_body
  end

  def transport_error_summary
    return nil if response_status.present? || response_body.blank?

    case response_body
    when /:econnrefused|connection_refused/i then "Connection refused"
    when /:timeout|request_timeout/i         then "Request timed out"
    when /:nxdomain|dns_lookup_failed/i      then "DNS lookup failed"
    when /:closed|connection_closed/i        then "Connection closed"
    when /:tls_alert|tls_handshake_failed/i  then "TLS handshake failed"
    when /%Req\.TransportError|transport_error/i then "Network error"
    end
  end

  private

  def humanize_transport_error(raw)
    return nil unless raw.include?("%Req.TransportError") || raw.include?("%Mint.TransportError")

    endpoint_url = portal_webhook_endpoint&.url || "the webhook endpoint"
    code, msg =
      case raw
      when /:econnrefused/
        [ "connection_refused",
          "Connection refused by #{endpoint_url} — verify your webhook server is running and reachable." ]
      when /:timeout/
        [ "request_timeout",
          "Timed out waiting for a response from #{endpoint_url} (5s limit)." ]
      when /:nxdomain/
        [ "dns_lookup_failed",
          "Could not resolve hostname for #{endpoint_url} (DNS lookup failed)." ]
      when /:ehostunreach/
        [ "host_unreachable",
          "Host unreachable while connecting to #{endpoint_url}." ]
      when /:enetunreach/
        [ "network_unreachable",
          "Network unreachable while connecting to #{endpoint_url}." ]
      when /:closed/
        [ "connection_closed",
          "The remote server at #{endpoint_url} closed the connection before sending a response." ]
      when /:tls_alert/
        [ "tls_handshake_failed",
          "TLS/SSL handshake failed when connecting to #{endpoint_url}." ]
      else
        reason = raw[/reason:\s*:([a-z0-9_]+)/i, 1] || "network_error"
        [ "transport_error",
          "Network error while connecting to #{endpoint_url} (#{reason})." ]
      end

    JSON.pretty_generate({ "error" => code, "message" => msg })
  end

  public

  def state_color
    case state
    when "delivered"  then "#16a34a"
    when "failed"     then "#f59e0b"
    when "exhausted"  then "#dc2626"
    when "delivering" then "#6366f1"
    else                   "#9ca3af"
    end
  end

  def short_event_id
    event_id&.first(12) || "—"
  end
end
