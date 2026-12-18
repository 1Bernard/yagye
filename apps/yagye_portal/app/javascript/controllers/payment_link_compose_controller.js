import { Controller } from "@hotwired/stimulus"

const SYM = { GHS: "GH₵", USD: "$", NGN: "₦", KES: "KSh", XOF: "CFA" }
const s = c => SYM[c] || c

export default class extends Controller {
  static targets = [
    "amountRow",          // editor: amount input row (hidden for open-amount kind)
    "maxUsesRow",         // editor: max-uses row (hidden when single-use)
    "escrowToggle",       // editor: escrow enabled checkbox
    "escrowDetails",      // editor: escrow config fields
    "pvDescription",      // preview: product description
    "pvAmountLabel",      // preview: totals row amount value
    "pvAmount",           // preview: amount hero value or "You choose"
    "pvPayButton",        // preview: CTA button text
    "pvCustomerSection",  // preview: wraps all collect fields
    "pvEscrowBadge",      // preview: trust hold badge
    "pvFeeRow",           // preview: processing fee row
    "brandHex",           // editor: hex text input paired with the colour picker
    "editorPanel",        // the floating editor card
    "panelTrigger",       // reopen button shown when panel is collapsed
    // Accordion section summaries
    "collectSummary",
    "usageSummary",
    "feeSummary",
    "escrowSummary",
    "brandSummary",
  ]

  connect() {
    if (this.element.querySelector('[name="currency"]')) {
      this.syncPreview()
      this.#updateUsageSummary()
      this.#updateBrandSummary()
    }
  }

  // ── Accordion ─────────────────────────────────────────────────────────────

  toggleSection(event) {
    const id      = event.currentTarget.dataset.plSection
    const grid    = this.element.querySelector(`[data-pl-content="${id}"]`)
    const chevron = this.element.querySelector(`[data-pl-chevron="${id}"]`)
    const summary = this.element.querySelector(`[data-pl-summary="${id}"]`)
    if (!grid) return

    const isOpen = grid.classList.contains("pl-open")
    if (isOpen) {
      grid.classList.remove("pl-open")
      chevron?.classList.remove("pl-open")
      summary?.classList.remove("pl-hidden")
    } else {
      grid.classList.add("pl-open")
      chevron?.classList.add("pl-open")
      summary?.classList.add("pl-hidden")
    }
  }

  // ── Summary updaters ──────────────────────────────────────────────────────

  #updateCollectSummary() {
    if (!this.hasCollectSummaryTarget) return
    const labels = []
    if (this.element.querySelector('[name="collect_email"]')?.checked) labels.push("Email")
    if (this.element.querySelector('[name="collect_phone"]')?.checked) labels.push("Phone")
    if (this.element.querySelector('[name="collect_name"]')?.checked)  labels.push("Name")
    this.collectSummaryTarget.textContent = labels.length ? labels.join(" · ") : "None"
  }

  #updateUsageSummary() {
    if (!this.hasUsageSummaryTarget) return
    const reusable  = this.element.querySelector('[name="reusable"]')?.checked ?? true
    const maxUses   = this.element.querySelector('[name="max_uses"]')?.value?.trim()
    const expiresAt = this.element.querySelector('[name="expires_at"]')?.value?.trim()

    const usagePart  = reusable ? (maxUses ? `Max ${maxUses}` : "Unlimited") : "Single-use"
    const expiryPart = expiresAt ? expiresAt.split(" ")[0] : "No expiry"
    this.usageSummaryTarget.textContent = `${usagePart} · ${expiryPart}`
  }

  #updateFeeSummary(value) {
    if (!this.hasFeeSummaryTarget) return
    this.feeSummaryTarget.textContent = value === "customer" ? "Customer pays" : "Merchant absorbs"
  }

  #updateEscrowSummary(enabled) {
    if (!this.hasEscrowSummaryTarget) return
    this.escrowSummaryTarget.textContent = enabled ? "Enabled" : "Off"
  }

  #updateBrandSummary() {
    if (!this.hasBrandSummaryTarget) return
    const hex = this.element.querySelector('[name="checkout_config[brand_colour]"]')?.value || "#3D47F5"
    this.brandSummaryTarget.textContent = hex.toUpperCase()
  }

  // ── Core sync ─────────────────────────────────────────────────────────────

  syncPreview() {
    const currency  = this.#val("currency") || "GHS"
    const kind      = this.element.querySelector('[name="kind"]:checked')?.value || "fixed_amount"
    const amount    = parseFloat(this.#val("amount")) || 0
    const discount  = Math.max(parseFloat(this.#val("discount_amount")) || 0, 0)
    const netAmount = Math.max(amount - discount, 0)
    const fixed     = kind === "fixed_amount"

    if (this.hasAmountRowTarget) this.amountRowTarget.hidden = !fixed

    if (this.hasPvDescriptionTarget) {
      const desc = this.#val("description")
      this.pvDescriptionTarget.textContent   = desc || "Your product"
      this.pvDescriptionTarget.style.opacity = desc ? "1" : "0.35"
    }

    const display = fixed && netAmount > 0 ? `${s(currency)} ${netAmount.toFixed(2)}` : "You choose"
    if (this.hasPvAmountLabelTarget) this.pvAmountLabelTarget.textContent = display
    if (this.hasPvAmountTarget)      this.pvAmountTarget.textContent = display

    if (this.hasPvPayButtonTarget) {
      const custom = this.pvPayButtonTarget.dataset.customLabel
      if (!custom) {
        this.pvPayButtonTarget.textContent = fixed && netAmount > 0
          ? `Pay ${s(currency)} ${netAmount.toFixed(2)}`
          : "Pay now"
      }
    }

    const methodBoxes = [...this.element.querySelectorAll('[name="allowed_methods[]"]')]
    if (methodBoxes.length > 0) {
      this.element.querySelectorAll("[data-pl-method]").forEach(el => {
        const checked = this.element
          .querySelector(`[name="allowed_methods[]"][value="${el.dataset.plMethod}"]`)?.checked
        el.hidden = !checked
      })
      const visibleMethods = [...this.element.querySelectorAll("[data-pl-method]:not([hidden])")]
      visibleMethods.forEach((el, idx) => {
        const sep = el.querySelector(".pv-method-sep")
        if (sep) sep.hidden = idx === 0
      })
    }

    // Editor: max-uses row
    if (this.hasMaxUsesRowTarget)
      this.maxUsesRowTarget.hidden = !this.element.querySelector('[name="reusable"]')?.checked
  }

  // Collect checkboxes changed
  syncCollect() {
    // Keep preview in sync
    const collectBoxes = [...this.element.querySelectorAll('[name^="collect_"]')]
    if (collectBoxes.length > 0) {
      let anyCollect = false
      this.element.querySelectorAll("[data-pl-collect]").forEach(el => {
        const checked = this.element.querySelector(`[name="${el.dataset.plCollect}"]`)?.checked
        el.hidden = !checked
        if (checked) anyCollect = true
      })
      if (this.hasPvCustomerSectionTarget) this.pvCustomerSectionTarget.hidden = !anyCollect
    }
    this.#updateCollectSummary()
  }

  // Usage fields changed
  syncUsage() {
    // Editor: max-uses row visibility
    if (this.hasMaxUsesRowTarget)
      this.maxUsesRowTarget.hidden = !this.element.querySelector('[name="reusable"]')?.checked
    this.#updateUsageSummary()
  }

  // Fee bearer changed
  syncFee(event) {
    const isCustomer = event.currentTarget.value === "customer"
    if (this.hasPvFeeRowTarget) this.pvFeeRowTarget.hidden = !isCustomer
    this.#updateFeeSummary(event.currentTarget.value)
  }

  // Escrow toggle changed
  syncEscrow() {
    const enabled = this.hasEscrowToggleTarget && this.escrowToggleTarget.checked
    if (this.hasEscrowDetailsTarget) this.escrowDetailsTarget.hidden = !enabled
    if (this.hasPvEscrowBadgeTarget) this.pvEscrowBadgeTarget.hidden = !enabled
    this.#updateEscrowSummary(enabled)
  }

  syncBrand() {
    const color = this.element.querySelector('[name="checkout_config[brand_colour]"]')?.value
    const name  = this.element.querySelector('[name="checkout_config[display_name]"]')?.value?.trim()
    if (this.hasBrandHexTarget) this.brandHexTarget.value = color || ""

    if (color) {
      this.element.querySelectorAll("[data-brand-color]").forEach(el => {
        el.style.setProperty("--preview-brand", color)
      })
      this.element.querySelectorAll("[data-pv-brand-bg]").forEach(el => { el.style.background = color })
      this.element.querySelectorAll("[data-pv-brand-border]").forEach(el => { el.style.borderColor = color })
      this.element.querySelectorAll("[data-pv-brand-dot]").forEach(el => { el.style.background = color })
      this.element.querySelectorAll("[data-pv-brand-text]").forEach(el => { el.style.color = color })
    }

    if (name !== undefined) {
      this.element.querySelectorAll("[data-pv-merchant-name]").forEach(el => {
        el.textContent = name || "Your business"
      })
      this.element.querySelectorAll("[data-pv-merchant-initials]").forEach(el => {
        const parts = (name || "Your business").trim().split(/\s+/).slice(0, 2)
        el.textContent = parts.map(w => w[0]?.toUpperCase() || "").join("")
      })
    }

    const selected = this.element.querySelector("[data-pl-method]:not([hidden]) .pv-method-hd")
      ?.closest("[data-pl-method]")
    if (selected && color) {
      const dot   = selected.querySelector(".pv-radio-dot")
      const inner = selected.querySelector(".pv-radio-inner")
      const icon  = selected.querySelector(".pv-method-icon")
      const hd    = selected.querySelector(".pv-method-hd")
      if (dot)   dot.style.borderColor = color
      if (inner) inner.style.background = color
      if (icon)  icon.style.color = color
      if (hd)    hd.style.background = `${color}0d`
    }

    this.#updateBrandSummary()
    this.syncPreview()
  }

  syncDiscountPreview() { this.syncPreview() }

  syncBrandHex() {
    const hex = this.brandHexTarget.value.trim()
    if (/^#[0-9a-fA-F]{6}$/.test(hex)) {
      const picker = this.element.querySelector('[name="checkout_config[brand_colour]"]')
      if (picker) picker.value = hex
      this.syncBrand()
    }
  }

  selectPreviewMethod(event) {
    const clicked = event.currentTarget.closest("[data-pl-method]")
    if (!clicked) return
    const color = this.element.querySelector('[name="checkout_config[brand_colour]"]')?.value || "#3D47F5"

    this.element.querySelectorAll("[data-pl-method]").forEach(el => {
      const on  = el === clicked
      const hd  = el.querySelector(".pv-method-hd")
      const dot = el.querySelector(".pv-radio-dot")
      const inner = el.querySelector(".pv-radio-inner")
      const icon  = el.querySelector(".pv-method-icon")
      const lbl   = hd?.querySelector("p")
      if (hd)    hd.style.background = on ? `${color}0d` : "#FFFFFF"
      if (dot)   dot.style.borderColor = on ? color : "#E5E7EB"
      if (inner) { inner.hidden = !on; inner.style.background = color }
      if (icon)  icon.style.color = on ? color : "#9CA3AF"
      if (lbl)   { lbl.style.fontWeight = on ? "600" : "500"; lbl.style.color = on ? "#111827" : "#6B7280" }
      const body = el.querySelector("[data-pl-method-body]")
      if (body) body.hidden = !on
    })
  }

  togglePanel() {
    const panel     = this.editorPanelTarget
    const collapsed = panel.dataset.collapsed === "true"
    if (collapsed) {
      panel.style.transform = ""
      panel.dataset.collapsed = "false"
      this.panelTriggerTarget.style.opacity = "0"
      this.panelTriggerTarget.style.pointerEvents = "none"
    } else {
      panel.style.transform = "translateX(calc(-100% - 20px))"
      panel.dataset.collapsed = "true"
      this.panelTriggerTarget.style.opacity = "1"
      this.panelTriggerTarget.style.pointerEvents = "auto"
    }
  }

  // Legacy names kept for backward compat (show page / other contexts)
  toggleEscrow()           { this.syncEscrow() }
  syncFeePreview(event)    { this.syncFee(event) }

  toggleFormTerms(event) {
    const checked = event.currentTarget.checked
    const fields  = document.getElementById("form-terms-fields")
    if (fields) fields.style.display = checked ? "" : "none"
    const previewRow = this.element.querySelector("[data-pv-terms-row]")
    if (previewRow) previewRow.hidden = !checked
  }

  syncHeadlinePreview(event) {
    const text    = event.currentTarget.value.trim()
    const wrapper = this.element.querySelector("[data-pv-headline-wrapper]")
    const el      = this.element.querySelector("[data-pv-headline]")
    if (wrapper) wrapper.hidden = !text
    if (el)      el.textContent = text
  }

  syncCtaPreview(event) {
    const label = event.currentTarget.value
    if (this.hasPvPayButtonTarget) {
      this.pvPayButtonTarget.dataset.customLabel = label
      if (label) {
        this.pvPayButtonTarget.textContent = label
      } else {
        delete this.pvPayButtonTarget.dataset.customLabel
        this.syncPreview()
      }
    }
  }

  syncTermsLabelPreview(event) {
    const el = this.element.querySelector("[data-pv-terms-label]")
    if (el) el.textContent = event.currentTarget.value.trim() || "I agree to the Terms & Conditions"
  }

  #val(name) {
    return this.element.querySelector(`[name="${name}"]`)?.value?.trim() || ""
  }
}
