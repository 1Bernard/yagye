import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [
    "input", "previewSlide", "replaceSlide", "deleteSlide",
    "filename", "filesize", "submitBtn", "btnLabel", "pickRow", "pickBtn",
    "cardContent", "progressBar"
  ]

  static values = {
    intentUrl:  String,
    confirmUrl: String
  }

  pick() {
    this.inputTarget.click()
  }

  picked() {
    const file = this.inputTarget.files[0]
    if (file) this.#showPreview(file)
  }

  clear(event) {
    event.stopPropagation()
    this.inputTarget.value = ""
    delete this.previewSlideTarget.dataset.open
    this.previewSlideTarget.querySelector(".doc-upload-error")?.remove()
    if (this.hasPickRowTarget)    this.pickRowTarget.hidden = false
    if (this.hasPickBtnTarget)    this.pickBtnTarget.hidden = false
    if (this.hasCardContentTarget) this.cardContentTarget.hidden = false
    if (this.hasProgressBarTarget) this.progressBarTarget.hidden = true
  }

  // ── Uploaded card ─────────────────────────────────────────────────────────

  replace() {
    if (this.hasDeleteSlideTarget) delete this.deleteSlideTarget.dataset.open
    if (this.hasReplaceSlideTarget) this.replaceSlideTarget.dataset.open = ""
  }

  cancelReplace() {
    this.inputTarget.value = ""
    delete this.previewSlideTarget.dataset.open
    if (this.hasPickRowTarget) this.pickRowTarget.hidden = false
    if (this.hasReplaceSlideTarget) delete this.replaceSlideTarget.dataset.open
  }

  showDelete() {
    if (this.hasReplaceSlideTarget) delete this.replaceSlideTarget.dataset.open
    if (this.hasDeleteSlideTarget) this.deleteSlideTarget.dataset.open = ""
  }

  cancelDelete() {
    if (this.hasDeleteSlideTarget) delete this.deleteSlideTarget.dataset.open
  }

  // ── Drag & drop ───────────────────────────────────────────────────────────

  dragover(event) {
    event.preventDefault()
    event.stopPropagation()
    this.element.dataset.dragging = "true"
  }

  dragleave(event) {
    event.stopPropagation()
    if (!this.element.contains(event.relatedTarget)) {
      delete this.element.dataset.dragging
    }
  }

  drop(event) {
    event.preventDefault()
    event.stopPropagation()
    delete this.element.dataset.dragging

    const file = event.dataTransfer?.files[0]
    if (!file) return

    // Uploaded card: auto-enter replace mode
    if (this.hasReplaceSlideTarget && !this.replaceSlideTarget.dataset.open) {
      this.replace()
    }

    const dt = new DataTransfer()
    dt.items.add(file)
    this.inputTarget.files = dt.files
    this.#showPreview(file)
  }

  // ── Browser-direct S3 upload ──────────────────────────────────────────────

  async submitting(event) {
    event.preventDefault()

    const form = event.target
    const file = this.inputTarget.files[0]
    if (!file) return

    this.#setSubmitting(true)
    this.previewSlideTarget.querySelector(".doc-upload-error")?.remove()

    try {
      // 1. Magic bytes check (read first 12 bytes to cover PDF/JPEG/PNG/WebP)
      const header = await file.slice(0, 12).arrayBuffer()
      if (!this.#allowedMagic(new Uint8Array(header))) {
        this.#showError("Unsupported file type. Upload PDF, JPEG, PNG, or WebP.")
        return
      }

      const kind  = form.querySelector("[name=kind]")?.value
      const token = form.querySelector("[name=authenticity_token]")?.value

      // 2. Get presigned PUT URL from portal
      const intentResp = await fetch(this.intentUrlValue, {
        method:  "POST",
        headers: { "Content-Type": "application/json", "X-CSRF-Token": token },
        body:    JSON.stringify({ kind, filename: file.name, content_type: file.type, size_bytes: file.size })
      })

      if (!intentResp.ok) {
        const data = await intentResp.json().catch(() => ({}))
        this.#showError(data.error || "Could not start upload. Please try again.")
        return
      }

      const { presigned_url, document_id } = await intentResp.json()

      // 3. Read file, compute SHA-256, PUT directly to S3
      const buffer  = await file.arrayBuffer()
      const hashBuf = await crypto.subtle.digest("SHA-256", buffer)
      const checksum = Array.from(new Uint8Array(hashBuf))
                            .map(b => b.toString(16).padStart(2, "0")).join("")

      const s3Resp = await fetch(presigned_url, {
        method:  "PUT",
        headers: { "Content-Type": file.type },
        body:    buffer
      })

      if (!s3Resp.ok) {
        this.#showError("Storage upload failed. Please try again.")
        return
      }

      // 4. Confirm with portal (Core marks document as uploaded)
      const confirmResp = await fetch(this.confirmUrlValue, {
        method:  "POST",
        headers: { "Content-Type": "application/json", "X-CSRF-Token": token },
        body:    JSON.stringify({ document_id, checksum })
      })

      if (!confirmResp.ok) {
        const data = await confirmResp.json().catch(() => ({}))
        this.#showError(data.error || "Upload saved but could not confirm. Please refresh.")
        return
      }

      // 5. Reload to show updated document state
      window.location.reload()

    } catch {
      this.#showError("Upload failed. Please try again.")
      this.#setSubmitting(false)
    }
  }

  // ── Private ───────────────────────────────────────────────────────────────

  #showPreview(file) {
    if (this.hasFilenameTarget)   this.filenameTarget.textContent = file.name
    if (this.hasFilesizeTarget)   this.filesizeTarget.textContent = this.#formatSize(file.size)
    if (this.hasPickRowTarget)    this.pickRowTarget.hidden = true
    if (this.hasPickBtnTarget)    this.pickBtnTarget.hidden = true
    if (this.hasCardContentTarget) this.cardContentTarget.hidden = true
    this.previewSlideTarget.dataset.open = ""
  }

  #setSubmitting(on) {
    if (this.hasSubmitBtnTarget)   this.submitBtnTarget.disabled = on
    if (this.hasBtnLabelTarget)    this.btnLabelTarget.textContent = on ? "Uploading…" : "Upload"
    if (this.hasProgressBarTarget) this.progressBarTarget.hidden = !on
  }

  #showError(msg) {
    this.#setSubmitting(false)
    let err = this.previewSlideTarget.querySelector(".doc-upload-error")
    if (!err) {
      err = document.createElement("p")
      err.className = "doc-upload-error text-[11px] text-red-600 px-4 pb-2"
      // Insert before the progress bar so it shows between the file row and the stripe
      this.progressBarTarget.parentNode.insertBefore(err, this.progressBarTarget)
    }
    err.textContent = msg
  }

  #allowedMagic(bytes) {
    // PDF: %PDF
    if (bytes[0] === 0x25 && bytes[1] === 0x50 && bytes[2] === 0x44 && bytes[3] === 0x46) return true
    // JPEG: FF D8 FF
    if (bytes[0] === 0xFF && bytes[1] === 0xD8 && bytes[2] === 0xFF) return true
    // PNG: 89 50 4E 47 0D 0A 1A 0A
    if (bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4E && bytes[3] === 0x47) return true
    // WebP: RIFF .... WEBP (bytes 0–3 and 8–11)
    if (bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
        bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50) return true
    return false
  }

  #formatSize(bytes) {
    if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(0)} KB`
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`
  }
}
