import { Controller } from "@hotwired/stimulus"

// CSP-safe clipboard & file download actions for Merchant (.env) and
// Internal Staff (2FA recovery codes) welcome vaults.
export default class extends Controller {
  static values = {
    payload:     String,
    filename:    String,
    copiedLabel: String
  }

  copyPayload(event) {
    const btn = event.currentTarget
    this.#writeClipboard(this.payloadValue)
    this.#flash(btn, this.copiedLabelValue || "Copied", 1600)
  }

  downloadPayload(event) {
    const btn  = event.currentTarget
    const blob = new Blob([this.payloadValue], { type: "text/plain;charset=utf-8" })
    const url  = URL.createObjectURL(blob)
    const link = document.createElement("a")
    link.href     = url
    link.download = this.filenameValue || "yagye-credentials.txt"
    document.body.appendChild(link)
    link.click()
    link.remove()
    URL.revokeObjectURL(url)
    this.#flash(btn, "Downloaded", 1600)
  }

  copyCell(event) {
    const cell = event.currentTarget
    const code = cell.dataset.code || cell.textContent.trim()
    this.#writeClipboard(code)
    this.#flash(cell, "Copied", 1200)
  }

  #writeClipboard(text) {
    if (navigator.clipboard && window.isSecureContext) {
      navigator.clipboard.writeText(text).catch(() => this.#fallbackCopy(text))
      return
    }
    this.#fallbackCopy(text)
  }

  #fallbackCopy(text) {
    const ta = document.createElement("textarea")
    ta.value = text
    ta.style.cssText = "position:fixed;top:-9999px;left:-9999px;opacity:0"
    document.body.appendChild(ta)
    ta.focus()
    ta.select()
    try { document.execCommand("copy") } catch { /* ignore */ }
    ta.remove()
  }

  #flash(el, text, ms) {
    if (el.dataset.flashing === "1") return
    const original = el.textContent
    el.dataset.flashing = "1"
    el.classList.add("is-copied")
    el.textContent = text
    setTimeout(() => {
      el.classList.remove("is-copied")
      el.textContent = original
      delete el.dataset.flashing
    }, ms)
  }
}
