import { Controller } from "@hotwired/stimulus"

const REGION_LABEL = { GH: "Region", NG: "State", KE: "County" }
const GPS_COUNTRIES = new Set(["GH", ""])

export default class extends Controller {
  static targets = ["regionLabel", "regionWrapper", "gpsWrapper"]
  static values  = { prefix: String }

  countryChanged({ target }) {
    const code = target.value

    if (this.hasRegionLabelTarget) {
      this.regionLabelTarget.textContent = REGION_LABEL[code] || "Region"
    }

    if (this.hasGpsWrapperTarget) {
      this.gpsWrapperTarget.hidden = !GPS_COUNTRIES.has(code)
    }
  }
}
