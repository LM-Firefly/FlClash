(() => {
  'use strict';

  // Every shape is star-shaped about its centre, so one radius per angle lets any two of them morph.
  const SAMPLES = 240;
  const SHAPES = globalThis.FlClashShapes;
  const TAU = Math.PI * 2;
  const COS = Float64Array.from({ length: SAMPLES }, (_, i) => Math.cos((i / SAMPLES) * TAU));
  const SIN = Float64Array.from({ length: SAMPLES }, (_, i) => Math.sin((i / SAMPLES) * TAU));
  const radiiCache = new Map();

  // A name, or what `blendShape` made.
  function radiiOf(name) {
    if (typeof name !== 'string') return name;
    let radii = radiiCache.get(name);
    if (radii) return radii;
    const points = [];
    for (const p of SHAPES[name]) {
      for (let step = 0; step < 12; step++) {
        const t = step / 12;
        const u = 1 - t;
        const at = (k) => u * u * u * p[k] + 3 * u * u * t * p[k + 2] + 3 * u * t * t * p[k + 4] + t * t * t * p[k + 6] - 0.5;
        const x = at(0);
        const y = at(1);
        points.push([(Math.atan2(y, x) + TAU) % TAU, Math.hypot(x, y)]);
      }
    }
    points.sort((a, b) => a[0] - b[0]);
    points.push([points[0][0] + TAU, points[0][1]]);
    points.unshift([points[points.length - 2][0] - TAU, points[points.length - 2][1]]);
    radii = new Float64Array(SAMPLES);
    for (let i = 0, j = 0; i < SAMPLES; i++) {
      const angle = (i / SAMPLES) * TAU;
      while (points[j + 1][0] < angle) j++;
      const [a, ra] = points[j];
      const [b, rb] = points[j + 1];
      radii[i] = b - a < 1e-9 ? ra : ra + ((rb - ra) * (angle - a)) / (b - a);
    }
    radiiCache.set(name, radii);
    return radii;
  }

  // Walks the outline between two shapes, through the midpoints of its samples so it stays smooth at any size.
  function walk(from, to, t, { cx = 500, cy = 500, size = 1000, turn = 0 }, move, curve) {
    const a = radiiOf(from);
    const b = radiiOf(to);
    const cos = Math.cos(turn) * size;
    const sin = Math.sin(turn) * size;
    const spot = (i) => {
      const k = i % SAMPLES;
      const r = a[k] + (b[k] - a[k]) * t;
      const x = COS[k] * r;
      const y = SIN[k] * r;
      return [cx + x * cos - y * sin, cy + x * sin + y * cos];
    };
    let [px, py] = spot(0);
    let [nx, ny] = spot(1);
    move((px + nx) / 2, (py + ny) / 2);
    for (let i = 1; i <= SAMPLES; i++) {
      [px, py] = [nx, ny];
      [nx, ny] = spot(i + 1);
      curve(px, py, (px + nx) / 2, (py + ny) / 2);
    }
  }

  function blendShape(from, to, t) {
    const b = radiiOf(to);
    return radiiOf(from).map((r, i) => r + (b[i] - r) * t);
  }

  function shapePath(from, to, t, at = {}) {
    const digits = (at.size ?? 1000) > 400 ? 1 : 2;
    const text = (...values) => values.map((value) => value.toFixed(digits)).join(' ');
    let d = '';
    walk(from, to, t, at, (x, y) => (d = `M${text(x, y)}`), (...points) => (d += `Q${text(...points)}`));
    return `${d}Z`;
  }

  function traceShape(ctx, from, to, t, at) {
    ctx.beginPath();
    walk(from, to, t, at, (x, y) => ctx.moveTo(x, y), (...points) => ctx.quadraticCurveTo(...points));
    ctx.closePath();
  }

  globalThis.FlClashForms = { shapePath, traceShape, blendShape };
})();
