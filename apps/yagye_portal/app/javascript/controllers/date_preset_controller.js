import { Controller } from "@hotwired/stimulus"

const DAY_NAMES   = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
const MONTH_NAMES = [
  "January", "February", "March", "April", "May", "June",
  "July", "August", "September", "October", "November", "December"
]

export default class extends Controller {
  static targets = [
    "preset", "from", "to",
    "calendar", "monthLabel", "rangeDisplay",
    "panel", "trigger", "triggerLabel"
  ]

  connect() {
    this.startDate  = this._parse(this.hasFromTarget ? this.fromTarget.value : "")
    this.endDate    = this._parse(this.hasToTarget   ? this.toTarget.value   : "")
    this._selecting = false

    const ref = this.endDate || this.startDate || new Date()
    this.displayYear  = ref.getFullYear()
    this.displayMonth = ref.getMonth()

    this._render()
    this._syncActivePreset()
    this._renderTriggerLabel()

    this._onOutside = this._outsideClick.bind(this)
    document.addEventListener("click", this._onOutside, true)
  }

  disconnect() {
    document.removeEventListener("click", this._onOutside, true)
  }

  // ── Popover open / close ────────────────────────────────────────────────

  toggle(event) {
    event.stopPropagation()
    if (!this.hasPanelTarget) return
    this.panelTarget.classList.contains("hidden") ? this._openPanel() : this._closePanel()
  }

  _openPanel() {
    if (!this.hasPanelTarget || !this.hasTriggerTarget) return
    const panel   = this.panelTarget
    const rect    = this.triggerTarget.getBoundingClientRect()
    const vw      = window.innerWidth

    panel.style.top  = `${rect.bottom + 6}px`
    panel.style.left = `${rect.left}px`
    panel.classList.remove("hidden")

    // Nudge left if the panel clips the right edge
    const pr = panel.getBoundingClientRect()
    if (pr.right > vw - 12) {
      panel.style.left = `${Math.max(12, vw - pr.width - 12)}px`
    }
  }

  _closePanel() {
    if (this.hasPanelTarget) this.panelTarget.classList.add("hidden")
  }

  _outsideClick(event) {
    if (!this.hasPanelTarget) return
    if (this.panelTarget.classList.contains("hidden")) return
    if (this.element.contains(event.target) || this.panelTarget.contains(event.target)) return
    this._closePanel()
  }

  // ── Preset selection ────────────────────────────────────────────────────

  selectPreset(event) {
    const key = event.currentTarget.dataset.preset
    const { from, to } = this._calculateRange(key)

    this.startDate  = from ? this._parse(from) : null
    this.endDate    = to   ? this._parse(to)   : null
    this._selecting = false

    this._writeInputs()
    this._updateActiveStyles(event.currentTarget)
    this._render()
    this._renderTriggerLabel()
  }

  // ── Calendar navigation ─────────────────────────────────────────────────

  prevMonth() {
    if (this.displayMonth === 0) { this.displayMonth = 11; this.displayYear-- }
    else { this.displayMonth-- }
    this._renderMonthLabel()
    this._renderCalendar()
  }

  nextMonth() {
    if (this.displayMonth === 11) { this.displayMonth = 0; this.displayYear++ }
    else { this.displayMonth++ }
    this._renderMonthLabel()
    this._renderCalendar()
  }

  // ── Day click (range selection) ─────────────────────────────────────────

  clickDay(event) {
    const date = this._parse(event.currentTarget.dataset.date)
    if (!date) return

    // "needsEnd": either we're mid-selection (after first click), or we have a
    // start date from the URL but no end date yet (the user just needs one click
    // to complete the range instead of two).
    const needsEnd = this._selecting || (this.startDate && !this.endDate)

    if (needsEnd && this.startDate) {
      if (date < this.startDate) {
        this.endDate   = this.startDate
        this.startDate = date
      } else {
        this.endDate = date
      }
      this._selecting = false
      this._syncActivePreset()
      this._writeInputs()
      this._renderCalendar()
      this._renderRangeDisplay()
      this._renderTriggerLabel()
      this.applyDates()
    } else {
      this.startDate  = date
      this.endDate    = null
      this._selecting = true
      this._writeInputs()
      this._renderCalendar()
      this._renderRangeDisplay()
      this._renderTriggerLabel()
    }
  }

  // ── Hover hint ──────────────────────────────────────────────────────────

  hoverDay(event) {
    if (!(this._selecting || (this.startDate && !this.endDate))) return
    if (!this.startDate) return
    this._hoverDate = this._parse(event.currentTarget.dataset.date)
    this._renderCalendar()
  }

  leaveCalendar() {
    if (!(this._selecting || (this.startDate && !this.endDate))) return
    this._hoverDate = null
    this._renderCalendar()
  }

  // ── Popover footer ──────────────────────────────────────────────────────

  applyDates() {
    this._closePanel()
    this._submitForm()
  }

  clearDates() {
    this.startDate  = null
    this.endDate    = null
    this._selecting = false
    this._writeInputs()
    this._updateActiveStyles(null)
    this._render()
    this._renderTriggerLabel()
    this._closePanel()
    this._submitForm()
  }

  // ── Private: render ─────────────────────────────────────────────────────

  _render() {
    this._renderMonthLabel()
    this._renderCalendar()
    this._renderRangeDisplay()
  }

  _renderMonthLabel() {
    if (!this.hasMonthLabelTarget) return
    this.monthLabelTarget.textContent = `${MONTH_NAMES[this.displayMonth]} ${this.displayYear}`
  }

  _renderCalendar() {
    if (!this.hasCalendarTarget) return

    const year      = this.displayYear
    const month     = this.displayMonth
    const today     = this._fmt(new Date())
    const firstDow  = new Date(year, month, 1).getDay()
    const offset    = firstDow === 0 ? 6 : firstDow - 1
    const daysCount = new Date(year, month + 1, 0).getDate()

    const pending  = this._selecting || (this.startDate && !this.endDate)
    const hoverEnd = pending && this._hoverDate && this._hoverDate >= this.startDate
      ? this._hoverDate : null
    const rangeEnd = this.endDate || hoverEnd

    let html = `<div class="grid grid-cols-7">`

    DAY_NAMES.forEach(d => {
      html += `<div class="text-center text-[10px] font-medium text-gray-400 pb-1.5">${d}</div>`
    })

    for (let i = 0; i < offset; i++) html += `<div></div>`

    for (let day = 1; day <= daysCount; day++) {
      const dateStr  = `${year}-${String(month + 1).padStart(2, "0")}-${String(day).padStart(2, "0")}`
      const date     = new Date(year, month, day)
      const isStart  = this.startDate && this._fmt(this.startDate) === dateStr
      const isEnd    = rangeEnd       && this._fmt(rangeEnd)       === dateStr
      const isSame   = isStart && isEnd
      const inRange  = !isSame && this.startDate && rangeEnd && date > this.startDate && date < rangeEnd
      const isToday  = today === dateStr

      let stripClass = "absolute inset-y-0.5 bg-indigo-50 "
      let showStrip  = true
      if (isSame || (!isStart && !isEnd && !inRange)) {
        showStrip = false
      } else if (isStart) {
        stripClass += "left-1/2 right-0"
      } else if (isEnd) {
        stripClass += "left-0 right-1/2"
      } else {
        stripClass += "inset-x-0"
      }

      let dotClass = "relative w-7 h-7 flex items-center justify-center mx-auto text-[12px] rounded-full z-10 "
      if (isStart || isEnd) {
        dotClass += "bg-indigo-600 text-white font-semibold"
      } else if (inRange) {
        dotClass += "text-indigo-700"
      } else if (isToday) {
        dotClass += "text-indigo-600 font-semibold"
      } else {
        dotClass += "text-gray-600 hover:bg-gray-100"
      }

      const strip = showStrip ? `<span class="${stripClass}" aria-hidden="true"></span>` : ""

      html += `<div class="relative py-0.5 cursor-pointer" ` +
        `data-date="${dateStr}" ` +
        `data-action="click->date-preset#clickDay mouseenter->date-preset#hoverDay">` +
        strip +
        `<span class="${dotClass}">${day}</span>` +
        `</div>`
    }

    html += `</div>`
    this.calendarTarget.innerHTML = html
    this.calendarTarget.dataset.action = "mouseleave->date-preset#leaveCalendar"
  }

  _renderRangeDisplay() {
    if (!this.hasRangeDisplayTarget) return
    this.rangeDisplayTarget.textContent = this._formatRange()
  }

  _renderTriggerLabel() {
    if (!this.hasTriggerLabelTarget) return
    const defaultLabel = this.hasTriggerTarget
      ? (this.triggerTarget.dataset.defaultLabel || null)
      : null
    const label = this._formatRange(true)
    this.triggerLabelTarget.textContent =
      (label === "All time" && defaultLabel) ? defaultLabel : label
  }

  _formatRange(compact = false) {
    if (!this.startDate) return "All time"

    const full    = { day: "numeric", month: "short", year: "numeric" }
    const short   = { day: "numeric", month: "short" }
    const opts    = compact ? short : full
    const fmt     = d => d.toLocaleDateString("en-GB", opts)

    if (!this.endDate) return `From ${fmt(this.startDate)}`
    if (this._fmt(this.startDate) === this._fmt(this.endDate)) return fmt(this.startDate)
    return `${fmt(this.startDate)} – ${fmt(this.endDate)}`
  }

  // ── Private: state sync ─────────────────────────────────────────────────

  _syncActivePreset() {
    const fromVal = this.startDate ? this._fmt(this.startDate) : ""
    const toVal   = this.endDate   ? this._fmt(this.endDate)   : ""
    let matched   = null

    this.presetTargets.forEach(btn => {
      const { from, to } = this._calculateRange(btn.dataset.preset)
      if (from === fromVal && to === toVal) matched = btn
    })

    this._updateActiveStyles(matched)
  }

  _updateActiveStyles(activeBtn) {
    this.presetTargets.forEach(btn => {
      const on = btn === activeBtn
      btn.classList.toggle("text-indigo-600", on)
      btn.classList.toggle("bg-indigo-50",    on)
      btn.classList.toggle("font-semibold",   on)
      btn.classList.toggle("text-gray-500",   !on)
      btn.classList.toggle("font-medium",     !on)
    })
  }

  _writeInputs() {
    if (this.hasFromTarget) this.fromTarget.value = this.startDate ? this._fmt(this.startDate) : ""
    if (this.hasToTarget)   this.toTarget.value   = this.endDate   ? this._fmt(this.endDate)   : ""
  }

  // ── Private: form submission ────────────────────────────────────────────

  _submitForm() {
    const form = this.element.closest("form")
    if (!form) return

    // POST / PATCH forms: use requestSubmit() so Rails CSRF + validation run.
    if ((form.method || "get").toLowerCase() !== "get") {
      form.requestSubmit()
      return
    }

    // GET forms: build the URL from the form elements explicitly and navigate.
    // requestSubmit() on a GET form can be intercepted by a nearby Turbo Frame
    // and silently no-op instead of doing a top-level navigation.
    const params = new URLSearchParams()
    for (const el of form.elements) {
      if (el.name && !el.disabled && el.type !== "submit" && el.type !== "reset" && el.type !== "button") {
        params.append(el.name, el.value)
      }
    }
    const base = form.action.split("?")[0]
    const url  = `${base}?${params.toString()}`
    window.Turbo ? window.Turbo.visit(url) : window.location.assign(url)
  }

  // ── Private: date helpers ───────────────────────────────────────────────

  _parse(str) {
    if (!str) return null
    const [y, m, d] = str.split("-").map(Number)
    return new Date(y, m - 1, d)
  }

  _fmt(d) {
    if (!d) return ""
    return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`
  }

  _calculateRange(preset) {
    const now      = new Date()
    const todayStr = this._fmt(now)

    switch (preset) {
      case "today":
        return { from: todayStr, to: todayStr }
      case "7d": {
        const s = new Date(now); s.setDate(s.getDate() - 6)
        return { from: this._fmt(s), to: todayStr }
      }
      case "4w": {
        const s = new Date(now); s.setDate(s.getDate() - 27)
        return { from: this._fmt(s), to: todayStr }
      }
      case "month_to_date": {
        const s = new Date(now.getFullYear(), now.getMonth(), 1)
        return { from: this._fmt(s), to: todayStr }
      }
      case "quarter_to_date": {
        const q = Math.floor(now.getMonth() / 3)
        const s = new Date(now.getFullYear(), q * 3, 1)
        return { from: this._fmt(s), to: todayStr }
      }
      case "all_time":
        return { from: "", to: "" }
      default:
        return { from: "", to: "" }
    }
  }
}
