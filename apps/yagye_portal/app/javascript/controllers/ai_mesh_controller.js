import { Controller } from "@hotwired/stimulus"

const BRAND     = [61, 71, 245]
const COUNT     = 55
const MAX_DIST  = 118
const SPEED     = 0.26
const PULSE_MS  = 2200
const PULSE_SPD = 0.016

export default class extends Controller {
  connect() {
    this.canvas = this.element.tagName === "CANVAS"
      ? this.element
      : this.element.querySelector("canvas")
    this.ctx      = this.canvas.getContext("2d")
    this.nodes    = []
    this.pulses   = []
    this.raf      = null
    this.lastTs   = 0
    this.pulseAcc = 0
    this.W = 0; this.H = 0

    this.ro = new ResizeObserver(() => this.#resize())
    this.ro.observe(this.canvas.parentElement ?? this.element)
    this.#resize()
    this.#initNodes()

    this.io = new IntersectionObserver(([e]) => {
      if (e.isIntersecting) { if (!this.raf) this.#loop(0) }
      else { cancelAnimationFrame(this.raf); this.raf = null }
    }, { threshold: 0 })
    this.io.observe(this.canvas)
    this.#loop(0)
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
    const W = rect.width  || 288
    const H = rect.height || 300
    this.W = W; this.H = H
    this.canvas.width  = W * dpr
    this.canvas.height = H * dpr
    this.canvas.style.width  = W + "px"
    this.canvas.style.height = H + "px"
    this.ctx.setTransform(1, 0, 0, 1, 0, 0)
    this.ctx.scale(dpr, dpr)
    this.nodes.forEach(n => {
      n.x = Math.random() * W
      n.y = Math.random() * H
    })
  }

  #initNodes() {
    const W = this.W || 288
    const H = this.H || 300
    this.nodes = Array.from({ length: COUNT }, () => {
      const angle = Math.random() * Math.PI * 2
      return {
        x:  Math.random() * W,
        y:  Math.random() * H,
        vx: Math.cos(angle) * SPEED * (0.5 + Math.random() * 0.9),
        vy: Math.sin(angle) * SPEED * (0.5 + Math.random() * 0.9),
        r:  1.4 + Math.random() * 2.0,
        a:  0.35 + Math.random() * 0.5,
      }
    })
  }

  #loop(ts) {
    const dt = Math.min(ts - this.lastTs, 34)
    this.lastTs   = ts
    this.pulseAcc += dt

    if (this.pulseAcc >= PULSE_MS) {
      this.pulseAcc = 0
      this.#spawnPulse()
    }

    this.#update()
    this.#draw()
    this.raf = requestAnimationFrame(t => this.#loop(t))
  }

  #update() {
    const W = this.W, H = this.H
    this.nodes.forEach(n => {
      n.x += n.vx
      n.y += n.vy
      if (n.x <= 0)      { n.x = 0;  n.vx =  Math.abs(n.vx) }
      else if (n.x >= W) { n.x = W;  n.vx = -Math.abs(n.vx) }
      if (n.y <= 0)      { n.y = 0;  n.vy =  Math.abs(n.vy) }
      else if (n.y >= H) { n.y = H;  n.vy = -Math.abs(n.vy) }
    })
    this.pulses = this.pulses.filter(p => {
      p.t += PULSE_SPD
      return p.t < 1
    })
  }

  #draw() {
    const ctx   = this.ctx
    const nodes = this.nodes
    const [r, g, b] = BRAND
    ctx.clearRect(0, 0, this.W, this.H)

    // ── Connections ──────────────────────────────────────────────────
    for (let i = 0; i < nodes.length; i++) {
      for (let j = i + 1; j < nodes.length; j++) {
        const dx   = nodes[j].x - nodes[i].x
        const dy   = nodes[j].y - nodes[i].y
        const dist = Math.sqrt(dx * dx + dy * dy)
        if (dist >= MAX_DIST) continue
        const a = (1 - dist / MAX_DIST) * 0.22
        ctx.strokeStyle = `rgba(${r},${g},${b},${a})`
        ctx.lineWidth   = 0.9
        ctx.beginPath()
        ctx.moveTo(nodes[i].x, nodes[i].y)
        ctx.lineTo(nodes[j].x, nodes[j].y)
        ctx.stroke()
      }
    }

    // ── Pulses ───────────────────────────────────────────────────────
    this.pulses.forEach(p => {
      const a  = nodes[p.from], bN = nodes[p.to]
      const dx = bN.x - a.x, dy = bN.y - a.y
      const dist = Math.sqrt(dx * dx + dy * dy)
      if (dist >= MAX_DIST) return
      const px   = a.x + dx * p.t
      const py   = a.y + dy * p.t
      const fade = Math.sin(p.t * Math.PI)

      const grd = ctx.createRadialGradient(px, py, 0, px, py, 10)
      grd.addColorStop(0,   `rgba(${r},${g},${b},${0.55 * fade})`)
      grd.addColorStop(0.4, `rgba(${r},${g},${b},${0.18 * fade})`)
      grd.addColorStop(1,   `rgba(${r},${g},${b},0)`)
      ctx.fillStyle = grd
      ctx.beginPath()
      ctx.arc(px, py, 10, 0, Math.PI * 2)
      ctx.fill()

      ctx.fillStyle = `rgba(${r},${g},${b},${0.95 * fade})`
      ctx.beginPath()
      ctx.arc(px, py, 2.2, 0, Math.PI * 2)
      ctx.fill()
    })

    // ── Nodes ────────────────────────────────────────────────────────
    nodes.forEach(n => {
      ctx.fillStyle = `rgba(${r},${g},${b},${n.a * 0.7})`
      ctx.beginPath()
      ctx.arc(n.x, n.y, n.r, 0, Math.PI * 2)
      ctx.fill()
    })
  }

  #spawnPulse() {
    for (let attempt = 0; attempt < 30; attempt++) {
      const from = (Math.random() * this.nodes.length) | 0
      const to   = (Math.random() * this.nodes.length) | 0
      if (from === to) continue
      const a = this.nodes[from], b = this.nodes[to]
      const dx = b.x - a.x, dy = b.y - a.y
      if (Math.sqrt(dx * dx + dy * dy) < MAX_DIST) {
        this.pulses.push({ from, to, t: 0 })
        if (Math.random() > 0.4) {
          setTimeout(() => {
            if (!this.nodes.length) return
            for (let k = 0; k < 15; k++) {
              const next = (Math.random() * this.nodes.length) | 0
              if (next === to) continue
              const c = this.nodes[next]
              const dx2 = c.x - b.x, dy2 = c.y - b.y
              if (Math.sqrt(dx2 * dx2 + dy2 * dy2) < MAX_DIST) {
                this.pulses.push({ from: to, to: next, t: 0 })
                break
              }
            }
          }, 320)
        }
        return
      }
    }
  }
}
