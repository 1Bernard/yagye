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
    if (this.hasCopyBtnTarget) this.copyBtnTarget.classList.add("is-copied")
    this.copyLabelTarget.textContent = "Copied"
    setTimeout(() => {
      if (this.hasCopyBtnTarget) this.copyBtnTarget.classList.remove("is-copied")
      this.copyLabelTarget.textContent = "Copy"
    }, 1600)
  }

  // Yagye keys have the prefix `<kind>_<mode>_` (e.g. `ysk_test_`, `ysk_live_`).
  // Only expose the first 2 segments so base64url tokens are never leaked.
  #masked() {
    const v = this.valueValue
    if (!v) return ""
    const parts  = v.split("_")
    const prefix = parts.length >= 2 ? `${parts.slice(0, 2).join("_")}_` : `${v.slice(0, 4)}_`
    const suffix = v.slice(-4)
    return `${prefix}${"•".repeat(24)}${suffix}`
  }
}
