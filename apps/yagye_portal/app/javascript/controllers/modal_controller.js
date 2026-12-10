import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["panel"]

  open() {
    const frame = this.element.querySelector("[id='modal-frame']")
    if (frame && !frame.firstElementChild) {
      this.close()
      return
    }

    // Allow loaded modal content to request a specific panel width by putting
    // data-modal-size="lg" (or xs/sm/md/xl/2xl) on its root element.
    const size = frame?.firstElementChild?.dataset?.modalSize
    if (size) this.applySize(size)

    document.body.classList.add("overflow-hidden")
    this.element.classList.remove("opacity-0", "pointer-events-none")
    this.panelTarget.classList.remove("translate-y-3", "scale-[0.98]")
  }

  close() {
    document.body.classList.remove("overflow-hidden")
    this.element.classList.add("opacity-0", "pointer-events-none")
    this.panelTarget.classList.add("translate-y-3", "scale-[0.98]")
  }

  closeOnBackdrop(event) {
    if (event.target === this.element) this.close()
  }

  closeOnEscape(event) {
    if (event.key === "Escape") this.close()
  }

  applySize(size) {
    const sizes = {
      xs:   "max-w-sm",
      sm:   "max-w-md",
      md:   "max-w-2xl",
      lg:   "max-w-4xl",
      xl:   "max-w-5xl",
      "2xl": "max-w-6xl"
    }
    const cls = sizes[size]
    if (!cls) return
    Object.values(sizes).forEach(c => this.panelTarget.classList.remove(c))
    this.panelTarget.classList.add(cls)
  }
}
