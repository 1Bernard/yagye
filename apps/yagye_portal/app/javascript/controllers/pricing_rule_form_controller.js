import { Controller } from "@hotwired/stimulus"

// Filters the Method and Provider selects based on the chosen Fee type.
//
// Fee type → valid methods:
//   psp_margin        → Any, Mobile Money, Card, Bank Transfer
//   orchestration_fee → Any, Mobile Money, Card (no Bank Transfer — merchant's PSP owns that)
//   disbursement_fee  → Disbursement only (all collection methods hidden)
//
// Fee type + Method → valid providers:
//   psp_margin        + mobile_money  → MTN, Telecel, AirtelTigo, Flutterwave, Paystack
//   psp_margin        + card          → Flutterwave, Paystack, Stripe
//   psp_margin        + bank_transfer → (no provider specificity)
//   orchestration_fee + mobile_money  → Flutterwave, Paystack only (no native rails)
//   orchestration_fee + card          → Flutterwave, Paystack, Stripe
//   disbursement_fee  + disbursement  → MTN, Telecel, AirtelTigo only (native rails handle payouts)
//   (method catch-all)                → providers valid for any method in that fee type

export default class extends Controller {
  static targets = ["feeType", "method", "provider"]

  connect() {
    this._methodOpts  = this.#snapshot(this.methodTarget)
    this._providerOpts = this.#snapshot(this.providerTarget)
    this.filter()
  }

  filter() {
    const feeType = this.feeTypeTarget.value
    const method  = this.methodTarget.value

    // 1 — filter method options
    this.#rebuild(this.methodTarget, this._methodOpts, ({ data }) => {
      const kinds = (data.feeTypes ?? "").split(" ").filter(Boolean)
      return kinds.length === 0 || kinds.includes(feeType)
    })

    // Reset method if it got hidden — select first available option, not blank,
    // so disbursement_fee auto-lands on "Disbursement" (the only remaining choice).
    if (!this.#optionExists(this.methodTarget, method)) {
      const opts = Array.from(this.methodTarget.options)
      this.methodTarget.value = opts.length > 0 ? opts[0].value : ""
    }

    const currentMethod = this.methodTarget.value

    // 2 — filter provider options
    this.#rebuild(this.providerTarget, this._providerOpts, ({ value, data }) => {
      if (!value) return true // catch-all always present
      const kinds    = (data.feeTypes ?? "").split(" ").filter(Boolean)
      const methods  = (data.methods  ?? "").split(" ").filter(Boolean)
      const kindOk   = kinds.includes(feeType)
      const methodOk = !currentMethod || methods.includes(currentMethod)
      return kindOk && methodOk
    })

    // Reset provider if it got hidden
    if (!this.#optionExists(this.providerTarget, this.providerTarget.value)) {
      this.providerTarget.value = ""
    }
  }

  // ── private ────────────────────────────────────────────────────────────────

  #snapshot(select) {
    return Array.from(select.options).map(o => ({
      value:   o.value,
      text:    o.text,
      data:    { ...o.dataset }
    }))
  }

  #rebuild(select, originals, predicate) {
    const current = select.value
    select.innerHTML = ""
    originals.forEach(({ value, text, data }) => {
      if (!predicate({ value, data })) return
      const opt = new Option(text, value)
      Object.entries(data).forEach(([k, v]) => opt.dataset[k] = v)
      select.add(opt)
    })
    if (this.#optionExists(select, current)) select.value = current
  }

  #optionExists(select, value) {
    return Array.from(select.options).some(o => o.value === value)
  }
}
