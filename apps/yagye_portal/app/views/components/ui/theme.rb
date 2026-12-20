# frozen_string_literal: true

# Single source of truth for every Tailwind string in the portal.
# Rules:
#   1. All colour/surface/typography tokens MUST come from this module.
#   2. Layout utilities (flex, gap, px, sizing, position) are exempt — inline is fine.
#   3. Status colours go through Theme.status_classes(status_string).
#   4. Tailwind JIT must scan app/components/**/*.rb for class detection.
module UI
  module Theme
    BRAND      = "#3D47F5"
    BRAND_DARK = "#2D35B8"  # used for text on TINT_BRAND backgrounds (insight callouts)

    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    # TYPE SCALE — single source of truth for hierarchy.
    # Rule: every visible text element MUST use one of these levels.
    # Never define ad-hoc font-size/color/weight outside this scale.
    #
    # Hierarchy (most → least prominent):
    #   DISPLAY → TITLE → HEADING → BODY → CAPTION → LABEL → MICRO
    #
    # Color ladder (high → low contrast on white):
    #   INK (#111827, 15:1) → BODY_TEXT (#374151, 9:1) → PROSE_TEXT (#4B5563, 7:1)
    #   → MUTED_TEXT (#6B7280, 4.7:1 — minimum for readable text)
    #   → SUBTLE_TEXT (#9CA3AF, 2.9:1 — decorative / placeholders only)
    #   → FAINT_TEXT (#D1D5DB — icons, separators, never body text)
    #
    # Surface / border:
    #   SURFACE (#F9FAFB) · BORDER (#F3F4F6) · BORDER_MED (#E5E7EB)
    # ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

    # ── Semantic palette ──────────────────────────────────────────────────────
    GREEN      = "#16a34a"   # Success, upward deltas
    GREEN_DARK = "#166534"   # Text on green tint backgrounds (green-800)
    AMBER      = "#d97706"   # Warning, pending
    AMBER_DARK = "#92400e"   # Text on amber tint backgrounds (amber-800)
    RED        = "#dc2626"   # Error, downward deltas, failed
    GRAY       = "#6b7280"   # Neutral / muted icons (gray-500)
    TEAL       = "#0d9488"   # Secondary accent (KYB, teal contexts)
    PURPLE     = "#6d28d9"   # Refunds, secondary data series

    # ── Semantic tints (8% opacity fills for icon containers / delta chips) ──────
    TINT_BRAND  = "rgba(61,71,245,0.08)"
    TINT_GREEN  = "rgba(22,163,74,0.08)"
    TINT_AMBER  = "rgba(217,119,6,0.08)"
    TINT_RED    = "rgba(220,38,38,0.08)"
    TINT_PURPLE = "rgba(109,40,217,0.08)"
    TINT_TEAL   = "rgba(13,148,136,0.08)"
    TINT_GRAY   = "rgba(107,114,128,0.08)"

    # ── Color tokens (CSS vars — auto-adapt to light/dark theme) ─────────────
    # See app/assets/tailwind/application.css for the token definitions.
    INK         = "var(--ink)"          # Titles, key data, primary text
    BODY_TEXT   = "var(--body-text)"    # Secondary text, subtitles, important body
    PROSE_TEXT  = "var(--prose-text)"   # Body text, descriptions, paragraphs
    MUTED_TEXT  = "var(--muted-text)"   # Labels, timestamps, captions
    SUBTLE_TEXT = "var(--subtle-text)"  # Decorative only — placeholders, resting icons
    FAINT_TEXT  = "var(--faint-text)"   # Separators, faint icons — never body text
    SURFACE     = "var(--surface)"      # Hover fills, input backgrounds
    BORDER      = "var(--border)"       # Default border / divider
    BORDER_MED  = "var(--border-med)"   # Stronger border for interactive elements
    CARD_BG     = "var(--card-bg)"      # White card / raised panel surface

    # ── Type scale (Tailwind class strings — use with class:) ────────────────
    # DISPLAY  — page/breadcrumb title, stat values, hero numbers
    TYPE_DISPLAY = "text-[16px] font-bold text-gray-900 tracking-tight leading-tight"
    # TITLE    — card headers, section names, modal headings
    TYPE_TITLE   = "text-[14px] font-semibold text-gray-900 leading-snug"
    # HEADING  — sub-section labels, table column titles (uppercase)
    TYPE_HEADING = "text-[10.5px] font-bold text-gray-500 uppercase tracking-[0.09em] leading-none"
    # BODY     — standard body text, cell values, descriptions
    TYPE_BODY    = "text-[13px] text-gray-600 leading-normal"
    # BODY_MD  — slightly heavier body for key values, names
    TYPE_BODY_MD = "text-[13px] font-medium text-gray-700 leading-normal"
    # CAPTION  — small supporting text, timestamps, metadata
    TYPE_CAPTION = "text-[11.5px] text-gray-500 leading-snug"
    # LABEL    — badge labels, status text inside pill badges
    TYPE_LABEL   = "text-[12px] font-medium text-gray-500"
    # MICRO    — uppercase section labels, keyboard shortcut hints
    TYPE_MICRO   = "text-[10px] font-bold text-gray-400 uppercase tracking-[0.1em]"
    # MONO     — transaction references, codes, API keys
    TYPE_MONO    = "font-mono text-[12px] font-medium text-gray-700"
    # NUM      — append to any type level for financial figures
    TYPE_NUM     = "tabular-nums"
    # STAT     — large KPI value in stat cards (26px, Plus Jakarta Sans 800)
    #            color is separate — append a text-* class after this token
    TYPE_STAT    = "font-display text-[26px] font-extrabold tracking-[-0.03em] tabular-nums leading-none"
    # AMOUNT   — hero-scale financial figure on show/detail pages (36px)
    TYPE_AMOUNT  = "font-display text-[36px] font-extrabold tracking-[-0.035em] tabular-nums leading-none"

    # ── Surfaces ───────────────────────────────────────────────────────────
    CANVAS_BG     = "bg-gray-50 min-h-screen text-gray-900 antialiased"
    SURFACE_CARD  = "bg-white border border-gray-100 rounded-2xl"

    # ── Typography ─────────────────────────────────────────────────────────
    TEXT_H1       = "text-[28px] font-bold tracking-tight text-gray-900"
    TEXT_H2       = "text-lg font-semibold text-gray-900"
    TEXT_BODY     = "text-sm text-gray-600"
    TEXT_LABEL    = "text-[10px] font-semibold text-gray-500 uppercase tracking-[0.18em]"
    TEXT_MONO     = "font-mono text-sm text-gray-700"
    TEXT_MUTED    = "text-xs text-gray-400"
    TEXT_VALUE    = "text-3xl font-bold tracking-tight text-gray-900"

    FORM_HINT     = "text-xs text-gray-500"

    # ── Links ──────────────────────────────────────────────────────────────
    LINK_PRIMARY  = "font-medium text-blue-600 hover:text-blue-700 transition-colors"
    LINK_MUTED    = "text-gray-400 hover:text-gray-600 transition-colors"

    # ── Buttons ────────────────────────────────────────────────────────────
    BTN_PRIMARY   = "bg-[#3D47F5] hover:opacity-90 text-white font-medium rounded-[8px] " \
                    "text-[12.5px] px-3 py-[5px] transition-opacity inline-flex items-center gap-[5px] " \
                    "disabled:opacity-50 disabled:cursor-not-allowed border-0 cursor-pointer"
    BTN_SUCCESS   = "bg-green-600 hover:opacity-90 text-white font-medium rounded-[8px] " \
                    "text-[12.5px] px-3 py-[5px] transition-opacity inline-flex items-center gap-[5px] " \
                    "disabled:opacity-50 disabled:cursor-not-allowed border-0 cursor-pointer"
    BTN_SECONDARY = "bg-white hover:border-gray-300 text-gray-700 border border-gray-200 " \
                    "font-medium rounded-[8px] text-[12.5px] px-3 py-[5px] transition-colors " \
                    "inline-flex items-center gap-[5px] cursor-pointer"
    BTN_DANGER    = "btn-danger bg-white text-red-600 border border-red-200 " \
                    "font-medium rounded-[8px] text-[12.5px] px-3 py-[5px] transition-colors " \
                    "inline-flex items-center gap-[5px] cursor-pointer"
    BTN_GHOST     = "text-gray-500 hover:text-gray-700 hover:bg-gray-100 font-medium " \
                    "rounded-[8px] text-[12.5px] px-3 py-[5px] transition-colors " \
                    "inline-flex items-center gap-[5px] cursor-pointer"
    BTN_ICON      = "w-7 h-7 rounded-[7px] grid place-items-center text-gray-400 " \
                    "hover:text-gray-700 hover:bg-gray-100 transition-colors border-0 cursor-pointer"

    CHECKBOX         = "h-4 w-4 rounded border-gray-300 text-blue-600 focus:ring-blue-500"

    # ── Form controls ──────────────────────────────────────────────────────
    INPUT_FIELD   = "w-full rounded-xl border border-gray-200 bg-gray-50 px-4 py-3 text-sm " \
                    "text-gray-900 placeholder:text-gray-400 focus:bg-white focus:border-blue-400 " \
                    "focus:ring-2 focus:ring-blue-500/10 focus:outline-none transition-all"
    SELECT_FIELD  = "w-full rounded-xl border border-gray-200 bg-gray-50 px-4 py-3 text-sm " \
                    "text-gray-900 focus:bg-white focus:border-blue-400 focus:ring-2 " \
                    "focus:ring-blue-500/10 focus:outline-none transition-all"
    DATE_FIELD    = "rounded-xl border border-gray-200 bg-gray-50 px-3 py-2.5 text-sm " \
                    "focus:bg-white focus:border-blue-400 focus:ring-2 " \
                    "focus:ring-blue-500/10 focus:outline-none transition-all"
    TEXTAREA_FIELD = "w-full rounded-xl border border-gray-200 bg-gray-50 px-4 py-3 text-sm " \
                     "text-gray-900 placeholder:text-gray-400 focus:bg-white focus:border-blue-400 " \
                     "focus:ring-2 focus:ring-blue-500/10 focus:outline-none transition-all resize-none"
    CHECKBOX_INPUT = "h-4 w-4 rounded border-gray-300 text-blue-600 focus:ring-blue-500 " \
                     "accent-blue-600"

    # ── Toast / Flash ──────────────────────────────────────────────────────
    TOAST_STACK = "fixed top-5 right-5 z-[90] flex flex-col items-end pointer-events-none"
    # Layout / animation classes only — colors and shadow use inline styles in UI::Flash
    # so Tailwind scanning can't break them.
    TOAST_BASE  = "pointer-events-auto relative overflow-hidden flex items-start gap-3 " \
                  "rounded-2xl transition-[opacity,transform] duration-300 ease-out"
    FLASH_NOTICE = "bg-green-50 border border-green-200 text-green-800 rounded-xl p-4 text-sm mb-5"
    FLASH_ALERT  = "bg-red-50 border border-red-200 text-red-700 rounded-xl p-4 text-sm mb-5"

    # ── Tables ─────────────────────────────────────────────────────────────
    # UI::Datatable is borderless — rows float on the page canvas.
    # TABLE_CARD remains for hand-built card tables (e.g. dashboard recent payments).
    TABLE_CARD    = "bg-white border border-gray-100 rounded-2xl overflow-hidden"
    TABLE_HEADER  = "border-t border-b border-gray-200"
    TABLE_ROW     = "bg-white border-b border-gray-100 hover:bg-gray-50 transition-colors group"
    TABLE_CELL    = "px-4 py-3.5 text-[13px] text-gray-700 first:pl-5"
    TABLE_TH      = "px-4 py-2.5 text-left text-[10px] font-semibold uppercase tracking-[0.14em] " \
                    "text-gray-400 whitespace-nowrap first:pl-5 bg-gray-50"

    # ── Filter toolbar controls (compact h-8 — for use inside table toolbars) ──
    FILTER_SEARCH_WRAP  = "flex items-center gap-2 px-3 h-8 border border-gray-200 " \
                          "rounded-[9px] bg-white"
    FILTER_SEARCH_INPUT = "border-0 outline-none bg-transparent text-[12.5px] text-gray-700 " \
                          "w-[180px] min-w-0 placeholder:text-gray-400"
    FILTER_SELECT       = "h-8 border border-gray-200 rounded-[9px] px-[10px] pr-8 " \
                          "text-[12.5px] font-medium text-gray-600 bg-white outline-none cursor-pointer"
    FILTER_DATE         = "h-8 border border-gray-200 rounded-[9px] px-3 " \
                          "text-[12.5px] text-gray-600 bg-white outline-none cursor-pointer"
    FILTER_CLEAR_LINK   = "text-[12px] text-gray-400 hover:text-gray-600 px-1 whitespace-nowrap transition-colors"

    # ── Pagination ─────────────────────────────────────────────────────────
    PAGER              = "flex items-center gap-1"
    PAGER_BTN          = "w-8 h-8 rounded-lg grid place-items-center text-gray-500 " \
                         "hover:border hover:border-gray-200 transition-colors"
    PAGER_BTN_ON       = "w-8 h-8 rounded-lg grid place-items-center bg-[#3D47F5] " \
                         "text-white font-semibold"
    PAGER_GAP          = "w-8 h-8 grid place-items-center text-gray-400"
    PAGINATION_STANDALONE = "flex items-center justify-between pt-4 pb-1 text-[12.5px] text-gray-400"
    PAGINATION_TFOOT   = "flex items-center justify-between px-6 py-4 border-t border-gray-100 " \
                         "text-[12.5px] text-gray-400"

    # ── Dropdown ───────────────────────────────────────────────────────────
    DROPDOWN_MENU      = "absolute z-40 min-w-[200px] bg-white border border-gray-100 rounded-xl " \
                         "shadow-lg p-1.5 opacity-0 -translate-y-1 scale-[0.98] pointer-events-none " \
                         "transition-[opacity,transform] duration-150"
    DROPDOWN_ITEM      = "flex items-center gap-2.5 w-full px-3 py-2.5 rounded-lg text-[13px] " \
                         "text-gray-500 hover:bg-gray-50 hover:text-gray-900 transition-colors text-left"
    DROPDOWN_ITEM_DANGER = "flex items-center gap-2.5 w-full px-3 py-2.5 rounded-lg " \
                           "text-[13px] text-red-600 hover:bg-red-50 transition-colors text-left"
    DROPDOWN_SEP       = "h-px bg-gray-100 my-1.5 mx-2"
    DROPDOWN_TITLE     = "px-3 pt-2 pb-1.5 text-[10px] font-semibold tracking-[0.16em] uppercase text-gray-400"

    # ── Tabs ───────────────────────────────────────────────────────────────
    TAB        = "pb-3 text-[13px] font-medium text-gray-400 border-b-[1.5px] border-transparent " \
                 "hover:text-gray-900 transition-colors whitespace-nowrap -mb-px cursor-pointer"
    TAB_ON     = "pb-3 text-[13px] font-medium text-gray-900 border-b-[1.5px] border-[#3D47F5] " \
                 "transition-colors whitespace-nowrap -mb-px cursor-pointer"
    TAB_COUNT  = "text-[11.5px] text-gray-400 ml-1.5"
    TABS_BAR   = "flex gap-6 border-b border-gray-100 mb-6"

    # ── Avatar ─────────────────────────────────────────────────────────────
    AVATAR     = "rounded-full bg-blue-50 text-blue-700 grid place-items-center font-semibold shrink-0"

    # ── Sidebar & Nav ──────────────────────────────────────────────────────
    # Width (240px/64px), overflow-x, and transition are in application.css (.sidebar-wrapper)
    SIDEBAR       = "sidebar-wrapper shrink-0 bg-white border-r border-gray-100 flex flex-col h-full"
    SIDEBAR_LABEL = "text-[10px] text-gray-400 font-semibold uppercase tracking-[0.18em] " \
                    "px-2 pt-4 pb-2"
    TOPBAR        = "bg-white border-b border-gray-100"

    NAV_ITEM      = "flex items-center gap-3 px-2.5 py-2 rounded-xl text-[13.5px] font-medium " \
                    "text-gray-500 hover:text-gray-900 hover:bg-gray-50 transition-colors"
    NAV_ITEM_ON   = "relative flex items-center gap-3 px-2.5 py-2 rounded-xl text-[13.5px] " \
                    "font-semibold nav-active"
    NAV_ACCENT_BAR = "absolute left-[-16px] top-1/2 -translate-y-1/2 w-0.5 h-4 bg-[#3D47F5]"
    NAV_ICON_ON   = "nav-active-icon flex-shrink-0"
    NAV_ICON_OFF  = "text-gray-400"

    # ── Icons ──────────────────────────────────────────────────────────────
    ICON_NAV = "w-4 h-4"
    ICON_SM  = "w-[13px] h-[13px]"

    # ── Drawer ─────────────────────────────────────────────────────────────
    DRAWER_OVERLAY = "fixed inset-0 bg-black/40 z-50 opacity-0 pointer-events-none " \
                     "transition-opacity duration-300"
    DRAWER_PANEL   = "fixed top-0 right-0 bottom-0 w-full sm:w-[min(640px,100vw)] bg-white " \
                     "border-l border-gray-100 z-[60] translate-x-full flex flex-col overflow-x-hidden overflow-y-auto " \
                     "transition-transform duration-300 ease-out"
    DRAWER_HEAD    = "sticky top-0 z-10 flex items-center justify-between bg-white/90 " \
                     "backdrop-blur border-b border-gray-100 px-6 py-4.5"

    # ── Modal ──────────────────────────────────────────────────────────────
    MODAL_OVERLAY  = "fixed inset-0 z-[70] grid place-items-center p-5 bg-gray-900/30 " \
                     "opacity-0 pointer-events-none transition-opacity duration-200"
    MODAL_PANEL_BASE = "w-full bg-white border border-gray-100 rounded-2xl " \
                       "shadow-2xl translate-y-3 scale-[0.98] transition-[transform,opacity] " \
                       "duration-200 max-h-[90vh] overflow-y-auto"
    MODAL_PANEL    = "#{MODAL_PANEL_BASE} max-w-2xl"
    MODAL_HEAD     = "flex items-center justify-between px-7 py-5 border-b border-gray-100"
    MODAL_BODY     = "px-7 py-6"
    MODAL_FOOT     = "flex items-center justify-end gap-3 px-7 py-5 border-t border-gray-100"

    # ── Stat band ──────────────────────────────────────────────────────────
    STAT_BAND = "grid grid-cols-2 lg:grid-cols-4 border border-gray-100 rounded-2xl bg-white overflow-hidden"
    STAT_CELL = "py-6 px-6 border-l border-gray-50 first:border-l-0 relative"
    STAT_UP   = "text-green-600 font-semibold"
    STAT_DOWN = "text-red-500 font-semibold"

    # ── Filter chips ───────────────────────────────────────────────────────
    CHIP = "peer-checked:bg-gray-900 peer-checked:border-gray-900 peer-checked:text-white " \
           "peer-checked:hover:text-white peer-checked:hover:bg-gray-800 peer-checked:hover:border-gray-800 " \
           "inline-flex items-center border border-gray-200 rounded-full px-3.5 py-1.5 text-xs " \
           "font-medium text-gray-500 transition-colors cursor-pointer"

    # ── Interactive card hover (navigable link-cards only) ────────────────
    CARD_HOVER = "hover:border-gray-200 hover:shadow-[0_4px_24px_rgba(0,0,0,0.07)] " \
                 "transition-all duration-200"

    # ── Row action button ──────────────────────────────────────────────────
    ROWBTN = "w-8 h-8 rounded-full grid place-items-center text-gray-400 " \
             "opacity-0 group-hover:opacity-100 " \
             "hover:bg-gray-100 hover:text-gray-700 transition-all duration-150"

    # ── Close / X button ───────────────────────────────────────────────────
    XBTN = "w-8 h-8 rounded-lg border border-gray-200 grid place-items-center " \
           "text-gray-400 hover:border-gray-400 hover:text-gray-700 transition-colors"

    # ── Charts ─────────────────────────────────────────────────────────────
    SR_ONLY            = "sr-only"
    CHART_DOWNLOAD_BTN = "absolute top-2 right-2 opacity-0 group-hover:opacity-100 " \
                         "transition-opacity w-7 h-7 rounded-lg border border-gray-100 " \
                         "bg-white/90 grid place-items-center text-gray-400 " \
                         "hover:text-gray-700 hover:border-gray-300"
    CHART_EMPTY_STATE  = "h-full flex flex-col items-center justify-center gap-2 " \
                         "text-sm text-gray-400"

    # ── Form error feedback ────────────────────────────────────────────────
    FIELD_ERROR_TEXT = "text-xs text-red-600 mt-1"
    ERROR_BANNER = "p-4 bg-red-50 border border-red-200 rounded-xl text-sm text-red-700 mb-4"
    ERROR_ITEM   = "text-xs text-red-600 space-y-0.5 list-disc list-inside"

    # ── Status semantic colours ────────────────────────────────────────────
    STATUS_SUCCESS  = "bg-green-50 text-green-700"
    STATUS_FAILED   = "bg-red-50 text-red-600"
    STATUS_PENDING  = "bg-violet-50 text-violet-700"
    STATUS_WARNING  = "bg-amber-50 text-amber-700"
    STATUS_INFO     = "bg-blue-50 text-blue-700"
    STATUS_NEUTRAL  = "bg-gray-100 text-gray-500"
    STATUS_INTERNAL = "bg-purple-50 text-purple-700"

    # ── Badge sizing ──────────────────────────────────────────────────────
    # Pair with a STATUS_* constant: `"#{BADGE} #{STATUS_SUCCESS}"`.
    BADGE    = "inline-flex items-center w-fit text-[11px] font-medium px-2.5 py-0.5 rounded-full"
    BADGE_XS = "inline-flex items-center w-fit text-[9.5px] font-bold px-[6px] py-[2px] rounded-full leading-tight"

    # ── Status dispatch ────────────────────────────────────────────────────
    STATUS_MAP = {
      # ── Green: terminal success ──────────────────────────────────────────
      "settled"            => STATUS_PENDING,  # queued for dispatch — money not yet wired
      "paid"               => STATUS_SUCCESS,
      "succeeded"          => STATUS_SUCCESS,
      "success"            => STATUS_SUCCESS,
      "completed"          => STATUS_SUCCESS,
      "processed"          => STATUS_SUCCESS,
      "approved"           => STATUS_SUCCESS,
      "active"             => STATUS_SUCCESS,
      "clean"              => STATUS_SUCCESS,
      "won"                => STATUS_SUCCESS,
      "collected"          => STATUS_SUCCESS,
      "reconciled"         => STATUS_SUCCESS,
      "delivered"          => STATUS_SUCCESS,
      # ── Red: terminal failure / urgent ───────────────────────────────────
      "failed"                  => STATUS_FAILED,
      "exhausted"               => STATUS_FAILED,  # webhook: all retries spent
      "rejected"                => STATUS_FAILED,
      "rejected_by_psp"         => STATUS_FAILED,
      "expired"                 => STATUS_FAILED,
      "blocked"                 => STATUS_FAILED,
      "lost"                    => STATUS_FAILED,
      "chargebacked"            => STATUS_FAILED,
      "true_match_blocked"      => STATUS_FAILED,
      "confirmed_match_blocked" => STATUS_FAILED,
      "overdue"                 => STATUS_FAILED,  # past due date = urgent, not just warning
      # ── Violet: in-flight / under review ────────────────────────────────
      "processing"         => STATUS_PENDING,
      "pending"            => STATUS_PENDING,
      "delivering"         => STATUS_PENDING,  # webhook: in-flight attempt
      "under_review"       => STATUS_PENDING,
      "initiated"          => STATUS_PENDING,
      "invited"            => STATUS_PENDING,
      "confirmed_pep"      => STATUS_PENDING,
      "potential_match"    => STATUS_PENDING,
      # ── Amber: warnings / partial states / needs attention ───────────────
      # Escrow lifecycle
      "escrow_held"        => STATUS_WARNING,   # amber — captured, held pending customer confirmation
      "escrow_released"    => STATUS_SUCCESS,   # green — funds released to merchant
      "escrow_disputed"    => STATUS_FAILED,    # red — under dispute
      "awaiting_funds"     => STATUS_WARNING,  # disbursement queued; waiting for settlement to fund it
      "submitted"          => STATUS_WARNING,  # application awaiting initial review
      "uploaded"           => STATUS_WARNING,  # document uploaded, awaiting review
      "disputed"           => STATUS_WARNING,
      "refunded"           => STATUS_WARNING,
      "partially_refunded" => STATUS_WARNING,
      "suspended"          => STATUS_WARNING,
      "cleared"            => STATUS_WARNING,
      "partially_paid"     => STATUS_WARNING,
      "indeterminate"      => STATUS_WARNING,  # ambiguous payment outcome — show amber, not gray
      "requires_action"    => STATUS_WARNING,
      # ── Blue: open / informational ──────────────────────────────────────
      "open"               => STATUS_INFO,
      "assigned"           => STATUS_INFO,   # break assigned to someone
      "medium"             => STATUS_INFO,   # medium severity
      # ── Reconciliation break states ──────────────────────────────────────
      "detected"           => STATUS_FAILED,
      "escalated"          => STATUS_FAILED,
      "triaged"            => STATUS_WARNING,
      "investigating"      => STATUS_PENDING,
      "resolved"           => STATUS_SUCCESS,
      "written_off"        => STATUS_NEUTRAL,
      # ── Severity levels ──────────────────────────────────────────────────
      "critical"           => STATUS_FAILED,
      "high"               => STATUS_WARNING,
      "low"                => STATUS_NEUTRAL,
      # ── Routing configuration lifecycle ──────────────────────────────────
      "published"          => STATUS_SUCCESS,
      "archived"           => STATUS_NEUTRAL,
      # ── Gray: neutral / terminal non-events ──────────────────────────────
      "pending_upload"     => STATUS_NEUTRAL,  # document slot not yet filled
      "draft"              => STATUS_NEUTRAL,
      "void"               => STATUS_NEUTRAL,
      "uncollectible"      => STATUS_NEUTRAL,
      "cancelled"          => STATUS_NEUTRAL,
      "returned"           => STATUS_NEUTRAL,
      "closed"             => STATUS_NEUTRAL
    }.freeze

    def self.status_classes(status)
      STATUS_MAP.fetch(status.to_s, STATUS_NEUTRAL)
    end

    # Convenience hash for custom-page views that use CSS custom properties
    # in inline style attributes (e.g. `style: "color: #{colors[:text_primary]}"`).
    # All entries resolve to the CSS token strings defined above.
    def colors
      {
        brand_primary:  BRAND,
        brand_subtle:   TINT_BRAND,
        warning:        AMBER,
        warning_subtle: TINT_AMBER,
        success:        GREEN,
        success_subtle: TINT_GREEN,
        surface:        CARD_BG,
        surface_subtle: SURFACE,
        border:         BORDER,
        border_med:     BORDER_MED,
        text_primary:   INK,
        text_secondary: BODY_TEXT,
        text_muted:     MUTED_TEXT
      }
    end
  end
end
