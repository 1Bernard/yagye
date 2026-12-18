import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["recipientSelect", "recipientName"]

  updateRecipientName() {
    const select = this.recipientSelectTarget
    const selected = select.options[select.selectedIndex]
    this.recipientNameTarget.value = selected?.dataset.name || ""
  }
}
