import { Controller } from "@hotwired/stimulus"

const SLASH_COMMANDS = [
  { cmd: "/csv",        label: "Attach CSV",        desc: "Attach a CSV file for analysis",                      action: "attach"  },
  { cmd: "/new",        label: "New conversation",  desc: "Start fresh",                                         action: "newChat" },
  { cmd: "/volume",     label: "Payment volume",    desc: "Volume this month by channel",
    prompt: "What's my payment volume this month? Show gross vs net broken down by payment channel."              },
  { cmd: "/failed",     label: "Failed payments",   desc: "What failed today and why",
    prompt: "What payments failed today? Summarise the top failure reasons and which channels were affected."      },
  { cmd: "/balance",    label: "Payout balance",    desc: "Current available funds",
    prompt: "What's my current payout balance and when is the next disbursement expected?"                        },
  { cmd: "/settlement", label: "Settlement",        desc: "Next batch and expected amount",
    prompt: "When is my next settlement and approximately how much will it be?"                                   },
  { cmd: "/health",     label: "Provider health",   desc: "MoMo & PSP success rates",
    prompt: "Show me current provider health — success rates, recent failures, and any issues to watch."          },
  { cmd: "/risk",       label: "Risk summary",      desc: "Flagged transactions to review",
    prompt: "Are there any risk-flagged or suspicious transactions I should review right now?"                    },
  { cmd: "/help",       label: "Help",              desc: "List all available commands",                          action: "help"    },
]

export default class extends Controller {
  static targets = ["messages", "welcome", "input", "form", "submit",
                     "fileInput", "fileChip", "fileLabel", "threadsList", "searchInput",
                     "slashMenu", "slashList",
                     "panelDefault", "panelExpanded", "panelExpandedContent", "panelExpandedLabel"]
  static values  = { chatUrl: { type: String, default: "/ai/chat" }, avatarUrl: { type: String, default: "" } }

  connect() {
    this.threadId        = null
    this.pendingCsv      = null
    this.allThreads      = []
    this._slashIndex     = 0
    this._slashFiltered  = []
    this.ensureStyles()
    this.loadThreads()
    // Modal mode: no sidebar, so auto-resume the most recent thread instead.
    if (!this.hasThreadsListTarget) this.resumeLatestThread()
    this._globalKeydown = (e) => this.#globalKeydown(e)
    window.addEventListener("keydown", this._globalKeydown)
  }

  disconnect() {
    window.removeEventListener("keydown", this._globalKeydown)
  }

  // ── Chat ──────────────────────────────────────────────────────────────────

  async send(event) {
    event.preventDefault()
    const typed = this.inputTarget.value.trim()
    if (!typed && !this.pendingCsv) return

    let content     = typed
    let displayText = typed
    if (this.pendingCsv) {
      const { name, content: csv } = this.pendingCsv
      content     = `[CSV: ${name}]\n\n${csv}${typed ? `\n\n${typed}` : ""}`
      displayText = typed ? typed : `Attached: ${name}`
      this.removeFile()
    }

    this.hideWelcome()
    this.appendUserBubble(displayText)
    this.inputTarget.value = ""
    this.autoResize()
    this.setLoading(true)

    const thinkingEl = this.appendThinking()

    try {
      const resp = await fetch(this.chatUrlValue, {
        method:  "POST",
        headers: { "Content-Type": "application/json", "X-CSRF-Token": this.csrfToken() },
        body:    JSON.stringify({ message: content, thread_id: this.threadId })
      })
      const data = await resp.json()
      thinkingEl.remove()

      if (resp.ok && data.reply) {
        this.threadId = data.thread_id
        this.appendAssistantBubble(data.reply)
        this.loadThreads()
      } else {
        this.appendErrorBubble(data.error || "Something went wrong. Please try again.")
      }
    } catch {
      thinkingEl.remove()
      this.appendErrorBubble("Connection error — check your network and try again.")
    } finally {
      this.setLoading(false)
    }
  }

  suggest(event) {
    this.inputTarget.value = event.params.text
    this.autoResize()
    this.inputTarget.focus()
    this.hideWelcome()
    setTimeout(() => this.formTarget.requestSubmit(), 80)
  }

  keydown(event) {
    // Slash menu navigation
    if (this.hasSlashMenuTarget && !this.slashMenuTarget.classList.contains("hidden")) {
      if (event.key === "ArrowDown") {
        event.preventDefault()
        this._slashIndex = Math.min(this._slashIndex + 1, this._slashFiltered.length - 1)
        this.#renderSlashItems()
        return
      }
      if (event.key === "ArrowUp") {
        event.preventDefault()
        this._slashIndex = Math.max(this._slashIndex - 1, 0)
        this.#renderSlashItems()
        return
      }
      if (event.key === "Enter") {
        event.preventDefault()
        const cmd = this._slashFiltered[this._slashIndex]
        if (cmd) this.#selectSlashCommand(cmd)
        return
      }
      if (event.key === "Escape") {
        this.#hideSlashMenu()
        return
      }
    }

    if (event.key === "Enter" && !event.shiftKey) {
      event.preventDefault()
      this.formTarget.requestSubmit()
    }
    if (event.key === "Escape") {
      this.inputTarget.value = ""
      this.inputTarget.blur()
      this.autoResize()
    }
  }

  #decorateCodeBlocks(el) {
    el.querySelectorAll("pre").forEach(pre => {
      if (pre.closest("[data-code-wrap]")) return
      const text  = pre.textContent.trim()
      const isSQL = /^\s*(SELECT|INSERT|UPDATE|DELETE|WITH|CREATE|DROP|ALTER)\b/i.test(text)
      const type  = isSQL ? "SQL Query" : "Code"

      const wrap = document.createElement("div")
      wrap.dataset.codeWrap = "true"
      wrap.style.cssText = "border-radius:10px;overflow:hidden;margin:10px 0;" +
        "border:1px solid rgba(61,71,245,0.12);background:#fafafa"
      pre.parentNode.insertBefore(wrap, pre)
      wrap.appendChild(pre)
      pre.style.cssText = "margin:0;padding:12px 14px;overflow-x:auto;font-size:12px;" +
        "font-family:ui-monospace,SFMono-Regular,monospace;line-height:1.65;background:transparent"

      if (isSQL) pre.innerHTML = this.#highlightSQL(text)

      const bar = document.createElement("div")
      bar.style.cssText = "display:flex;align-items:center;justify-content:space-between;" +
        "padding:5px 10px 5px 12px;background:rgba(61,71,245,0.05);" +
        "border-bottom:1px solid rgba(61,71,245,0.1)"
      bar.innerHTML =
        `<span style="font-size:10px;font-weight:700;text-transform:uppercase;` +
        `letter-spacing:0.09em;color:#3D47F5">${type}</span>` +
        `<div style="display:flex;gap:2px">` +
          `<button type="button" title="Copy" data-action="click->ai-page#copyBlock" ` +
            `style="padding:3px 7px;border-radius:5px;border:0;background:transparent;` +
            `cursor:pointer;color:#9ca3af;font-size:11px;font-family:ui-monospace,monospace;` +
            `transition:color 0.15s" ` +
            `onmouseover="this.style.color='#374151'" onmouseout="this.style.color='#9ca3af'">copy</button>` +
          `<button type="button" title="Expand in panel" data-action="click->ai-page#expandPanel" ` +
            `data-expand-type="${type}" ` +
            `style="padding:3px 7px;border-radius:5px;border:0;background:transparent;` +
            `cursor:pointer;color:#9ca3af;font-size:14px;line-height:1;transition:color 0.15s" ` +
            `onmouseover="this.style.color='#374151'" onmouseout="this.style.color='#9ca3af'">↗</button>` +
        `</div>`
      wrap.insertBefore(bar, pre)
    })
  }

  #highlightSQL(raw) {
    return this.esc(raw)
      .replace(/'([^']*)'/g,
        `<span style="color:#16a34a">'$1'</span>`)
      .replace(/\b(COUNT|SUM|AVG|MAX|MIN|DATE_TRUNC|DATE_ADD|DATE_SUB|NOW|CURRENT_TIMESTAMP|CURRENT_DATE|COALESCE|NULLIF|LENGTH|LOWER|UPPER|TRIM|SUBSTR|SUBSTRING|REPLACE|CONCAT|ROUND|FLOOR|CEIL|ABS|EXTRACT|TO_DATE|TO_CHAR|CAST|CONVERT|GREATEST|LEAST|ISNULL|IFNULL)\b/gi,
        `<span style="color:#9333ea">$&</span>`)
      .replace(/\b(SELECT|FROM|WHERE|GROUP BY|ORDER BY|PARTITION BY|HAVING|JOIN|LEFT|RIGHT|INNER|OUTER|CROSS|FULL|ON|AS|AND|OR|NOT|IN|LIKE|BETWEEN|IS|NULL|DISTINCT|LIMIT|OFFSET|INSERT|INTO|UPDATE|SET|DELETE|CREATE|DROP|ALTER|TABLE|INDEX|VIEW|WITH|UNION|ALL|CASE|WHEN|THEN|ELSE|END|OVER|ROW_NUMBER|RANK|DENSE_RANK|LEAD|LAG|RETURNS|ASC|DESC)\b/gi,
        `<span style="color:#3D47F5;font-weight:600">$&</span>`)
      .replace(/\b(\d+(?:\.\d+)?)\b/g,
        `<span style="color:#ea580c">$&</span>`)
      .replace(/(--[^\n]*)/g,
        `<span style="color:#9ca3af;font-style:italic">$1</span>`)
  }

  #checkSlash() {
    if (!this.hasSlashMenuTarget) return
    const val = this.inputTarget.value
    if (!val.startsWith("/")) { this.#hideSlashMenu(); return }
    const query = val.slice(1).toLowerCase()
    this._slashFiltered = SLASH_COMMANDS.filter(c =>
      c.cmd.slice(1).startsWith(query) || c.label.toLowerCase().includes(query)
    )
    if (this._slashFiltered.length === 0) { this.#hideSlashMenu(); return }
    this._slashIndex = 0
    this.slashMenuTarget.classList.remove("hidden")
    this.#renderSlashItems()
  }

  #hideSlashMenu() {
    if (this.hasSlashMenuTarget) this.slashMenuTarget.classList.add("hidden")
  }

  #renderSlashItems() {
    if (!this.hasSlashListTarget) return
    this.slashListTarget.innerHTML = this._slashFiltered.map((c, i) => `
      <button type="button" data-cmd="${c.cmd}"
              style="width:100%;display:flex;align-items:center;gap:12px;padding:10px 16px;
                     border:0;text-align:left;cursor:pointer;background:${i === this._slashIndex ? "rgba(61,71,245,0.06)" : "transparent"};
                     transition:background 0.1s">
        <span style="font-family:ui-monospace,monospace;font-size:12px;font-weight:700;
                     color:#3D47F5;min-width:88px;flex-shrink:0">${c.cmd}</span>
        <div style="flex:1;min-width:0">
          <p style="font-size:13px;font-weight:600;color:#111827;margin:0;line-height:1.3">${c.label}</p>
          <p style="font-size:11.5px;color:#6B7280;margin:0;line-height:1.3;
                    overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${c.desc}</p>
        </div>
        <span style="font-size:11px;color:#9CA3AF;flex-shrink:0;font-family:ui-monospace,monospace">↵</span>
      </button>
    `).join("")

    this.slashListTarget.querySelectorAll("button[data-cmd]").forEach(btn => {
      btn.addEventListener("click", () => {
        const cmd = this._slashFiltered.find(c => c.cmd === btn.dataset.cmd)
        if (cmd) this.#selectSlashCommand(cmd)
      })
      btn.addEventListener("mouseenter", () => {
        const idx = this._slashFiltered.findIndex(c => c.cmd === btn.dataset.cmd)
        if (idx !== -1) { this._slashIndex = idx; this.#renderSlashItems() }
      })
    })
  }

  #selectSlashCommand(cmd) {
    this.#hideSlashMenu()
    this.inputTarget.value = ""
    this.autoResize()

    if (cmd.action === "attach")  { this.attach(); return }
    if (cmd.action === "newChat") { this.newChat(); return }
    if (cmd.action === "help") {
      this.hideWelcome()
      this.appendAssistantBubble(
        "**Available commands**\n\n" +
        SLASH_COMMANDS.map(c => `\`${c.cmd}\` — ${c.desc}`).join("\n")
      )
      return
    }
    if (cmd.prompt) {
      this.inputTarget.value = cmd.prompt
      this.autoResize()
      this.inputTarget.focus()
      setTimeout(() => this.formTarget.requestSubmit(), 60)
    }
  }

  #globalKeydown(e) {
    if ((e.metaKey || e.ctrlKey) && e.key === "/") {
      e.preventDefault()
      this.newChat()
    }
  }

  autoResizeInput() {
    this.autoResize()
    this.#checkSlash()
  }

  // ── Thread sidebar ────────────────────────────────────────────────────────

  newChat() {
    this.threadId = null
    this.messagesTarget.querySelectorAll(".ai-msg-in").forEach(el => el.remove())
    if (this.hasWelcomeTarget) {
      const w = this.welcomeTarget
      w.style.display    = ""
      w.style.opacity    = "1"
      w.style.transition = ""
    }
    this.inputTarget.value = ""
    this.inputTarget.focus()
    this.highlightThread(null)
  }

  async loadThread(event) {
    const threadId = event.currentTarget.dataset.threadId
    if (!threadId) return

    this.highlightThread(threadId)

    try {
      const resp = await fetch(`${this.chatUrlValue}/threads/${threadId}`, {
        headers: { "X-CSRF-Token": this.csrfToken() }
      })
      const data = await resp.json()
      if (!resp.ok) return

      this.threadId = threadId
      this.messagesTarget.querySelectorAll(".ai-msg-in").forEach(el => el.remove())
      data.messages.forEach(m => {
        if (m.role === "user") this.appendUserBubble(m.content)
        else                   this.appendAssistantBubble(m.content)
      })
      this.hideWelcome()
      this.scrollBottom()
    } catch {}
  }

  // In modal mode: silently resume the most recent thread on connect.
  async resumeLatestThread() {
    try {
      const resp = await fetch(`${this.chatUrlValue}/threads`, {
        headers: { "X-CSRF-Token": this.csrfToken() }
      })
      if (!resp.ok) return
      const data = await resp.json()
      const latest = (data.threads || [])[0]
      if (!latest) return

      const msgResp = await fetch(`${this.chatUrlValue}/threads/${latest.id}`, {
        headers: { "X-CSRF-Token": this.csrfToken() }
      })
      if (!msgResp.ok) return
      const msgData = await msgResp.json()

      this.threadId = latest.id
      msgData.messages.forEach(m => {
        if (m.role === "user") this.appendUserBubble(m.content)
        else                   this.appendAssistantBubble(m.content)
      })
      this.hideWelcome()
      this.scrollBottom()
    } catch {}
  }

  async deleteThread(event) {
    event.stopPropagation()
    const threadId = event.currentTarget.dataset.threadId
    if (!threadId) return

    try {
      await fetch(`${this.chatUrlValue}/threads/${threadId}`, {
        method:  "DELETE",
        headers: { "X-CSRF-Token": this.csrfToken() }
      })
      if (this.threadId === threadId) this.newChat()
      await this.loadThreads()
    } catch {}
  }

  async loadThreads() {
    if (!this.hasThreadsListTarget) return

    try {
      const resp = await fetch(`${this.chatUrlValue}/threads`, {
        headers: { "X-CSRF-Token": this.csrfToken() }
      })
      const data = await resp.json()
      this.allThreads = data.threads || []
      this.renderFilteredThreads()
    } catch {
      if (this.hasThreadsListTarget) this.threadsListTarget.innerHTML = ""
    }
  }

  filterThreads() {
    this.renderFilteredThreads()
  }

  renderFilteredThreads() {
    const q = this.hasSearchInputTarget
      ? this.searchInputTarget.value.toLowerCase().trim()
      : ""
    const filtered = q
      ? this.allThreads.filter(t => t.title.toLowerCase().includes(q))
      : this.allThreads
    this.renderThreads(filtered)
  }

  renderThreads(threads) {
    if (!this.hasThreadsListTarget) return

    if (!threads.length) {
      this.threadsListTarget.innerHTML = `
        <p class="text-[11.5px] px-3 py-2 italic" style="color:#9ca3af">No conversations yet</p>`
      return
    }

    this.threadsListTarget.innerHTML = threads.map(t => `
      <div class="group relative flex items-center gap-2 px-3 py-2.5 rounded-xl cursor-pointer
                  transition-colors hover:bg-gray-50
                  ${this.threadId === t.id ? "ai-thread-active" : ""}"
           data-action="click->ai-page#loadThread"
           data-thread-id="${this.esc(t.id)}">
        <div class="flex-1 min-w-0">
          <p class="text-[12.5px] font-medium truncate leading-tight" style="color:#1e293b">
            ${this.esc(t.title)}
          </p>
          <p class="text-[11px] mt-0.5 leading-none" style="color:#9ca3af">
            ${this.relativeTime(t.last_message_at)}
          </p>
        </div>
        <button type="button"
                class="opacity-0 group-hover:opacity-100 flex-shrink-0 w-5 h-5 rounded-md
                       flex items-center justify-center transition-all hover:bg-red-50 hover:text-red-400"
                style="color:#d1d5db"
                data-action="click->ai-page#deleteThread"
                data-thread-id="${this.esc(t.id)}"
                title="Delete">
          <svg width="10" height="10" viewBox="0 0 24 24" fill="none" stroke="currentColor"
               stroke-width="2.5" stroke-linecap="round">
            <line x1="18" y1="6" x2="6" y2="18"/><line x1="6" y1="6" x2="18" y2="18"/>
          </svg>
        </button>
      </div>`
    ).join("")
  }

  highlightThread(activeId) {
    if (!this.hasThreadsListTarget) return
    this.threadsListTarget.querySelectorAll("[data-thread-id]").forEach(el => {
      const isActive = el.dataset.threadId === activeId
      el.classList.toggle("ai-thread-active", isActive)
    })
  }

  // ── Bubble builders ───────────────────────────────────────────────────────

  appendUserBubble(text) {
    const el = document.createElement("div")
    el.className = "ai-msg-in flex justify-center px-4 mb-4"
    el.innerHTML = `
      <div class="w-full max-w-[720px] flex justify-end">
        <div class="max-w-[70%] text-[14px] leading-relaxed whitespace-pre-wrap
                    px-2.5 py-1.5 rounded-2xl rounded-br-sm"
             style="background:var(--card-bg);border:1px solid var(--border-med);color:var(--ink);box-shadow:0 1px 2px rgba(0,0,0,0.02)">${this.esc(text)}</div>
      </div>`
    this.messagesTarget.appendChild(el)
    this.scrollBottom()
  }

  appendAssistantBubble(text) {
    const el = document.createElement("div")
    el.className = "ai-msg-in flex justify-center px-4 mb-6"
    el.innerHTML = `
      <div class="w-full max-w-[720px]">
        <div class="flex items-start gap-3">
          ${this.avatarHtml()}
          <div class="flex-1 min-w-0 pt-0.5">
            <div class="text-[14px] leading-relaxed" style="color:var(--body-text);word-break:break-word">
              ${this.renderMarkdown(text)}
            </div>
            ${this.feedbackRowHtml(text)}
          </div>
        </div>
      </div>`
    this.messagesTarget.appendChild(el)
    this.#decorateCodeBlocks(el)
    this.scrollBottom()
  }

  feedbackRowHtml(text) {
    const encoded = this.esc(text)
    return `
      <div class="ai-fb-row">
        <button type="button" class="ai-fb-btn" title="Copy response"
                data-action="click->ai-page#copyMessage" data-text="${encoded}">
          <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor"
               stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
            <rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/>
          </svg>
        </button>
        <button type="button" class="ai-fb-btn" title="Good response"
                data-action="click->ai-page#thumbsUp">
          <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor"
               stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
            <path d="M14 9V5a3 3 0 0 0-3-3l-4 9v11h11.28a2 2 0 0 0 2-1.7l1.38-9a2 2 0 0 0-2-2.3H14z"/>
            <path d="M7 22H4a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2h3"/>
          </svg>
        </button>
        <button type="button" class="ai-fb-btn" title="Bad response"
                data-action="click->ai-page#thumbsDown">
          <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor"
               stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
            <path d="M10 15v4a3 3 0 0 0 3 3l4-9V2H5.72a2 2 0 0 0-2 1.7l-1.38 9a2 2 0 0 0 2 2.3H10z"/>
            <path d="M17 2h2.67A2.31 2.31 0 0 1 22 4v7a2.31 2.31 0 0 1-2.33 2H17"/>
          </svg>
        </button>
      </div>`
  }

  copyMessage(event) {
    const text = event.currentTarget.dataset.text
    navigator.clipboard?.writeText(text)
      .then(() => {
        const btn = event.currentTarget
        const prev = btn.style.color
        btn.style.color = "#10b981"
        btn.style.opacity = "1"
        setTimeout(() => { btn.style.color = prev; btn.style.opacity = "" }, 1800)
      })
      .catch(() => {})
  }

  thumbsUp(event) {
    const btn = event.currentTarget
    const row = btn.closest(".ai-fb-row")
    const wasActive = btn.classList.contains("ai-fb-active")
    row.querySelectorAll(".ai-fb-btn").forEach(b => { b.classList.remove("ai-fb-active"); b.style.color = "" })
    if (!wasActive) { btn.classList.add("ai-fb-active"); btn.style.color = "#6366f1" }
  }

  thumbsDown(event) {
    const btn = event.currentTarget
    const row = btn.closest(".ai-fb-row")
    const wasActive = btn.classList.contains("ai-fb-active")
    row.querySelectorAll(".ai-fb-btn").forEach(b => { b.classList.remove("ai-fb-active"); b.style.color = "" })
    if (!wasActive) { btn.classList.add("ai-fb-active"); btn.style.color = "#ef4444" }
  }

  // ── Right panel expand/collapse ───────────────────────────────────────────

  expandPanel(event) {
    const wrap = event.currentTarget.closest("[data-code-wrap]")
    if (!wrap) return
    const pre  = wrap.querySelector("pre")
    const text = pre ? pre.textContent : ""
    const type = event.currentTarget.dataset.expandType || "Output"

    if (this.hasPanelExpandedLabelTarget)   this.panelExpandedLabelTarget.textContent = type
    if (this.hasPanelExpandedContentTarget) {
      const html = type === "SQL Query" ? this.#highlightSQL(text) : this.esc(text)
      this.panelExpandedContentTarget.innerHTML =
        `<pre style="font-family:ui-monospace,SFMono-Regular,monospace;font-size:12px;` +
        `line-height:1.75;white-space:pre-wrap;word-break:break-word;color:#1f2937;margin:0">${html}</pre>`
    }
    if (this.hasPanelDefaultTarget)  this.panelDefaultTarget.classList.add("hidden")
    if (this.hasPanelExpandedTarget) this.panelExpandedTarget.classList.remove("hidden")
  }

  collapsePanel() {
    if (this.hasPanelDefaultTarget)  this.panelDefaultTarget.classList.remove("hidden")
    if (this.hasPanelExpandedTarget) this.panelExpandedTarget.classList.add("hidden")
  }

  copyPanelContent() {
    if (!this.hasPanelExpandedContentTarget) return
    const text = this.panelExpandedContentTarget.querySelector("pre")?.textContent || ""
    navigator.clipboard.writeText(text).catch(() => {})
  }

  copyBlock(event) {
    const wrap = event.currentTarget.closest("[data-code-wrap]")
    const text = wrap?.querySelector("pre")?.textContent || ""
    navigator.clipboard.writeText(text).catch(() => {})
  }

  appendThinking() {
    const el = document.createElement("div")
    el.className = "ai-msg-in flex justify-center px-4 mb-5 pt-1"
    el.innerHTML = `
      <div class="w-full max-w-[720px] flex items-center gap-3">
        ${this.avatarHtml()}
        <div class="inline-flex items-center gap-2 px-3 py-1.5 rounded-xl"
             style="background:var(--card-bg);border:1px solid var(--border)">
          <span class="ai-thinking-label text-[12px] font-medium" style="color:var(--muted-text)">Thinking</span>
          <span class="inline-flex items-center gap-[4px]">
            <span class="ai-dot"></span>
            <span class="ai-dot" style="animation-delay:.15s"></span>
            <span class="ai-dot" style="animation-delay:.30s"></span>
          </span>
        </div>
      </div>`
    this.messagesTarget.appendChild(el)
    this.scrollBottom()
    return el
  }

  avatarHtml() {
    return `
      <div class="flex-shrink-0 w-7 h-7 rounded-lg flex items-center justify-center mt-0.5"
           style="background:rgba(61,71,245,0.09);color:#3D47F5">
        <svg width="13.5" height="13.5" viewBox="0 0 24 24" fill="none" stroke="currentColor"
             stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">
          <path d="M9.937 15.5A2 2 0 0 0 8.5 14.063l-6.135-1.582a.5.5 0 0 1 0-.962L8.5 9.936A2 2 0 0 0 9.937 8.5l1.582-6.135a.5.5 0 0 1 .963 0L14.063 8.5A2 2 0 0 0 15.5 9.937l6.135 1.581a.5.5 0 0 1 0 .964L15.5 14.063a2 2 0 0 0-1.437 1.437l-1.582 6.135a.5.5 0 0 1-.963 0z"/>
          <path d="M20 3v4"/><path d="M22 5h-4"/><path d="M4 17v2"/><path d="M5 18H3"/>
        </svg>
      </div>`
  }

  appendErrorBubble(text) {
    const el = document.createElement("div")
    el.className = "ai-msg-in flex justify-center px-4 mb-4"
    el.innerHTML = `
      <div class="w-full max-w-[720px]">
        <div class="text-[13px] px-4 py-3 rounded-xl"
             style="color:#ef4444;background:#fff1f2;border:1px solid #fecdd3">
          ${this.esc(text)}
        </div>
      </div>`
    this.messagesTarget.appendChild(el)
    this.scrollBottom()
  }

  // ── Markdown ──────────────────────────────────────────────────────────────

  renderMarkdown(raw) {
    const lines  = raw.split('\n')
    const blocks = []
    let i = 0

    while (i < lines.length) {
      // Fenced code block
      if (lines[i].startsWith('```')) {
        i++
        const codeLines = []
        while (i < lines.length && !lines[i].startsWith('```')) {
          codeLines.push(lines[i++])
        }
        if (i < lines.length) i++ // skip closing ```
        blocks.push(`<pre>${this.esc(codeLines.join('\n'))}</pre>`)
      } else if (i + 1 < lines.length &&
          this.#isTableRow(lines[i]) &&
          this.#isTableSep(lines[i + 1])) {
        const tLines = [lines[i], lines[i + 1]]
        i += 2
        while (i < lines.length && this.#isTableRow(lines[i])) {
          tLines.push(lines[i++])
        }
        blocks.push(this.#renderTable(tLines))
      } else {
        blocks.push(this.#renderInline(lines[i]))
        i++
      }
    }

    return blocks.join('<br>')
  }

  #isTableRow(line) {
    return /^\s*\|/.test(line) && /\|\s*$/.test(line)
  }

  #isTableSep(line) {
    return /^\s*\|[\s|:=-]+\|\s*$/.test(line)
  }

  #parseRow(line) {
    return line.split('|').slice(1, -1).map(c => c.trim())
  }

  #renderTable(lines) {
    const headers = this.#parseRow(lines[0])
    const rows    = lines.slice(2).map(l => this.#parseRow(l))

    const ths = headers.map(h =>
      `<th style="padding:8px 12px;text-align:left;font-size:12px;font-weight:600;` +
      `color:#6b7280;background:#f8fafc;border-bottom:1px solid #e5e7eb;white-space:nowrap">` +
      `${this.#renderInline(h)}</th>`
    ).join('')

    const trs = rows.map(row => {
      const tds = row.map(cell =>
        `<td style="padding:7px 12px;font-size:13px;color:#374151;` +
        `border-bottom:1px solid #f3f4f6">${this.#renderInline(cell)}</td>`
      ).join('')
      return `<tr class="ai-trow">${tds}</tr>`
    }).join('')

    return `<div style="overflow-x:auto;margin:4px 0;border-radius:10px;` +
           `border:1px solid #e5e7eb;background:#fff">` +
           `<table style="width:100%;border-collapse:collapse">` +
           `<thead><tr>${ths}</tr></thead>` +
           `<tbody>${trs}</tbody>` +
           `</table></div>`
  }

  #renderInline(text) {
    let s = this.esc(text)
    s = s.replace(/\*\*(.+?)\*\*/g, '<strong>$1</strong>')
    s = s.replace(/`([^`]+)`/g,
      '<code style="font-family:monospace;font-size:12.5px;background:#f1f5f9;' +
      'padding:1px 5px;border-radius:4px;color:#4f46e5">$1</code>')
    // Relative-path links only ([text](/path)) — blocks javascript: and external URLs
    s = s.replace(/\[([^\]]+)\]\((\/[^)]*)\)/g,
      '<a href="$2" style="color:#3D47F5;text-decoration:underline;font-weight:500" ' +
      'data-turbo-frame="_top">$1</a>')
    s = s.replace(/^[-•]\s+(.+)$/,
      '<div style="display:flex;gap:8px;margin-top:6px">' +
      '<span style="color:#a5b4fc;flex-shrink:0;margin-top:2px">•</span><span>$1</span></div>')
    return s
  }

  ensureStyles() {
    if (document.getElementById('ai-page-styles')) return
    const style = document.createElement('style')
    style.id = 'ai-page-styles'
    style.textContent =
      `.ai-trow:last-child td{border-bottom:none!important}` +
      `.ai-trow:hover td{background:#f9fafb}` +
      `.ai-thread-active{background:rgba(61,71,245,0.07)!important}` +
      `.ai-fb-row{display:flex;align-items:center;gap:4px;margin-top:9px}` +
      `.ai-fb-btn{display:flex;align-items:center;justify-content:center;` +
        `width:26px;height:26px;border-radius:6px;border:none;` +
        `background:none;cursor:pointer;color:#9ca3af;opacity:0.55;` +
        `transition:opacity 0.15s,color 0.15s,background 0.15s;padding:0}` +
      `.ai-fb-btn:hover{opacity:1;background:#f3f4f6;color:#4b5563}` +
      `.ai-fb-btn.ai-fb-active{opacity:1}` +
      `.ai-dot{width:5px;height:5px;border-radius:50%;background:#3D47F5;` +
        `animation:ai-pulse 1.2s ease-in-out infinite}` +
      `@keyframes ai-pulse{0%,100%{opacity:0.25;transform:scale(0.8)}50%{opacity:1;transform:scale(1)}}` +
      `@keyframes ai-shimmer{0%{opacity:0.55}50%{opacity:1}100%{opacity:0.55}}` +
      `.ai-thinking-label{animation:ai-shimmer 1.6s ease-in-out infinite}`
    document.head.appendChild(style)
  }

  // ── CSV attach ────────────────────────────────────────────────────────────

  attach() { this.fileInputTarget.click() }

  fileChange(event) {
    const file = event.target.files[0]
    if (!file) return
    if (file.size > 2 * 1024 * 1024) {
      this.appendErrorBubble("CSV file is too large (max 2 MB).")
      event.target.value = ""
      return
    }
    const reader = new FileReader()
    reader.onload = (e) => {
      const parsed = this.parseCSV(e.target.result, file.name)
      this.pendingCsv = { name: file.name, content: parsed }
      this.fileLabelTarget.textContent = file.name
      this.fileChipTarget.classList.remove("hidden")
      this.inputTarget.focus()
    }
    reader.readAsText(file)
    event.target.value = ""
  }

  removeFile() {
    this.pendingCsv = null
    this.fileChipTarget.classList.add("hidden")
    this.fileLabelTarget.textContent = ""
  }

  parseCSV(text, filename) {
    const lines = text.trim().split(/\r?\n/).filter(l => l.trim())
    if (!lines.length) return `(empty file: ${filename})`
    const MAX_ROWS  = 50
    const header    = lines[0]
    const dataRows  = lines.slice(1)
    const preview   = dataRows.slice(0, MAX_ROWS)
    const truncated = dataRows.length > MAX_ROWS
    let out = header + "\n" + preview.join("\n")
    if (truncated) out += `\n\n(Note: showing first ${MAX_ROWS} of ${dataRows.length} data rows)`
    return out
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  hideWelcome() {
    if (!this.hasWelcomeTarget || this.welcomeTarget.style.display === "none") return
    this.welcomeTarget.style.transition = "opacity 0.2s"
    this.welcomeTarget.style.opacity    = "0"
    setTimeout(() => { this.welcomeTarget.style.display = "none" }, 200)
  }

  setLoading(on) { this.submitTarget.disabled = on }

  scrollBottom() {
    requestAnimationFrame(() => {
      this.messagesTarget.scrollTo({ top: this.messagesTarget.scrollHeight, behavior: "smooth" })
    })
  }

  autoResize() {
    const ta = this.inputTarget
    ta.style.height = "auto"
    ta.style.height = Math.min(ta.scrollHeight, 140) + "px"
  }

  relativeTime(iso) {
    if (!iso) return ""
    const delta = (Date.now() - new Date(iso)) / 1000
    if (delta < 60)      return "Just now"
    if (delta < 3600)    return `${Math.floor(delta / 60)}m ago`
    if (delta < 86400)   return `${Math.floor(delta / 3600)}h ago`
    if (delta < 604800)  return `${Math.floor(delta / 86400)}d ago`
    return new Date(iso).toLocaleDateString()
  }

  esc(str) {
    return String(str)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
  }

  csrfToken() {
    return document.querySelector('meta[name="csrf-token"]')?.content || ""
  }
}
