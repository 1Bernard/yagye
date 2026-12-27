import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["customFields", "customFromInput", "customToInput", "formatRadio"]

  presetChanged(event) {
    const isCustom = event.target.value === "custom"
    this.customFieldsTarget.classList.toggle("hidden", !isCustom)
    this.customFromInputTarget.disabled = !isCustom
    this.customToInputTarget.disabled   = !isCustom
  }
}
