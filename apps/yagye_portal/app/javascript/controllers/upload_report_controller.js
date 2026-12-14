import { Controller } from "@hotwired/stimulus"

// Filename → provider code heuristics for Ghana MNOs.
const PROVIDER_PATTERNS = [
  { pattern: /SIMULATOR/i,        code: "simulator"     },
  { pattern: /MTN/i,              code: "mtn_gh"        },
  { pattern: /VODAFONE|TELECEL/i, code: "vodafone_gh"   },
  { pattern: /AIRTEL|TIGO/i,      code: "airteltigo_gh" },
]

const SAMPLE_CSV = [
  "SETTLEMENT_DATE,LINE_NO,CHARGE_REF,LINE_TYPE,GROSS_PESEWAS,FEE_PESEWAS,NET_PESEWAS,VALUE_DATE",
  "2026-11-25,1,CHG_MTN_000101,charge,150000,2250,147750,2026-11-25",
  "2026-11-25,2,CHG_MTN_000102,charge,85000,1275,83725,2026-11-25",
  "2026-11-25,3,CHG_MTN_000103,charge,240000,3600,236400,2026-11-25",
].join("\n")

export default class extends Controller {
  static targets = [
    "file", "dropZone", "fileList", "fileCard", "fileName", "fileMeta", "fileStatus",
    "progressRow", "progressBar", "progressPct",
    "retryBtn", "removeBtn", "cancelIcon", "trashIcon",
    "preview", "providerSelect", "dateDisplay", "lineCount", "netTotal",
    "submitBtn",
  ]

  disconnect() {
    this.#clearTimer()
    this.reader = null
  }

  // ── Drag and drop handlers ────────────────────────────────────────────────

  dragOver(event) {
    event.preventDefault()
    event.stopPropagation()
  }

  dragEnter(event) {
    event.preventDefault()
    event.stopPropagation()
    if (this.hasDropZoneTarget) {
      this.dropZoneTarget.style.borderColor = "rgba(61,71,245,0.4)"
      this.dropZoneTarget.style.background  = "rgba(61,71,245,0.025)"
    }
  }

  dragLeave(event) {
    event.preventDefault()
    event.stopPropagation()
    if (this.hasDropZoneTarget) {
      this.dropZoneTarget.style.borderColor = ""
      this.dropZoneTarget.style.background  = ""
    }
  }

  drop(event) {
    event.preventDefault()
    event.stopPropagation()
    this.dragLeave(event)

    const files = event.dataTransfer?.files
    if (!files || !files.length) return

    const dt = new DataTransfer()
    dt.items.add(files[0])
    this.fileTarget.files = dt.files
    this.#startFileLoad(files[0])
  }

  // ── File input & actions ──────────────────────────────────────────────────

  fileChanged(event) {
    const file = event.target.files[0]
    if (!file) {
      this.reset()
      return
    }
    this.#startFileLoad(file)
  }

  retryFile() {
    const file = this.fileTarget.files[0]
    if (file) {
      this.#startFileLoad(file)
    } else {
      this.fileTarget.click()
    }
  }

  removeFile() {
    this.#clearTimer()
    this.fileTarget.value = ""
    this.reset()
  }

  downloadSample() {
    const blob = new Blob([SAMPLE_CSV], { type: "text/csv;charset=utf-8;" })
    const url  = URL.createObjectURL(blob)
    const link = document.createElement("a")
    link.href = url
    link.setAttribute("download", "yagye_mno_settlement_sample.csv")
    document.body.appendChild(link)
    link.click()
    document.body.removeChild(link)
    URL.revokeObjectURL(url)
  }

  // ── Internal file lifecycle ───────────────────────────────────────────────

  #startFileLoad(file) {
    this.#clearTimer()

    const dateStr = this.#formatDate(file.lastModified ? new Date(file.lastModified) : new Date())
    const sizeStr = this.#formatSize(file.size)

    this.fileNameTarget.textContent = file.name
    this.fileMetaTarget.textContent = `Date: ${dateStr}   Size: ${sizeStr}`

    // Put card into "In Progress" state
    this.fileListTarget.hidden    = false
    this.fileStatusTarget.hidden  = true
    this.progressRowTarget.classList.remove("hidden")
    this.progressBarTarget.style.width = "0%"
    this.progressPctTarget.textContent = "0%"

    this.retryBtnTarget.hidden = true
    this.cancelIconTarget.classList.remove("hidden")
    this.cancelIconTarget.classList.add("flex")
    this.trashIconTarget.classList.add("hidden")
    this.trashIconTarget.classList.remove("flex")

    this.previewTarget.hidden     = true
    this.submitBtnTarget.disabled = true

    // Animate progress while reading, then complete to 100%
    let pct = 0
    this.progressTimer = setInterval(() => {
      pct = Math.min(pct + 18, 86)
      this.progressBarTarget.style.width = `${pct}%`
      this.progressPctTarget.textContent = `${pct}%`
    }, 55)

    // Store on this to prevent GC before onload fires
    this.reader = new FileReader()
    this.reader.onload = (e) => {
      const content = e.target.result  // capture before async boundary
      setTimeout(() => {
        this.#clearTimer()
        this.progressBarTarget.style.width = "100%"
        this.progressPctTarget.textContent = "100%"
        setTimeout(() => this.#processCSV(content, file.name), 120)
      }, 220)
    }
    this.reader.onerror = () => {
      this.#clearTimer()
      this.#showError("Upload Failed — Could not read file")
    }
    this.reader.readAsText(file, "UTF-8")
  }

  #processCSV(text, filename) {
    try {
      text = text.replace(/^\uFEFF/, "")
      const lines = text.split(/\r?\n/).map(l => l.trim()).filter(Boolean)

      if (lines.length < 2) {
        throw new Error("Upload Failed — File has no data rows")
      }

      const header = lines[0].split(",").map(h => h.trim().toUpperCase())
      const required = [
        "SETTLEMENT_DATE", "LINE_NO", "CHARGE_REF", "LINE_TYPE",
        "GROSS_PESEWAS", "FEE_PESEWAS", "NET_PESEWAS", "VALUE_DATE"
      ]
      const missing = required.filter(col => !header.includes(col))
      if (missing.length) {
        throw new Error(
          `Wrong file format. Expected an MNO settlement report with columns: ` +
          `SETTLEMENT_DATE, LINE_NO, CHARGE_REF, etc. Missing: ${missing.slice(0, 3).join(", ")}${missing.length > 3 ? "…" : ""}`
        )
      }

      const netIdx  = header.indexOf("NET_PESEWAS")
      const dateIdx = header.indexOf("VALUE_DATE")

      const dataRows   = lines.slice(1)
      const firstCols  = dataRows[0].split(",").map(c => c.trim())
      const reportDate = firstCols[dateIdx] || "—"

      const netTotal = dataRows.reduce((sum, row) => {
        const cols = row.split(",")
        return sum + (parseInt(cols[netIdx], 10) || 0)
      }, 0)

      const ghs = (netTotal / 100).toLocaleString("en-GH", {
        minimumFractionDigits: 2, maximumFractionDigits: 2,
      })

      // Auto-detect provider from filename
      const detected = PROVIDER_PATTERNS.find(p => p.pattern.test(filename))
      if (detected) this.providerSelectTarget.value = detected.code

      this.dateDisplayTarget.textContent = reportDate
      this.lineCountTarget.textContent   = `${dataRows.length} row${dataRows.length !== 1 ? "s" : ""}`
      this.netTotalTarget.textContent    = `GHS ${ghs}`

      // Transition card to "Completed" state
      this.progressRowTarget.classList.add("hidden")
      this.fileStatusTarget.textContent   = "Ready to upload"
      this.fileStatusTarget.style.color   = "#3D47F5"
      this.fileStatusTarget.hidden        = false

      this.retryBtnTarget.hidden = true
      this.cancelIconTarget.classList.add("hidden")
      this.cancelIconTarget.classList.remove("flex")
      this.trashIconTarget.classList.remove("hidden")
      this.trashIconTarget.classList.add("flex")

      this.previewTarget.hidden     = false
      this.submitBtnTarget.disabled = false
    } catch (err) {
      this.#showError(err.message || "Upload Failed")
    }
  }

  #showError(msg) {
    this.progressRowTarget.classList.add("hidden")
    this.fileStatusTarget.textContent = msg
    this.fileStatusTarget.style.color = "#dc2626"
    this.fileStatusTarget.hidden      = false

    this.retryBtnTarget.hidden = false
    this.cancelIconTarget.classList.add("hidden")
    this.cancelIconTarget.classList.remove("flex")
    this.trashIconTarget.classList.remove("hidden")
    this.trashIconTarget.classList.add("flex")

    this.previewTarget.hidden     = true
    this.submitBtnTarget.disabled = true
  }

  reset() {
    this.fileListTarget.hidden    = true
    this.previewTarget.hidden     = true
    this.submitBtnTarget.disabled = true
  }

  #clearTimer() {
    if (this.progressTimer) {
      clearInterval(this.progressTimer)
      this.progressTimer = null
    }
  }

  #formatDate(d) {
    const year  = d.getFullYear()
    const month = String(d.getMonth() + 1).padStart(2, "0")
    const day   = String(d.getDate()).padStart(2, "0")
    return `${year}-${month}-${day}`
  }

  #formatSize(bytes) {
    if (!bytes || bytes <= 0) return "0 KB"
    if (bytes >= 1024 * 1024) {
      return `${(bytes / (1024 * 1024)).toFixed(1)} MB`
    }
    return `${Math.max(1, Math.round(bytes / 1024))} KB`
  }
}
