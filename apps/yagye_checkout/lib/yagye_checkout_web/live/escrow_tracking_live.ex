defmodule YagyeCheckoutWeb.Live.EscrowTrackingLive do
  use Phoenix.LiveView, layout: false

  alias YagyeCheckout.CoreClient

  @poll_ms 30_000

  @impl true
  def mount(%{"hold_public_id" => hold_public_id}, _session, socket) do
    case CoreClient.get_escrow_hold(hold_public_id) do
      {:ok, hold} ->
        socket = assign(socket, hold: hold, error: nil, action_error: nil, dispute_note: "", disputing: false, confirming: false, confirm_modal: false)
        socket = if connected?(socket) and hold["state"] in ["held", "disputed"], do: schedule_poll(socket), else: socket
        {:ok, socket}

      {:error, :not_found} ->
        {:ok, assign(socket, hold: nil, error: :not_found, action_error: nil, dispute_note: "", disputing: false, confirming: false, confirm_modal: false)}

      _ ->
        {:ok, assign(socket, hold: nil, error: :load_failed, action_error: nil, dispute_note: "", disputing: false, confirming: false, confirm_modal: false)}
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
        {:noreply, assign(socket, hold: updated, confirming: false, action_error: nil)}

      _ ->
        {:noreply, assign(socket, confirming: false, action_error: :confirm_failed)}
    end
  end

  def handle_event("open_dispute", _, %{assigns: %{hold: hold, dispute_note: note}} = socket) do
    socket = assign(socket, disputing: true)

    case CoreClient.open_escrow_dispute(hold["public_id"], note) do
      {:ok, updated} ->
        {:noreply, assign(socket, hold: updated, disputing: false, dispute_note: "", action_error: nil)}

      _ ->
        {:noreply, assign(socket, disputing: false, action_error: :dispute_failed)}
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
        <link rel="preconnect" href="https://fonts.googleapis.com" />
        <link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700;800&family=Plus+Jakarta+Sans:wght@700;800&display=swap" />
        <script src="https://cdn.jsdelivr.net/npm/phoenix@1.8.12/priv/static/phoenix.min.js"></script>
        <script src="https://cdn.jsdelivr.net/npm/phoenix_live_view@1.2.11/priv/static/phoenix_live_view.min.js"></script>
        <link rel="stylesheet" href="/assets/checkout.css" />
        <style>
          /* Escrow tracker page overrides */
          body { padding: 0; background: #F3F4F6; }

          .et-page {
            min-height: 100svh;
            display: flex;
            flex-direction: column;
          }

          /* ── Top bar ── */
          .et-topbar {
            display: flex; align-items: center; justify-content: space-between;
            padding: 1rem 1.5rem;
            background: #fff;
            border-bottom: 1px solid #E5E7EB;
          }
          .et-wordmark {
            display: flex; align-items: center; gap: 7px;
            font-size: 0.9375rem; font-weight: 800; color: #111827;
            letter-spacing: -0.02em; text-decoration: none;
          }
          .et-wordmark-dot { color: #3D47F5; }
          .et-trust-pill {
            display: flex; align-items: center; gap: 5px;
            font-size: 0.6875rem; font-weight: 600; color: #6B7280;
            background: #F9FAFB; border: 1px solid #E5E7EB;
            border-radius: 999px; padding: 0.25rem 0.625rem;
            letter-spacing: 0.02em;
          }

          /* ── Main content area ── */
          .et-main {
            flex: 1;
            display: flex;
            flex-direction: column;
            align-items: center;
            justify-content: flex-start;
            padding: 2.5rem 1.25rem 4rem;
            gap: 1rem;
          }
          @media (max-width: 480px) {
            .et-main { padding: 1.5rem 0.75rem 3rem; }
          }

          /* ── Card ── */
          .et-card {
            width: 100%; max-width: 460px;
            background: #fff;
            border-radius: 20px;
            box-shadow: 0 1px 3px rgba(0,0,0,0.06), 0 8px 32px rgba(0,0,0,0.07);
            overflow: hidden;
          }

          /* Coloured accent strip at the top of the card */
          .et-card-accent {
            height: 4px;
            background: linear-gradient(90deg, #f59e0b 0%, #fbbf24 100%);
          }
          .et-card-accent--blue {
            background: linear-gradient(90deg, #3b82f6 0%, #60a5fa 100%);
          }
          .et-card-accent--green {
            background: linear-gradient(90deg, #10b981 0%, #34d399 100%);
          }
          .et-card-accent--red {
            background: linear-gradient(90deg, #ef4444 0%, #f87171 100%);
          }

          .et-card-body {
            padding: 2rem 1.75rem 1.75rem;
            display: flex; flex-direction: column; align-items: center;
            gap: 1.125rem;
          }
          @media (max-width: 480px) {
            .et-card-body { padding: 1.5rem 1.25rem 1.25rem; }
          }

          /* ── State icon ── */
          .et-icon {
            width: 56px; height: 56px; border-radius: 50%;
            display: flex; align-items: center; justify-content: center;
          }
          .et-icon--amber { background: #fef3c7; }
          .et-icon--blue  { background: #dbeafe; }
          .et-icon--green { background: #d1fae5; }

          /* ── Amount ── */
          .et-amount-row {
            text-align: center;
          }
          .et-amount-label {
            font-size: 0.6875rem; font-weight: 700; text-transform: uppercase;
            letter-spacing: 0.12em; color: #6B7280; margin-bottom: 4px;
          }
          .et-amount-val {
            font-family: 'Plus Jakarta Sans', system-ui, sans-serif;
            font-size: 2.75rem; font-weight: 800;
            color: #111827; letter-spacing: -0.03em; line-height: 1;
          }

          /* ── Title / desc ── */
          .et-title {
            font-size: 1.1875rem; font-weight: 800; color: #111827;
            text-align: center; letter-spacing: -0.02em;
          }
          .et-desc {
            font-size: 0.875rem; color: #4B5563; line-height: 1.65;
            text-align: center; max-width: 320px;
          }

          /* ── Notice strip (amber auto-release info) ── */
          .et-notice {
            display: flex; align-items: flex-start; gap: 7px;
            background: #fffbeb; border: 1px solid #fde68a;
            border-radius: 12px; padding: 0.75rem 1rem;
            font-size: 0.8rem; color: #92400e; line-height: 1.55;
            width: 100%; text-align: left;
          }
          .et-notice--blue {
            background: #eff6ff; border-color: #bfdbfe; color: #1e40af;
          }

          /* ── Detail table ── */
          .et-details {
            width: 100%;
            border: 1px solid #F3F4F6;
            border-radius: 14px;
            overflow: hidden;
          }
          .et-detail-row {
            display: flex; justify-content: space-between; align-items: flex-start;
            padding: 0.65rem 1rem; gap: 1rem;
            font-size: 0.8125rem;
          }
          .et-detail-row + .et-detail-row {
            border-top: 1px solid #F3F4F6;
          }
          .et-detail-label { color: #6B7280; flex-shrink: 0; }
          .et-detail-value { color: #111827; font-weight: 500; text-align: right; word-break: break-all; }
          .et-detail-mono  { font-family: monospace; font-size: 0.75rem; color: #6B7280; text-align: right; word-break: break-all; }

          /* ── Status badge ── */
          .et-badge {
            display: inline-flex; align-items: center; gap: 5px;
            font-size: 0.6875rem; font-weight: 700; border-radius: 999px;
            padding: 0.2rem 0.6rem;
          }
          .et-badge--held     { background: #fef3c7; color: #92400e; }
          .et-badge--disputed { background: #dbeafe; color: #1e40af; }
          .et-badge--released { background: #d1fae5; color: #065f46; }
          .et-badge--refunded { background: #d1fae5; color: #065f46; }

          .et-badge-dot {
            width: 6px; height: 6px; border-radius: 50%;
            background: currentColor; flex-shrink: 0;
          }

          /* ── Buttons ── */
          .et-btn-primary {
            width: 100%; padding: 0.8125rem 1.25rem;
            background: var(--brand, #3D47F5); color: #fff;
            border: none; border-radius: 12px; cursor: pointer;
            font-size: 0.9375rem; font-weight: 700; font-family: inherit;
            letter-spacing: -0.01em;
            transition: background 0.15s, opacity 0.15s;
          }
          .et-btn-primary:hover:not(:disabled) { background: rgba(61,71,245,0.9); }
          .et-btn-primary:disabled { opacity: 0.6; cursor: not-allowed; }

          .et-btn-secondary {
            width: 100%; padding: 0.75rem 1.25rem;
            background: #fff; color: #374151;
            border: 1.5px solid #D1D5DB; border-radius: 12px; cursor: pointer;
            font-size: 0.875rem; font-weight: 600; font-family: inherit;
            transition: border-color 0.15s;
          }
          .et-btn-secondary:hover:not(:disabled) { border-color: #9CA3AF; }
          .et-btn-secondary:disabled { opacity: 0.55; cursor: not-allowed; }

          .et-btn-ghost {
            padding: 0.75rem 1.25rem;
            background: transparent; color: #6B7280;
            border: 1.5px solid #E5E7EB; border-radius: 12px; cursor: pointer;
            font-size: 0.875rem; font-weight: 600; font-family: inherit;
          }
          .et-btn-ghost:hover { border-color: #9CA3AF; color: #374151; }

          /* ── Divider ── */
          .et-divider {
            display: flex; align-items: center; gap: 0.75rem; width: 100%;
            font-size: 0.75rem; color: #9CA3AF; text-transform: uppercase; letter-spacing: 0.05em;
          }
          .et-divider::before, .et-divider::after {
            content: ""; flex: 1; height: 1px; background: #F3F4F6;
          }

          /* ── Dispute section ── */
          .et-dispute-section {
            width: 100%; display: flex; flex-direction: column; gap: 0.625rem; text-align: left;
          }
          .et-dispute-label {
            font-size: 0.8125rem; font-weight: 600; color: #374151;
          }
          .et-dispute-note {
            width: 100%; border: 1.5px solid #E5E7EB; border-radius: 12px;
            padding: 0.75rem 0.875rem; font-size: 0.875rem; color: #111827;
            background: #F9FAFB; resize: vertical; min-height: 80px;
            outline: none; transition: border-color 0.15s; font-family: inherit;
            box-sizing: border-box;
          }
          .et-dispute-note:focus { border-color: #3D47F5; }

          /* ── Error banner ── */
          .et-error {
            width: 100%; background: #fef2f2; border: 1px solid #fecaca;
            border-radius: 12px; padding: 0.75rem 1rem;
            font-size: 0.8rem; color: #b91c1c; text-align: left;
          }

          /* ── Modal ── */
          .et-modal-overlay {
            position: fixed; inset: 0; background: rgba(0,0,0,0.45);
            display: flex; align-items: center; justify-content: center;
            z-index: 100; padding: 1rem;
            backdrop-filter: blur(2px);
          }
          .et-modal {
            background: #fff; border-radius: 20px;
            padding: 1.75rem; max-width: 360px; width: 100%;
            box-shadow: 0 20px 60px rgba(0,0,0,0.18);
          }
          .et-modal-title {
            font-size: 1.0625rem; font-weight: 800; color: #111827;
            margin-bottom: 0.5rem; letter-spacing: -0.02em;
          }
          .et-modal-body {
            font-size: 0.875rem; color: #4B5563; line-height: 1.6;
            margin-bottom: 1.25rem;
          }
          .et-modal-actions {
            display: flex; gap: 0.625rem; justify-content: flex-end;
          }

          /* ── Footer ── */
          .et-footer {
            display: flex; align-items: center; justify-content: center; gap: 6px;
            padding: 1.25rem;
            font-size: 0.75rem; color: #9CA3AF;
          }
        </style>
      </head>
      <body>
        <div class="et-page">

          <%!-- Top bar --%>
          <header class="et-topbar">
            <span class="et-wordmark">
              <svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="#3D47F5" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round">
                <rect x="3" y="11" width="18" height="11" rx="2" ry="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/>
              </svg>
              Yagye<span class="et-wordmark-dot">.</span>Pay
            </span>
            <span class="et-trust-pill">
              <svg xmlns="http://www.w3.org/2000/svg" width="10" height="10" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/></svg>
              Escrow Trust
            </span>
          </header>

          <%!-- Main content --%>
          <main class="et-main">
            <%= cond do %>

              <%!-- Error: not found --%>
              <% @error == :not_found -> %>
                <div class="et-card">
                  <div class="et-card-accent et-card-accent--red"></div>
                  <div class="et-card-body">
                    <div class="et-icon et-icon--amber">
                      <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#d97706" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                        <circle cx="12" cy="12" r="10"/><line x1="12" y1="8" x2="12" y2="12"/><line x1="12" y1="16" x2="12.01" y2="16"/>
                      </svg>
                    </div>
                    <h2 class="et-title">Hold Not Found</h2>
                    <p class="et-desc">This escrow reference is invalid or no longer exists. If you have a copy of the link, check that it is correct.</p>
                  </div>
                </div>

              <%!-- Error: load failed --%>
              <% @error -> %>
                <div class="et-card">
                  <div class="et-card-accent et-card-accent--red"></div>
                  <div class="et-card-body">
                    <div class="et-icon et-icon--amber">
                      <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#d97706" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                        <polygon points="7.86 2 16.14 2 22 7.86 22 16.14 16.14 22 7.86 22 2 16.14 2 7.86 7.86 2"/>
                        <line x1="12" y1="8" x2="12" y2="12"/><line x1="12" y1="16" x2="12.01" y2="16"/>
                      </svg>
                    </div>
                    <h2 class="et-title">Something Went Wrong</h2>
                    <p class="et-desc">We couldn't load this escrow status. Please refresh the page or try again later.</p>
                  </div>
                </div>

              <%!-- State: held --%>
              <% @hold["state"] == "held" -> %>
                <% {whole, cents} = format_amount_parts(@hold["amount"] || 0) %>
                <div class="et-card">
                  <div class="et-card-accent"></div>
                  <div class="et-card-body">
                    <div class="et-icon et-icon--amber">
                      <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#d97706" stroke-width="2.25" stroke-linecap="round" stroke-linejoin="round">
                        <rect x="3" y="11" width="18" height="11" rx="2" ry="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/>
                      </svg>
                    </div>
                    <div class="et-amount-row">
                      <p class="et-amount-label">Amount held</p>
                      <div class="et-amount-val">{currency_symbol(@hold["currency"])}{whole}.{cents}</div>
                    </div>
                    <h2 class="et-title">Payment Held in Trust</h2>
                    <p class="et-desc">Your payment is secured. Once your order arrives, confirm receipt to release funds to the merchant. If something is wrong, open a dispute.</p>
                    <div class="et-notice">
                      <svg xmlns="http://www.w3.org/2000/svg" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" style="flex-shrink:0;margin-top:1px"><circle cx="12" cy="12" r="10"/><polyline points="12 6 12 12 16 14"/></svg>
                      Auto-releases on {format_datetime(@hold["auto_release_at"])} if no action is taken.
                    </div>
                    <div class="et-details">
                      <div class="et-detail-row">
                        <span class="et-detail-label">Escrow reference</span>
                        <span class="et-detail-mono">{@hold["public_id"]}</span>
                      </div>
                      <div class="et-detail-row">
                        <span class="et-detail-label">Dispute window</span>
                        <span class="et-detail-value">{format_datetime(@hold["dispute_window_ends_at"])}</span>
                      </div>
                      <div class="et-detail-row">
                        <span class="et-detail-label">Status</span>
                        <span class="et-badge et-badge--held"><span class="et-badge-dot"></span>Held in Trust</span>
                      </div>
                    </div>
                    <%= if @action_error do %>
                      <div class="et-error">
                        <%= case @action_error do %>
                          <% :confirm_failed -> %>Could not confirm receipt. Please try again or contact support.
                          <% :dispute_failed -> %>Could not open dispute. Please try again or contact support.
                          <% _ -> %>Action failed. Please try again.
                        <% end %>
                      </div>
                    <% end %>
                    <button class="et-btn-primary" phx-click="show_confirm_modal" disabled={@confirming}>
                      <%= if @confirming do %>Confirming…<% else %>I've received my order ✓<% end %>
                    </button>
                    <div class="et-divider">or</div>
                    <div class="et-dispute-section">
                      <p class="et-dispute-label">Something went wrong with your order?</p>
                      <textarea phx-change="change_note" name="dispute_note" placeholder="Describe the issue — e.g. item not received, wrong item..." class="et-dispute-note" rows="3">{@dispute_note}</textarea>
                      <button class="et-btn-secondary" phx-click="open_dispute" phx-disable-with="Opening dispute…" disabled={@disputing || String.trim(@dispute_note) == ""}>
                        Open a dispute
                      </button>
                    </div>
                  </div>
                </div>
                <%= if @confirm_modal do %>
                  <div class="et-modal-overlay" phx-click="hide_confirm_modal">
                    <div class="et-modal" phx-click-stop="">
                      <h3 class="et-modal-title">Confirm receipt?</h3>
                      <p class="et-modal-body">
                        This is irreversible. Once confirmed, the merchant receives the funds immediately. Only confirm if you have fully received your order in good condition.
                      </p>
                      <div class="et-modal-actions">
                        <button class="et-btn-ghost" phx-click="hide_confirm_modal">Cancel</button>
                        <button class="et-btn-primary" style="width:auto;padding:0.75rem 1.25rem" phx-click="confirm_receipt" phx-disable-with="Confirming…">Yes, confirm</button>
                      </div>
                    </div>
                  </div>
                <% end %>

              <%!-- State: disputed --%>
              <% @hold["state"] == "disputed" -> %>
                <% {whole, cents} = format_amount_parts(@hold["amount"] || 0) %>
                <div class="et-card">
                  <div class="et-card-accent et-card-accent--blue"></div>
                  <div class="et-card-body">
                    <div class="et-icon et-icon--blue">
                      <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#3b82f6" stroke-width="2.25" stroke-linecap="round" stroke-linejoin="round">
                        <path d="M10.29 3.86L1.82 18a2 2 0 001.71 3h16.94a2 2 0 001.71-3L13.71 3.86a2 2 0 00-3.42 0z"/><line x1="12" y1="9" x2="12" y2="13"/><line x1="12" y1="17" x2="12.01" y2="17"/>
                      </svg>
                    </div>
                    <div class="et-amount-row">
                      <p class="et-amount-label">Amount in dispute</p>
                      <div class="et-amount-val">{currency_symbol(@hold["currency"])}{whole}.{cents}</div>
                    </div>
                    <h2 class="et-title">Dispute Under Review</h2>
                    <p class="et-desc">Your dispute has been received and your funds remain secured. Our team will review it within 2 business days.</p>
                    <div class="et-notice et-notice--blue">
                      <svg xmlns="http://www.w3.org/2000/svg" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" style="flex-shrink:0;margin-top:1px"><circle cx="12" cy="12" r="10"/><line x1="12" y1="8" x2="12" y2="12"/><line x1="12" y1="16" x2="12.01" y2="16"/></svg>
                      Funds remain secured until the dispute is resolved.
                    </div>
                    <div class="et-details">
                      <div class="et-detail-row">
                        <span class="et-detail-label">Escrow reference</span>
                        <span class="et-detail-mono">{@hold["public_id"]}</span>
                      </div>
                      <div class="et-detail-row">
                        <span class="et-detail-label">Status</span>
                        <span class="et-badge et-badge--disputed"><span class="et-badge-dot"></span>Under Review</span>
                      </div>
                    </div>
                  </div>
                </div>

              <%!-- State: released --%>
              <% @hold["state"] == "released" -> %>
                <% {whole, cents} = format_amount_parts(@hold["amount"] || 0) %>
                <div class="et-card">
                  <div class="et-card-accent et-card-accent--green"></div>
                  <div class="et-card-body">
                    <div class="et-icon et-icon--green">
                      <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#059669" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round">
                        <polyline points="20 6 9 17 4 12"/>
                      </svg>
                    </div>
                    <div class="et-amount-row">
                      <p class="et-amount-label">Amount released</p>
                      <div class="et-amount-val">{currency_symbol(@hold["currency"])}{whole}.{cents}</div>
                    </div>
                    <h2 class="et-title">Funds Released</h2>
                    <p class="et-desc">The escrow has been closed. The merchant has received payment. Thank you for using Yagye Pay.</p>
                    <div class="et-details">
                      <div class="et-detail-row">
                        <span class="et-detail-label">Escrow reference</span>
                        <span class="et-detail-mono">{@hold["public_id"]}</span>
                      </div>
                      <div class="et-detail-row">
                        <span class="et-detail-label">Released on</span>
                        <span class="et-detail-value">{format_datetime(@hold["released_at"])}</span>
                      </div>
                      <div class="et-detail-row">
                        <span class="et-detail-label">Status</span>
                        <span class="et-badge et-badge--released"><span class="et-badge-dot"></span>Released</span>
                      </div>
                    </div>
                  </div>
                </div>

              <%!-- State: refunded --%>
              <% @hold["state"] == "refunded" -> %>
                <% {whole, cents} = format_amount_parts(@hold["amount"] || 0) %>
                <div class="et-card">
                  <div class="et-card-accent et-card-accent--green"></div>
                  <div class="et-card-body">
                    <div class="et-icon et-icon--green">
                      <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#059669" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round">
                        <polyline points="1 4 1 10 7 10"/><path d="M3.51 15a9 9 0 1 0 .49-3.1"/>
                      </svg>
                    </div>
                    <div class="et-amount-row">
                      <p class="et-amount-label">Amount refunded</p>
                      <div class="et-amount-val">{currency_symbol(@hold["currency"])}{whole}.{cents}</div>
                    </div>
                    <h2 class="et-title">Payment Refunded</h2>
                    <p class="et-desc">The dispute was resolved in your favour. Your funds have been returned.</p>
                    <div class="et-details">
                      <div class="et-detail-row">
                        <span class="et-detail-label">Escrow reference</span>
                        <span class="et-detail-mono">{@hold["public_id"]}</span>
                      </div>
                      <div class="et-detail-row">
                        <span class="et-detail-label">Refunded on</span>
                        <span class="et-detail-value">{format_datetime(@hold["released_at"])}</span>
                      </div>
                      <div class="et-detail-row">
                        <span class="et-detail-label">Status</span>
                        <span class="et-badge et-badge--refunded"><span class="et-badge-dot"></span>Refunded</span>
                      </div>
                    </div>
                  </div>
                </div>

              <%!-- Loading / unknown state --%>
              <% true -> %>
                <div class="et-card">
                  <div class="et-card-accent"></div>
                  <div class="et-card-body" style="padding: 3rem 2rem;">
                    <div class="co-spinner"><div class="co-spinner-ring"></div></div>
                    <p class="et-desc">Loading escrow status…</p>
                  </div>
                </div>

            <% end %>
          </main>

          <%!-- Footer --%>
          <footer class="et-footer">
            <svg xmlns="http://www.w3.org/2000/svg" width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/></svg>
            Funds secured by Yagye Escrow
          </footer>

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
