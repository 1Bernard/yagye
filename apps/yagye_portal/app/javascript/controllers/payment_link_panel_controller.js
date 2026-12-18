import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  toggleSection(event) {
    const btn     = event.currentTarget
    const id      = btn.dataset.section
    const content = this.element.querySelector(`[data-content="${id}"]`)
    const chevron = btn.querySelector(`[data-chevron="${id}"]`)
    const summary = btn.querySelector(`[data-summary="${id}"]`)
    if (!content) return

    const opening = !content.classList.contains("pl-open")
    content.classList.toggle("pl-open", opening)
    if (chevron) chevron.classList.toggle("pl-open", opening)
    if (summary) summary.classList.toggle("opacity-0", opening)
  }

  enterEdit(event) {
    const id    = event.currentTarget.dataset.section
    const view  = this.element.querySelector(`[data-view="${id}"]`)
    const edit  = this.element.querySelector(`[data-edit="${id}"]`)
    if (view) view.hidden = true
    if (edit) {
      edit.hidden = false
      const first = edit.querySelector("input:not([type=hidden]), textarea, select")
      if (first) first.focus()
    }
  }

  cancelEdit(event) {
    const id   = event.currentTarget.dataset.section
    const view = this.element.querySelector(`[data-view="${id}"]`)
    const edit = this.element.querySelector(`[data-edit="${id}"]`)
    if (edit) edit.hidden = true
    if (view) view.hidden = false
  }
}
