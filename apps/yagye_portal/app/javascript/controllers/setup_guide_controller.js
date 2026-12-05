import { Controller } from "@hotwired/stimulus"

const LS_KEY     = "yagye_setup_guide_state"
const LS_VERSION = 2  // bump when semantics change to reset stale state
const LS_DEFAULT = { v: LS_VERSION, dismissed: false, minimized: false, sections: { integration: true, test: false } }

export default class extends Controller {
  static targets = [
    "panel", "pill", "body",
    "sectionIntegration", "sectionTest",
    "chevronIntegration", "chevronTest"
  ]
  static values  = { completed: Boolean, kybDone: Boolean }

  connect() {
    const state = this.#loadState()
    if (state.dismissed) { this.element.hidden = true; return }
    if (state.minimized)  { this.#showPill(); return }
    this.#applySection("integration", state.sections?.integration ?? true)
    this.#applySection("test",        state.sections?.test        ?? false)
  }

  minimize() {
    this.#saveState({ minimized: true })
    this.#showPill()
  }

  expand() {
    this.#saveState({ minimized: false })
    this.#showPanel()
  }

  dismiss() {
    this.minimize()
  }

  permanentlyDismiss() {
    this.#saveState({ dismissed: true })
    this.element.hidden = true
  }

  toggleSection(event) {
    const key  = event.currentTarget.dataset.sectionKey
    const body = this.#sectionTarget(key)
    if (!body) return
    const open = body.style.display !== "none"
    this.#applySection(key, !open)
    const state = this.#loadState()
    state.sections ||= {}
    state.sections[key] = !open
    this.#saveState(state)
  }

  // ── private ──────────────────────────────────────────────────────────────

  #sectionTarget(key) {
    // "integration" → sectionIntegrationTarget, "test" → sectionTestTarget
    const pascal = key.charAt(0).toUpperCase() + key.slice(1)
    return this[`section${pascal}Target`]
  }

  #chevronTarget(key) {
    const pascal = key.charAt(0).toUpperCase() + key.slice(1)
    return this[`chevron${pascal}Target`]
  }

  #showPill() {
    this.panelTarget.style.display = "none"
    this.pillTarget.style.display  = "flex"
  }

  #showPanel() {
    this.pillTarget.style.display  = "none"
    this.panelTarget.style.display = "block"
  }

  #applySection(key, open) {
    const body    = this.#sectionTarget(key)
    const chevron = this.#chevronTarget(key)
    if (!body) return
    body.style.display = open ? "block" : "none"
    if (chevron) chevron.style.transform = open ? "rotate(0deg)" : "rotate(-90deg)"
  }

  #loadState() {
    try {
      const stored = JSON.parse(localStorage.getItem(LS_KEY))
      // Reset stale state from an older version (e.g. pre-v2 where X permanently dismissed).
      if (!stored || stored.v !== LS_VERSION) return { ...LS_DEFAULT }
      return stored
    } catch { return { ...LS_DEFAULT } }
  }

  #saveState(patch) {
    try {
      const current = this.#loadState()
      localStorage.setItem(LS_KEY, JSON.stringify({ ...current, ...patch, v: LS_VERSION }))
    } catch { /* storage blocked in private mode */ }
  }
}
