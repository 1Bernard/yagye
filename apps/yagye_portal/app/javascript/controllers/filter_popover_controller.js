import { Controller } from "@hotwired/stimulus"

const HIDDEN = ["opacity-0", "translate-y-1", "scale-[0.98]", "pointer-events-none"]
const SHOWN  = ["opacity-100", "translate-y-0", "scale-100",   "pointer-events-auto"]

export default class extends Controller {
  static targets = ["panel", "attributeList", "valuePanel", "advancedPanel", "savePanel",
                    "searchInput", "attributeItem", "dateOpSection"]

  connect() {
    this._onDocClick    = this._onDocClick.bind(this)
    this._onDocKeydown  = this._onDocKeydown.bind(this)
    this._onOtherOpened = this._onOtherOpened.bind(this)
    document.addEventListener("click",           this._onDocClick)
    document.addEventListener("keydown",         this._onDocKeydown)
    document.addEventListener("dropdown:opened", this._onOtherOpened)
  }

  disconnect() {
    document.removeEventListener("click",           this._onDocClick)
    document.removeEventListener("keydown",         this._onDocKeydown)
    document.removeEventListener("dropdown:opened", this._onOtherOpened)
  }

  toggle(event) {
    event.stopPropagation()
    if (this.isOpen) {
      this.close()
    } else {
      this._trigger = event.currentTarget
      this.open()
    }
  }

  open() {
    const trigger = this._trigger || this.element
    const rect    = trigger.getBoundingClientRect()
    const panel   = this.panelTarget

    panel.style.top   = (rect.bottom + 6) + "px"
    panel.style.right = (window.innerWidth - rect.right) + "px"

    panel.classList.remove(...HIDDEN)
    panel.classList.add(...SHOWN)

    this._showPanel("attribute")
    document.dispatchEvent(new CustomEvent("dropdown:opened", { detail: { source: this.element } }))
  }

  close() {
    const panel = this.panelTarget
    panel.classList.remove(...SHOWN)
    panel.classList.add(...HIDDEN)
  }

  get isOpen() {
    return this.panelTarget.classList.contains("opacity-100")
  }

  selectAttribute(event) {
    const btn  = event.currentTarget
    const attr = btn.dataset.attribute
    if (attr === "advanced") {
      this._showPanel("advanced")
    } else if (attr === "save") {
      this._showPanel("save")
    } else {
      this._showPanel("value", attr)
    }
  }

  changeDateOp(event) {
    const op = event.target.value
    this.dateOpSectionTargets.forEach(el => {
      const isActive = el.dataset.forOp === op
      el.classList.toggle("hidden", !isActive)
      el.querySelectorAll("input, select").forEach(input => { input.disabled = !isActive })
    })
  }

  back() {
    this._showPanel("attribute")
    if (this.hasSearchInputTarget) {
      this.searchInputTarget.value = ""
      this._filterAttributes("")
    }
  }

  searchAttributes(event) {
    this._filterAttributes(event.target.value.toLowerCase())
  }

  // ── Private ────────────────────────────────────────────────────────────────

  _showPanel(which, attr = null) {
    if (this.hasAttributeListTarget)  this.attributeListTarget.classList.add("hidden")
    this.valuePanelTargets.forEach(el => el.classList.add("hidden"))
    if (this.hasAdvancedPanelTarget)  this.advancedPanelTarget.classList.add("hidden")
    if (this.hasSavePanelTarget)      this.savePanelTarget.classList.add("hidden")

    if (which === "attribute") {
      this.attributeListTarget.classList.remove("hidden")
    } else if (which === "value") {
      const panel = this.valuePanelTargets.find(el => el.dataset.attr === attr)
      if (panel) panel.classList.remove("hidden")
    } else if (which === "advanced") {
      if (this.hasAdvancedPanelTarget) this.advancedPanelTarget.classList.remove("hidden")
    } else if (which === "save") {
      if (this.hasSavePanelTarget) this.savePanelTarget.classList.remove("hidden")
    }
  }

  _filterAttributes(query) {
    this.attributeItemTargets.forEach(item => {
      item.classList.toggle("hidden", !item.textContent.toLowerCase().includes(query))
    })
  }

  _onOtherOpened(event) {
    if (event.detail.source !== this.element) this.close()
  }

  _onDocClick(event) {
    if (!this.element.contains(event.target)) this.close()
  }

  _onDocKeydown(event) {
    if (event.key === "Escape") this.close()
  }
}
