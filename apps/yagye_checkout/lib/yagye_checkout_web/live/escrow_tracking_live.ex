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
        <link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Inter:ital,opsz,wght@0,14..32,300..900;1,14..32,300..900&family=Plus+Jakarta+Sans:wght@700;800;900&display=swap" />
        <script src="https://cdn.jsdelivr.net/npm/phoenix@1.8.12/priv/static/phoenix.min.js"></script>
        <script src="https://cdn.jsdelivr.net/npm/phoenix_live_view@1.2.11/priv/static/phoenix_live_view.min.js"></script>
        <link rel="stylesheet" href="/assets/checkout.css" />
        <style>
          *, *::before, *::after { box-sizing: border-box; margin: 0; padding: 0; }

          body {
            font-family: 'Inter', system-ui, -apple-system, sans-serif;
            background: #F5F6FA;
            color: #111827;
            -webkit-font-smoothing: antialiased;
          }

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
            border-bottom: 1px solid #EAECF0;
          }
          .et-wordmark {
            display: flex; align-items: center; gap: 7px;
            font-size: 0.9375rem; font-weight: 800; color: #101828;
            letter-spacing: -0.025em; text-decoration: none;
          }
          .et-wordmark-dot { color: #3D47F5; }
          .et-trust-pill {
            display: flex; align-items: center; gap: 5px;
            font-size: 0.6875rem; font-weight: 600; color: #667085;
            background: #F9FAFB; border: 1px solid #EAECF0;
            border-radius: 999px; padding: 0.25rem 0.75rem;
            letter-spacing: 0.01em;
          }

          /* ── Main ── */
          .et-main {
            flex: 1;
            display: flex;
            flex-direction: column;
            align-items: center;
            padding: 3rem 1.25rem 5rem;
            gap: 0;
          }
          @media (max-width: 480px) {
            .et-main { padding: 2rem 1rem 4rem; }
          }

          /* ── Card ── */
          .et-card {
            width: 100%; max-width: 440px;
            background: #fff;
            border-radius: 24px;
            border: 1px solid #EAECF0;
            box-shadow:
              0 1px 2px rgba(16,24,40,0.05),
              0 4px 16px rgba(16,24,40,0.06),
              0 16px 48px rgba(16,24,40,0.05);
          }

          .et-card-body {
            padding: 2.25rem 2rem 2rem;
            display: flex; flex-direction: column; align-items: center;
            gap: 1.25rem;
          }
          @media (max-width: 480px) {
            .et-card-body { padding: 1.75rem 1.5rem 1.5rem; }
          }

          /* ── State icon ── */
          .et-icon-wrap {
            width: 64px; height: 64px; border-radius: 50%;
            display: flex; align-items: center; justify-content: center;
            flex-shrink: 0;
          }
          .et-icon-wrap--amber { background: #FEF9EE; box-shadow: 0 0 0 8px #FEF3C7; }
          .et-icon-wrap--blue  { background: #EFF8FF; box-shadow: 0 0 0 8px #DBEAFE; }
          .et-icon-wrap--green { background: #ECFDF5; box-shadow: 0 0 0 8px #D1FAE5; }
          .et-icon-wrap--red   { background: #FFF1F3; box-shadow: 0 0 0 8px #FECDD6; }

          /* ── Amount hero ── */
          .et-amount-block { text-align: center; margin-top: 0.5rem; }
          .et-amount-label {
            font-size: 0.6875rem; font-weight: 600; text-transform: uppercase;
            letter-spacing: 0.1em; color: #667085; margin-bottom: 0.375rem;
          }
          .et-amount-val {
            font-family: 'Plus Jakarta Sans', system-ui, sans-serif;
            font-size: 3rem; font-weight: 800;
            color: #101828; letter-spacing: -0.04em; line-height: 1;
          }

          /* ── Title / desc ── */
          .et-title {
            font-size: 1.125rem; font-weight: 700; color: #101828;
            text-align: center; letter-spacing: -0.02em; line-height: 1.3;
          }
          .et-desc {
            font-size: 0.875rem; font-weight: 400; color: #475467;
            line-height: 1.65; text-align: center; max-width: 300px;
          }

          /* ── Divider ── */
          .et-rule {
            width: 100%; height: 1px; background: #F2F4F7; flex-shrink: 0;
          }

          /* ── Notice strip ── */
          .et-notice {
            display: flex; align-items: flex-start; gap: 8px;
            background: #FFFCF5; border: 1px solid #FDE68A;
            border-radius: 12px; padding: 0.875rem 1rem;
            font-size: 0.8125rem; color: #92400E; line-height: 1.55;
            width: 100%; text-align: left;
          }
          .et-notice--blue {
            background: #F0F9FF; border-color: #BAE6FD; color: #0C4A6E;
          }
          .et-notice svg { flex-shrink: 0; margin-top: 1px; }

          /* ── Detail table ── */
          .et-details { width: 100%; }
          .et-detail-row {
            display: flex; justify-content: space-between; align-items: baseline;
            padding: 0.625rem 0; gap: 1.5rem;
            font-size: 0.8125rem;
          }
          .et-detail-row + .et-detail-row {
            border-top: 1px solid #F2F4F7;
          }
          .et-detail-label { color: #667085; font-weight: 400; flex-shrink: 0; }
          .et-detail-value { color: #101828; font-weight: 500; text-align: right; }
          .et-detail-mono  {
            font-family: 'SF Mono', 'Fira Code', monospace;
            font-size: 0.75rem; color: #344054;
            text-align: right; word-break: break-all; line-height: 1.5;
          }

          /* ── Status badge ── */
          .et-badge {
            display: inline-flex; align-items: center; gap: 5px;
            font-size: 0.6875rem; font-weight: 600; border-radius: 999px;
            padding: 0.2rem 0.6rem;
          }
          .et-badge--held     { background: #FEF9C3; color: #713F12; }
          .et-badge--disputed { background: #DBEAFE; color: #1E40AF; }
          .et-badge--released { background: #DCFCE7; color: #14532D; }
          .et-badge--refunded { background: #DCFCE7; color: #14532D; }
          .et-badge-dot {
            width: 5px; height: 5px; border-radius: 50%;
            background: currentColor; flex-shrink: 0;
          }

          /* ── Action buttons ── */
          .et-actions { width: 100%; display: flex; flex-direction: column; gap: 0.75rem; }

          .et-btn-primary {
            width: 100%; padding: 0.875rem 1.25rem;
            background: #3D47F5; color: #fff;
            border: none; border-radius: 12px; cursor: pointer;
            font-size: 0.9375rem; font-weight: 600; font-family: inherit;
            letter-spacing: -0.01em; line-height: 1;
            transition: background 0.15s, box-shadow 0.15s;
          }
          .et-btn-primary:hover:not(:disabled) {
            background: #3038DC;
            box-shadow: 0 4px 12px rgba(61,71,245,0.3);
          }
          .et-btn-primary:disabled { opacity: 0.55; cursor: not-allowed; }

          .et-btn-secondary {
            width: 100%; padding: 0.8125rem 1.25rem;
            background: #fff; color: #344054;
            border: 1px solid #D0D5DD; border-radius: 12px; cursor: pointer;
            font-size: 0.875rem; font-weight: 600; font-family: inherit;
            transition: border-color 0.15s, box-shadow 0.15s;
          }
          .et-btn-secondary:hover:not(:disabled) {
            border-color: #98A2B3;
            box-shadow: 0 1px 4px rgba(16,24,40,0.08);
          }
          .et-btn-secondary:disabled { opacity: 0.5; cursor: not-allowed; }

          .et-btn-ghost {
            padding: 0.75rem 1.25rem;
            background: transparent; color: #667085;
            border: 1px solid #D0D5DD; border-radius: 10px; cursor: pointer;
            font-size: 0.875rem; font-weight: 500; font-family: inherit;
            transition: border-color 0.15s;
          }
          .et-btn-ghost:hover { border-color: #98A2B3; color: #344054; }

          /* ── Or divider ── */
          .et-or {
            display: flex; align-items: center; gap: 0.75rem; width: 100%;
            font-size: 0.75rem; font-weight: 500; color: #98A2B3;
          }
          .et-or::before, .et-or::after {
            content: ""; flex: 1; height: 1px; background: #F2F4F7;
          }

          /* ── Dispute section ── */
          .et-dispute-section { width: 100%; display: flex; flex-direction: column; gap: 0.625rem; }
          .et-dispute-label {
            font-size: 0.8125rem; font-weight: 500; color: #344054;
          }
          .et-dispute-note {
            width: 100%; border: 1px solid #D0D5DD; border-radius: 10px;
            padding: 0.75rem 0.875rem; font-size: 0.875rem; color: #101828;
            background: #FCFCFD; resize: vertical; min-height: 80px;
            outline: none; transition: border-color 0.15s, box-shadow 0.15s;
            font-family: inherit; line-height: 1.55;
          }
          .et-dispute-note::placeholder { color: #98A2B3; }
          .et-dispute-note:focus {
            border-color: #3D47F5;
            box-shadow: 0 0 0 3px rgba(61,71,245,0.1);
          }

          /* ── Error banner ── */
          .et-error {
            width: 100%; background: #FFF1F3; border: 1px solid #FECDD6;
            border-radius: 10px; padding: 0.75rem 1rem;
            font-size: 0.8125rem; font-weight: 500; color: #C01048; text-align: left;
          }

          /* ── Confirm modal ── */
          .et-modal-overlay {
            position: fixed; inset: 0;
            background: rgba(16,24,40,0.5);
            display: flex; align-items: flex-end; justify-content: center;
            z-index: 100; padding: 1rem;
            backdrop-filter: blur(4px);
          }
          @media (min-width: 480px) {
            .et-modal-overlay { align-items: center; }
          }
          .et-modal {
            background: #fff; border-radius: 20px;
            padding: 1.75rem; max-width: 380px; width: 100%;
            box-shadow: 0 20px 60px rgba(16,24,40,0.2);
          }
          .et-modal-icon {
            width: 48px; height: 48px; border-radius: 50%;
            background: #FEF9EE; box-shadow: 0 0 0 6px #FEF3C7;
            display: flex; align-items: center; justify-content: center;
            margin-bottom: 1.25rem;
          }
          .et-modal-title {
            font-size: 1.0625rem; font-weight: 700; color: #101828;
            margin-bottom: 0.5rem; letter-spacing: -0.02em;
          }
          .et-modal-body {
            font-size: 0.875rem; color: #475467; line-height: 1.65;
            margin-bottom: 1.5rem;
          }
          .et-modal-actions {
            display: flex; gap: 0.625rem;
          }
          .et-modal-actions > * { flex: 1; }

          /* ── Footer ── */
          .et-footer {
            display: flex; align-items: center; justify-content: center; gap: 6px;
            padding: 1.5rem;
            font-size: 0.75rem; font-weight: 500; color: #98A2B3;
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

          <%!-- Main --%>
          <main class="et-main">
            <%= cond do %>

              <%!-- Error: not found --%>
              <% @error == :not_found -> %>
                <div class="et-card">
                  <div class="et-card-body">
                    <div class="et-icon-wrap et-icon-wrap--red">
                      <svg xmlns="http://www.w3.org/2000/svg" width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="#E31B54" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                        <circle cx="12" cy="12" r="10"/><line x1="12" y1="8" x2="12" y2="12"/><line x1="12" y1="16" x2="12.01" y2="16"/>
                      </svg>
                    </div>
                    <div style="height:0.25rem"></div>
                    <h2 class="et-title">Hold Not Found</h2>
                    <p class="et-desc">This escrow reference is invalid or no longer active. Check that your link is correct.</p>
                  </div>
                </div>

              <%!-- Error: load failed --%>
              <% @error -> %>
                <div class="et-card">
                  <div class="et-card-body">
                    <div class="et-icon-wrap et-icon-wrap--red">
                      <svg xmlns="http://www.w3.org/2000/svg" width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="#E31B54" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
                        <polygon points="7.86 2 16.14 2 22 7.86 22 16.14 16.14 22 7.86 22 2 16.14 2 7.86 7.86 2"/>
                        <line x1="12" y1="8" x2="12" y2="12"/><line x1="12" y1="16" x2="12.01" y2="16"/>
                      </svg>
                    </div>
                    <div style="height:0.25rem"></div>
                    <h2 class="et-title">Something Went Wrong</h2>
                    <p class="et-desc">We couldn't load this escrow status. Please refresh the page or try again shortly.</p>
                  </div>
                </div>

              <%!-- State: held --%>
              <% @hold["state"] == "held" -> %>
                <% {whole, cents} = format_amount_parts(@hold["amount"] || 0) %>
                <div class="et-card">
                  <div class="et-card-body">
                    <div class="et-icon-wrap et-icon-wrap--amber">
                      <svg xmlns="http://www.w3.org/2000/svg" width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="#B45309" stroke-width="2.25" stroke-linecap="round" stroke-linejoin="round">
                        <rect x="3" y="11" width="18" height="11" rx="2" ry="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/>
                      </svg>
                    </div>
                    <div class="et-amount-block" style="margin-top:0.25rem">
                      <p class="et-amount-label">Amount held</p>
                      <div class="et-amount-val">{currency_symbol(@hold["currency"])}{whole}.{cents}</div>
                    </div>
                    <h2 class="et-title">Payment Held in Trust</h2>
                    <p class="et-desc">Your payment is secured. Confirm receipt once your order arrives to release funds, or open a dispute if something is wrong.</p>

                    <div class="et-rule"></div>

                    <div class="et-notice">
                      <svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><polyline points="12 6 12 12 16 14"/></svg>
                      Auto-releases on {format_datetime(@hold["auto_release_at"])} if no action is taken.
                    </div>

                    <div class="et-details">
                      <div class="et-detail-row">
                        <span class="et-detail-label">Reference</span>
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

                    <div class="et-rule"></div>

                    <%= if @action_error do %>
                      <div class="et-error">
                        <%= case @action_error do %>
                          <% :confirm_failed -> %>Could not confirm receipt. Please try again or contact support.
                          <% :dispute_failed -> %>Could not open the dispute. Please try again or contact support.
                          <% _ -> %>Action failed. Please try again.
                        <% end %>
                      </div>
                    <% end %>

                    <div class="et-actions">
                      <button class="et-btn-primary" phx-click="show_confirm_modal" disabled={@confirming}>
                        <%= if @confirming do %>Confirming…<% else %>I've received my order ✓<% end %>
                      </button>
                      <div class="et-or">or</div>
                      <div class="et-dispute-section">
                        <p class="et-dispute-label">Something went wrong with your order?</p>
                        <textarea
                          phx-change="change_note"
                          name="dispute_note"
                          placeholder="Describe the issue — e.g. item not received, wrong item…"
                          class="et-dispute-note"
                          rows="3"
                        >{@dispute_note}</textarea>
                        <button class="et-btn-secondary" phx-click="open_dispute" phx-disable-with="Opening dispute…" disabled={@disputing}>
                          Open a dispute
                        </button>
                      </div>
                    </div>
                  </div>
                </div>
                <%= if @confirm_modal do %>
                  <div class="et-modal-overlay" phx-click="hide_confirm_modal">
                    <div class="et-modal" phx-click-stop="">
                      <div class="et-modal-icon">
                        <svg xmlns="http://www.w3.org/2000/svg" width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="#B45309" stroke-width="2.25" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg>
                      </div>
                      <h3 class="et-modal-title">Confirm receipt?</h3>
                      <p class="et-modal-body">
                        This cannot be undone. Once you confirm, the merchant receives the funds immediately. Only proceed if your order has arrived in full and in good condition.
                      </p>
                      <div class="et-modal-actions">
                        <button class="et-btn-ghost" phx-click="hide_confirm_modal">Cancel</button>
                        <button class="et-btn-primary" phx-click="confirm_receipt" phx-disable-with="Confirming…">Yes, confirm</button>
                      </div>
                    </div>
                  </div>
                <% end %>

              <%!-- State: disputed --%>
              <% @hold["state"] == "disputed" -> %>
                <% {whole, cents} = format_amount_parts(@hold["amount"] || 0) %>
                <div class="et-card">
                  <div class="et-card-body">
                    <div class="et-icon-wrap et-icon-wrap--blue">
                      <svg xmlns="http://www.w3.org/2000/svg" width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="#1D4ED8" stroke-width="2.25" stroke-linecap="round" stroke-linejoin="round">
                        <path d="M10.29 3.86L1.82 18a2 2 0 001.71 3h16.94a2 2 0 001.71-3L13.71 3.86a2 2 0 00-3.42 0z"/><line x1="12" y1="9" x2="12" y2="13"/><line x1="12" y1="17" x2="12.01" y2="17"/>
                      </svg>
                    </div>
                    <div class="et-amount-block" style="margin-top:0.25rem">
                      <p class="et-amount-label">Amount in dispute</p>
                      <div class="et-amount-val">{currency_symbol(@hold["currency"])}{whole}.{cents}</div>
                    </div>
                    <h2 class="et-title">Dispute Under Review</h2>
                    <p class="et-desc">Your dispute has been received and your funds remain secured. Our team will review it within 2 business days.</p>

                    <div class="et-rule"></div>

                    <div class="et-notice et-notice--blue">
                      <svg xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><line x1="12" y1="8" x2="12" y2="12"/><line x1="12" y1="16" x2="12.01" y2="16"/></svg>
                      Funds remain fully secured until the dispute is resolved.
                    </div>

                    <div class="et-details">
                      <div class="et-detail-row">
                        <span class="et-detail-label">Reference</span>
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
                  <div class="et-card-body">
                    <div class="et-icon-wrap et-icon-wrap--green">
                      <svg xmlns="http://www.w3.org/2000/svg" width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="#047857" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round">
                        <polyline points="20 6 9 17 4 12"/>
                      </svg>
                    </div>
                    <div class="et-amount-block" style="margin-top:0.25rem">
                      <p class="et-amount-label">Amount released</p>
                      <div class="et-amount-val">{currency_symbol(@hold["currency"])}{whole}.{cents}</div>
                    </div>
                    <h2 class="et-title">Funds Released</h2>
                    <p class="et-desc">The escrow is closed. The merchant has received payment. Thank you for using Yagye Pay.</p>

                    <div class="et-rule"></div>

                    <div class="et-details">
                      <div class="et-detail-row">
                        <span class="et-detail-label">Reference</span>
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
                  <div class="et-card-body">
                    <div class="et-icon-wrap et-icon-wrap--green">
                      <svg xmlns="http://www.w3.org/2000/svg" width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="#047857" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round">
                        <polyline points="1 4 1 10 7 10"/><path d="M3.51 15a9 9 0 1 0 .49-3.1"/>
                      </svg>
                    </div>
                    <div class="et-amount-block" style="margin-top:0.25rem">
                      <p class="et-amount-label">Amount refunded</p>
                      <div class="et-amount-val">{currency_symbol(@hold["currency"])}{whole}.{cents}</div>
                    </div>
                    <h2 class="et-title">Payment Refunded</h2>
                    <p class="et-desc">The dispute was resolved in your favour. Your funds have been returned.</p>

                    <div class="et-rule"></div>

                    <div class="et-details">
                      <div class="et-detail-row">
                        <span class="et-detail-label">Reference</span>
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
                  <div class="et-card-body" style="padding: 3.5rem 2rem;">
                    <div class="co-spinner"><div class="co-spinner-ring"></div></div>
                    <p class="et-desc" style="margin-top:0.75rem">Loading escrow status…</p>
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
