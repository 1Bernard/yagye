# frozen_string_literal: true

class ReceiptMailer < ApplicationMailer
  # Accepts a plain hash of serializable values so this can be called via deliver_later.
  def payment_confirmed(to:, amount:, currency:, public_id:, merchant_name:, method:, network: nil, paid_at: "")
    @amount        = format("%.2f", amount / 100.0)
    @currency      = currency.presence || "GHS"
    @public_id     = public_id
    @merchant_name = merchant_name
    @method        = method.to_s.split("_").map(&:capitalize).join(" ")
    @network       = network&.upcase
    @paid_at       = paid_at.present? ? Time.parse(paid_at.to_s).strftime("%d %b %Y, %H:%M") : ""
    base           = ENV["RECEIPT_BASE_URL"].presence || "http://localhost:4010"
    @receipt_url   = "#{base.delete_suffix('/')}/r/#{public_id}"

    mail(
      to:      to,
      subject: "Payment confirmed – #{@currency} #{@amount}"
    )
  end

  def escrow_held(to:, amount:, currency:, public_id:, hold_public_id:, merchant_name:, method:, network: nil, tracker_url: nil)
    @amount        = format("%.2f", amount / 100.0)
    @currency      = currency.presence || "GHS"
    @public_id     = public_id
    @merchant_name = merchant_name
    @method        = method.to_s.split("_").map(&:capitalize).join(" ")
    @network       = network&.upcase
    base           = ENV["RECEIPT_BASE_URL"].presence || "http://localhost:4010"
    @tracker_url   = tracker_url.presence ||
                       (hold_public_id.present? ? "#{base.delete_suffix('/')}/escrow/#{hold_public_id}" : "#{base.delete_suffix('/')}/r/#{public_id}")

    mail(
      to:      to,
      subject: "Payment held in escrow – #{@currency} #{@amount}"
    )
  end
end
