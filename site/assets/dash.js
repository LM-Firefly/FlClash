// The app's dashboard in HTML, at the app's own logical pixels: a phone's cards and the compact desktop grid of
// lib/views/dashboard, and the way from one to the other.
globalThis.FlClashDash = (() => {
  'use strict';

  const FRAMES = [
    { w: 393, h: 812, r: 54, bezel: 12 },
    { w: 1200, h: 760, r: 16, bezel: 1 },
  ];
  // x, y, w, h of each card on a phone and a desktop. What a phone does not list waits below its screen, at its size.
  const CARDS = {
    status: [[16, 130, 361, 188], [236, 84, 462, 176]],
    speed: [[16, 326, 361, 181], [714, 84, 462, 176]],
    up: [[36, 382, 155.5, 107], [714, 84, 223, 176]],
    down: [[201.5, 382, 155.5, 107], [953, 84, 223, 176]],
    mode: [[16, 515, 361, 126], [236, 276, 462, 56]],
    profile: [[16, 649, 361, 171], [475, 348, 223, 152]],
    groups: [[16, 830, 370, 220], [806, 516, 370, 220]],
    proxy: [[16, 1060, 223, 56], [714, 276, 223, 56]],
    tun: [[16, 1124, 223, 56], [953, 276, 223, 56]],
    lan: [[16, 1188, 223, 152], [236, 348, 223, 152]],
    service: [[16, 1348, 223, 152], [714, 348, 223, 152]],
    memory: [[16, 1508, 223, 152], [953, 348, 223, 152]],
    table: [[16, 1668, 554, 220], [236, 516, 554, 220]],
  };
  const RADII = { status: [34, 32], speed: [34, 32], up: [22, 32], down: [22, 32], mode: [34, 32], profile: [34, 32] };
  // What moves inside those cards, the first list with its type size and the second stretched to its box.
  const TYPE =
    '.d-cap > *, .d-peak, .d-flag, .d-exit p:first-child, .d-chips > *, .d-pair > p, .d-go, .d-halo, .d-num, .d-sub, ' +
    '.d-segs svg, .d-segs span, .d-name, .d-days, .d-used > *';
  const BOXES = '.d-chart, .d-segs i, .d-wave';
  const TITLE = [[16, 66], [236, 22]];
  const EDIT = [[333, 59], [1132, 14]];
  const DOCK = { w: 351, bottom: 84 };
  const SIDE = 220;

  // AppGlyphs of lib/ui/icons/app_glyphs.dart, each as its bodies, lines, details and dots.
  const GLYPHS = {
    dashboard: ['M5.5 3.5H8.5a2 2 0 0 1 2 2V9.5a2 2 0 0 1 -2 2H5.5a2 2 0 0 1 -2-2V5.5a2 2 0 0 1 2-2ZM15.5 3.5H18.5a2 2 0 0 1 2 2V7.5a2 2 0 0 1 -2 2H15.5a2 2 0 0 1 -2-2V5.5a2 2 0 0 1 2-2ZM5.5 14.5H8.5a2 2 0 0 1 2 2V18.5a2 2 0 0 1 -2 2H5.5a2 2 0 0 1 -2-2V16.5a2 2 0 0 1 2-2ZM15.5 12.5H18.5a2 2 0 0 1 2 2V18.5a2 2 0 0 1 -2 2H15.5a2 2 0 0 1 -2-2V14.5a2 2 0 0 1 2-2Z'],
    proxies: ['M3.2 12a8.8 8.8 0 1 0 17.6 0a8.8 8.8 0 1 0 -17.6 0Z', '', 'M8.2 12a3.8 8.8 0 1 0 7.6 0a3.8 8.8 0 1 0 -7.6 0ZM3.2 12L20.8 12'],
    profiles: ['M7.5 3L12.5 3Q13.5 3 14.21 3.71L18.29 7.79Q19 8.5 19 9.5L19 18.5Q19 21 16.5 21L7.5 21Q5 21 5 18.5L5 5.5Q5 3 7.5 3Z', '', 'M13.5 3.2L13.5 7Q13.5 8.5 15 8.5L18.8 8.5M8.5 12.5L15.5 12.5M8.5 16L13 16'],
    requests: ['M8.5 3.5H15.5a5 5 0 0 1 5 5V15.5a5 5 0 0 1 -5 5H8.5a5 5 0 0 1 -5-5V8.5a5 5 0 0 1 5-5Z', '', 'M9 16.5L9 7.8M6.4 10.4L8.72 8.08Q9 7.8 9.28 8.08L11.6 10.4M15 7.5L15 16.2M12.4 13.6L14.72 15.92Q15 16.2 15.28 15.92L17.6 13.6'],
    tools: ['M5.8 7H18.2a2.8 2.8 0 0 1 2.8 2.8V17.2a2.8 2.8 0 0 1 -2.8 2.8H5.8a2.8 2.8 0 0 1 -2.8-2.8V9.8a2.8 2.8 0 0 1 2.8-2.8Z', 'M9 7L9 5.8Q9 4.6 10.4 4.6L13.6 4.6Q15 4.6 15 5.8L15 7', 'M3.2 12.6L9.6 12.6M14.4 12.6L20.8 12.6M11.4 11H12.6a1 1 0 0 1 1 1V13.4a1 1 0 0 1 -1 1H11.4a1 1 0 0 1 -1-1V12a1 1 0 0 1 1-1Z'],
    edit: ['M4.97 19.75L7.78 19Q8.75 18.75 9.46 18.04L19.19 8.31Q20.25 7.25 19.19 6.19L17.81 4.81Q16.75 3.75 15.69 4.81L5.96 14.54Q5.25 15.25 5 16.22L4.25 19.03Q4 20 4.97 19.75Z', '', 'M13.25 7.25L16.75 10.75'],
    status: ['M7.5 4.2H16.5a4.5 4.5 0 0 1 4.5 4.5V15.3a4.5 4.5 0 0 1 -4.5 4.5H7.5a4.5 4.5 0 0 1 -4.5-4.5V8.7a4.5 4.5 0 0 1 4.5-4.5Z', '', 'M6.4 12.3L8.3 12.3Q8.8 12.3 8.98 11.83L10.22 8.67Q10.4 8.2 10.57 8.67L13.23 15.93Q13.4 16.4 13.58 15.93L14.82 12.77Q15 12.3 15.5 12.3L17.6 12.3'],
    speed: ['M6.759 19.057 Q5.259 19.057 4.396 17.83 A8.8 8.8 0 1 1 19.604 17.83 Q18.741 19.057 17.241 19.057 Z', '', 'M12 13.4L15.47 9.26', 'M10.6 13.4a1.4 1.4 0 1 0 2.8 0a1.4 1.4 0 1 0 -2.8 0Z'],
    split: ['', 'M4.5 4L10.23 9.73Q12 11.5 12 14L12 20.5M19.5 4L13.77 9.73Q12 11.5 12 14L12 20.5M4.5 9.5L4.5 4.5Q4.5 4 5 4L10 4M14 4L19 4Q19.5 4 19.5 4.5L19.5 9.5'],
    rules: ['M6 4H18a3 3 0 0 1 3 3V17a3 3 0 0 1 -3 3H6a3 3 0 0 1 -3-3V7a3 3 0 0 1 3-3Z', '', 'M10.8 8L17.2 8M10.8 12L17.2 12M10.8 16L17.2 16', 'M5.9 8a1.1 1.1 0 1 0 2.2 0a1.1 1.1 0 1 0 -2.2 0ZM5.9 12a1.1 1.1 0 1 0 2.2 0a1.1 1.1 0 1 0 -2.2 0ZM5.9 16a1.1 1.1 0 1 0 2.2 0a1.1 1.1 0 1 0 -2.2 0Z'],
    target: ['M10 12a2 2 0 1 0 4 0a2 2 0 1 0 -4 0Z', 'M3.41 10.08A8.8 8.8 0 0 1 20.59 10.08M20.59 13.92A8.8 8.8 0 0 1 3.41 13.92'],
    arrowUp: ['', 'M12 5L12 19M5.5 11.5L11.72 5.28Q12 5 12.28 5.28L18.5 11.5'],
    arrowDown: ['', 'M12 5L12 19M5.5 12.5L11.72 18.72Q12 19 12.28 18.72L18.5 12.5'],
    devices: ['M17 10H18.8a2 2 0 0 1 2 2V18.5a2 2 0 0 1 -2 2H17a2 2 0 0 1 -2-2V12a2 2 0 0 1 2-2Z', 'M11.4 14.5L6 14.5Q4 14.5 4 12.5L4 6Q4 4 6 4L16.8 4Q18.8 4 18.8 5.2L18.8 6.4M2.9 18.2L11.4 18.2'],
    copy: ['M11 7.5H18a2.5 2.5 0 0 1 2.5 2.5V18.5a2.5 2.5 0 0 1 -2.5 2.5H11a2.5 2.5 0 0 1 -2.5-2.5V10a2.5 2.5 0 0 1 2.5-2.5Z', 'M4 16.5L4 5.5Q4 3 6.5 3L16 3'],
    sync: ['', 'M5 8.6A7.78 7.78 0 0 1 19.74 12.81M5 5L5 8.2Q5 8.6 5.4 8.6L8.6 8.6M19 15.4A7.78 7.78 0 0 1 4.26 11.19M19 19L19 15.8Q19 15.4 18.6 15.4L15.4 15.4'],
    chevronForward: ['', 'M8.75 5.5L14.97 11.72Q15.25 12 14.97 12.28L8.75 18.5'],
    radar: ['M3.4 12a8.6 8.6 0 1 0 17.2 0a8.6 8.6 0 1 0 -17.2 0Z', 'M7.6 12a4.4 4.4 0 1 0 8.8 0a4.4 4.4 0 1 0 -8.8 0ZM12 12L18.1 5.9', '', 'M14.1 15.6a1.1 1.1 0 1 0 2.2 0a1.1 1.1 0 1 0 -2.2 0Z'],
    memory: ['M6 7.2H18a2.5 2.5 0 0 1 2.5 2.5V14.3a2.5 2.5 0 0 1 -2.5 2.5H6a2.5 2.5 0 0 1 -2.5-2.5V9.7a2.5 2.5 0 0 1 2.5-2.5Z', 'M8 7.2L8 3.8M12 7.2L12 3.8M16 7.2L16 3.8M8 16.8L8 20.2M12 16.8L12 20.2M16 16.8L16 20.2'],
    nodeGroup: ['M9.7 5.4a2.3 2.3 0 1 0 4.6 0a2.3 2.3 0 1 0 -4.6 0ZM2.5 18a2.3 2.3 0 1 0 4.6 0a2.3 2.3 0 1 0 -4.6 0ZM16.9 18a2.3 2.3 0 1 0 4.6 0a2.3 2.3 0 1 0 -4.6 0Z', 'M9.97 8.96L6.83 14.44M14.03 8.96L17.17 14.44M8.9 18L15.1 18'],
    vpn: ['M13.42 3.39L17.71 4.85Q19.6 5.5 19.6 7.5L19.6 9Q19.6 12.5 16.29 16.25L13.66 19.23Q12 21.1 10.34 19.23L7.71 16.25Q4.4 12.5 4.4 9L4.4 7.5Q4.4 5.5 6.29 4.85L10.58 3.39Q12 2.9 13.42 3.39Z', '', 'M12 11L12 14.6', 'M10.4 10.2a1.6 1.6 0 1 0 3.2 0a1.6 1.6 0 1 0 -3.2 0Z'],
    shuffle: ['', 'M3 7L5 7Q7 7 8.25 8.56L13.75 15.44Q15 17 17 17L20.5 17M3 17H5Q7 17 8.25 15.44L8.69 14.88M13.31 9.12L13.75 8.56Q15 7 17 7H20.5M17.5 4L20.22 6.72Q20.5 7 20.22 7.28L17.5 10M17.5 14L20.22 16.72Q20.5 17 20.22 17.28L17.5 20'],
    sidebar: ['M6.5 4.5H17.5a3.5 3.5 0 0 1 3.5 3.5V16a3.5 3.5 0 0 1 -3.5 3.5H6.5a3.5 3.5 0 0 1 -3.5-3.5V8a3.5 3.5 0 0 1 3.5-3.5Z', '', 'M11.5 4.5L11.5 19.5M5.5 8.5L9 8.5M5.5 11L9 11M5.5 13.5L9 13.5'],
  };
  const SERVICES = {
    google: 'M12.48 10.92v3.28h7.84c-.24 1.84-.853 3.187-1.787 4.133-1.147 1.147-2.933 2.4-6.053 2.4-4.827 0-8.6-3.893-8.6-8.72s3.773-8.72 8.6-8.72c2.6 0 4.507 1.027 5.907 2.347l2.307-2.307C18.747 1.44 16.133 0 12.48 0 5.867 0 .307 5.387.307 12s5.56 12 12.173 12c3.573 0 6.267-1.173 8.373-3.36 2.16-2.16 2.84-5.213 2.84-7.667 0-.76-.053-1.467-.173-2.053H12.48z',
    github: 'M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12',
  };
  const WAVE_UP = 'M0 43C8 40 14 38 22 40S38 47 48 45 64 44 76 36 92 17 103 18 114 28 120 26';
  const WAVE_DOWN = 'M0 41C10 43 16 47 26 46S42 38 52 39 66 42 76 33 90 10 101 12 113 24 120 19';

  const i18n = (key, tag = 'span', cls = '') => `<${tag}${cls ? ` class="${cls}"` : ''} data-i18n="${key}"></${tag}>`;
  const glyph = (name, cls = '') => {
    const parts = GLYPHS[name].map((d, i) => d && `<path class="${['g-body', 'g-line', 'g-detail', 'g-dot'][i]}" d="${d}"/>`);
    return `<svg class="d-ico ${cls}" viewBox="0 0 24 24">${parts.join('')}</svg>`;
  };
  const header = (name, key, extra = '', end = '') =>
    `<p class="d-cap">${glyph(name)}${i18n(key)}${extra}<span class="d-end">${end}</span></p>`;
  const more = glyph('chevronForward');
  const toggle = (on) => `<i class="sw${on ? ' on' : ''}"></i>`;

  const speed = (name, key, value, unit, peak, total, wave) =>
    `<svg class="d-chart" viewBox="0 0 120 52" preserveAspectRatio="none"><path class="fill" d="${wave}V54H0Z"/><path class="line" d="${wave}"/></svg>` +
    `<p class="d-cap">${glyph(name)}${i18n(key)}<span class="d-peak">${i18n('uiPeak')} ${peak}</span></p>` +
    `<p class="d-num">${value}<small>${unit}</small></p><p class="d-sub">${i18n('uiTotal')} ${total}</p>`;
  const takeover = (name, key, on) =>
    `<span class="d-mark${on ? ' on' : ''}"><svg viewBox="0 0 1000 1000" data-form="${on ? 'cookie6' : 'circle'}"><path/></svg>${glyph(name)}</span>${i18n(key, 'b')}${toggle(on)}`;
  const service = (name, delay) =>
    `<div class="d-block d-cell"><i><svg viewBox="0 0 24 24"><path d="${SERVICES[name]}"/></svg></i><b>${delay}</b></div>`;

  const BODY = {
    status:
      '<svg class="d-halo" viewBox="0 0 1000 1000" data-form="cookie12"><path/></svg>' +
      '<div class="d-go"><svg viewBox="0 0 1000 1000" data-form="cookie9"><path/></svg><i></i><i></i></div>' +
      header('status', 'uiStatus', `<span class="d-chip ok"><i></i>${i18n('running')}</span>`) +
      `<div class="d-exit"><span class="d-flag">${glyph('proxies')}</span><div><p>203.0.113.42</p>` +
      `<p class="d-chips">${i18n('uiHome', 'span', 'd-chip')}${i18n('uiGood', 'span', 'd-chip ok')}</p></div></div>` +
      `<div class="d-pair"><p>${i18n('uiRunTime', 'small')}<b>02:13:57</b></p><p>${i18n('uiOrg', 'small')}<b>Example Broadband</b></p></div>`,
    speed: header('speed', 'uiSpeed'),
    up: speed('arrowUp', 'uiUpload', '50.6', 'KB/s', '73.5 KB/s', '1.2 GB', WAVE_UP),
    down: speed('arrowDown', 'uiDownload', '2.1', 'MB/s', '2.2 MB/s', '8.6 GB', WAVE_DOWN),
    mode:
      header('split', 'uiMode') +
      `<div class="d-segs">${[['rules', 'uiRule', 'on'], ['proxies', 'uiGlobal', ''], ['target', 'uiDirect', '']]
        .map(([name, key, cls]) => `<div class="${cls}"><i></i><p>${glyph(name)}${i18n(key)}</p></div>`)
        .join('')}</div>`,
    profile:
      header('profiles', 'uiProfile', '', glyph('sync') + more) +
      `<p class="d-name">Example</p>${i18n('uiDaysLeft', 'small', 'd-days')}` +
      `<p class="d-used"><b>42%<small>${i18n('uiUsed')}</small></b><span>42 GB / 100 GB</span></p><svg class="d-wave"><path class="use"/><path class="rest"/><circle r="2" cy="6"/></svg>`,
    groups:
      header('nodeGroup', 'uiGroups', '<span class="d-chip">5</span>', more) +
      `<div class="d-list">${[['uiProxy', 'United States 01'], ['uiAuto', 'Hong Kong 01'], ['uiStreaming', 'Singapore 01']]
        .map(([key, node]) => `<div class="d-block d-group">${i18n(key, 'i')}<p>${i18n(key, 'b')}<small>${node}</small></p></div>`)
        .join('')}</div>`,
    proxy: takeover('shuffle', 'uiSystemProxy', true),
    tun: takeover('vpn', 'uiTun', false),
    lan:
      header('devices', 'uiIntranet', '', glyph('copy')) +
      `<p class="d-num mid">192.168.1.10</p><div class="d-block d-lan-row"><p>${i18n('uiAllowLan', 'b')}${i18n('uiOff', 'small')}</p>${toggle(false)}</div>`,
    service: header('radar', 'uiService', '', more) + service('google', '38 ms') + service('github', '64 ms'),
    memory:
      header('memory', 'uiMemory', '', more) +
      `<p class="d-num mid">228.8<small>MB</small></p><div class="d-prop"><i></i><i></i></div>` +
      `<div class="d-leg"><p>${i18n('uiApp', 'small')}<b>182.6 MB</b></p><p>${i18n('uiCore', 'small')}<b>46.2 MB</b></p></div>`,
    table:
      `<div class="d-tabs"><p class="on"><b>10</b>${i18n('uiLive')}</p><p><b>1,284</b>${i18n('uiRecent')}</p><p><b>342</b><span>DNS</span></p></div>` +
      `<div class="d-list"><div class="d-tr d-th">${i18n('uiSource')}${i18n('vTarget')}${i18n('vExit')}${i18n('uiDownload')}${i18n('uiUpload')}</div>` +
      [
        ['Safari', 'www.youtube.com', 443, 'Singapore 01', '92 MB', '2.3 MB'],
        ['Chrome', 'github.com', 443, 'Hong Kong 01', '8.2 MB', '92 KB'],
        ['Telegram', '149.154.167.51', 443, 'Hong Kong 01', '3 MB', '918 KB'],
        ['Spotify', 'audio-fa.scdn.co', 443, 'Singapore 01', '43.9 MB', '37.1 KB'],
      ]
        .map(([app, host, port, ...rest]) =>
          `<div class="d-tr"><span><i>${app[0]}</i><b>${app}</b></span><span>${host}<small>:${port}</small></span>${rest.map((cell) => `<span>${cell}</span>`).join('')}</div>`)
        .join('') +
      '</div>',
  };
  const NAV = [['dashboard', 'uiDashboard'], ['proxies', 'uiProxies'], ['profiles', 'uiProfiles'], ['requests', 'uiRequests'], ['tools', 'uiTools']];
  const items = (list, filled) =>
    list.map(([name, key], i) => `<div class="d-item">${glyph(name, filled || i === 0 ? 'filled' : '')}${i18n(key)}</div>`).join('');
  const STATUS_BAR =
    '<b>9:41</b><i class="hole"></i><svg viewBox="0 0 66 14"><path d="M0 9.500h3V13H0zM4.700 7h3v6h-3zM9.400 4h3v9h-3zM14.100 1h3v12h-3z"/>' +
    '<path d="M29.500 1.500c2.900 0 5.500 1.100 7.400 3l-1.800 1.900a8 8 0 0 0-11.200 0l-1.800-1.900c1.900-1.900 4.500-3 7.400-3Zm0 4.700c1.600 0 3.100.6 4.200 1.700l-4.200 4.400-4.200-4.400a6 6 0 0 1 4.200-1.700Z"/>' +
    '<rect x="42" y="1" width="21" height="12" rx="4"/><rect x="64" y="5" width="1.600" height="4" rx=".8"/></svg>';

  const lerp = (a, b, t) => a + (b - a) * t;
  const unit = (value) => Math.min(Math.max(value, 0), 1);
  const smooth = (value) => {
    const t = unit(value);
    return t * t * (3 - 2 * t);
  };
  // A frame keeps a continuous corner where the browser can draw one, which reaches further along the sides.
  const REACH = globalThis.CSS?.supports('corner-shape', 'superellipse(1.7)') ? 1.53 : 1;

  // _WavyProgressPainter of the profile card.
  function drawUsage(svg, width, share) {
    const [use, rest, stop] = svg.children;
    const split = 2 + (width - 4) * share;
    let wave = 'M2 6';
    for (let x = 3; x <= split; x++) wave += `L${x} ${(6 + 3 * Math.sin(((x - 2) / 12) * 2 * Math.PI)).toFixed(2)}`;
    use.setAttribute('d', wave);
    rest.setAttribute('d', `M${(split + 10).toFixed(1)} 6H${(width - 12).toFixed(1)}`);
    stop.setAttribute('cx', (width - 4).toFixed(1));
  }

  function create(host) {
    const root = document.createElement('div');
    root.className = 'dash';
    root.innerHTML =
      `<p class="d-title" data-i18n="uiDashboard"></p><div class="d-edit">${glyph('edit', 'filled')}</div>` +
      Object.entries(BODY)
        .map(([name, body]) => `<div class="d-card d-${name}" data-card="${name}"><div class="d-in">${body}</div></div>`)
        .join('') +
      `<div class="d-side">${glyph('sidebar')}${items(NAV)}</div><div class="d-dock">${items(NAV.filter(([name]) => name !== 'requests'), true)}</div>` +
      `<div class="d-bar">${STATUS_BAR}</div><div class="cap"><i></i><i></i><i></i></div>`;
    host.append(root);
    const find = (selector) => root.querySelector(selector);
    const cards = [...root.querySelectorAll('.d-card')].map((node) => {
      const name = node.dataset.card;
      return { node, name, inner: node.firstChild, rects: CARDS[name], radii: RADII[name], parts: [] };
    });
    const resized = cards.filter(({ radii }) => radii);
    for (const { inner, parts } of resized) {
      for (const [list, stretched] of [[TYPE, false], [BOXES, true]]) {
        for (const node of inner.querySelectorAll(list)) {
          node.style.transformOrigin = '0 50%';
          // A phone has no peak and keeps the profile's usage behind the dock.
          const fade = node.matches('.d-peak') ? [3, 2] : node.matches('.d-days, .d-used > *, .d-wave') ? [4, 0] : null;
          parts.push({ node, stretched, fade, ends: [] });
        }
      }
    }
    const [title, edit, side, dock, bar, cap, speedCard, usage] =
      ['.d-title', '.d-edit', '.d-side', '.d-dock', '.d-bar', '.cap', '.d-speed', '.d-wave'].map(find);
    const size = { w: 0, h: 0 };
    let last = null;
    let view = -1;

    function setView(next) {
      if (view === next) return;
      view = next;
      root.classList.toggle('wide', next === 1);
      for (const { inner, rects } of resized) {
        inner.style.width = `${rects[next][2]}px`;
        inner.style.height = `${rects[next][3]}px`;
      }
      drawUsage(usage, CARDS.profile[next][2] - 40, 0.42);
    }

    // Reads where the parts of a card stand in either layout. On the way from one to the other they are moved and
    // scaled between the two, as laying out type at a new size on every frame is more than a phone has time for.
    function measure() {
      const from = last;
      for (const next of [0, 1]) {
        layout(next);
        const scale = root.getBoundingClientRect().width / root.offsetWidth;
        for (const { inner, parts } of resized) {
          const base = inner.getBoundingClientRect();
          for (const part of parts) {
            const box = part.node.getBoundingClientRect();
            const type = part.node.matches('svg, .d-flag, .d-go') ? box.width / scale : parseFloat(getComputedStyle(part.node).fontSize);
            part.ends[next] = {
              x: (box.left - base.left) / scale,
              y: (box.top + box.height / 2 - base.top) / scale,
              w: part.stretched ? box.width : type,
              h: part.stretched ? box.height : type,
            };
          }
        }
      }
      last = null;
      if (from !== null) layout(from);
    }

    // at runs from 0, a phone, to 1, a desktop. Things move across before they move up, so a card slides out from
    // beside its neighbour instead of over it.
    function layout(at) {
      if (at === last) return size;
      last = at;
      const across = smooth(at / 0.72);
      const along = smooth((at - 0.28) / 0.72);
      const wide = smooth((at - 0.3) / 0.7);
      const pair = ([from, to], i, t) => lerp(from[i], to[i], t).toFixed(2);
      const key = (name, t) => lerp(FRAMES[0][name], FRAMES[1][name], t);
      setView(wide < 0.5 ? 0 : 1);
      size.w = key('w', across);
      size.h = key('h', along);
      root.style.width = `${size.w.toFixed(2)}px`;
      root.style.height = `${size.h.toFixed(2)}px`;
      root.style.borderRadius = `${(key('r', along) * REACH).toFixed(2)}px`;
      root.style.setProperty('--bezel', `${key('bezel', along).toFixed(2)}px`);
      root.style.setProperty('--rim', wide.toFixed(3));
      bar.style.opacity = unit(1 - wide * 4).toFixed(3);
      cap.style.opacity = unit(wide * 3 - 2).toFixed(3);
      speedCard.style.opacity = (1 - smooth((at - 0.1) / 0.35)).toFixed(3);
      root.classList.toggle('loose', at > 0.06);
      for (const { node, rects } of cards) {
        node.style.transform = `translate(${pair(rects, 0, across)}px,${pair(rects, 1, along)}px)`;
      }
      const still = at === 0 || at === 1;
      for (const { node, name, rects, radii, parts } of resized) {
        node.style.width = `${pair(rects, 2, across)}px`;
        node.style.height = `${pair(rects, 3, along)}px`;
        node.style.borderRadius = `${(lerp(...radii, wide) * REACH).toFixed(1)}px`;
        if (name === 'mode') node.style.cornerShape = `superellipse(${lerp(1.7, 1, wide).toFixed(2)})`;
        for (const { node: part, ends, fade } of parts) {
          if (fade) part.style.opacity = unit(wide * fade[0] - fade[1]).toFixed(3);
          if (still || !ends[1]) {
            part.style.transform = '';
            continue;
          }
          const [from, to] = ends;
          const own = ends[view];
          const x = lerp(from.x, to.x, across) - own.x;
          const y = lerp(from.y, to.y, along) - own.y;
          part.style.transform =
            `translate(${x.toFixed(2)}px,${y.toFixed(2)}px) scale(${(lerp(from.w, to.w, wide) / own.w).toFixed(4)},${(lerp(from.h, to.h, wide) / own.h).toFixed(4)})`;
        }
      }
      title.style.transform = `translate(${pair(TITLE, 0, across)}px,${pair(TITLE, 1, along)}px)`;
      edit.style.transform = `translate(${pair(EDIT, 0, across)}px,${pair(EDIT, 1, along)}px)`;
      const sunk = smooth((at - 0.2) / 0.35) * (DOCK.bottom + 20);
      dock.style.transform = `translate(${((size.w - DOCK.w) / 2).toFixed(2)}px,${(size.h - DOCK.bottom + sunk).toFixed(2)}px)`;
      side.style.transform = `translateX(${(-SIDE * (1 - smooth((at - 0.45) / 0.45))).toFixed(2)}px)`;
      return size;
    }

    for (const { node, rects, radii } of cards) {
      if (radii) continue;
      node.style.width = `${rects[1][2]}px`;
      node.style.height = `${rects[1][3]}px`;
    }
    return { root, layout, measure };
  }

  return { create };
})();
