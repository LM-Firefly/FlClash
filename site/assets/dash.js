// The app's dashboard in HTML, laid out between its phone column and its desktop grid.
globalThis.FlClashDash = (() => {
  'use strict';

  const FRAMES = [
    { w: 300, h: 620, r: 42, bezel: 9 },
    { w: 1080, h: 680, r: 16, bezel: 1 },
  ];
  // x, y, w, h of each card on a phone and a desktop.
  const CARDS = {
    status: [[14, 90, 272, 138], [216, 78, 416, 152]],
    up: [[14, 238, 131, 112], [644, 78, 202, 152]],
    down: [[155, 238, 131, 112], [858, 78, 202, 152]],
    mode: [[14, 360, 272, 96], [216, 242, 416, 52]],
    tun: [[14, 466, 272, 56], [858, 242, 202, 52]],
    proxy: [[14, 532, 272, 56], [644, 242, 202, 52]],
    lan: [[14, 640, 272, 130], [216, 306, 202, 136]],
    profile: [[14, 780, 272, 130], [430, 306, 202, 136]],
    service: [[14, 920, 272, 130], [644, 306, 202, 136]],
    memory: [[14, 1060, 272, 130], [858, 306, 202, 136]],
    table: [[14, 1200, 272, 206], [216, 454, 520, 206]],
    groups: [[14, 1420, 272, 206], [748, 454, 312, 206]],
  };
  const TITLE = [[16, 46], [218, 26]];
  const MODE = { cap: [[16, 14], [18, 16]], segs: [[14, 42, 40], [134, 8, 36]] };
  const NAV = [
    ['uiDashboard', '<rect x="3.5" y="3.5" width="7" height="8" rx="2"/><rect x="13.5" y="3.5" width="7" height="6" rx="2"/><rect x="3.5" y="14.5" width="7" height="6" rx="2"/><rect x="13.5" y="12.5" width="7" height="8" rx="2"/>', 'solid'],
    ['uiProxies', '<circle cx="12" cy="12" r="8.8"/><ellipse cx="12" cy="12" rx="3.8" ry="8.8"/><path d="M3.2 12h17.6"/>'],
    ['uiProfiles', '<path d="M7.5 3h5.6L19 8.9v9.6a2.5 2.5 0 0 1-2.5 2.5h-9A2.5 2.5 0 0 1 5 18.500v-13A2.5 2.5 0 0 1 7.500 3ZM13 3.200v5.300h5.700M8.500 12.500h7M8.500 16H13"/>'],
    ['uiTools', '<rect x="3" y="7" width="18" height="13" rx="2.800"/><path d="M9 7V6a1.400 1.400 0 0 1 1.400-1.400h3.200A1.400 1.400 0 0 1 15 6v1M3.200 12.600h6.400M14.400 12.600h6.400"/><rect x="10.400" y="11" width="3.200" height="3.400" rx="1"/>'],
    ['uiConnections', '<circle cx="12" cy="5.200" r="2.400"/><circle cx="5.200" cy="17.600" r="2.400"/><circle cx="18.800" cy="17.600" r="2.400"/><path d="m10.900 7.300-4.600 8.200M13.100 7.300l4.600 8.200M7.600 17.600h8.800"/>'],
  ];
  const WAVE_A = 'M0 22C14 8 22 14 34 17S56 38 68 34 82 14 96 14s14 8 24 8';
  const WAVE_B = 'M0 24C10 14 18 34 32 34s22-10 34-10S86 12 98 14s14 14 22 8';

  const i18n = (key, tag = 'span', cls = '') => `<${tag}${cls ? ` class="${cls}"` : ''} data-i18n="${key}"></${tag}>`;
  const items = (list) => list.map(([key, body, cls]) => `<div class="d-item">${icon(body, cls)}${i18n(key)}</div>`).join('');
  const icon = (body, cls = '') => `<svg class="d-ico ${cls}" viewBox="0 0 24 24">${body}</svg>`;
  const chart = (d, cls) =>
    `<svg class="d-chart ${cls}" viewBox="0 0 120 52" preserveAspectRatio="none"><path class="fill" d="${d}V52H0Z"/><path class="line" d="${d}"/></svg>`;
  const speed = (key, arrow, value, unit, peak, total, wave) =>
    `<p class="d-cap">${icon(arrow)}${i18n(key)}</p><p class="d-num">${value}<small>${unit}</small></p>` +
    `<p class="d-sub">${i18n('uiTotal')} ${total}</p>${chart(wave, key === 'uiUpload' ? 'second' : '')}`;

  const BODY = {
    status:
      '<svg class="d-halo" viewBox="0 0 1000 1000" data-form="cookie12"><path/></svg>' +
      '<div class="d-go"><svg viewBox="0 0 1000 1000" data-form="cookie9"><path/></svg><i></i><i></i></div>' +
      `<p class="d-cap">${i18n('uiStatus')}<span class="d-run"><i></i>${i18n('running')}</span></p>` +
      '<p class="d-num ip">203.0.113.42</p>' +
      `<div class="d-pair"><p>${i18n('uiRunTime', 'small')}<b class="d-time">02:13:57</b></p><p>${i18n('uiOrg', 'small')}<b>Example Broadband</b></p></div>`,
    up: speed('uiUpload', '<path d="M12 19V5m0 0-5.500 5.500M12 5l5.500 5.500"/>', '50.6', 'KB/s', '73.5 KB/s', '1.2 GB', WAVE_A),
    down: speed('uiDownload', '<path d="M12 5v14m0 0 5.500-5.500M12 19l-5.500-5.500"/>', '2.1', 'MB/s', '2.2 MB/s', '8.6 GB', WAVE_B),
    mode:
      `<p class="d-cap mode-cap">${i18n('uiMode')}</p>` +
      `<div class="d-segs">${i18n('uiRule', 'span', 'on')}${i18n('uiGlobal')}${i18n('uiDirect')}</div>`,
    tun: `${i18n('uiTun', 'b')}<i class="sw on"></i>`,
    proxy: `${i18n('uiSystemProxy', 'b')}<i class="sw on"></i>`,
    lan: `<p class="d-cap">${i18n('uiIntranet')}</p><p class="d-num mid">192.168.1.10</p><div class="d-block row">${i18n('uiAllowLan', 'b')}<i class="sw"></i></div>`,
    profile:
      `<p class="d-cap">${i18n('uiProfile')}</p><p class="d-line"><b>Example</b>${i18n('uiDaysLeft', 'small')}</p>` +
      `<p class="d-line low"><b>42% ${i18n('uiUsed', 'small')}</b><small>42 GB / 100 GB</small></p><svg class="d-wave" viewBox="0 0 174 12"><path class="use"/><path class="rest" d="M82 6H164"/><circle cx="171" cy="6" r="2"/></svg>`,
    service:
      `<p class="d-cap">${i18n('uiService')}</p><div class="d-block row"><b>Google</b><small>38 ms</small></div><div class="d-block row"><b>GitHub</b><small>64 ms</small></div>`,
    memory:
      `<p class="d-cap">${i18n('uiMemory')}</p><p class="d-num mid">228.8<small>MB</small></p><div class="d-prop"><i></i><i></i></div>` +
      `<p class="d-leg">${i18n('uiApp')}<b>182.6 MB</b></p><p class="d-leg two">${i18n('uiCore')}<b>46.2 MB</b></p>`,
    table:
      `<div class="d-tr d-th">${i18n('vApp')}${i18n('vTarget')}${i18n('vExit')}${i18n('vDown')}</div>` +
      [
        ['Safari', 'www.youtube.com', 'Singapore 01', '92 MB'],
        ['Chrome', 'github.com', 'United States 01', '8.2 MB'],
        ['Telegram', '149.154.167.51', 'Hong Kong 01', '3 MB'],
        ['Spotify', 'audio-fa.scdn.co', 'Hong Kong 01', '43.9 MB'],
      ]
        .map((row) => `<div class="d-tr">${row.map((cell, i) => (i ? `<span>${cell}</span>` : `<b>${cell}</b>`)).join('')}</div>`)
        .join(''),
    groups:
      `<p class="d-cap">${i18n('uiGroups')}<em>5</em></p>` +
      [['uiProxy', 'United States 01'], ['uiAuto', 'Hong Kong 01'], ['uiStreaming', 'Singapore 01']]
        .map(([key, node]) => `<div class="d-block group">${i18n(key, 'b')}<small>${node}</small></div>`)
        .join(''),
  };

  const lerp = (a, b, t) => a + (b - a) * t;
  const unit = (value) => Math.min(Math.max(value, 0), 1);
  const smooth = (value) => {
    const t = unit(value);
    return t * t * (3 - 2 * t);
  };

  function wavePath(width, amplitude, period, y) {
    let d = `M0 ${y}`;
    for (let x = 0, up = true; x < width; x += period / 2, up = !up) {
      const to = Math.min(x + period / 2, width);
      d += `Q${((x + to) / 2).toFixed(1)} ${(y + (up ? -amplitude : amplitude) * 2 * ((to - x) / (period / 2))).toFixed(1)} ${to.toFixed(1)} ${y}`;
    }
    return d;
  }

  function create(host) {
    const root = document.createElement('div');
    root.className = 'dash';
    root.innerHTML =
      '<p class="d-title" data-i18n="uiDashboard"></p>' +
      Object.entries(BODY)
        .map(([name, body]) => `<div class="d-card d-${name}" data-card="${name}">${body}</div>`)
        .join('') +
      `<div class="d-side">${items(NAV)}</div><div class="d-dock">${items(NAV.slice(0, 4))}</div>` +
      '<div class="d-bar"><b>9:41</b><i class="hole"></i><i class="cell"></i></div>' +
      '<div class="cap"><i></i><i></i><i></i></div>';
    host.append(root);
    const cards = [...root.querySelectorAll('.d-card')].map((node, index) => ({ node, index, rects: CARDS[node.dataset.card] }));
    const title = root.querySelector('.d-title');
    const side = root.querySelector('.d-side');
    const dock = root.querySelector('.d-dock');
    const bar = root.querySelector('.d-bar');
    const cap = root.querySelector('.cap');
    const modeCap = root.querySelector('.mode-cap');
    const segs = root.querySelector('.d-segs');
    root.querySelector('.d-wave .use').setAttribute('d', wavePath(74, 2.6, 12, 6));
    const size = { w: 0, h: 0 };
    let last = null;

    // at runs from 0, a phone, to 1, a desktop. Things move across before they move up, so a card slides out from
    // beside its neighbour instead of over it.
    function layout(at) {
      if (at === last) return size;
      last = at;
      const across = smooth(at / 0.72);
      const along = smooth((at - 0.28) / 0.72);
      const pair = ([from, to], i, t) => lerp(from[i], to[i], t);
      const key = (name, t) => lerp(FRAMES[0][name], FRAMES[1][name], t);
      size.w = key('w', across);
      size.h = key('h', along);
      root.style.width = `${size.w.toFixed(2)}px`;
      root.style.height = `${size.h.toFixed(2)}px`;
      root.style.borderRadius = `${key('r', along).toFixed(2)}px`;
      root.style.setProperty('--bezel', `${key('bezel', along).toFixed(2)}px`);
      const wide = smooth((at - 0.3) / 0.7);
      root.style.setProperty('--t', wide.toFixed(4));
      bar.style.opacity = unit(1 - wide * 4).toFixed(4);
      cap.style.opacity = unit(wide * 3 - 2).toFixed(4);
      for (const { node, rects } of cards) {
        node.style.transform = `translate(${pair(rects, 0, across).toFixed(2)}px,${pair(rects, 1, along).toFixed(2)}px)`;
        node.style.width = `${pair(rects, 2, across).toFixed(2)}px`;
        node.style.height = `${pair(rects, 3, along).toFixed(2)}px`;
      }
      title.style.transform = `translate(${pair(TITLE, 0, across)}px,${pair(TITLE, 1, along)}px)`;
      modeCap.style.transform = `translate(${pair(MODE.cap, 0, across)}px,${pair(MODE.cap, 1, across)}px)`;
      segs.style.left = `${pair(MODE.segs, 0, across)}px`;
      segs.style.top = `${pair(MODE.segs, 1, along)}px`;
      segs.style.height = `${pair(MODE.segs, 2, along)}px`;
      dock.style.transform = `translate(${(size.w / 2 - 138).toFixed(2)}px,${(size.h - 72 + smooth((at - 0.2) / 0.35) * 90).toFixed(2)}px)`;
      side.style.transform = `translateX(${(-200 * (1 - smooth((at - 0.45) / 0.45))).toFixed(2)}px)`;
      return size;
    }

    return { root, layout };
  }

  return { create };
})();
