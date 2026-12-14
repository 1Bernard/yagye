import { Controller } from "@hotwired/stimulus"

const HIDDEN_DOWN = ["opacity-0", "-translate-y-1", "scale-[0.98]", "pointer-events-none"]
const HIDDEN_UP   = ["opacity-0",  "translate-y-1", "scale-[0.98]", "pointer-events-none"]
const SHOWN       = ["opacity-100", "translate-y-0", "scale-100",   "pointer-events-auto"]

export default class extends Controller {
  static targets = ["menu"]

  connect() {
    this._direction     = 'down'
    this._onDocClick    = this._onDocClick.bind(this)
    this._onDocKeydown  = this._onDocKeydown.bind(this)
    this._onOtherOpened = this._onOtherOpened.bind(this)
    document.addEventListener("click",            this._onDocClick)
    document.addEventListener("keydown",          this._onDocKeydown)
    document.addEventListener("dropdown:opened",  this._onOtherOpened)
  }

  disconnect() {
    document.removeEventListener("click",           this._onDocClick)
    document.removeEventListener("keydown",         this._onDocKeydown)
    document.removeEventListener("dropdown:opened", this._onOtherOpened)
  }

  toggle(event) {
    event.stopPropagation()
    this.isOpen ? this.close() : this.open()
  }

  open() {
    const rect = this.element.getBoundingClientRect()
    const menu = this.menuTarget

    // Escape any overflow:hidden ancestor via viewport-relative positioning.
    // Open upward when there isn't enough room below the trigger.
    menu.style.position  = 'fixed'
    menu.style.left      = 'auto'
    menu.style.right     = (window.innerWidth - rect.right) + 'px'

    if (window.innerHeight - rect.bottom < 180) {
      this._direction    = 'up'
      menu.style.top     = 'auto'
      menu.style.bottom  = (window.innerHeight - rect.top + 4) + 'px'
      menu.classList.remove(...HIDDEN_UP)
    } else {
      this._direction    = 'down'
      menu.style.top     = (rect.bottom + 4) + 'px'
      menu.style.bottom  = 'auto'
      menu.classList.remove(...HIDDEN_DOWN)
    }

    document.dispatchEvent(new CustomEvent("dropdown:opened", { detail: { source: this.element } }))
    menu.classList.add(...SHOWN)
  }

  close() {
    const menu    = this.menuTarget
    const hidden  = this._direction === 'up' ? HIDDEN_UP : HIDDEN_DOWN
    menu.classList.remove(...SHOWN)
    menu.classList.add(...hidden)
    menu.style.position = ''
    menu.style.top      = ''
    menu.style.bottom   = ''
    menu.style.right    = ''
    menu.style.left     = ''
  }

  get isOpen() {
    return this.menuTarget.classList.contains("opacity-100")
  }

  _onOtherOpened(event) {
    if (event.detail.source !== this.element) this.close()
  }

  _onDocClick(event) {
    if (!this.element.contains(event.target)) { this.close(); return }
    if (this.hasMenuTarget && event.target.closest("a") && this.menuTarget.contains(event.target)) {
      this.close()
    }
  }

  _onDocKeydown(event) {
    if (event.key === "Escape") this.close()
  }
}
