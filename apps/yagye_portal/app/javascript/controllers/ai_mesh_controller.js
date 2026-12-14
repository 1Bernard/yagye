import { Controller } from "@hotwired/stimulus"

// Icosahedron: 12 vertices at (0, ±1, ±φ) and cyclic permutations, normalised to unit sphere
const PHI = (1 + Math.sqrt(5)) / 2
const RAW = [
  [ 0,  1,  PHI], [ 0, -1,  PHI], [ 0,  1, -PHI], [ 0, -1, -PHI],
  [ 1,  PHI,  0], [-1,  PHI,  0], [ 1, -PHI,  0], [-1, -PHI,  0],
  [ PHI,  0,  1], [-PHI,  0,  1], [ PHI,  0, -1], [-PHI,  0, -1],
]
const VERTS = RAW.map(([x, y, z]) => {
  const r = Math.sqrt(x*x + y*y + z*z)
  return [x/r, y/r, z/r]
})

// Build the 30 edges: adjacent vertices are those within edge-length distance
const EDGE_D2 = (2 / Math.sqrt(1 + PHI * PHI)) ** 2 * 1.05  // slight tolerance
const EDGES = []
for (let i = 0; i < VERTS.length; i++) {
  for (let j = i + 1; j < VERTS.length; j++) {
    const dx = VERTS[i][0] - VERTS[j][0]
    const dy = VERTS[i][1] - VERTS[j][1]
    const dz = VERTS[i][2] - VERTS[j][2]
    if (dx*dx + dy*dy + dz*dz < EDGE_D2) EDGES.push([i, j])
  }
}

export default class extends Controller {
  connect() {
    this.canvas = this.element.tagName === "CANVAS"
      ? this.element
      : this.element.querySelector("canvas")
    this.ctx   = this.canvas.getContext("2d")
    this.angle = 0
    this.raf   = null
    this.W = 0; this.H = 0

    this.ro = new ResizeObserver(() => this.#resize())
    this.ro.observe(this.canvas.parentElement ?? this.element)
    this.#resize()
    this.#loop()

    this.io = new IntersectionObserver(([e]) => {
      if (e.isIntersecting) { if (!this.raf) this.#loop() }
      else { cancelAnimationFrame(this.raf); this.raf = null }
    })
    this.io.observe(this.canvas)
  }

  disconnect() {
    cancelAnimationFrame(this.raf)
    this.ro?.disconnect()
    this.io?.disconnect()
  }

  #resize() {
    const dpr  = window.devicePixelRatio || 1
    const par  = this.canvas.parentElement ?? this.element
    const rect = par.getBoundingClientRect()
    this.W = rect.width  || 320
    this.H = rect.height || 280
    this.canvas.width  = this.W * dpr
    this.canvas.height = this.H * dpr
    this.canvas.style.width  = this.W + "px"
    this.canvas.style.height = this.H + "px"
    this.ctx.setTransform(1, 0, 0, 1, 0, 0)
    this.ctx.scale(dpr, dpr)
  }

  #loop() {
    this.angle += 0.0038          // ~25 s per full revolution
    this.#draw()
    this.raf = requestAnimationFrame(() => this.#loop())
  }

  // Project a 3-D point onto the canvas, rotating around Y (animated) then X (fixed tilt)
  #project(x, y, z) {
    const cy = Math.cos(this.angle),  sy = Math.sin(this.angle)
    const cx = Math.cos(0.42),        sx = Math.sin(0.42)

    // Rotate Y
    const x1 = x * cy + z * sy
    const z1 = z * cy - x * sy
    // Rotate X (fixed tilt so we look slightly down at the shape)
    const y2 = y * cx - z1 * sx
    const z2 = y * sx + z1 * cx

    // Perspective
    const fov   = 2.6
    const scale = (fov / (fov + z2)) * Math.min(this.W, this.H) * 0.36
    return { sx: this.W / 2 + x1 * scale, sy: this.H / 2 - y2 * scale, z: z2 }
  }

  #draw() {
    const ctx = this.ctx
    ctx.clearRect(0, 0, this.W, this.H)

    const proj = VERTS.map(([x, y, z]) => this.#project(x, y, z))

    // Sort edges back-to-front for natural depth rendering
    const sorted = EDGES
      .map(([i, j]) => ({ i, j, avgZ: (proj[i].z + proj[j].z) / 2 }))
      .sort((a, b) => a.avgZ - b.avgZ)

    sorted.forEach(({ i, j, avgZ }) => {
      const t = (avgZ + 1) / 2            // 0 = back, 1 = front
      const alpha = 0.12 + t * 0.78
      const width = 0.7 + t * 1.1
      ctx.strokeStyle = `rgba(61,71,245,${alpha.toFixed(2)})`
      ctx.lineWidth   = width
      ctx.lineCap     = "round"
      ctx.beginPath()
      ctx.moveTo(proj[i].sx, proj[i].sy)
      ctx.lineTo(proj[j].sx, proj[j].sy)
      ctx.stroke()
    })

    // Vertices — brighter dots at front, dimmer at back
    proj.forEach(({ sx, sy, z }) => {
      const t     = (z + 1) / 2
      const alpha = 0.25 + t * 0.65
      const r     = 1.8 + t * 1.8
      ctx.fillStyle = `rgba(61,71,245,${alpha.toFixed(2)})`
      ctx.beginPath()
      ctx.arc(sx, sy, r, 0, Math.PI * 2)
      ctx.fill()
    })
  }
}
