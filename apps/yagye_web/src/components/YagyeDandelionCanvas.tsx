import { useEffect, useRef } from 'react';

export const TIME_OF_DAY_THEMES: Record<string, {
  name: string;
  colorTop: string;
  colorBottom: string;
  coreColor: string;
  background: string;
  activeTint: string;
  isDark?: boolean;
}> = {
  'pre-dawn': {
    name: 'Pre-dawn',
    colorTop: '#d91aff',
    colorBottom: '#0008ff',
    coreColor: '#ffd79b',
    background: 'radial-gradient(1653px 1092px at 50% calc(100% + 28px), #486ffd 0%, #7f81f3 9.84%, #c489ff 20.83%, #dac0ff 34.13%, #eadcff 44.86%, #f9f6ff 58.59%, #f8fafd 100%)',
    activeTint: 'bg-indigo-50 text-indigo-600',
  },
  'sunrise': {
    name: 'Sunrise',
    colorTop: '#ff29b0',
    colorBottom: '#9435ed',
    coreColor: '#ffc977',
    background: 'radial-gradient(1653px 1055px at 50% 104.6%, #cb83ff 0%, #ff90b9 15.77%, #ffc977 30.62%, #ffd79b 38.04%, #fff1dc 50.11%, #ffffff 63.1%, #fcfdfe 77.95%, #f8fafd 98.81%)',
    activeTint: 'bg-fuchsia-50 text-fuchsia-600',
  },
  'daytime': {
    name: 'Daytime',
    colorTop: '#66c9ff',
    colorBottom: '#0000db',
    coreColor: '#ffe082',
    background: 'radial-gradient(1656px 1117px at 50% calc(100% + 53px), #0071c1 1.33%, #60a8e2 15.71%, #b4d8ff 33.15%, #d9ebff 45%, #f8fafd 60%)',
    activeTint: 'bg-sky-50 text-sky-600',
  },
  'dusk': {
    name: 'Dusk',
    colorTop: '#66c9ff',
    colorBottom: '#0000ff',
    coreColor: '#ffb451',
    background: 'radial-gradient(1656px 1098px at 50% calc(100% + 48px), #ffb451 0%, #efc680 16.73%, #b4d8ff 33.03%, #d2e8ff 43.38%, #fafdff 59.16%, #fdfeff 76.24%, #f8fafd 100%)',
    activeTint: 'bg-blue-50 text-blue-600',
  },
  'sunset': {
    name: 'Sunset',
    colorTop: '#f394ff',
    colorBottom: '#5b24db',
    coreColor: '#ffa577',
    background: 'radial-gradient(1660px 1064px at 50% 100%, #ffa577 0%, #ff90a1 15.52%, #ddadff 30.09%, #ecd8ff 45.72%, #f5eaff 54.96%, #f8fafd 88.16%)',
    activeTint: 'bg-purple-50 text-purple-600',
  },
  'night': {
    name: 'Night',
    colorTop: '#ffffff',
    colorBottom: '#8285f5',
    coreColor: '#ffffff',
    background: 'radial-gradient(1655px 1133px at 50% calc(100% + 69px), #fcfdfe 1.11%, #6763e4 28.73%, #453bb3 45.76%, #29227d 63.37%, #1e2064 78.67%, #141e4b 100%)',
    activeTint: 'bg-slate-100 text-slate-900',
    isDark: true,
  },
};

function hexToRgb(hex: string) {
  const clean = hex.replace('#', '');
  const bigint = parseInt(clean, 16);
  return { r: (bigint >> 16) & 255, g: (bigint >> 8) & 255, b: bigint & 255 };
}

function lerpRgb(a: { r: number; g: number; b: number }, b: { r: number; g: number; b: number }, t: number) {
  return {
    r: Math.round(a.r + (b.r - a.r) * t),
    g: Math.round(a.g + (b.g - a.g) * t),
    b: Math.round(a.b + (b.b - a.b) * t),
  };
}

export const YagyeDandelionCanvas = ({ currentThemeKey = 'dusk' }: { currentThemeKey?: string }) => {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const themeRef = useRef(currentThemeKey);
  const prevThemeRef = useRef(currentThemeKey);
  const transitionProgress = useRef(1);

  useEffect(() => {
    if (themeRef.current !== currentThemeKey) {
      prevThemeRef.current = themeRef.current;
      themeRef.current = currentThemeKey;
      transitionProgress.current = 0;
    }
  }, [currentThemeKey]);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    let animationFrameId: number;

    const dpr = Math.min(window.devicePixelRatio || 2, 2.5);
    let width = 0;
    let height = 0;

    const resize = () => {
      if (!canvas) return;
      const rect = canvas.getBoundingClientRect();
      width = canvas.width = rect.width * dpr;
      height = canvas.height = rect.height * dpr;
      initRays();
    };

    window.addEventListener('resize', resize);

    const mouse = { x: -9999, y: -9999, active: false };

    const handleMouseMove = (e: MouseEvent) => {
      const rect = canvas.getBoundingClientRect();
      mouse.x = (e.clientX - rect.left) * dpr;
      mouse.y = (e.clientY - rect.top) * dpr;
      mouse.active = true;
    };

    const handleMouseLeave = () => { mouse.active = false; };

    canvas.addEventListener('mousemove', handleMouseMove);
    canvas.addEventListener('mouseleave', handleMouseLeave);

    const NUM_RAYS = 720;
    let rays: {
      originX: number; originY: number; origTargetX: number; origTargetY: number;
      currTargetX: number; currTargetY: number; vx: number; vy: number;
      tierScale: number; dotSize: number; hasMiddleDot: boolean; middleDotSize: number;
      swayOffset: number; swaySpeed: number;
    }[] = [];

    const initRays = () => {
      rays = [];
      const originX = width / 2;
      const originY = height + (12 * dpr);
      const maxRadiusX = width * 0.47;
      const maxRadiusY = height * 1.08;

      for (let i = 0; i < NUM_RAYS; i++) {
        const progress = i / (NUM_RAYS - 1);
        const spread = Math.asin((progress - 0.5) * 1.96) / (Math.PI / 2);
        const baseAngle = -Math.PI / 2 + (spread * (Math.PI * 0.485));
        const angle = baseAngle + (Math.sin(i * 14.17) * 0.025);

        const depthTier = i % 5;
        let tierScale = 1.0;
        if (depthTier === 0) tierScale = 0.58 + (Math.cos(i) * 0.08);
        else if (depthTier === 1) tierScale = 0.74 + (Math.sin(i) * 0.09);
        else if (depthTier === 2) tierScale = 0.88 + (Math.cos(i * 2) * 0.08);
        else tierScale = 0.98 + (Math.sin(i * 3) * 0.1);

        const rx = maxRadiusX * tierScale;
        const ry = maxRadiusY * tierScale;
        const origTargetX = originX + Math.cos(angle) * rx;
        const origTargetY = originY + Math.sin(angle) * ry;

        rays.push({
          originX, originY, origTargetX, origTargetY,
          currTargetX: origTargetX, currTargetY: origTargetY,
          vx: 0, vy: 0, tierScale,
          dotSize: (1.2 + (Math.sin(i * 6.78) * 0.85)) * (dpr * 0.85),
          hasMiddleDot: i % 4 === 0,
          middleDotSize: (0.9 + (Math.cos(i) * 0.5)) * (dpr * 0.75),
          swayOffset: i * 0.12,
          swaySpeed: 0.0012 + (Math.cos(i * 3) * 0.0006),
        });
      }
    };

    resize();

    let lastTime = performance.now();

    const render = (now: number) => {
      const delta = Math.min((now - lastTime) / 1000, 0.05);
      lastTime = now;

      if (transitionProgress.current < 1) {
        transitionProgress.current = Math.min(transitionProgress.current + delta * 2.2, 1);
      }
      const t = transitionProgress.current;

      const curTheme = TIME_OF_DAY_THEMES[themeRef.current] || TIME_OF_DAY_THEMES.dusk;
      const prevTheme = TIME_OF_DAY_THEMES[prevThemeRef.current] || TIME_OF_DAY_THEMES.dusk;

      const activeTopRgb = lerpRgb(hexToRgb(prevTheme.colorTop), hexToRgb(curTheme.colorTop), t);
      const activeBotRgb = lerpRgb(hexToRgb(prevTheme.colorBottom), hexToRgb(curTheme.colorBottom), t);
      const activeCoreRgb = lerpRgb(hexToRgb(prevTheme.coreColor), hexToRgb(curTheme.coreColor), t);

      ctx.clearRect(0, 0, width, height);

      const coreGrad = ctx.createRadialGradient(width / 2, height, 8 * dpr, width / 2, height, width * 0.38);
      coreGrad.addColorStop(0, `rgba(${activeCoreRgb.r}, ${activeCoreRgb.g}, ${activeCoreRgb.b}, 0.72)`);
      coreGrad.addColorStop(0.32, `rgba(${activeCoreRgb.r}, ${activeCoreRgb.g}, ${activeCoreRgb.b}, 0.32)`);
      coreGrad.addColorStop(0.7, `rgba(${activeCoreRgb.r}, ${activeCoreRgb.g}, ${activeCoreRgb.b}, 0.08)`);
      coreGrad.addColorStop(1, 'rgba(255, 255, 255, 0)');
      ctx.fillStyle = coreGrad;
      ctx.fillRect(0, 0, width, height);

      for (let i = 0; i < rays.length; i++) {
        const r = rays[i];
        const idleSwayX = Math.sin(now * r.swaySpeed + r.swayOffset) * (3.5 * dpr);
        const idleSwayY = Math.cos(now * r.swaySpeed * 0.8 + r.swayOffset) * (1.8 * dpr);
        const targetX = r.origTargetX + idleSwayX;
        const targetY = r.origTargetY + idleSwayY;

        if (mouse.active) {
          const dx = r.currTargetX - mouse.x;
          const dy = r.currTargetY - mouse.y;
          const distSq = dx * dx + dy * dy;
          const maxDist = 200 * dpr;
          if (distSq < maxDist * maxDist && distSq > 0.001) {
            const dist = Math.sqrt(distSq);
            const force = (1 - dist / maxDist) * (42 * dpr);
            r.vx += (dx / dist) * force;
            r.vy += (dy / dist) * force;
          }
        }

        const springStrength = 0.052;
        const damping = 0.89;
        r.vx = (r.vx + (targetX - r.currTargetX) * springStrength) * damping;
        r.vy = (r.vy + (targetY - r.currTargetY) * springStrength) * damping;
        r.currTargetX += r.vx;
        r.currTargetY += r.vy;

        const midX = (r.originX + r.currTargetX) / 2 + (r.currTargetX - r.origTargetX) * 0.22;
        const midY = (r.originY + r.currTargetY) / 2;

        ctx.beginPath();
        ctx.moveTo(r.originX, r.originY);
        ctx.quadraticCurveTo(midX, midY, r.currTargetX, r.currTargetY);

        const rayGrad = ctx.createLinearGradient(r.originX, r.originY, r.currTargetX, r.currTargetY);
        rayGrad.addColorStop(0, `rgba(${activeCoreRgb.r}, ${activeCoreRgb.g}, ${activeCoreRgb.b}, 0.55)`);
        rayGrad.addColorStop(0.28, `rgba(${activeBotRgb.r}, ${activeBotRgb.g}, ${activeBotRgb.b}, 0.6)`);
        rayGrad.addColorStop(1, `rgba(${activeTopRgb.r}, ${activeTopRgb.g}, ${activeTopRgb.b}, 0.85)`);

        ctx.strokeStyle = rayGrad;
        ctx.lineWidth = 0.75 * (dpr * 0.75);
        ctx.stroke();

        if (r.hasMiddleDot) {
          const mX = (r.originX + r.currTargetX) * 0.62;
          const mY = (r.originY + r.currTargetY) * 0.62;
          ctx.beginPath();
          ctx.arc(mX, mY, r.middleDotSize, 0, Math.PI * 2);
          ctx.fillStyle = `rgba(${activeBotRgb.r}, ${activeBotRgb.g}, ${activeBotRgb.b}, 0.7)`;
          ctx.fill();
        }

        ctx.beginPath();
        ctx.arc(r.currTargetX, r.currTargetY, r.dotSize, 0, Math.PI * 2);
        ctx.fillStyle = `rgb(${activeTopRgb.r}, ${activeTopRgb.g}, ${activeTopRgb.b})`;
        ctx.fill();
      }

      animationFrameId = requestAnimationFrame(render);
    };

    animationFrameId = requestAnimationFrame(render);

    return () => {
      cancelAnimationFrame(animationFrameId);
      window.removeEventListener('resize', resize);
      canvas.removeEventListener('mousemove', handleMouseMove);
      canvas.removeEventListener('mouseleave', handleMouseLeave);
    };
  }, []);

  return (
    <canvas
      ref={canvasRef}
      className="w-full h-full block cursor-crosshair"
      style={{ touchAction: 'none' }}
    />
  );
};
