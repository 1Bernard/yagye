import { Controller } from "@hotwired/stimulus"
import flatpickr from "flatpickr"

export default class extends Controller {
  static values = {
    mode:        { type: String,  default: "single" },
    maxDate:     { type: String,  default: "" },
    minDate:     { type: String,  default: "" },
    dateFormat:  { type: String,  default: "Y-m-d" },
    altFormat:   { type: String,  default: "M j, Y" },
    defaultDate: { type: String,  default: "" },
    enableTime:  { type: Boolean, default: false },
  }

  connect() {
    this._fp = flatpickr(this.element, {
      mode:          this.modeValue,
      maxDate:       this.maxDateValue  || undefined,
      minDate:       this.minDateValue  || undefined,
      dateFormat:    this.dateFormatValue,
      altInput:      true,
      altFormat:     this.altFormatValue,
      defaultDate:   this.defaultDateValue || undefined,
      enableTime:    this.enableTimeValue,
      time_24hr:     false,
      disableMobile: true,
      onChange: (_dates, dateStr) => {
        this.element.value = dateStr
        this.element.dispatchEvent(new Event("change", { bubbles: true }))
      },
    })

    // Mirror styling onto the visible altInput flatpickr inserts after the original
    const alt = this.element.nextElementSibling
    if (alt?.classList.contains("flatpickr-input")) {
      const override = this.element.dataset.altClass
      alt.className  = override ? override : this.element.className
    }
  }

  disconnect() {
    this._fp?.destroy()
  }
}
