defmodule YagyeCheckoutWeb.Live.EscrowTrackingLive do
  use Phoenix.LiveView, layout: false

  alias YagyeCheckout.CoreClient

  @poll_ms 30_000

  @impl true
  def mount(%{"hold_public_id" => hold_public_id}, _session, socket) do
    case CoreClient.get_escrow_hold(hold_public_id) do
      {:ok, hold} ->
        socket = assign(socket, hold: hold, error: nil, dispute_note: "", disputing: false, confirming: false, confirm_modal: false)
        socket = if connected?(socket) and hold["state"] in ["held", "disputed"], do: schedule_poll(socket), else: socket
        {:ok, socket}

      {:error, :not_found} ->
        {:ok, assign(socket, hold: nil, error: :not_found, dispute_note: "", disputing: false, confirming: false, confirm_modal: false)}

      _ ->
        {:ok, assign(socket, hold: nil, error: :load_failed, dispute_note: "", disputing: false, confirming: false, confirm_modal: false)}
    end
  end

  # ── Event Handlers ───────────────────────────────────────────────────────────

  @impl true
  def handle_event("show_confirm_modal", _, socket) do
    {:noreply, assign(socket, confirm_modal: true)}
  end

  def handle_event("hide_confirm_modal", _, socket) do
    {:noreply, assign(socket, confirm_modal: false)}
  end

  def handle_event("change_note", %{"dispute_note" => note}, socket) do
    {:noreply, assign(socket, dispute_note: note)}
  end

  def handle_event("confirm_receipt", _, %{assigns: %{hold: hold}} = socket) do
    socket = assign(socket, confirming: true, confirm_modal: false)

    case CoreClient.confirm_escrow_receipt(hold["public_id"]) do
      {:ok, updated} ->
        {:noreply, assign(socket, hold: updated, confirming: false)}

      _ ->
        {:noreply, assign(socket, confirming: false, error: :action_failed)}
    end
  end

  def handle_event("open_dispute", _, %{assigns: %{hold: hold, dispute_note: note}} = socket) do
    socket = assign(socket, disputing: true)

    case CoreClient.open_escrow_dispute(hold["public_id"], note) do
      {:ok, updated} ->
        {:noreply, assign(socket, hold: updated, disputing: false, dispute_note: "")}

      _ ->
        {:noreply, assign(socket, disputing: false, error: :action_failed)}
    end
  end

  @impl true
  def handle_info(:poll, %{assigns: %{hold: %{"public_id" => id, "state" => state}}} = socket)
      when state in ["held", "disputed"] do
    case CoreClient.get_escrow_hold(id) do
      {:ok, hold} ->
        socket = assign(socket, hold: hold)
        socket = if hold["state"] in ["held", "disputed"], do: schedule_poll(socket), else: socket
        {:noreply, socket}

      _ ->
        {:noreply, schedule_poll(socket)}
    end
  end

  def handle_info(:poll, socket), do: {:noreply, socket}

  # ── Render ───────────────────────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="UTF-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1.0" />
        <meta name="csrf-token" content={Plug.CSRFProtection.get_csrf_token()} />
        <title>Escrow Status — Yagye Pay</title>
        <link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&display=swap" />
        <script src="https://cdn.jsdelivr.net/npm/phoenix@1.8.12/priv/static/phoenix.min.js"></script>
        <script src="https://cdn.jsdelivr.net/npm/phoenix_live_view@1.2.11/priv/static/phoenix_live_view.min.js"></script>
        <link rel="stylesheet" href="/assets/checkout.css" />
      </head>
      <body>
        <div class="co-checkout-container">
          <div class="co-panel co-terminal-panel" style="max-width:420px;margin:0 auto;">
            <%= cond do %>
              <% @error == :not_found -> %>
                <div class="co-warn-icon-wrap">
                  <svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="0 0 24 24" fill="none" stroke="#d97706" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                    <circle cx="12" cy="12" r="10"/><line x1="12" y1="8" x2="12" y2="12"/><line x1="12" y1="16" x2="12.01" y2="16"/>
                  </svg>
                </div>
                <h2 class="co-terminal-title">Hold Not Found</h2>
                <p class="co-terminal-desc">This escrow reference is invalid or doesn't exist.</p>

              <% @error -> %>
                <div class="co-warn-icon-wrap">
                  <svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="0 0 24 24" fill="none" stroke="#d97706" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                    <polygon points="7.86 2 16.14 2 22 7.86 22 16.14 16.14 22 7.86 22 2 16.14 2 7.86 7.86 2"/>
                    <line x1="12" y1="8" x2="12" y2="12"/><line x1="12" y1="16" x2="12.01" y2="16"/>
                  </svg>
                </div>
                <h2 class="co-terminal-title">Something Went Wrong</h2>
                <p class="co-terminal-desc">We couldn't load this escrow status. Please try again.</p>

              <% @hold["state"] == "held" -> %>
                <% {whole, cents} = format_amount_parts(@hold["amount"] || 0) %>
                <div class="co-escrow-icon-wrap">
                  <svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 24 24" fill="none" stroke="#d97706" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                    <rect x="3" y="11" width="18" height="11" rx="2" ry="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/>
                  </svg>
                </div>
                <h2 class="co-terminal-title">Payment Held in Trust</h2>
                <div class="co-terminal-amount">{currency_symbol(@hold["currency"])}{whole}.{cents}</div>
                <p class="co-terminal-desc">
                  Your payment is safely held. Confirm receipt once your order arrives, or open a dispute if something is wrong.
                </p>
                <div class="co-escrow-notice">
                  <svg xmlns="http://www.w3.org/2000/svg" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" style="flex-shrink:0;margin-top:1px"><circle cx="12" cy="12" r="10"/><polyline points="12 6 12 12 16 14"/></svg>
                  Auto-releases on {format_datetime(@hold["auto_release_at"])}
                </div>
                <%= if @error == :action_failed do %>
                  <div class="co-error-banner">Action failed. Please try again.</div>
                <% end %>
                <button class="co-btn-primary co-escrow-confirm-btn" phx-click="show_confirm_modal" disabled={@confirming}>
                  <%= if @confirming do %>Confirming…<% else %>I've received my order ✓<% end %>
                </button>
                <div class="co-escrow-divider">or</div>
                <div class="co-escrow-dispute-section">
                  <p class="co-escrow-dispute-label">Something went wrong with your order?</p>
                  <textarea phx-change="change_note" name="dispute_note" placeholder="Describe the issue…" class="co-escrow-dispute-note" rows="3">{@dispute_note}</textarea>
                  <button class="co-btn-secondary" phx-click="open_dispute" phx-disable-with="Opening dispute…" disabled={@disputing || String.trim(@dispute_note) == ""}>
                    Open a dispute
                  </button>
                </div>
                <div class="co-receipt-box" style="margin-top:16px">
                  <div class="co-receipt-row">
                    <span>Hold reference</span>
                    <span class="co-receipt-mono">{@hold["public_id"]}</span>
                  </div>
                  <div class="co-receipt-row">
                    <span>Dispute window</span>
                    <span>{format_datetime(@hold["dispute_window_ends_at"])}</span>
                  </div>
                  <div class="co-receipt-row">
                    <span>Status</span>
                    <span class="co-badge-escrow">Held in Trust</span>
                  </div>
                </div>
                <%= if @confirm_modal do %>
                  <div class="co-modal-overlay" phx-click="hide_confirm_modal">
                    <div class="co-modal" phx-click-stop="">
                      <h3 class="co-modal-title">Confirm receipt?</h3>
                      <p class="co-modal-body">
                        This is irreversible — once confirmed, the merchant will receive the funds immediately.
                      </p>
                      <div class="co-modal-actions">
                        <button class="co-btn-ghost" phx-click="hide_confirm_modal">Cancel</button>
                        <button class="co-btn-primary" phx-click="confirm_receipt" phx-disable-with="Confirming…">Yes, confirm receipt</button>
                      </div>
                    </div>
                  </div>
                <% end %>

              <% @hold["state"] == "disputed" -> %>
                <div class="co-escrow-icon-wrap co-escrow-icon-wrap--disputed">
                  <svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 24 24" fill="none" stroke="#3b82f6" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                    <path d="M10.29 3.86L1.82 18a2 2 0 001.71 3h16.94a2 2 0 001.71-3L13.71 3.86a2 2 0 00-3.42 0z"/><line x1="12" y1="9" x2="12" y2="13"/><line x1="12" y1="17" x2="12.01" y2="17"/>
                  </svg>
                </div>
                <h2 class="co-terminal-title">Dispute Under Review</h2>
                <p class="co-terminal-desc">
                  Your dispute has been received. Our team will review it within 2 business days and notify you of the outcome.
                </p>
                <div class="co-receipt-box">
                  <div class="co-receipt-row">
                    <span>Hold reference</span>
                    <span class="co-receipt-mono">{@hold["public_id"]}</span>
                  </div>
                  <div class="co-receipt-row">
                    <span>Status</span>
                    <span class="co-badge-pending">Under Review</span>
                  </div>
                </div>

              <% @hold["state"] == "released" -> %>
                <div class="co-success-icon-wrap">
                  <svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 24 24" fill="none" stroke="#059669" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round">
                    <polyline points="20 6 9 17 4 12"/>
                  </svg>
                </div>
                <h2 class="co-terminal-title">Funds Released</h2>
                <p class="co-terminal-desc">
                  The escrow has been released. The merchant has received payment.
                </p>
                <div class="co-receipt-box">
                  <div class="co-receipt-row">
                    <span>Released on</span>
                    <span>{format_datetime(@hold["released_at"])}</span>
                  </div>
                  <div class="co-receipt-row">
                    <span>Status</span>
                    <span class="co-badge-paid">Released</span>
                  </div>
                </div>

              <% @hold["state"] == "refunded" -> %>
                <div class="co-success-icon-wrap">
                  <svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 24 24" fill="none" stroke="#059669" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round">
                    <polyline points="1 4 1 10 7 10"/><path d="M3.51 15a9 9 0 1 0 .49-3.1"/>
                  </svg>
                </div>
                <h2 class="co-terminal-title">Payment Refunded</h2>
                <p class="co-terminal-desc">
                  The dispute was resolved in your favour. Your funds have been refunded.
                </p>
                <div class="co-receipt-box">
                  <div class="co-receipt-row">
                    <span>Refunded on</span>
                    <span>{format_datetime(@hold["refunded_at"])}</span>
                  </div>
                  <div class="co-receipt-row">
                    <span>Status</span>
                    <span class="co-badge-paid">Refunded</span>
                  </div>
                </div>

              <% true -> %>
                <div class="co-spinner"><div class="co-spinner-ring"></div></div>
                <p class="co-terminal-desc">Loading escrow status…</p>
            <% end %>
            <p class="co-right-footer" style="text-align:center;margin-top:16px;">Powered by Yagye</p>
          </div>
        </div>
        <script>
          var csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content");
          var liveSocket = new LiveView.LiveSocket("/live", Phoenix.Socket, {params: {_csrf_token: csrfToken}});
          liveSocket.connect();
          window.liveSocket = liveSocket;
        </script>
      </body>
    </html>
    """
  end

  # ── Private helpers ───────────────────────────────────────────────────────────

  defp schedule_poll(socket) do
    Process.send_after(self(), :poll, @poll_ms)
    socket
  end

  defp format_amount_parts(nil), do: {"0", "00"}

  defp format_amount_parts(amount) when is_integer(amount) do
    whole = div(amount, 100)
    cents = rem(amount, 100)
    {Integer.to_string(whole), String.pad_leading(Integer.to_string(cents), 2, "0")}
  end

  defp currency_symbol("GHS"), do: "₵"
  defp currency_symbol("USD"), do: "$"
  defp currency_symbol("EUR"), do: "€"
  defp currency_symbol("GBP"), do: "£"
  defp currency_symbol(code) when is_binary(code), do: code <> " "
  defp currency_symbol(_), do: "₵"

  defp format_datetime(nil), do: "—"

  defp format_datetime(iso_string) when is_binary(iso_string) do
    case DateTime.from_iso8601(iso_string) do
      {:ok, dt, _} ->
        "#{dt.year}-#{pad2(dt.month)}-#{pad2(dt.day)} #{pad2(dt.hour)}:#{pad2(dt.minute)} UTC"

      _ ->
        iso_string
    end
  end

  defp pad2(n), do: String.pad_leading(Integer.to_string(n), 2, "0")
end
