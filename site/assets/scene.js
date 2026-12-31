(() => {
  'use strict';

  const root = document.documentElement;
  const $ = (selector, scope = document) => scope.querySelector(selector);
  const $$ = (selector, scope = document) => [...scope.querySelectorAll(selector)];
  const { PERF, signedPercent, translate, fillText } = globalThis.FlClashSite;
  const { create: createDash } = globalThis.FlClashDash;
  const { shapePath } = globalThis.FlClashForms;
  const { create: createEngine, laneAcross, laneAround } = globalThis.FlClashCore;
  const stillQuery = matchMedia('(prefers-reduced-motion: reduce)');
  const darkQuery = matchMedia('(prefers-color-scheme: dark)');
  const live = root.classList.contains('js') && !stillQuery.matches;
  root.classList.toggle('live', live);

  const TAU = Math.PI * 2;
  const unit = (value) => Math.min(Math.max(value, 0), 1);
  const lerp = (a, b, t) => a + (b - a) * t;
  const smooth = (value) => {
    const t = unit(value);
    return t * t * (3 - 2 * t);
  };
  const span = (value, from, to) => unit((value - from) / (to - from));
  // Flutter's easeOutBack, the curve the app's start button morphs on.
  const easeOutBack = (t) => 1 + 2.70158 * (t - 1) ** 3 + 1.70158 * (t - 1) ** 2;
  const easeOut = (t) => 1 - (1 - t) ** 4;

  function setText(node, key) {
    node.dataset.i18n = key;
    fillText(node, translate(root.lang.startsWith('zh') ? 'zh' : 'en', key));
  }

  function showView(list, at) {
    [...list.children].forEach((view, i) => {
      if (view.classList.contains('on') === (i === at)) return;
      view.classList.toggle('on', i === at);
      $('button', view).setAttribute('aria-pressed', String(i === at));
    });
  }

  function wireViews(list, onPick) {
    list.addEventListener('click', (event) => {
      const view = event.target.closest('.view');
      if (view) onPick([...list.children].indexOf(view));
    });
  }

  // ---- Glyphs ----------------------------------------------------------------------------------------------------

  function write(path, d) {
    if (path.getAttribute('d') !== d) path.setAttribute('d', d);
  }

  function drawForm(svg, from, to = from, t = 0) {
    write(svg.firstElementChild, shapePath(from, to, t));
  }

  // AppGlyphs.playPause in lib/ui/icons/app_glyphs.dart, on its 24-unit grid: the play corners, and each half of
  // play beside the pause bar it folds into.
  const PLAY = [[8.3, 5.6], [18.8, 12], [8.3, 18.4]];
  const PLAY_HALVES = [
    [[[8.3, 5.6], [18.8, 12], [18.8, 12], [8.3, 12]], [[5.9, 6.9], [18.1, 6.9], [18.1, 9.1], [5.9, 9.1]]],
    [[[8.3, 12], [18.8, 12], [18.8, 12], [8.3, 18.4]], [[5.9, 14.9], [18.1, 14.9], [18.1, 17.1], [5.9, 17.1]]],
  ];

  function roundedPolygon(points, radius) {
    let d = '';
    points.forEach(([x, y], i) => {
      const [px, py] = points[(i + points.length - 1) % points.length];
      const [nx, ny] = points[(i + 1) % points.length];
      const before = Math.hypot(px - x, py - y);
      const after = Math.hypot(nx - x, ny - y);
      let cut = 0;
      if (before > 1e-6 && after > 1e-6) {
        const cos = ((px - x) * (nx - x) + (py - y) * (ny - y)) / (before * after);
        const half = Math.acos(Math.min(1, Math.max(-1, cos))) / 2;
        cut = Math.min(radius / Math.tan(half), before / 2, after / 2);
      }
      const at = (...values) => values.map((value) => value.toFixed(2)).join(' ');
      d +=
        `${i ? 'L' : 'M'}${at(x + ((px - x) / (before || 1)) * cut, y + ((py - y) / (before || 1)) * cut)}` +
        `Q${at(x, y, x + ((nx - x) / (after || 1)) * cut, y + ((ny - y) / (after || 1)) * cut)}`;
    });
    return `${d}Z`;
  }

  function playPausePath(progress) {
    const fold = unit(progress);
    const angle = (Math.PI / 2) * progress;
    const cos = Math.cos(angle);
    const sin = Math.sin(angle);
    const turned = ([x, y]) => [12 + (x - 12) * cos - (y - 12) * sin, 12 + (x - 12) * sin + (y - 12) * cos];
    if (fold === 0) return roundedPolygon(PLAY.map(turned), 1.2);
    return PLAY_HALVES.map(([half, bar]) =>
      roundedPolygon(half.map(([x, y], i) => turned([lerp(x, bar[i][0], fold), lerp(y, bar[i][1], fold)])), 1.2),
    ).join('');
  }

  // ---- Page metrics and the frame loop ---------------------------------------------------------------------------

  // `scroll` is where the page is, `y` follows it. It is kept from the scroll event, as reading scrollY after a write
  // lays the page out once more. `h` is the height of a pin, which a phone's toolbar does not change, and `view` what the
  // toolbar leaves of it. `pace` is how far `y` stays behind, in ms.
  const page = { w: 0, h: 0, view: 0, scroll: 0, y: 0, wide: true, time: 0, step: 0, pace: 70 };
  const scenes = [];
  const tweens = new Set();
  let frame = 0;
  let lastTime = 0;

  function topOf(node) {
    return node.getBoundingClientRect().top + scrollY;
  }

  const screenNow = () => (live ? $('.pin').offsetHeight : innerHeight);

  function measure() {
    page.w = root.clientWidth;
    page.h = screenNow();
    page.view = innerHeight;
    page.wide = page.w >= 900;
    for (const scene of scenes) {
      scene.top = topOf(scene.el);
      scene.height = scene.el.offsetHeight;
      const travel = Math.max(scene.height - page.h, 0);
      scene.places = scene.items
        ? Array.from({ length: scene.items }, (_, i) => (i * (travel - TAIL)) / (scene.items - 1))
        : (scene.stops ?? []).map((p) => p * travel);
    }
    // A scene reads its places and returns what it writes, so that no write comes between two reads.
    const writes = scenes.map((scene) => scene.measure?.());
    for (const write of writes) write?.();
    draw(true);
    if (running().length) wake();
  }

  function play(scene, all) {
    const past = page.y - scene.top;
    if (scene.items) return scene.update(follow(scene, all), past);
    const travel = scene.height - page.h;
    scene.update(live && travel > 0 ? unit(past / travel) : scene.still ?? 0, past);
  }

  // The screen is at `scroll` while `y` is still on its way, so what lies between the two is in view as well.
  function near(top, height) {
    const { y, scroll, h } = page;
    return top < Math.max(y, scroll) + h * 1.2 && top + height > Math.min(y, scroll) - h * 0.2;
  }

  function draw(all) {
    for (const scene of scenes) {
      if (all || near(scene.top, scene.height)) play(scene, all);
      else scene.item = null;
    }
    chrome(all);
  }

  // A scene that moves by itself keeps the loop going while it is on screen.
  function running() {
    return scenes.filter(
      (scene) => live && (scene.moves || scene.busy) && scene.top < page.y + page.h && scene.top + scene.height > page.y,
    );
  }

  const paceHere = () => scenes.findLast((scene) => scene.top <= page.y + page.h * 0.5)?.pace ?? 70;

  function tick(time) {
    // What goes on by itself needs no more than 60 frames a second, whatever the screen can do.
    if (lastTime && time - lastTime < 14 && page.y === page.scroll && !tweens.size && !running().some(({ busy }) => busy === 2)) {
      frame = requestAnimationFrame(tick);
      return;
    }
    const step = Math.min(time - (lastTime || time - 16), 64);
    const first = !lastTime;
    lastTime = time;
    page.step = step;
    page.time += step;
    const from = page.y;
    const gap = page.scroll - page.y;
    page.pace += (paceHere() - page.pace) * (1 - Math.exp(-step / 160));
    page.y = live && Math.abs(gap) > 0.4 && Math.abs(gap) < page.h * 3 ? page.y + gap * (1 - Math.exp(-step / page.pace)) : page.scroll;
    for (const tween of tweens) tween(time);
    if (first || tweens.size || page.y !== from) draw(false);
    else {
      const own = running();
      own.forEach((scene) => play(scene));
      if (own.includes(themeScene)) paintTheme();
    }
    page.step = 0;
    if (tweens.size || page.y !== page.scroll || running().length) frame = requestAnimationFrame(tick);
    else frame = lastTime = 0;
  }

  function wake() {
    if (!frame) frame = requestAnimationFrame(tick);
  }

  function tween(duration, onStep) {
    let begun = 0;
    const run = (time) => {
      begun ||= time;
      const t = unit((time - begun) / duration);
      onStep(t);
      if (t === 1) tweens.delete(run);
    };
    if (!live) {
      onStep(1);
      return () => {};
    }
    tweens.add(run);
    wake();
    return () => tweens.delete(run);
  }

  function scene(el, spec) {
    const own = { el, top: 0, height: 0, places: [], item: null, busy: 0, ...spec };
    scenes.push(own);
    if (own.items) el.style.setProperty('--items', own.items);
    return own;
  }

  // ---- One item at a time ----------------------------------------------------------------------------------------

  // The last item rests this many px before its pin leaves, so the next section's edge is not in view yet.
  const TAIL = 56;

  // A value on its way to another by the clock. Sent elsewhere before it is there, it goes on from where it is, at the
  // speed it has.
  class Glide {
    constructor(at) {
      this.set(at);
    }

    set(at) {
      this.at = this.from = this.to = at;
      this.speed = this.push = this.spent = this.ms = 0;
      this.next = null;
    }

    go(to, { ms = 0, after = 0, even = false }) {
      if (this.next?.to === to) return;
      this.next = to === this.to ? null : { to, ms, even, wait: after };
    }

    // Returns 2 while it moves, 1 while it waits or moves evenly, as time passing by, and 0 at rest.
    step(by) {
      if (this.next && (this.next.wait -= by) <= 0) {
        const { to, ms, even } = this.next;
        const reach = 3 * Math.abs(to - this.at);
        Object.assign(this, { from: this.at, to, ms, even, spent: 0, next: null });
        this.push = Math.min(Math.max(this.speed * ms, -reach), reach);
      }
      if (this.at !== this.to || this.spent < this.ms) {
        this.spent += by;
        const { from, to, push, ms, even } = this;
        const t = ms ? unit(this.spent / ms) : 1;
        const far = to - from;
        this.at = t === 1 ? to : even ? from + far * t : from + far * t * t * (3 - 2 * t) + push * t * (1 - t) ** 2;
        this.speed = t === 1 ? 0 : (even ? far : 6 * far * t * (1 - t) + push * (1 - t) * (1 - 3 * t)) / ms;
      }
      if (this.spent < this.ms) return this.even ? 1 : 2;
      return this.next ? 1 : 0;
    }
  }

  // Where a value stands at each item of a scene: a number, or `{ to, ms, after }` for one that gets there in its own
  // time. With `play` it starts from `to` and goes on to there by itself, once the section has come in.
  function cue(ms, ...stands) {
    return { glide: new Glide(0), stands: stands.map((stand) => ({ ms, ...(typeof stand === 'number' ? { to: stand } : stand) })) };
  }

  // The way a scroll goes, it picks the next item a quarter of the way there, and turning round takes a tenth: resting
  // anywhere in between, the item stays.
  const EARLY = 0.25;
  const TURN = 0.1;

  function itemAt(own, at) {
    if (own.item === null) Object.assign(own, { way: 1, turn: at });
    else if ((at - own.turn) * own.way < -TURN) Object.assign(own, { way: -own.way, turn: at });
    else if ((at - own.turn) * own.way > 0) own.turn = at;
    const item = own.way > 0 ? Math.max(own.item ?? 0, Math.floor(at + 1 - EARLY)) : Math.min(own.item, Math.ceil(at - 1 + EARLY));
    return Math.min(Math.max(item, 0), own.items - 1);
  }

  // The scroll only picks the item; what is drawn then goes to it through the cues.
  function follow(own, all) {
    const cues = Object.entries(own.cues);
    const fresh = own.item === null;
    const at = live ? (page.scroll - own.top) / own.places[1] : own.still ?? 0;
    const item = itemAt(own, at);
    const now = { item, fresh, moved: all || item !== own.item };
    if (item !== own.item) {
      own.item = item;
      own.played = !live;
      for (const [, { glide, stands }] of cues) {
        const stand = stands[item];
        if (fresh) glide.set(stand.to);
        else if (!stand.play) glide.go(stand.to, stand);
      }
    }
    const last = own.top + own.places.at(-1);
    if (!own.played && page.scroll > own.top - page.h / 2 && page.scroll < last + page.h / 2) {
      own.played = true;
      for (const [, { glide, stands }] of cues) if (stands[item].play) glide.go(stands[item].play.to, stands[item].play);
    }
    own.busy = 0;
    for (const [name, { glide }] of cues) {
      const before = glide.at;
      own.busy = Math.max(own.busy, glide.step(page.step));
      now[name] = glide.at;
      now.moved ||= glide.at !== before;
    }
    return now;
  }

  // Stops stand more than a screen apart, as closer ones would also hold a slow scroll.
  const halts = [];

  function buildStops() {
    if (!live) return;
    const host = document.createElement('div');
    host.className = 'stops';
    host.setAttribute('aria-hidden', 'true');
    for (const own of scenes) {
      for (let i = 0; i < (own.items ?? own.stops?.length ?? 0); i++) halts.push({ own, i, node: host.appendChild(document.createElement('i')) });
    }
    document.body.append(host);
  }

  function placeStops() {
    for (const { own, i, node } of halts) {
      const top = `${Math.round(own.top + own.places[i] + page.h / 2)}px`;
      if (node.style.top !== top) node.style.top = top;
    }
  }

  function seek(el, i) {
    const own = scenes.find((entry) => entry.el === el);
    scrollTo({ top: own.top + own.places[i], behavior: 'smooth' });
  }

  // ---- Theme -----------------------------------------------------------------------------------------------------

  const ACCENTS = ['vermilion', 'blue', 'purple', 'pink', 'orange', 'yellow', 'green', 'graphite'];
  const SWATCH_FORMS = ['cookie9', 'clover', 'sunny', 'flower', 'cookie6', 'softBurst', 'clover8', 'cookie12'];
  // The theme section goes through colors of its own until the reader picks one; from there each item takes the next one
  // in the row. `item` is the one the color was picked at, and `shown` the color the section has come to.
  const theme = { picked: null, item: 0, shown: 'purple', style: 'vivid', mode: 'system' };

  function isDark() {
    return theme.mode === 'system' ? darkQuery.matches : theme.mode === 'dark';
  }

  // A section wears one color from the start, and only the bar, the rail and the theme section change theirs on the
  // way: a color that changes around a section restyles all of it, in the middle of a scroll.
  function wear(node, accent) {
    if (node.dataset.accent !== accent) node.dataset.accent = accent;
    if (node.dataset.style !== theme.style) node.dataset.style = theme.style;
  }

  function pick(accent) {
    theme.picked = accent;
    theme.item = themeScene.item ?? 0;
  }

  function colorOf(item) {
    if (!theme.picked) return COLOR_WALK[item];
    return ACCENTS[(ACCENTS.indexOf(theme.picked) + item - theme.item + ACCENTS.length) % ACCENTS.length];
  }

  // A picked color is the whole page's, and stays the one the theme section was left with.
  const wornBy = (step) => (theme.picked ? theme.shown : step);

  // What is out of view takes a new color one section a frame, as all of them at once would drop one. The root alone
  // drops one, so it waits until the page rests; nothing of it shows before.
  function paintTheme(all) {
    const aside = [];
    for (const { el, step, top, height } of zones) {
      const accent = step === null ? skinAt(page.w / 2, page.h / 2) : wornBy(step);
      if (all || step === null || near(top, height)) wear(el, accent);
      else if (el.dataset.accent !== accent) aside.push([el, accent]);
    }
    const late = theme.picked && root.dataset.accent !== theme.shown;
    if (aside.length) wear(...aside[0]);
    else if (theme.picked && (all || (late && page.y === page.scroll && dressed.length === 1))) wear(root, theme.shown);
    if (core.worn !== core.el.dataset.accent) {
      core.worn = core.el.dataset.accent;
      core.engine.refresh();
    }
    for (const { node, x, y } of preview.parts) wear(node, skinAt(x, y));
    const here = zones.findLast(({ top }) => top <= page.y + page.h * 0.5) ?? zones[0];
    wear(bar, here.step === null ? skinAt(page.w / 2, 0) : wornBy(here.step));
    wear(rail, here.step === null ? skinAt(page.w / 2, page.h) : wornBy(here.step));
    if (theme.checked !== theme.shown) {
      theme.checked = theme.shown;
      for (const swatch of $$('.swatch')) swatch.setAttribute('aria-checked', String(swatch.dataset.accent === theme.shown));
    }
    if (aside.length || late) themeScene.busy = 2;
  }

  // Only what is on screen eases to a new theme. The scroll keeps it marked, as the system changes its mode before any
  // script hears of it. In the theme section the color that fills the screen eases, and the parts on it do so by themselves.
  function easeOnScreen() {
    const { y, h } = page;
    for (const { el, step, top, height } of zones) el.classList.toggle('eases', step !== null && top < y + h && top + height > y);
  }

  function repaint() {
    paintTheme(true);
    core.engine.refresh();
    if (!live) paintStill();
  }

  function checkRadio(group, value) {
    for (const button of group.children) {
      const on = button.dataset.value === value;
      button.setAttribute('aria-checked', String(on));
      button.tabIndex = on ? 0 : -1;
    }
  }

  function wireRadio(group, onPick) {
    group.addEventListener('click', (event) => {
      const button = event.target.closest('[role="radio"]');
      if (button) onPick(button.dataset.value ?? button.dataset.accent);
    });
    group.addEventListener('keydown', (event) => {
      const by = { ArrowLeft: -1, ArrowUp: -1, ArrowRight: 1, ArrowDown: 1 }[event.key];
      if (!by) return;
      event.preventDefault();
      const all = $$('[role="radio"]', group);
      const next = all[(all.indexOf(document.activeElement) + by + all.length) % all.length];
      next.focus();
      next.click();
    });
  }

  // ---- Hero: the start button opens into the core -----------------------------------------------------------------

  const hero = {
    button: $('#start'),
    glyph: $('#start-glyph'),
    portal: $('#portal'),
    halo: $('#halo'),
    copy: $('#hero-copy'),
    hint: $('#scroll-hint'),
    chip: $('#run-chip'),
    letters: $$('#word span'),
    forms: $$('.hero .form[data-form]'),
    running: 0,
    on: false,
    touched: false,
  };
  // The core slides over the hero's last screen, so the button has opened by the time it comes in.
  const HERO_PACE = 1.26;
  let heroAt = 0;

  function setRunning(on) {
    if (hero.on === on) return;
    hero.on = on;
    root.classList.toggle('running', on);
    hero.button.setAttribute('aria-pressed', String(on));
    hero.button.dataset.i18nLabel = on ? 'stopLabel' : 'startLabel';
    hero.button.setAttribute('aria-label', translate(root.lang.startsWith('zh') ? 'zh' : 'en', hero.button.dataset.i18nLabel));
    setText($('span', hero.chip), on ? 'running' : 'stopped');
    hero.stop?.();
    const from = hero.running;
    hero.stop = tween(520, (t) => {
      hero.running = lerp(from, on ? 1 : 0, easeOutBack(t));
      drawHero(heroAt);
    });
  }

  function drawHero(p) {
    heroAt = p;
    const { w, h } = page;
    const box = hero.box;
    if (!box) return;
    const open = live ? smooth(span(p, 0.06, 0.8)) : 0;
    const cover = (Math.hypot(w, h) / 0.86) * 1.04;
    const size = box.size * (cover / box.size) ** open;
    const cx = lerp(box.x, w / 2, open);
    const cy = lerp(box.y, h / 2, open);
    const turn = p * 1.7 + hero.running * 0.35;
    const full = open > 0.995;
    if (live) {
      hero.portal.style.clipPath = full
        ? 'none'
        : `path("${shapePath('circle', 'cookie9', hero.running, { cx, cy, size, turn })}")`;
    }
    hero.glyph.setAttribute('d', playPausePath(hero.running));
    hero.button.style.transform = `scale(${lerp(1, 2.4, open).toFixed(3)})`;
    hero.button.style.opacity = 1 - span(open, 0.02, 0.26);
    hero.button.style.visibility = open > 0.3 ? 'hidden' : '';
    const haloSize = lerp(1, 1.12, unit(hero.running)) * (1 + open * 2.6);
    hero.halo.style.transform = `translate(-50%,-50%) scale(${haloSize.toFixed(3)}) rotate(${(-p * 80 + hero.running * 30).toFixed(1)}deg)`;
    hero.halo.style.opacity = 1 - span(open, 0.3, 0.6);
    if (!live) return;
    const away = span(p, 0, 0.5);
    hero.copy.style.transform = `translateY(${(-away * h * 0.34).toFixed(1)}px)`;
    hero.copy.style.opacity = 1 - span(p, 0.1, 0.3);
    hero.copy.style.visibility = p > 0.32 ? 'hidden' : '';
    hero.hint.style.opacity = hero.chip.style.opacity = 1 - span(p, 0.01, 0.1);
    hero.hint.style.visibility = p > 0.12 ? 'hidden' : '';
    hero.letters.forEach((letter, i) => {
      letter.style.transform = `translateY(${(-p * h * (0.24 + i * 0.075)).toFixed(1)}px)`;
    });
    hero.forms.forEach((form, i) => {
      const depth = [0.5, 0.85, 1.35][i];
      const sway = [1, -1, 1][i];
      drawForm(form, form.dataset.form, form.dataset.to, smooth(p * 1.4));
      form.style.transform = `translateY(${(-p * h * depth).toFixed(1)}px) rotate(${(p * 120 * sway).toFixed(1)}deg)`;
    });
  }

  scene($('.hero'), {
    still: 0,
    pace: 110,
    measure() {
      const { offsetLeft: x, offsetTop: y, offsetWidth: size } = hero.button;
      hero.box = { x: x + size / 2, y: y + size / 2, size };
      return () => {
        hero.halo.style.left = `${hero.box.x}px`;
        hero.halo.style.top = `${hero.box.y}px`;
        if (live) return;
        hero.button.style.setProperty('--fill', 'var(--primary)');
        hero.button.style.clipPath = `path("${shapePath('circle', 'cookie9', 1, { cx: size / 2, cy: size / 2, size })}")`;
      };
    },
    update(p) {
      const own = p * HERO_PACE;
      if (own > 0.03 && !hero.on && !hero.touched) setRunning(true);
      drawHero(own);
    },
  });
  drawForm(hero.halo, 'cookie12');
  for (const form of hero.forms) drawForm(form, form.dataset.form);
  hero.button.addEventListener('click', () => {
    hero.touched = true;
    setRunning(!hero.on);
  });

  // ---- Core: into the word, through the rules, to the figures ----------------------------------------------------

  const RULES = [
    ['RULE-SET', 'youtube', 'uiStreaming', 0],
    ['IP-CIDR', '149.154.160.0/20', 'uiAuto', 2],
    ['PROCESS-NAME', 'git', 'uiProxy', 1],
    ['DOMAIN-SUFFIX', 'lan', 'flowDirect', 3],
    ['RULE-SET', 'ads', 'flowReject', 4],
  ];
  const REJECT = 4;
  const CORE_FORMS = ['cookie9', 'clover8', 'softBurst', 'clover', 'cookie6', 'cookie12'];

  const METRICS = ['memory', 'cpu', 'throughput'];
  const METRIC_FORMS = ['clover8', 'cookie9', 'sunny'];
  const RULES_AT = 1;
  const METRICS_AT = 2;

  const core = {
    el: $('#core'),
    pin: $('#core-pin'),
    intro: $('#core-intro'),
    flow: $('#core-flow'),
    perf: $('#core-perf'),
    kind: $('#flow-kind'),
    rule: $('#flow-rule'),
    from: $$('#flow-src li'),
    to: $$('#flow-dst li'),
    rows: $$('.perf-row'),
    metrics: $$('#perf-metrics button'),
    engine: createEngine($('#engine')),
    shown: { ...PERF.all },
    set: 'all',
    active: -1,
    lean: [0, 0],
    aim: [0, 0],
  };
  core.rule.innerHTML = '<code></code><b></b>';

  function writeFigures() {
    for (const row of core.rows) {
      const { metric } = row.dataset;
      const figure = $('.perf-fig', row);
      const skipped = PERF[core.set][metric] === null;
      row.classList.toggle('skipped', skipped);
      if (skipped) {
        if (figure.dataset.i18n !== 'perfLinkBound') setText(figure, 'perfLinkBound');
      } else {
        delete figure.dataset.i18n;
        figure.textContent = signedPercent(core.shown[metric]);
      }
    }
  }

  function showPerf(set) {
    if (set === core.set) return;
    core.set = set;
    for (const button of $('#perf-seg').children) {
      const on = button.dataset.value === set;
      button.setAttribute('aria-selected', String(on));
      button.tabIndex = on ? 0 : -1;
    }
    setText($('#perf-scope'), PERF[set].scope);
    const from = { ...core.shown };
    core.stop?.();
    core.stop = tween(400, (t) => {
      for (const metric of METRICS) core.shown[metric] = lerp(from[metric], PERF[set][metric] ?? 0, easeOut(t));
      writeFigures();
      if (!live) paintStill();
    });
  }

  $('#perf-seg').addEventListener('click', (event) => {
    const button = event.target.closest('[role="tab"]');
    if (button) showPerf(button.dataset.value);
  });
  $('#perf-seg').addEventListener('keydown', (event) => {
    const by = { ArrowLeft: -1, ArrowRight: 1 }[event.key];
    if (!by) return;
    event.preventDefault();
    const tabs = [...event.currentTarget.children];
    const next = tabs[(tabs.indexOf(document.activeElement) + by + tabs.length) % tabs.length];
    next.focus();
    showPerf(next.dataset.value);
  });
  $('#perf-metrics').addEventListener('click', (event) => {
    const at = METRICS.indexOf(event.target.closest('[data-metric]')?.dataset.metric);
    if (at >= 0) seek(core.el, METRICS_AT + at);
  });
  if (matchMedia('(hover: hover)').matches) {
    core.pin.addEventListener('pointermove', (event) => {
      core.aim = [event.clientX / page.w - 0.5, event.clientY / page.h - 0.5];
    });
  }

  function show(node, seen, shift = 0) {
    node.style.opacity = seen.toFixed(3);
    node.style.visibility = seen > 0.01 ? 'visible' : 'hidden';
    node.style.transform = shift ? `translateY(${shift.toFixed(1)}px)` : '';
  }

  function placeRule(active, own) {
    core.from.forEach((node, i) => node.classList.toggle('on', i === active));
    core.to.forEach((node, i) => node.classList.toggle('on', i === RULES[active][3] && own > 0.56));
    core.rule.classList.toggle('on', own > 0.3);
    core.kind.classList.toggle('on', own > 0.3);
    if (core.active === active) return;
    core.active = active;
    const [kind, value, exit] = RULES[active];
    core.kind.textContent = kind;
    core.rule.firstChild.textContent = `${kind},${value},`;
    setText(core.rule.lastChild, exit);
  }

  function engineAt(spot, extra) {
    return {
      time: page.time / 1000,
      step: page.step,
      at: 0,
      drift: 0,
      side: 0,
      lean: core.lean,
      room: Infinity,
      reference: 0,
      fine: page.wide ? 1 : 0.62,
      beat: 1,
      grow: [1, 1],
      lanes: core.lanes,
      lit: [[0, 0, 0, 0, 0], [0, 0, 0, 0, 0]],
      core: ['cookie9', 'cookie9', 0],
      form: ['clover8', 'clover8', 0],
      share: 1,
      ...spot,
      ...extra,
    };
  }

  // Without the scroll the same canvas lies under the whole section and holds one drawing of each part.
  function paintStill() {
    core.engine.begin();
    core.engine.engine(engineAt(core.hub));
    core.spots.forEach((spot, i) => {
      const form = [METRIC_FORMS[i], METRIC_FORMS[i], 0];
      core.engine.engine(engineAt(spot, { side: 1, form, share: 1 + core.shown[METRICS[i]] / 100 }));
    });
  }

  const atFigures = (stand) => METRICS.map(() => stand);
  scene(core.el, {
    moves: true,
    items: METRICS_AT + METRICS.length,
    pace: 90,
    cues: {
      zoom: cue(600, 0, 1, ...atFigures(1)),
      intro: cue(180, { to: 1, ms: 300, after: 250 }, 0, ...atFigures(0)),
      flow: cue(180, 0, { to: 1, ms: 400, after: 200 }, ...atFigures(0)),
      perf: cue(180, 0, 0, ...atFigures({ to: 1, ms: 240, after: 60 })),
      part: cue(500, 0, RULES_AT, ...atFigures({ to: METRICS_AT, ms: 320 })),
      into: cue(180, 0, { to: 1, ms: 350, after: 300 }, ...atFigures(1)),
      out: cue(180, 0, { to: 1, ms: 350, after: 400 }, ...atFigures(1)),
      // The rules one after another, the last one left standing.
      rule: cue(
        300,
        { to: 0, after: 200 },
        { to: 0, play: { to: RULES.length - 0.1, ms: RULES.length * 460, after: 750, even: true } },
        ...atFigures({ to: 0, after: 320 }),
      ),
      side: cue(350, 0, 0, ...atFigures(1)),
      metric: cue(280, 0, 0, ...METRICS.keys()),
      turn: cue(350, 0, { to: 0.8, ms: 650 }, ...METRICS.map((_, i) => 1.8 + i * 0.7)),
    },
    measure() {
      core.flow.style.transform = core.perf.style.transform = '';
      const base = core.pin.getBoundingClientRect();
      const boxOf = (node) => {
        const r = node.getBoundingClientRect();
        return { x: r.left - base.left + r.width / 2, y: r.top - base.top + r.height / 2, w: r.width, h: r.height };
      };
      const hub = boxOf($('#flow-core'));
      core.hub = { x: hub.x, y: hub.y, u: hub.w / 1.1 };
      core.lanes = RULES.map(([, , , exit], i) => {
        const from = boxOf(core.from[i]);
        const to = boxOf(core.to[exit]);
        const stopped = exit === REJECT;
        const start = [from.x + from.w / 2 + (page.wide ? 9 : 6), from.y];
        const end = [to.x - to.w / 2 - (page.wide ? 9 : 6), to.y];
        const lane = { stopped };
        const aside = (row) => hub.w * (Math.abs(row - 2) === 2 ? 0.1 : 0.3);
        lane.into =
          page.wide || i === 2
            ? laneAcross(start, [hub.x - hub.w * 0.24, hub.y + (i - 2) * hub.h * 0.15], page.wide ? 9 : 5)
            : laneAround(start, [hub.x - aside(i), hub.y], 5);
        lane.out =
          page.wide || exit === 2
            ? laneAcross([hub.x + hub.w * 0.24, hub.y + (exit - 2) * hub.h * 0.15], end, page.wide ? 9 : 5, stopped ? 0.52 : 1)
            : laneAround(end, [hub.x + aside(exit), hub.y], 5, { back: true, share: stopped ? 0.6 : 1 });
        return lane;
      });
      const stage = boxOf($('#perf-stage'));
      core.stage = { x: stage.x, y: stage.y, reference: Math.min(stage.w, stage.h) * 0.94 };
      core.spots = $$('.perf-spot').map((node) => {
        const spot = boxOf(node);
        return { x: spot.x, y: spot.y, u: 0, reference: spot.w };
      });
      const { clientWidth, clientHeight } = core.pin;
      return () => {
        core.engine.resize(clientWidth, clientHeight);
        writeFigures();
        if (live) return;
        placeRule(0, 1);
        paintStill();
      };
    },
    update(now, past) {
      if (!live) return;
      const { engine, hub, stage } = core;
      const { zoom, side, metric } = now;
      const enter = unit((past + page.h) / page.h);
      core.lean = core.lean.map((value, i) => lerp(value, core.aim[i], 1 - Math.exp(-page.step / 220)));
      const active = Math.min(Math.max(Math.floor(now.rule), 0), RULES.length - 1);
      const own = now.rule - active;

      if (now.moved) {
        show(core.intro, now.intro, -zoom * page.h * 0.5);
        show(core.flow, now.flow, (RULES_AT - now.part) * 70);
        show(core.perf, now.perf, (METRICS_AT - now.part) * 70);
        placeRule(active, own);
        core.rows.forEach((row, i) => {
          row.style.transform = `translateY(${((i - metric) * 108).toFixed(2)}%)`;
          row.style.opacity = unit(1.6 - Math.abs(i - metric) * 2).toFixed(3);
        });
        const picked = Math.max(now.item - METRICS_AT, 0);
        core.metrics.forEach((button, i) => button.setAttribute('aria-pressed', String(i === picked)));
      }

      engine.begin();
      const eye = zoom < 1 ? engine.word({ zoom, enter, hub }) : { ...hub, room: Infinity };
      const pos = active + smooth(span(own, 0.24, 0.5));
      const k = Math.min(Math.floor(pos), CORE_FORMS.length - 2);
      const m = Math.min(Math.max(Math.floor(metric), 0), METRICS.length - 2);
      const values = METRICS.map((name) => core.shown[name]);
      const lit = [[0, 0.12], [0.44, 0.58]].map(([from, to]) =>
        RULES.map((_, i) => (i === active ? smooth(span(own, from, to)) * (1 - smooth(span(own, 0.92, 1))) : 0)),
      );
      engine.engine(
        engineAt(null, {
          x: lerp(eye.x, stage.x, side),
          y: lerp(eye.y, stage.y, side),
          u: hub.u,
          reference: stage.reference,
          at: now.turn,
          drift: smooth(now.rule / RULES.length),
          side,
          room: eye.room,
          beat: 1 + Math.sin(unit((own - 0.26) / 0.3) * Math.PI) * 0.09,
          grow: [now.into, now.out],
          lit,
          core: [CORE_FORMS[k], CORE_FORMS[k + 1], pos - k],
          form: [METRIC_FORMS[m], METRIC_FORMS[m + 1], metric - m],
          share: 1 + lerp(values[m], values[m + 1], metric - m) / 100,
        }),
      );
    },
  });

  for (const row of $$('.proto-row')) {
    // A row is wider than the page, so it repeats once to stay full while it drifts.
    for (const item of [...row.children]) {
      const copy = item.cloneNode(true);
      copy.setAttribute('aria-hidden', 'true');
      row.append(copy);
    }
  }
  scene($('#proto'), {
    update(_, past) {
      if (!live) return;
      for (const row of $$('.proto-row')) {
        const drift = Number(row.dataset.drift);
        const x = (past + page.h) * 0.34;
        row.style.transform = `translateX(${(drift < 0 ? -x : x - page.w * 0.9).toFixed(1)}px)`;
      }
    },
  });

  // ---- Platforms: one dashboard, from a phone to a desktop -------------------------------------------------------

  function buildDash(host) {
    const dash = createDash(host);
    for (const svg of $$('svg[data-form]', dash.root)) drawForm(svg, svg.dataset.form);
    return dash;
  }

  const plat = { stage: $('#device'), views: $('#plat-views'), dash: buildDash($('#device')) };

  function placeDash(dash, at, fit) {
    const { w, h } = dash.layout(at);
    const scale = Math.min(fit.w / (w + 20), fit.h / (h + 18));
    dash.root.style.transform = `translate(-50%,-50%) scale(${scale.toFixed(4)})`;
  }

  scene($('#platforms'), {
    still: 1,
    stops: [0, 0.9],
    pace: 45,
    measure() {
      plat.fit = { w: plat.stage.clientWidth, h: plat.stage.clientHeight };
      return () => plat.dash.measure();
    },
    update(p) {
      const at = span(p, 0.06, 0.86);
      placeDash(plat.dash, at, plat.fit);
      showView(plat.views, at < 0.5 ? 0 : 1);
    },
  });
  wireViews(plat.views, (i) => {
    if (live) return seek($('#platforms'), i);
    placeDash(plat.dash, i, plat.fit);
    showView(plat.views, i);
  });

  // ---- Interface: the levels of one card, then the curve of its corner -------------------------------------------

  // The tones .agents/surfaces.md gives the page, card and block levels, light then dark.
  const LEVEL_TONES = [[94, 6], [98, 15], [94, 21]];
  const ui = { stage: $('#ui-stage'), steps: $$('#ui-steps article'), levels: $$('#levels li') };
  ui.stage.innerHTML =
    '<svg class="form ui-form" viewBox="0 0 1000 1000"><path/></svg>' +
    '<div class="stack"><div class="lv lv-page"><div class="print"><i></i></div></div><div class="lv lv-card"><div class="print"><i></i><i></i><i></i></div></div>' +
    '<div class="lv lv-block"><i></i><i></i><i></i></div>' +
    '<div class="lv lv-mark"><svg class="lv-go" viewBox="0 0 1000 1000"><path/></svg><svg class="lv-pause" viewBox="0 0 24 24"><path d="M9 6.900v10.200M15 6.900v10.200"/></svg><i class="lv-pick" data-i18n="uiRule"></i><i class="sw on"></i><i class="sw"></i></div>' +
    '<div class="lv lv-text"><b data-i18n="uiStatus"></b><strong>203.0.113.42</strong><span class="s2" data-i18n="uiGlobal"></span><span class="s3" data-i18n="uiDirect"></span><em class="t1" data-i18n="uiSystemProxy"></em><em class="t2" data-i18n="uiTun"></em></div></div>' +
    '<svg class="comb"><path class="comb-fill"/><path class="comb-was"/><path class="comb-was"/><path class="comb-hair"/><path class="comb-top"/><path class="comb-edge"/></svg>' +
    '<p class="comb-key"><span data-i18n="cornerPlain"></span><span data-i18n="cornerSuper"></span></p>';
  drawForm($('.lv-go', ui.stage), 'cookie9');
  const stack = $('.stack', ui.stage);
  const planes = $$('.lv', ui.stage);
  const prints = $$('.print', ui.stage);
  const uiForm = $('.ui-form', ui.stage);
  // Where each level comes to stand, with everything drawn on them kept on the topmost one.
  const LEVEL_RISE = [-128, 0, 128, 129, 130];
  const comb = $('.comb', ui.stage);
  const [combFill, combWasEdge, combWasTop, combHair, combTop, combEdge] = comb.children;
  const combKeys = $$('.comb-key span', ui.stage);

  // The corner of a rounded square as |x|^n + |y|^n = 1: n = 2 over one radius is the arc, and stretching it over
  // 1.53 radii with n = 3.26 keeps the middle of the bend where the arc has it, as Apple's continuous corner does.
  function combOf(morph, shown) {
    const { size } = ui;
    const radius = size * 0.5;
    const reach = radius * lerp(1, 1.53, morph);
    const power = lerp(2, 3.26, morph);
    const inset = size * 0.24;
    const end = size * 1.3;
    const line = [[end, inset]];
    const FINE = 400;
    for (let i = 0; i <= FINE; i++) {
      const angle = (i / FINE) * (Math.PI / 2);
      line.push([inset + reach * (1 - Math.sin(angle) ** (2 / power)), inset + reach * (1 - Math.cos(angle) ** (2 / power))]);
    }
    line.push([inset, end]);
    // Resampled evenly along the edge, so the hairs stand at equal distances and their height alone reads as curvature.
    const lengths = [0];
    for (let i = 1; i < line.length; i++) lengths.push(lengths[i - 1] + Math.hypot(line[i][0] - line[i - 1][0], line[i][1] - line[i - 1][1]));
    const total = lengths[lengths.length - 1];
    const HAIRS = 150;
    const step = total / HAIRS;
    const even = [];
    for (let i = 0, j = 0; i <= HAIRS; i++) {
      while (j < line.length - 2 && lengths[j + 1] < i * step) j++;
      const t = (i * step - lengths[j]) / (lengths[j + 1] - lengths[j] || 1);
      even.push([lerp(line[j][0], line[j + 1][0], t), lerp(line[j][1], line[j + 1][1], t)]);
    }
    const near = (i) => even[Math.min(Math.max(i, 0), HAIRS)];
    const bends = even.map(([x, y], i) => {
      const [ax, ay] = near(i - 2);
      const [bx, by] = near(i + 2);
      if (i < 2 || i > HAIRS - 2) return 0;
      const bend = Math.abs(Math.atan2(y - ay, x - ax) - Math.atan2(by - y, bx - x));
      return Math.min(bend, TAU - bend) / (2 * step);
    });
    const scale = size * size * 0.085 * shown;
    let edge = '';
    let hair = '';
    let top = '';
    even.forEach(([x, y], i) => {
      const [ax, ay] = near(i - 1);
      const [bx, by] = near(i + 1);
      const long = Math.hypot(bx - ax, by - ay) || 1;
      const tip = `${(x + ((by - ay) / long) * -bends[i] * scale).toFixed(1)} ${(y + (-(bx - ax) / long) * -bends[i] * scale).toFixed(1)}`;
      edge += `${i ? 'L' : 'M'}${x.toFixed(1)} ${y.toFixed(1)}`;
      top += `${i ? 'L' : 'M'}${tip}`;
      if (bends[i] * scale > 1) hair += `M${x.toFixed(1)} ${y.toFixed(1)}L${tip}`;
    });
    return { fill: `${edge}H${end}Z`, hair, top, edge };
  }

  function drawComb(morph, shown) {
    const { fill, hair, top, edge } = combOf(morph, shown);
    write(combFill, fill);
    write(combHair, hair);
    write(combTop, top);
    write(combEdge, edge);
    combWasEdge.style.opacity = combWasTop.style.opacity = unit(morph * 4);
  }

  function labelLevels() {
    const dark = isDark();
    ui.levels.forEach((node, i) => (node.lastElementChild.textContent = LEVEL_TONES[i][dark ? 1 : 0]));
  }

  // The canvas reads its colors as it draws, and only the scroll makes it draw again.
  function followTheme() {
    labelLevels();
    repaint();
  }

  scene($('#interface'), {
    // The corner has two: the arc, and the superellipse the scroll bends it into on the way there.
    items: 4,
    still: 1,
    pace: 45,
    cues: {
      part: cue(320, 0, 1, 2, 2),
      tilt: cue(320, 0, 1, 0, 0),
      apart: cue(300, 0, { to: 1, after: 80 }, 0, 0),
      // Counts the levels lit so far.
      lit: cue(0, { to: 0, after: 100 }, { to: 0, play: { to: 2.1, ms: 850, after: 550, even: true } }, { to: 0, after: 100 }, 0),
      form: cue(350, 0, 1, 2, 2),
      corner: cue(260, 0, 0, { to: 1, after: 80 }, 1),
      hairs: cue(260, 0, 0, { to: 1, after: 120 }, 1),
    },
    measure() {
      ui.size = Math.min(ui.stage.clientWidth, ui.stage.clientHeight);
      return () => {
        comb.setAttribute('viewBox', `0 0 ${ui.size} ${ui.size}`);
        stack.style.setProperty('--k', (ui.size / 560).toFixed(3));
        const { edge, top } = combOf(0, 1);
        write(combWasEdge, edge);
        write(combWasTop, top);
      };
    },
    update({ moved, part, tilt, apart, lit, form, corner, hairs }, past) {
      const [, , arc, bent] = this.places;
      const round = live ? smooth(span((past - arc) / (bent - arc), 0.04, 0.84)) : 0;
      const bloom = (live ? smooth(span(past + page.h, 0, page.h * 0.7)) : 1) * (1 - unit(corner));
      uiForm.style.transform = `translate(-50%,-50%) scale(${lerp(0.55, 1, bloom).toFixed(3)}) rotate(${(form * 46.2).toFixed(1)}deg)`;
      uiForm.style.opacity = unit(bloom * 1.6).toFixed(3);
      if (!moved && round === ui.round) return;
      ui.round = round;
      drawForm(uiForm, 'cookie12', 'flower', unit(form) * 0.55);
      if (live) {
        ui.steps.forEach((step, i) => {
          const seen = smooth(1 - Math.abs(i - part) * 1.8);
          step.style.opacity = seen.toFixed(3);
          step.style.transform = `translateY(${((i - part) * 70).toFixed(1)}px)`;
          step.style.visibility = seen < 0.02 ? 'hidden' : '';
        });
      }
      stack.style.transform = `scale(calc(var(--k) * ${lerp(0.94, 0.8, tilt).toFixed(3)})) translate(${(tilt * 6).toFixed(1)}px,${(apart * -8).toFixed(1)}px) rotateX(${(tilt * 56).toFixed(2)}deg) rotateZ(${(tilt * -42).toFixed(2)}deg)`;
      stack.style.opacity = 1 - unit(corner);
      planes.forEach((plane, i) => {
        plane.style.transform = `translateZ(${(LEVEL_RISE[i] * apart).toFixed(1)}px)`;
        plane.classList.toggle('lit', i < ui.levels.length && i < lit);
      });
      ui.levels.forEach((node, i) => node.classList.toggle('on', i < lit));
      for (const print of prints) print.style.opacity = unit(apart);
      comb.style.opacity = combKeys[0].parentNode.style.opacity = unit(corner);
      if (corner > 0) drawComb(round, unit(hairs));
      combKeys[0].classList.toggle('on', round < 0.5);
      combKeys[1].classList.toggle('on', round >= 0.5);
    },
  });

  // ---- Theme: a color grows out of its swatch until it fills the screen --------------------------------------------

  const swatches = $('#swatches');
  swatches.innerHTML = ACCENTS.map(
    (accent, i) =>
      `<button class="swatch" type="button" role="radio" data-accent="${accent}" data-style="vivid" aria-checked="false">` +
      `<svg viewBox="0 0 1000 1000" aria-hidden="true"><path/></svg><svg class="tick" viewBox="0 0 24 24" aria-hidden="true"><path d="m6.500 12.500 3.700 3.700 7.300-8"/></svg>` +
      `<span data-i18n="color${accent[0].toUpperCase()}${accent.slice(1)}"></span></button>`,
  ).join('');
  const swatchNodes = [...swatches.children];
  swatchNodes.forEach((node, i) => drawForm(node.firstChild, SWATCH_FORMS[i]));
  // The colors the scroll goes through, from the one of the section before to the one of the section after.
  const GROW = { ms: 500 };
  const COLOR_WALK = ['purple', 'green', 'orange'];
  const skins = $('#skins');
  skins.innerHTML = COLOR_WALK.map(
    (accent) => `<div class="skin" data-accent="${accent}" data-style="${theme.style}"><div class="skin-rim"></div><div class="skin-face"></div></div>`,
  ).join('');
  const layers = [...skins.children].map((el) => ({ el, rim: el.firstChild, face: el.lastChild, dash: buildDash(el.lastChild), grown: new Glide(1) }));
  // The colors on show, from the one that fills the screen to the last one that grows over it.
  let dressed = [layers[0]];
  const preview = { stage: $('#theme-stage'), origins: {}, parts: [] };

  // Grows a color over the ones on show, or takes the last one back when the color under it is asked for again.
  function dress(accent, atOnce) {
    if (atOnce) {
      dressed = [layers.find(({ el }) => el.dataset.accent === accent) ?? dressed[0]];
      dressed[0].grown.set(1);
      return wear(dressed[0].el, accent);
    }
    const under = dressed.at(-2);
    const top = dressed.at(-1);
    if (top.el.dataset.accent === accent) return top.grown.go(1, GROW);
    if (under?.el.dataset.accent === accent) {
      under.grown.go(1, GROW);
      return top.grown.go(0, GROW);
    }
    const free = layers.filter((layer) => !dressed.includes(layer));
    const next = free.find(({ el }) => el.dataset.accent === accent) ?? free[0];
    // With every layer still on its way, the color waits for one to be done.
    if (!next) return;
    wear(next.el, accent);
    next.grown.set(0);
    next.grown.go(1, GROW);
    dressed.push(next);
  }

  // Moves the growing colors on and lets go of the layers that are done, for `dress` to use again.
  function growSkins() {
    for (const { grown } of dressed) grown.step(page.step);
    dressed = dressed.slice(dressed.findLastIndex(({ grown }) => grown.at === 1)).filter(({ grown }, i) => i === 0 || grown.at > 0 || grown.to > 0);
  }

  // The color on show at a point of the screen. What stands on the colors takes this one, so it changes as the edge of
  // the growing color passes it. LEAD makes up for the time the change takes.
  const LEAD = 0.15;

  function skinAt(x, y) {
    return dressed.findLast(({ reach, el }, i) => {
      const from = preview.origins[el.dataset.accent];
      return i === 0 || Math.hypot(x - from.x, y - from.y) < reach;
    }).el.dataset.accent;
  }

  function paintSkins() {
    for (const layer of layers) {
      const { el, rim, face, grown } = layer;
      const k = grown.at;
      const depth = dressed.indexOf(layer);
      const partly = depth > 0 && k < 1;
      el.style.opacity = depth < 0 ? 0 : 1;
      el.style.zIndex = Math.max(depth, 0);
      // Not in the frame it takes its color in, or it would come from the one it had before.
      el.classList.toggle('eases', depth >= 0 && k > 0);
      rim.style.visibility = partly ? '' : 'hidden';
      layer.reach = Infinity;
      if (!partly) {
        face.style.clipPath = '';
        continue;
      }
      const { x, y, size } = preview.origins[el.dataset.accent];
      const full = 2.1 * Math.hypot(Math.max(x, page.w - x), Math.max(y, page.h - y));
      const form = SWATCH_FORMS[ACCENTS.indexOf(el.dataset.accent)];
      const acrossAt = (at) => size * (full / size) ** at;
      const across = acrossAt(k);
      layer.reach = acrossAt(k + (grown.to ? LEAD : -LEAD)) / 2;
      const shape = (more) =>
        `path("${shapePath(form, 'circle', smooth(k * 1.6 - 0.6), { cx: x, cy: y, size: across + more, turn: k * 1.4 })}")`;
      rim.style.clipPath = shape(64 * Math.sin(Math.PI * Math.sqrt(unit(k))));
      face.style.clipPath = shape(0);
    }
  }

  const themeScene = scene($('#theme'), {
    items: COLOR_WALK.length,
    pace: 50,
    cues: { turn: cue(GROW.ms, ...COLOR_WALK.map((_, i) => i * 60)) },
    measure() {
      const base = skins.getBoundingClientRect();
      const box = preview.stage.getBoundingClientRect();
      for (const node of swatchNodes) {
        const own = node.firstChild.getBoundingClientRect();
        preview.origins[node.dataset.accent] = {
          x: own.left - base.left + own.width / 2,
          y: own.top - base.top + own.height / 2,
          size: node.firstChild.clientWidth,
        };
      }
      preview.parts = $$('.title, .sub, .swatch span, .seg', this.el).map((node) => {
        const own = node.getBoundingClientRect();
        return { node, x: own.left - base.left + own.width / 2, y: own.top - base.top + own.height / 2 };
      });
      return () => {
        for (const { dash } of layers) {
          const { w, h } = dash.layout(1);
          const scale = Math.min(box.width / (w + 4), box.height / (h + 4));
          dash.root.style.left = `${(box.left - base.left + box.width / 2).toFixed(1)}px`;
          dash.root.style.top = `${(box.top - base.top + box.height / 2).toFixed(1)}px`;
          dash.root.style.transform = `translate(-50%,-50%) scale(${scale.toFixed(4)})`;
        }
      };
    },
    update(now) {
      // Come back to at another item, the section goes on from the color the page wears.
      if (now.fresh && theme.picked) pick(theme.shown);
      theme.shown = colorOf(now.item);
      if (live && now.moved) {
        swatchNodes.forEach((node, i) => {
          node.firstChild.style.transform = `rotate(${(now.turn * (i % 2 ? -1 : 1)).toFixed(1)}deg)`;
        });
      }
      growSkins();
      dress(theme.shown, now.fresh || !live);
      paintSkins();
      if (dressed.length > 1) this.busy = 2;
    },
  });

  function pickAccent(accent) {
    pick(accent);
    if (live) {
      themeScene.busy = 2;
      return wake();
    }
    theme.shown = accent;
    dress(accent, true);
    paintSkins();
    repaint();
  }

  wireRadio(swatches, pickAccent);
  wireRadio($('#style-seg'), (style) => {
    theme.style = style;
    if (!theme.picked) pick(theme.shown);
    for (const { el } of layers) el.dataset.style = style;
    checkRadio($('#style-seg'), style);
    followTheme();
  });
  wireRadio($('#mode-seg'), (mode) => {
    theme.mode = mode;
    if (mode === 'system') delete root.dataset.theme;
    else root.dataset.theme = mode;
    checkRadio($('#mode-seg'), mode);
    followTheme();
  });
  checkRadio($('#style-seg'), 'vivid');
  checkRadio($('#mode-seg'), 'system');
  darkQuery.addEventListener('change', followTheme);
  labelLevels();

  // ---- Features: the app's deck of cards ---------------------------------------------------------------------------

  // The poses of live_status_deck.dart in lib/views/dashboard/widgets, for a card 320 wide: from the card that has
  // left the front to the one fading in behind the rest, as x, y, z, tilt, turn and opacity.
  const DECK_POSES = [
    [0, 110, 80, -14, 0, 0],
    [0, 0, 0, 0, 0, 1],
    [-10, -44, -70, 14, 8, 1],
    [10, -92, -140, 24, -8, 0.85],
    [0, -120, -220, 32, 0, 0],
  ];
  const DECK_WIDTH = 320;
  const deck = { cards: $$('.deck-card'), views: $('#feat-views'), scale: 1, at: 0 };
  for (const svg of $$('#deck svg[data-form]')) drawForm(svg, svg.dataset.form);

  function deckPose(depth) {
    const t = Math.min(Math.max(depth, -1), 3) + 1;
    const i = Math.min(Math.floor(t), DECK_POSES.length - 2);
    return DECK_POSES[i].map((value, k) => lerp(value, DECK_POSES[i + 1][k], t - i));
  }

  // The deck goes round: a card that passes the front leaves forward, then drops in again behind the last one.
  function deckSlot(offset) {
    const count = deck.cards.length;
    let depth = ((offset % count) + count) % count;
    let seen = 1;
    if (depth > count - 1) {
      const passed = count - depth;
      depth = passed <= 0.5 ? -passed * 2 : count - (passed * 2 - 1);
      if (passed > 0.5) seen = passed * 2 - 1;
    }
    const pose = deckPose(depth);
    pose[5] *= seen;
    return { depth, pose };
  }

  function placeDeck(at) {
    deck.at = at;
    deck.cards.forEach((card, i) => {
      const { depth, pose } = deckSlot(i - at);
      const [x, y, z, tilt, turn, opacity] = pose;
      const k = deck.scale;
      card.style.opacity = opacity.toFixed(3);
      card.style.visibility = opacity > 0.004 ? 'visible' : 'hidden';
      card.style.zIndex = Math.round(50 - depth * 10);
      card.style.setProperty('--deep', unit(depth / 2).toFixed(3));
      card.style.transform =
        `translate(-50%,-50%) perspective(${(1000 * k).toFixed(0)}px) translate3d(${(x * k).toFixed(1)}px,${(y * k).toFixed(1)}px,${(z * k).toFixed(1)}px) ` +
        `rotateX(${tilt.toFixed(2)}deg) rotateY(${turn.toFixed(2)}deg)`;
    });
  }

  scene($('#features'), {
    items: deck.cards.length,
    pace: 45,
    cues: { at: cue(260, ...deck.cards.keys()) },
    measure() {
      deck.scale = deck.cards[0].offsetWidth / DECK_WIDTH;
      const net = $('#v-net');
      const w = net.clientWidth;
      const h = net.clientHeight;
      return () => {
        $('.v-net-wires', net).setAttribute('viewBox', `0 0 ${w} ${h}`);
        $('.v-net-wires path', net).setAttribute(
          'd',
          `M${w * 0.5} ${h * 0.2}L${w * 0.2} ${h * 0.62}M${w * 0.5} ${h * 0.2}L${w * 0.8} ${h * 0.62}M${w * 0.2} ${h * 0.62}H${w * 0.8}`,
        );
        if (!live) placeDeck(deck.at);
      };
    },
    update({ item, moved, at }) {
      if (!live || !moved) return;
      placeDeck(at);
      showView(deck.views, item);
    },
  });
  wireViews(deck.views, (i) => {
    if (live) return seek($('#features'), i);
    placeDeck(i);
    showView(deck.views, i);
  });

  // ---- Download, edges and footer --------------------------------------------------------------------------------

  const getForm = $('.form-get');
  drawForm(getForm, 'cookie9');
  scene($('#download'), {
    stops: [0],
    update(_, past) {
      if (!live) return;
      const seen = unit((past + page.h) / (page.h * 1.8));
      drawForm(getForm, getForm.dataset.form, getForm.dataset.to, smooth(seen));
      getForm.style.transform = `translateY(${((1 - seen) * page.h * 0.3).toFixed(1)}px) rotate(${(seen * 140).toFixed(1)}deg)`;
    },
  });

  const EDGE = { height: 44, period: 132, swing: 15 };
  const edges = $$('[data-edge]').map((svg) => ({ svg, path: svg.firstElementChild, up: svg.classList.contains('edge-top') }));

  function drawEdge(edge) {
    if (!near(edge.top, 0)) return;
    const { w, y } = page;
    const half = EDGE.period / 2;
    const phase = live ? (y * 0.35 * (edge.up ? -1 : 1)) % EDGE.period : 0;
    const mid = EDGE.height / 2;
    let x = -EDGE.period + (phase - (phase < 0 ? 0 : EDGE.period));
    let sign = 1;
    let d = `M${x.toFixed(1)} ${edge.up ? EDGE.height : 0}V${mid}`;
    for (; x < w + half; x += half, sign = -sign) {
      d += `Q${(x + half / 2).toFixed(1)} ${mid + EDGE.swing * sign * 1.4} ${(x + half).toFixed(1)} ${mid}`;
    }
    write(edge.path, `${d}V${edge.up ? EDGE.height : 0}Z`);
    edge.svg.setAttribute('viewBox', `0 0 ${w} ${EDGE.height}`);
  }

  const footWord = $('#foot-word');
  footWord.innerHTML = [...'FlClash'].map((letter) => `<span>${letter}</span>`).join('');
  scene($('#foot'), {
    update() {
      if (!live) return;
      const seen = unit((page.y + page.h - scenes[scenes.length - 1].top) / scenes[scenes.length - 1].height);
      [...footWord.children].forEach((letter, i) => {
        letter.style.transform = `translateY(${((1 - smooth(span(seen, i * 0.05, 0.7 + i * 0.05))) * 70).toFixed(1)}%)`;
      });
    },
  });

  // ---- Bar and rail ----------------------------------------------------------------------------------------------

  const bar = $('#bar');
  const rail = $('#rail');
  const [railAhead, railPast, needle] = $('#rail-ticks').children;
  const stops = $$('a[data-part]', rail).map((link) => ({ link, el: $(link.hash), top: 0 }));
  const grounds = [['#core', 'field'], ['#platforms', 'tint'], ['#theme', 'tint'], ['#download', 'field']].map(([id, name]) => ({ name, el: $(id) }));
  let worn = 'vermilion';
  const zones = $$('main > section, #foot').map((el) => {
    worn = el.dataset.accentStep ?? worn;
    return { el, step: el.id === 'theme' ? null : worn, top: 0, height: 0 };
  });
  for (const el of [bar, rail, ...zones.map((zone) => zone.el)]) el.classList.add('zone');
  const TICKS = 6;
  const RAIL = 44;
  let barFrom = 0;
  let footTop = Infinity;

  const railGap = () => Math.min(Math.max(page.w * 0.11, 88), 156);

  // Where the page is along the stops. The axis rests on a stop for as long as its section fills the screen, so the
  // needle stands on the tick of the name it picks, and moves on while the next section comes in.
  function railPlace(y) {
    const { h } = page;
    const last = stops.length - 1;
    const early = h * 0.1;
    let i = last;
    while (i > 0 && y < stops[i].top - early) i--;
    const next = i < last ? stops[i + 1].top : footTop;
    const leave = Math.max(next - h, stops[i].top + 1);
    return { at: i < last ? i + smooth(span(y, leave, next - early)) : i, read: i + span(y, stops[i].top, leave) };
  }

  function groundAt(y) {
    const under = grounds.find(({ el }) => {
      const own = scenes.find((entry) => entry.el === el);
      return y >= own.top && y < own.top + own.height;
    });
    return under?.name ?? 'page';
  }

  function drawRail() {
    const { w, y } = page;
    const { at, read } = railPlace(y);
    const gap = railGap();
    const from = w / 2 - at * gap;
    const paths = ['', ''];
    for (let i = 0; i <= (stops.length - 1) * TICKS; i++) {
      const own = i / TICKS;
      const long = (i % TICKS ? 5 : 11) + 5 * Math.exp(-(((own - at) / 0.42) ** 2));
      paths[own <= read + 0.01 ? 1 : 0] += `M${(from + own * gap).toFixed(1)} 0v${long.toFixed(1)}`;
    }
    write(railAhead, paths[0]);
    write(railPast, paths[1]);
    write(needle, `M${(w / 2).toFixed(1)} 0v17`);
    const ground = groundAt(y + page.view - RAIL / 2);
    if (rail.dataset.ground !== ground) rail.dataset.ground = ground;
    const now = Math.round(at);
    stops.forEach(({ link }, i) => {
      link.style.transform = `translateX(${(from + (i - 0.5) * gap).toFixed(1)}px)`;
      link.classList.toggle('near', Math.abs(i - now) <= 1);
      if (i === now) link.setAttribute('aria-current', 'true');
      else link.removeAttribute('aria-current');
    });
  }

  function chrome(all) {
    for (const edge of edges) drawEdge(edge);
    paintTheme(all);
    easeOnScreen();
    const y = page.scroll;
    if (y < 80) bar.classList.remove('away');
    else if (y > barFrom + 6) bar.classList.add('away');
    else if (y < barFrom - 6) bar.classList.remove('away');
    barFrom = y;
    const shown = page.y > stops[0].top - page.h * 0.35 && page.y + page.view < footTop + RAIL;
    rail.classList.toggle('shown', shown);
    if (shown) drawRail();
  }

  scenes.sort((a, b) => (a.el.compareDocumentPosition(b.el) & Node.DOCUMENT_POSITION_FOLLOWING ? -1 : 1));

  buildStops();

  function relayout() {
    size = sizeNow();
    for (const edge of edges) edge.top = topOf(edge.svg);
    for (const stop of stops) stop.top = topOf(stop.el);
    footTop = topOf($('#foot'));
    for (const zone of zones) {
      zone.top = topOf(zone.el);
      zone.height = zone.el.offsetHeight;
    }
    rail.style.setProperty('--gap', `${railGap()}px`);
    measure();
    placeStops();
  }

  const sizeNow = () => `${root.clientWidth}x${document.body.offsetHeight}x${screenNow()}`;
  let size = '';
  new ResizeObserver(() => {
    if (sizeNow() !== size) relayout();
  }).observe(document.body);
  addEventListener('resize', () => {
    page.view = innerHeight;
    if (sizeNow() !== size) relayout();
    else chrome(false);
  });
  addEventListener(
    'scroll',
    () => {
      page.scroll = scrollY;
      wake();
    },
    { passive: true },
  );
  document.fonts?.ready.then(relayout);
  page.y = page.scroll = scrollY;
  relayout();
  if (scrollY < innerHeight * 0.2) {
    setTimeout(() => {
      if (!hero.touched) setRunning(true);
    }, 900);
  } else setRunning(true);
  root.classList.add('ready');
})();
