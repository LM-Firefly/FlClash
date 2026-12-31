(() => {
  'use strict';

  const { traceShape, blendShape } = globalThis.FlClashForms;
  const TAU = Math.PI * 2;
  const unit = (value) => Math.min(Math.max(value, 0), 1);
  const lerp = (a, b, t) => a + (b - a) * t;
  const smooth = (value) => {
    const t = unit(value);
    return t * t * (3 - 2 * t);
  };

  // The outlines of Google Sans Flex at weight 700 and full roundness, 2000 units to the em with y up. As paths the word
  // stays sharp however far the view goes into it.
  const GLYPHS = {
    C: 'M816 -34Q491 -34 279 179Q66 392 66 718Q66 1044 279 1255Q492 1466 816 1466Q915 1466 1009 1441Q1103 1416 1179 1371Q1255 1326 1291 1288Q1345 1236 1348 1172Q1351 1109 1307 1062L1308 1063Q1261 1014 1199 1014Q1136 1015 1094 1052Q1066 1080 1024 1105Q982 1130 932 1143Q881 1157 818 1157Q635 1157 512 1036Q388 915 388 719Q388 524 510 400Q633 276 817 276Q882 276 939 293Q996 309 1041 339Q1086 368 1107 389Q1158 433 1218 434Q1278 434 1327 388H1327Q1374 344 1372 278Q1370 212 1322 162Q1274 111 1196 64Q1117 17 1020 -8Q922 -34 816 -34Z',
    o: 'M617 -34Q371 -34 212 122Q53 278 53 514Q53 756 213 910Q372 1064 617 1064Q862 1064 1021 909Q1180 754 1180 514Q1180 278 1022 122Q863 -34 617 -34ZM617 231Q727 231 801 310Q876 390 876 515Q876 641 801 720Q726 800 617 800Q506 800 432 720Q358 641 358 515Q358 390 432 310Q506 231 617 231Z',
    n: 'M116 142V896Q116 957 160 1002Q204 1047 266 1047Q328 1047 372 1004Q416 962 416 904V840L385 881H422Q472 967 566 1016Q660 1064 760 1064Q931 1064 1030 960Q1130 856 1130 680V142Q1130 75 1084 29Q1038 -17 973 -17H974Q909 -17 862 29Q816 75 816 142V606Q816 704 769 755Q722 806 631 806Q544 806 486 741Q429 676 429 579V142Q429 75 383 29Q337 -17 272 -17H273Q208 -17 162 29Q116 75 116 142Z',
    c: 'M601 -34Q362 -34 207 120Q53 274 53 515Q53 758 207 911Q361 1064 603 1064Q764 1064 878 1000Q992 936 1036 848Q1066 788 1046 730Q1026 674 968 652V652Q920 632 874 648Q828 663 804 704Q778 747 730 774Q681 800 611 800Q505 800 431 722Q356 644 356 517Q356 390 430 310Q504 231 610 231Q682 231 732 260Q781 288 808 328Q836 370 879 384Q923 399 969 385H968Q1030 365 1053 311Q1076 257 1053 203Q1011 113 892 40Q773 -34 601 -34Z',
    r: 'M273 -17Q208 -17 162 29Q116 75 116 142V896Q116 958 160 1002Q204 1047 265 1047H264Q326 1047 370 1004Q414 962 414 904V835L383 873H420Q451 958 529 1012Q606 1064 695 1064Q716 1064 731 1062Q746 1060 759 1056Q806 1042 834 1004Q861 966 861 906V905Q861 842 816 801Q772 760 710 778Q696 783 684 785Q672 787 657 787Q558 787 494 715Q429 643 429 526V142Q429 75 383 29Q337 -17 272 -17Z',
    d: 'M531 -34Q324 -34 188 115Q53 264 53 512Q53 758 192 911Q331 1064 544 1064Q644 1064 727 1022Q810 981 853 915L857 914V1292Q857 1358 902 1403Q948 1449 1012 1449Q1076 1449 1122 1403Q1167 1358 1167 1292V137Q1167 77 1123 30Q1079 -16 1013 -16Q954 -16 911 20Q868 57 868 104V180L901 130H864Q819 55 730 10Q640 -34 531 -34ZM612 229Q720 229 792 309Q863 390 863 515Q863 641 791 721Q719 800 612 800Q504 800 431 721Q359 642 359 514Q359 388 431 308Q504 229 612 229Z',
  };
  const WORD = [['C', 0], ['o', 1298], ['n', 2413], ['c', 3527], ['o', 4543], ['r', 5658], ['d', 6397]];
  const WORD_WIDTH = 7560;
  const EYE = { x: 5160, y: 515, r: 259 };

  const LAYERS = [
    { size: 3.1, alpha: 0.1, forms: ['cookie12', 'cookie12'], turn: 0.05, by: 1.5, depth: 5 },
    { size: 2.36, alpha: 0.13, forms: ['clover8', 'sunny'], turn: -0.08, by: -2.4, depth: 10 },
    { size: 1.72, alpha: 0.24, forms: ['softBurst', 'clover8'], turn: 0.13, by: 3.2, depth: 16 },
  ];
  const TRACKS = [-1, 0, 1];
  const DASH = [16, 19];

  // The start of a cubic up to t, by de Casteljau.
  function headOf([a, b, c, d], t) {
    const mix = (p, q) => [lerp(p[0], q[0], t), lerp(p[1], q[1], t)];
    const ab = mix(a, b);
    const bc = mix(b, c);
    const cd = mix(c, d);
    const abc = mix(ab, bc);
    return [a, ab, abc, mix(abc, mix(bc, cd))];
  }

  function lengthOf(points) {
    let long = 0;
    let [px, py] = points[0];
    for (let i = 1; i <= 24; i++) {
      const [, , , [x, y]] = headOf(points, i / 24);
      long += Math.hypot(x - px, y - py);
      [px, py] = [x, y];
    }
    return long;
  }

  // Three tracks side by side along a lane, kept apart along its normal so they do not close up where it is steep.
  function laneAcross([ax, ay], [bx, by], gap, share = 1) {
    const slope = Math.atan2(2 * (by - ay), bx - ax);
    const mid = (ax + bx) / 2;
    return TRACKS.map((track) => {
      const off = track * gap;
      const dx = ((-8 * Math.sin(slope)) / 6) * off;
      const dy = ((8 * Math.cos(slope) - 2) / 6) * off;
      const points = [[ax, ay + off], [mid + dx, ay + dy], [mid + dx, by + dy], [bx, by + off]];
      return share < 1 ? headOf(points, share) : points;
    });
  }

  // The same from a row beside the core into its top or bottom, for a screen too narrow to go across.
  function laneAround([ax, ay], [bx, by], gap, { share = 1, back = false } = {}) {
    const down = by > ay ? 1 : -1;
    const tracks = TRACKS.map((track) => {
      const off = track * gap;
      const x = bx - off * down * (back ? -1 : 1);
      const points = [[ax, ay + off], [x, ay + off], [x, lerp(ay, by, 0.25)], [x, by]];
      if (back) points.reverse();
      return share < 1 ? headOf(points, share) : points;
    });
    // The tracks of a bend differ in length, so on the way in they count their dashes back from the core.
    if (!back) for (const track of tracks) track.shift = lengthOf(tracks[1]) - lengthOf(track);
    return tracks;
  }

  function create(canvas) {
    const ctx = canvas.getContext('2d');
    const letters = WORD.map(([letter, x]) => ({ path: new Path2D(GLYPHS[letter]), x }));
    const ink = getComputedStyle(canvas);
    const flowed = new Float64Array(16);
    let w = 0;
    let h = 0;
    let dpr = 1;
    let field = '';
    let paper = '';
    let stale = true;
    let settled = 0;

    function resize(width, height) {
      const next = Math.min(devicePixelRatio || 1, 2);
      if (width === w && height === h && next === dpr) return;
      [w, h, dpr] = [width, height, next];
      canvas.width = Math.round(w * dpr);
      canvas.height = Math.round(h * dpr);
    }

    // Reading a color brings the styles up to date, so the canvas asks for its own only while they may change.
    function refresh() {
      settled = performance.now() + 900;
      stale = true;
    }

    function begin() {
      // A window can move to another screen without an event that says so.
      resize(w, h);
      if (stale) {
        stale = performance.now() < settled;
        field = ink.getPropertyValue('--primary');
        paper = ink.getPropertyValue('--on-primary');
      }
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, w, h);
      ctx.globalAlpha = 1;
      ctx.lineCap = 'round';
    }

    // The word, then through its second o onto `hub`. Returns the place of that o and the size a shape inside it can have.
    function word({ zoom, enter, hub }) {
      const small = Math.min(w * 0.86, h * 1.7) / WORD_WIDTH;
      const far = Math.hypot(Math.max(hub.x, w - hub.x), Math.max(hub.y, h - hub.y));
      const k = small * ((far * 1.04) / EYE.r / small) ** smooth(zoom);
      const pull = smooth(zoom * 1.7);
      const rise = (i) => ((1 - smooth(enter * 1.4 - i * 0.06)) * 0.2 - (1 - enter) * 0.36) * h;
      const x = lerp((w - WORD_WIDTH * small) / 2 + EYE.x * small, hub.x, pull);
      const y = lerp(h * 0.5, hub.y, pull);
      ctx.fillStyle = paper;
      letters.forEach((letter, i) => {
        ctx.setTransform(dpr * k, 0, 0, -dpr * k, dpr * (x + (letter.x - EYE.x) * k), dpr * (y + EYE.y * k + rise(i)));
        ctx.fill(letter.path);
      });
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      return { x, y: y + rise(4), room: (EYE.r * k * 0.8) / 0.46 };
    }

    function lane(tracks, grow, lit, alpha, fine, index, step) {
      flowed[index] += step * lerp(0.045, 0.17, lit);
      ctx.setLineDash(DASH);
      ctx.lineWidth = lerp(3.5, 6.5, lit) * fine;
      ctx.globalAlpha = lerp(0.3, 1, lit) * alpha;
      for (const track of tracks) {
        const [a, b, c, d] = grow < 1 ? headOf(track, grow) : track;
        ctx.lineDashOffset = (track.shift ?? 0) - flowed[index];
        ctx.beginPath();
        ctx.moveTo(...a);
        ctx.bezierCurveTo(...b, ...c, ...d);
        ctx.stroke();
      }
      ctx.setLineDash([]);
    }

    function gate(track, lit, alpha, fine) {
      const [, , c, d] = track;
      const long = Math.hypot(d[0] - c[0], d[1] - c[1]) || 1;
      const [dx, dy] = [((d[0] - c[0]) / long) * fine, ((d[1] - c[1]) / long) * fine];
      ctx.lineWidth = 7 * fine;
      ctx.globalAlpha = lerp(0.4, 1, lit) * alpha;
      ctx.beginPath();
      ctx.moveTo(d[0] + dx * 15 - dy * 21, d[1] + dy * 15 + dx * 21);
      ctx.lineTo(d[0] + dx * 15 + dy * 21, d[1] + dy * 15 - dx * 21);
      ctx.stroke();
    }

    // The core with its layers and the lanes in and out of it. `side` moves it over to the figures: the outer layer
    // becomes the reference, the core Concord's share of it, both the same shape so their areas compare.
    function engine(s) {
      const { x, y, u, step, side } = s;
      ctx.strokeStyle = ctx.fillStyle = paper;
      const [first, ...others] = LAYERS;
      const layer = (spec) => {
        const size = Math.min(spec.size * u, s.room);
        ctx.globalAlpha = spec.alpha * (1 - side);
        traceShape(ctx, spec.forms[0], spec.forms[1], s.drift, {
          cx: x + s.lean[0] * spec.depth,
          cy: y + s.lean[1] * spec.depth,
          size: lerp(size, s.reference * 0.9, side),
          turn: s.time * spec.turn + s.at * spec.by,
        });
        ctx.fill();
      };
      const common = s.time * 0.09 + s.at * 2;
      const even = (turn) => {
        const gap = (((turn - common) % TAU) + TAU) % TAU;
        return common + (gap > Math.PI ? gap - TAU : gap) * (1 - side);
      };
      ctx.globalAlpha = lerp(first.alpha, 0.26, side);
      const outer = {
        cx: x + s.lean[0] * first.depth * (1 - side),
        cy: y + s.lean[1] * first.depth * (1 - side),
        size: lerp(Math.min(first.size * u, s.room), s.reference, side),
        turn: even(s.time * first.turn + s.at * first.by),
      };
      const figure = side > 0 && side < 1 ? blendShape(...s.form) : s.form[0];
      const [from, to, t] = side < 1 ? ['cookie12', figure, side] : s.form;
      traceShape(ctx, from, to, t, outer);
      ctx.fill();
      if (side < 1) others.forEach(layer);

      if (s.lanes && side < 1) {
        const alpha = 1 - unit(side * 2.4);
        s.lanes.forEach(({ into, out, stopped }, i) => {
          lane(into, s.grow[0], s.lit[0][i], alpha, s.fine, i, step);
          lane(out, s.grow[1], s.lit[1][i], alpha, s.fine, i + 8, step);
          if (stopped && s.grow[1] === 1) gate(out[1], s.lit[1][i], alpha, s.fine);
        });
      }

      ctx.globalAlpha = 1;
      const inner = {
        cx: lerp(x + s.lean[0] * 22, x, side),
        cy: lerp(y + s.lean[1] * 22, y, side),
        size: lerp(Math.min(1.1 * u * s.beat, s.room * 0.5), s.reference * Math.sqrt(s.share), side),
        turn: even(s.at * 5),
      };
      const [a, b, k] = side <= 0 ? s.core : side < 1 ? [blendShape(...s.core), figure, side] : s.form;
      traceShape(ctx, a, b, k, inner);
      ctx.fill();
      if (side > 0.6) {
        traceShape(ctx, from, to, t, outer);
        ctx.lineWidth = 2.5;
        for (const [color, alpha] of [[paper, 1], [field, 0.5]]) {
          ctx.strokeStyle = color;
          ctx.globalAlpha = (alpha * (side - 0.6)) / 0.4;
          ctx.stroke();
        }
      }
    }

    return { resize, refresh, begin, word, engine };
  }

  globalThis.FlClashCore = { create, laneAcross, laneAround };
})();
