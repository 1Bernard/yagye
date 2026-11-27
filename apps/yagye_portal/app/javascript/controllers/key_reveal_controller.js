import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["display", "revealBtn", "copyBtn", "copyLabel"]
  static values  = { value: String }

  #revealed = false

  toggle() {
    this.#revealed = !this.#revealed
    this.displayTarget.textContent = this.#revealed
      ? this.valueValue
      : this.#masked()
    this.revealBtnTarget.textContent = this.#revealed ? "Hide" : "Reveal"
  }

  async copy() {
    const text = this.valueValue
    try {
      await navigator.clipboard.writeText(text)
    } catch {
      const range = document.createRange()
      range.selectNodeContents(this.displayTarget)
      window.getSelection()?.removeAllRanges()
      window.getSelection()?.addRange(range)
    }
    this.copyLabelTarget.textContent = "Copied!"
    setTimeout(() => { this.copyLabelTarget.textContent = "Copy" }, 2000)
  }

  #masked() {
    const v = this.valueValue
    if (!v) return ""
    const parts  = v.split("_")
    const prefix = parts.slice(0, 3).join("_") + "_"
    const suffix = v.slice(-4)
    return `${prefix}${"•".repeat(24)}${suffix}`
  }
}
