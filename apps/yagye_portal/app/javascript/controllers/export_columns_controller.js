import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["checkbox", "counter", "toggleBtn"]

  updateCount() {
    const total = this.checkboxTargets.length
    const checked = this.checkboxTargets.filter(cb => cb.checked).length
    this.counterTarget.textContent = `${checked} selected`
    this.toggleBtnTarget.textContent = checked === total ? "Deselect all" : "Select all"
  }

  toggleAll() {
    const total = this.checkboxTargets.length
    const checked = this.checkboxTargets.filter(cb => cb.checked).length
    const selectAll = checked < total
    this.checkboxTargets.forEach(cb => { cb.checked = selectAll })
    this.updateCount()
  }
}
