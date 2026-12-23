globalThis.FlClashSite = (() => {
  'use strict';

  const REPO = 'https://github.com/concord-net/FlClash';
  const FIRST_PAGE = 3;
  // Entries a group shows before the release is opened.
  const GROUP_LIMIT = 5;
  const TYPE_BY_TITLE = {
    'Breaking Changes': 'breaking',
    Features: 'feat',
    'Bug Fixes': 'fix',
    Performance: 'perf',
    Reverts: 'revert',
  };
  const TYPE_KEYS = { breaking: 'typeBreaking', feat: 'typeFeat', fix: 'typeFix', perf: 'typePerf', revert: 'typeRevert' };

  const STRINGS = {
    en: {
      pageTitle: 'FlClash – Clash proxy client for Android, Windows, macOS and Linux',
      pageDescription:
        'FlClash is a free, open-source Clash proxy client for Android, Windows, macOS and Linux, built on the Concord core, with rule routing, TUN mode and subscription import. No ads.',
      skip: 'Skip to downloads',
      langGroup: 'Language',
      railLabel: 'Sections',
      railCore: 'Core',
      railPlatforms: 'Platforms',
      railUi: 'Interface',
      railTheme: 'Theme',
      railFeatures: 'Features',
      railDownload: 'Download',
      railLog: 'Changelog',

      heroLede: 'A proxy client with its own Rust core and its own interface. One codebase for phones and desktops.',
      heroFree: 'Open source and free of ads',
      ctaDownload: (p) => `Download for ${p}`,
      ctaChoose: 'Choose a download',
      ctaIos: 'FlClash does not run on iOS. Pick a build for another device below.',
      scrollHint: 'The core, platforms, themes and downloads are below',
      startLabel: 'Start',
      stopLabel: 'Stop',
      running: 'Running',
      stopped: 'Stopped',

      coreLede: 'Our own proxy core, written in Rust. It reads Clash profiles and hands every connection to the exit your rules choose.',
      flowTitle: 'Rules decide where each connection leaves',
      flowSub: 'Match on domain, address, process or rule set, then send the connection to a group, straight out, or nowhere.',
      flowDirect: 'Direct',
      flowReject: 'Reject',

      perfTitle: 'The same traffic for less CPU and memory',
      perfAll: 'Overall',
      perfScopeLabel: 'Platform measured',
      perfMetricLabel: 'Metric',
      perfThroughput: 'Throughput',
      perfCpu: 'CPU time',
      perfMemory: 'Memory',
      perfScopeAll: 'Against the Go cores mihomo and sing-box, all published results together',
      perfScopeAndroid: 'Against the mihomo core FlClash used before, proxied traffic on a Snapdragon 888',
      perfScopeWindows: 'Against sing-box over TUN, in an ARM64 virtual machine',
      perfScopeMacos: 'Against mihomo over the SOCKS5 port',
      perfScopeLinux: 'Against mihomo over the SOCKS5 port',
      perfLinkBound: 'The phone’s own link sets the ceiling, so throughput is not compared',
      perfNote: 'Each figure is the geometric mean of the published results, including those where Concord trails.',
      perfLink: 'Method and every result',
      perfConcord: 'Concord',
      perfReference: 'Reference',
      protoTitle: 'Protocols it speaks',

      platTitle: 'One codebase, many platforms',
      platSub: 'Android, macOS, Windows and Linux share it. The layout follows the width of the window, not the system.',
      viewMobileTitle: 'Mobile view',
      viewMobileText: 'Cards in one column, navigation at the bottom. Phones use it, and so does a desktop window made narrow.',
      viewDesktopTitle: 'Desktop view',
      viewDesktopText: 'Cards in a grid, navigation at the side. A tablet or any window that is wide enough gets it.',

      uiTitle1: 'Every component is our own',
      uiText1: 'The interface comes from prism_ui, a library built on Flutter’s widgets layer alone, with no Material or Cupertino components underneath. Buttons, switches and sheets look and behave the same on every system.',
      uiTitle2: 'Depth comes from tone',
      uiText2: 'Page, card and block each sit one step lighter or darker than the last. No outlines are needed, and light and dark are tuned separately so they read alike.',
      lvPage: 'Page',
      lvCard: 'Card',
      lvBlock: 'Block',
      uiTitle3: 'Corners keep a continuous curve',
      uiText3: 'Every rounded corner is a superellipse, pills included, so the edge eases into the bend instead of snapping to an arc.',
      uiLink: 'prism_ui on GitHub',
      cornerPlain: 'Circular arc',
      cornerSuper: 'Superellipse',

      themeTitle: 'Pick one color and the whole app follows',
      themeSub: 'Eight presets or any color of your own, in four styles. Try one: this page uses the app’s real color schemes.',
      themeColor: 'Theme color',
      themeStyle: 'Color style',
      themeMode: 'Appearance',
      styleVivid: 'Vivid',
      styleTinted: 'Tinted',
      styleSoft: 'Soft',
      styleMonochrome: 'Monochrome',
      modeSystem: 'Follow system',
      modeLight: 'Light',
      modeDark: 'Dark',
      colorVermilion: 'Vermilion',
      colorBlue: 'Blue',
      colorPurple: 'Purple',
      colorPink: 'Pink',
      colorOrange: 'Orange',
      colorYellow: 'Yellow',
      colorGreen: 'Green',
      colorGraphite: 'Graphite',

      featTitle: 'What you can do with it',
      feat1Title: 'See where every connection went',
      feat1Text: 'Live connections, HTTP requests, DNS queries and logs sit side by side. Open one to see the rule it matched, the exit it took and how long it lived. Usage adds up by app, domain and node, and stays on your device.',
      feat2Title: 'Decrypt and rewrite HTTPS',
      feat2Text: 'Modules written for Surge, Loon, Quantumult X and Stash work as they are: rewrite headers, addresses and bodies, answer from a local file, or run a script. Only the hosts you list are ever decrypted.',
      feat3Title: 'Shape a subscription your way',
      feat3Text: 'Import profiles from a link or a file and edit them in the built-in editor. Add your own rules, proxies and groups, or write a script that reworks the profile after every update.',
      feat4Title: 'Join your own tailnet',
      feat4Text: 'Tailscale is built in. Reach your own devices by name while the proxy runs, and leave through one of them when you need its address.',
      feat5Title: 'At home on each system',
      feat5Text: 'Android gets a quick settings tile and per-app proxying. Desktops get a tray menu and global hotkeys. Back up to WebDAV or a file and restore on another device.',
      vApp: 'App',
      vTarget: 'Target',
      vExit: 'Exit',
      vDown: 'Download',
      vHeader: 'Header rewrite',
      vBody: 'Body rewrite',
      vMap: 'Map local',
      vScript: 'Script',
      vTile: 'Quick settings tile',
      vPerApp: 'App access control',
      vPerAppSub: '12 apps use the proxy',
      vHotkey: 'Global hotkeys',
      vBackup: 'WebDAV backup',
      vBackupSub: 'Finished today at 09:41',
      vTv: 'Android TV',
      vTvSub: 'Works from the remote',
      vExitNode: 'Exit node',
      deckModules: 'Modules',
      deckScript: 'Script',
      deckTailscale: 'Tailscale',
      deckSystem: 'System',

      uiDashboard: 'Dashboard',
      uiProxies: 'Proxies',
      uiProfiles: 'Profiles',
      uiConnections: 'Connections',
      uiRequests: 'Requests',
      uiTools: 'Tools',
      uiStatus: 'Status',
      uiRunTime: 'Run time',
      uiOrg: 'Organization',
      uiUpload: 'Upload',
      uiDownload: 'Download',
      uiTotal: 'Total',
      uiPeak: 'Peak',
      uiSpeed: 'Network speed',
      uiHome: 'Home',
      uiGood: 'Good',
      uiMode: 'Outbound',
      uiRule: 'Rule',
      uiGlobal: 'Global',
      uiDirect: 'Direct',
      uiSystemProxy: 'System proxy',
      uiTun: 'TUN',
      uiIntranet: 'Intranet IP',
      uiAllowLan: 'Allow LAN',
      uiOff: 'Disabled',
      uiProfile: 'Profile',
      uiDaysLeft: '30 days left',
      uiUsed: 'used',
      uiService: 'Service status',
      uiMemory: 'Memory info',
      uiApp: 'App',
      uiCore: 'Core',
      uiGroups: 'Proxy group',
      uiLive: 'Live connections',
      uiRecent: 'Recent requests',
      uiSource: 'Source',
      uiAuto: 'Auto',
      uiStreaming: 'Streaming',
      uiProxy: 'Proxy',

      dlTitle: 'Download',
      dlMeta: (d) => `Released ${d}`,
      dlLead: 'The build for this device is already selected. Each file says which devices it is for.',
      dlAll: 'All releases on GitHub',
      dlError: 'Release details could not be loaded. Download from GitHub Releases instead.',
      platformLabel: 'Platform',
      archLabel: 'Architecture',
      recommended: 'Recommended',
      copied: 'Copied',
      copy: 'Copy',
      copySha: (name) => `Copy the SHA-256 of ${name}`,
      hintAndroid: 'Not sure which one? Pick arm64-v8a.',
      hintWindows: 'ARM64 is for Snapdragon and other ARM laptops.',
      hintMacos: 'Apple menu › About This Mac shows your chip.',
      hintLinux: 'Pick the package format your distribution uses.',
      noteAndroidArm64: 'Most phones and tablets from recent years',
      noteAndroidArm32: 'Older 32-bit devices',
      noteAndroidX64: 'Emulators and x86 devices',
      winSetup: 'Installer',
      noteWinSetup: 'Adds a Start menu entry and an uninstaller',
      winPortable: 'Portable',
      noteWinPortable: 'Unzip and run, nothing to install',
      noteMacArm: 'Macs with an M-series chip',
      noteMacIntel: 'Macs with an Intel processor',
      noteDeb: '.deb package for Debian, Ubuntu and their derivatives',
      noteRpm: '.rpm package for Fedora, openSUSE and their derivatives',
      noteAppImage: 'Runs on most distributions without installing',
      tipFdroidTitle: 'F-Droid',
      tipFdroid: 'Add the FlClash repository to your F-Droid client to get updates there.',
      tipFdroidLink: 'Open the F-Droid repository',
      tipIntentTitle: 'Automation',
      tipIntent: 'Other apps can start, stop or toggle the proxy with these intent actions.',
      tipBrewTitle: 'Homebrew',
      tipBrew: 'Install from the terminal, and upgrade with brew later.',
      tipTrayTitle: 'Tray icon',
      tipTray:
        'The tray icon is a StatusNotifierItem. KDE Plasma, XFCE and most panels show it as is; GNOME needs the AppIndicator and KStatusNotifierItem Support extension.',

      clTitle: 'Changelog',
      clMeta: (n, d) => `${n} releases since ${d}`,
      clSearch: 'Search changes or versions',
      clLatest: 'Latest',
      clMore: (n) => `Show earlier releases (${n} more)`,
      clExpand: (n) => `Show ${n} more changes`,
      clResults: (e, v) => `${e} ${e === 1 ? 'change' : 'changes'} in ${v} ${v === 1 ? 'release' : 'releases'}`,
      clNone: (q) => `Nothing matches “${q}”.`,
      clClear: 'Clear',
      clEmpty: 'Internal improvements only.',
      clError: 'The changelog could not be loaded.',
      clErrorLink: 'Read CHANGELOG.md on GitHub',
      clOnGithub: 'Release page',
      clOnGithubLabel: (v) => `Release ${v} on GitHub`,
      typeBreaking: 'Breaking changes',
      typeFeat: 'Features',
      typeFix: 'Fixes',
      typePerf: 'Performance',
      typeRevert: 'Reverts',

      footLicense: 'Free and open source under GPL-3.0.',
      footUpdated: 'This page updates with every release.',
      footReleases: 'Releases',
      footTelegram: 'Telegram channel',
      footCore: 'Concord core',
      stars: (n) => `${n} stars on GitHub`,
    },
    zh: {
      pageTitle: 'FlClash – 基于 Concord 内核的多平台代理客户端，支持 Android、Windows、macOS、Linux',
      pageDescription:
        'FlClash 是免费开源的 Clash 代理客户端，基于 Concord 内核，支持 Android、Windows、macOS 与 Linux，提供规则分流、TUN 模式与订阅导入，没有广告。',
      skip: '跳到下载',
      langGroup: '语言',
      railLabel: '章节',
      railCore: '内核',
      railPlatforms: '跨端',
      railUi: '界面',
      railTheme: '主题',
      railFeatures: '功能',
      railDownload: '下载',
      railLog: '日志',

      heroLede: '多平台代理客户端。|内核用 Rust 自研，|界面从头自绘，|手机和桌面|共用一套代码。',
      heroFree: '开源，无广告',
      ctaDownload: (p) => `下载 ${p} 版`,
      ctaChoose: '选择下载版本',
      ctaIos: 'FlClash 不支持 iOS，可以在下方选择其他设备的版本。',
      scrollHint: '往下看内核、跨端、主题和下载',
      startLabel: '启动',
      stopLabel: '停止',
      running: '运行中',
      stopped: '已停止',

      coreLede: '自研的 Rust 代理内核。|读取 Clash 配置，|把每条连接|交给规则选定的出口。',
      flowTitle: '规则决定|每条连接|从哪里出去',
      flowSub: '按域名、地址、进程或规则集匹配，然后交给策略组、直接连接，或者拒绝。',
      flowDirect: '直连',
      flowReject: '拒绝',

      perfTitle: '同样的流量，|更少的 CPU 和内存',
      perfAll: '总体',
      perfScopeLabel: '测试平台',
      perfMetricLabel: '指标',
      perfThroughput: '吞吐',
      perfCpu: 'CPU 时间',
      perfMemory: '内存',
      perfScopeAll: '对比 Go 内核 mihomo 与 sing-box，合并全部公开结果',
      perfScopeAndroid: '对比 FlClash 原先使用的 mihomo 内核，骁龙 888 手机，经代理的流量',
      perfScopeWindows: '对比 sing-box，TUN 模式，ARM64 虚拟机',
      perfScopeMacos: '对比 mihomo，SOCKS5 端口',
      perfScopeLinux: '对比 mihomo，SOCKS5 端口',
      perfLinkBound: '手机的上限由网络决定，不比较吞吐',
      perfNote: '每个数字都是公开结果的几何平均，Concord 落后的项目也计算在内。',
      perfLink: '测试方法与全部结果',
      perfConcord: 'Concord',
      perfReference: '对照内核',
      protoTitle: '支持的协议',

      platTitle: '一套代码，|多个平台',
      platSub: 'Android、macOS、Windows 和 Linux 共用同一套界面，布局只看窗口宽度，不看系统。',
      viewMobileTitle: '移动视图',
      viewMobileText: '卡片排成一列，导航在底部。手机上是这样，桌面上把窗口拉窄也是这样。',
      viewDesktopTitle: '桌面视图',
      viewDesktopText: '卡片铺成网格，导航移到侧边。平板或任何够宽的窗口都会用它。',

      uiTitle1: '每个组件|都由自己绘制',
      uiText1: '界面来自自研的组件库 prism_ui，只建立在 Flutter 的 widgets 层上，底下没有 Material，也没有 Cupertino 组件。按钮、开关和弹出面板在每个系统上长得一样，用起来也一样。',
      uiTitle2: '层次来自明度',
      uiText2: '页面、卡片、内容块，一层比一层深或浅一级，不需要描边来分隔。浅色和深色分别调过，看起来分量相当。',
      lvPage: '页面',
      lvCard: '卡片',
      lvBlock: '内容块',
      uiTitle3: '转角是|连续的曲线',
      uiText3: '所有圆角都是超椭圆，胶囊按钮也不例外。直边是慢慢弯进转角的，不会突然接上一段圆弧。',
      uiLink: '在 GitHub 查看 prism_ui',
      cornerPlain: '圆弧',
      cornerSuper: '超椭圆',

      themeTitle: '选一种颜色，|整个应用跟着变',
      themeSub: '八种预设或任意自定义颜色，配四种风格。可以直接点，这个页面用的就是应用里的配色。',
      themeColor: '主题色',
      themeStyle: '配色风格',
      themeMode: '外观',
      styleVivid: '鲜明',
      styleTinted: '氛围',
      styleSoft: '柔和',
      styleMonochrome: '单色',
      modeSystem: '跟随系统',
      modeLight: '浅色',
      modeDark: '深色',
      colorVermilion: '朱红',
      colorBlue: '蓝色',
      colorPurple: '紫色',
      colorPink: '粉色',
      colorOrange: '橙色',
      colorYellow: '黄色',
      colorGreen: '绿色',
      colorGraphite: '石墨',

      featTitle: '用它能做什么',
      feat1Title: '每条连接去了哪里|都看得到',
      feat1Text: '实时连接、HTTP 请求、DNS 查询和日志放在一起，点开就能看到命中的规则、走过的出口和持续时间。用量按应用、域名和节点累计，数据只留在本机。',
      feat2Title: '解密并改写| HTTPS',
      feat2Text: '为 Surge、Loon、Quantumult X 和 Stash 写的模块可以直接用：改写请求头、地址和正文，用本地文件应答，或者运行脚本。只有列出的主机才会被解密。',
      feat3Title: '订阅|按自己的方式改',
      feat3Text: '从链接或文件导入配置，用内置编辑器修改。可以添加自己的规则、代理和策略组，也可以写一段脚本，让它在每次更新后重新处理配置。',
      feat4Title: '接入自己的| tailnet',
      feat4Text: '内置 Tailscale。开着代理也能用名字访问自己的设备，需要时还可以从其中一台出去。',
      feat5Title: '贴合每个系统',
      feat5Text: 'Android 有快捷设置磁贴和分应用代理，桌面有托盘菜单和全局快捷键。备份到 WebDAV 或本地文件，换台设备就能恢复。',
      vApp: '应用',
      vTarget: '目标',
      vExit: '出口',
      vDown: '下载',
      vHeader: '改写请求头',
      vBody: '改写正文',
      vMap: '本地映射',
      vScript: '脚本',
      vTile: '快捷设置磁贴',
      vPerApp: '应用访问控制',
      vPerAppSub: '12 个应用经过代理',
      vHotkey: '全局快捷键',
      vBackup: 'WebDAV 备份',
      vBackupSub: '今天 09:41 完成',
      vTv: 'Android TV',
      vTvSub: '用遥控器操作',
      vExitNode: '出口节点',
      deckModules: '模块',
      deckScript: '覆写脚本',
      deckTailscale: 'Tailscale',
      deckSystem: '系统集成',

      uiDashboard: '仪表盘',
      uiProxies: '代理',
      uiProfiles: '配置',
      uiConnections: '连接',
      uiRequests: '请求',
      uiTools: '工具',
      uiStatus: '状态',
      uiRunTime: '运行时长',
      uiOrg: '组织',
      uiUpload: '上传',
      uiDownload: '下载',
      uiTotal: '累计',
      uiPeak: '峰值',
      uiSpeed: '网络速度',
      uiHome: '住宅',
      uiGood: '优',
      uiMode: '出站',
      uiRule: '规则',
      uiGlobal: '全局',
      uiDirect: '直连',
      uiSystemProxy: '系统代理',
      uiTun: '虚拟网卡',
      uiIntranet: '内网 IP',
      uiAllowLan: '局域网代理',
      uiOff: '已关闭',
      uiProfile: '配置',
      uiDaysLeft: '剩余 30 天',
      uiUsed: '已用',
      uiService: '服务状态',
      uiMemory: '内存信息',
      uiApp: '应用',
      uiCore: '内核',
      uiGroups: '策略组',
      uiLive: '实时连接',
      uiRecent: '最近请求',
      uiSource: '来源',
      uiAuto: '自动选择',
      uiStreaming: '流媒体',
      uiProxy: '节点选择',

      dlTitle: '下载',
      dlMeta: (d) => `${d}发布`,
      dlLead: '已为当前设备选好安装包，每个文件都注明了适用的设备。',
      dlAll: '在 GitHub 查看全部版本',
      dlError: '未能读取版本信息，请前往 GitHub Releases 下载。',
      platformLabel: '平台',
      archLabel: '架构',
      recommended: '推荐',
      copied: '已复制',
      copy: '复制',
      copySha: (name) => `复制 ${name} 的 SHA-256`,
      hintAndroid: '不确定选哪个？选 arm64-v8a。',
      hintWindows: 'ARM64 适用于骁龙等 ARM 架构笔记本。',
      hintMacos: '在苹果菜单 › 关于本机中可以查看芯片类型。',
      hintLinux: '按发行版使用的软件包格式选择。',
      noteAndroidArm64: '近几年的绝大多数手机与平板',
      noteAndroidArm32: '较老的 32 位设备',
      noteAndroidX64: '模拟器与 x86 设备',
      winSetup: '安装版',
      noteWinSetup: '添加开始菜单入口与卸载程序',
      winPortable: '便携版',
      noteWinPortable: '解压即用，无需安装',
      noteMacArm: '搭载 M 系列芯片的 Mac',
      noteMacIntel: '搭载 Intel 处理器的 Mac',
      noteDeb: '.deb 安装包，也适用于其衍生版',
      noteRpm: '.rpm 安装包，也适用于其衍生版',
      noteAppImage: '适用于多数发行版，无需安装',
      tipFdroidTitle: 'F-Droid',
      tipFdroid: '在 F-Droid 客户端中添加 FlClash 仓库，即可在那里接收更新。',
      tipFdroidLink: '打开 F-Droid 仓库',
      tipIntentTitle: '自动化',
      tipIntent: '其他应用可以通过以下 Intent Action 启动、停止或切换代理。',
      tipBrewTitle: 'Homebrew',
      tipBrew: '在终端中安装，之后用 brew 升级。',
      tipTrayTitle: '托盘图标',
      tipTray: '托盘图标是 StatusNotifierItem。KDE Plasma、XFCE 和多数面板直接显示；GNOME 需要安装 AppIndicator and KStatusNotifierItem Support 扩展。',

      clTitle: '更新日志',
      clMeta: (n, d) => `自 ${d}以来共 ${n} 个版本`,
      clSearch: '搜索更新内容或版本',
      clLatest: '最新',
      clMore: (n) => `显示更早的版本（还有 ${n} 个）`,
      clExpand: (n) => `展开其余 ${n} 条`,
      clResults: (e, v) => `${v} 个版本中有 ${e} 条匹配`,
      clNone: (q) => `没有与「${q}」相关的更新。`,
      clClear: '清除',
      clEmpty: '仅内部改进。',
      clError: '未能加载更新日志。',
      clErrorLink: '在 GitHub 查看 CHANGELOG.md',
      clOnGithub: '发布页',
      clOnGithubLabel: (v) => `在 GitHub 查看 ${v} 发布页`,
      typeBreaking: '不兼容变更',
      typeFeat: '新功能',
      typeFix: '问题修复',
      typePerf: '性能',
      typeRevert: '回退',

      footLicense: '以 GPL-3.0 协议免费开源。',
      footUpdated: '本页随每次发布自动更新。',
      footReleases: '发布页',
      footTelegram: 'Telegram 频道',
      footCore: 'Concord 内核',
      stars: (n) => `GitHub 上有 ${n} 个星标`,
    },
  };

  function parseChangelog(markdown) {
    const versions = [];
    let version = null;
    let group = null;
    let entry = null;
    for (const raw of markdown.split(/\r?\n/)) {
      const line = raw.trimEnd();
      let match = line.match(/^## (v?\d[^\s(]*)(?: \((\d{4}-\d{2}-\d{2})\))?$/);
      if (match) {
        version = { tag: match[1], version: match[1].replace(/^v/, ''), date: match[2] || '', groups: [], empty: false };
        versions.push(version);
        group = null;
        entry = null;
        continue;
      }
      if (!version) continue;
      match = line.match(/^\*\*(.+)\*\*$/);
      if (match) {
        group = { type: TYPE_BY_TITLE[match[1]] || 'other', title: match[1], entries: [] };
        version.groups.push(group);
        entry = null;
        continue;
      }
      match = line.match(/^[-*] (.+)$/);
      if (match) {
        if (!group) {
          group = { type: null, title: '', entries: [] };
          version.groups.push(group);
        }
        entry = parseEntry(match[1]);
        group.entries.push(entry);
        continue;
      }
      if (entry && /^\s+\S/.test(raw)) {
        entry.text += ` ${raw.trim()}`;
        continue;
      }
      if (line === 'Internal improvements only.') version.empty = true;
    }
    return versions;
  }

  function parseEntry(source) {
    let text = source;
    let scope = null;
    let id = null;
    const scoped = text.match(/^\*\*([^*]+)\*\* (.+)$/);
    if (scoped) {
      scope = scoped[1];
      text = scoped[2];
    }
    const hashed = text.match(/^(.*) \(([0-9a-f]{7,40})\)$/);
    if (hashed) {
      text = hashed[1];
      id = hashed[2];
    }
    return { scope, text, id };
  }

  function translate(lang, key, ...args) {
    const value = STRINGS[lang][key] ?? STRINGS.en[key] ?? key;
    return typeof value === 'function' ? value(...args) : value;
  }

  function formatDate(iso, lang) {
    if (!iso) return '';
    return new Intl.DateTimeFormat(lang === 'zh' ? 'zh-CN' : 'en', {
      year: 'numeric',
      month: lang === 'zh' ? 'long' : 'short',
      day: 'numeric',
      timeZone: 'UTC',
    }).format(new Date(`${iso}T00:00:00Z`));
  }

  function changelogMeta(versions, lang) {
    const oldest = versions.filter((version) => version.date).pop();
    return oldest ? translate(lang, 'clMeta', versions.length, formatDate(oldest.date, lang)) : '';
  }

  // A | in a string marks where a Chinese heading may break, so a phrase is never split.
  function fillText(node, text) {
    const parts = text.split('|');
    node.replaceChildren(...parts.flatMap((part, i) => (i ? [document.createElement('wbr'), part] : [part])));
  }

  function escapeHtml(text) {
    return String(text).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
  }

  function highlight(text, query) {
    if (!query) return escapeHtml(text);
    const lower = text.toLowerCase();
    let html = '';
    let from = 0;
    for (let at = lower.indexOf(query); at !== -1; at = lower.indexOf(query, from)) {
      html += `${escapeHtml(text.slice(from, at))}<mark>${escapeHtml(text.slice(at, at + query.length))}</mark>`;
      from = at + query.length;
    }
    return html + escapeHtml(text.slice(from));
  }

  function releaseHtml(version, groups, { lang, query, isLatest, ago }) {
    const t = (key, ...args) => translate(lang, key, ...args);
    const tag = escapeHtml(version.tag);
    let held = 0;
    const sections = groups.map((group) => {
      const title = group.type ? (TYPE_KEYS[group.type] ? t(TYPE_KEYS[group.type]) : group.title) : '';
      const heading = title ? `<h4 class="group-title">${escapeHtml(title)}</h4>` : '';
      const entries = group.entries.map((entry, index) => {
        const extra = !query && index >= GROUP_LIMIT;
        if (extra) held++;
        const scope = entry.scope ? `<span class="scope">${highlight(entry.scope, query)}</span>` : '';
        const hash = entry.id ? `<a class="hash" href="${REPO}/commit/${entry.id}">${entry.id.slice(0, 7)}</a>` : '';
        return `<li class="${extra ? 'entry extra' : 'entry'}"><span class="entry-text">${scope}${highlight(entry.text, query)}</span>${hash}</li>`;
      });
      return (
        `<section class="group" data-type="${escapeHtml(group.type || 'plain')}">` +
        `${heading}<ul class="entries">${entries.join('')}</ul></section>`
      );
    });
    const empty = version.empty && !groups.length ? `<p class="empty">${escapeHtml(t('clEmpty'))}</p>` : '';
    const title = ago ? ` title="${escapeHtml(ago(version.date))}"` : '';
    const date = version.date
      ? `<time datetime="${version.date}"${title}>${formatDate(version.date, lang)}</time>`
      : '';
    const expand = held
      ? `<button class="expand" type="button" data-expand>${escapeHtml(t('clExpand', held))}</button>`
      : '';
    return (
      `<article class="release" id="${tag}"><header class="release-head"><h3 class="ver-row">` +
      `<a class="ver" href="#${tag}">${highlight(version.version, query)}</a>` +
      (isLatest ? `<span class="latest">${escapeHtml(t('clLatest'))}</span>` : '') +
      `</h3><p class="when">${date}<a href="${REPO}/releases/tag/${tag}" ` +
      `aria-label="${escapeHtml(t('clOnGithubLabel', version.tag))}">${escapeHtml(t('clOnGithub'))}</a></p>` +
      `</header><div class="release-body">${empty}${sections.join('')}${expand}</div></article>`
    );
  }

  function timelineHtml(items, { lang, query = '', latestTag, ago }) {
    return items
      .map(({ version, groups }) => releaseHtml(version, groups, { lang, query, isLatest: version.tag === latestTag, ago }))
      .join('');
  }

  // Percent change against the reference, from concord/README.md: `all` from its opening figures, the others from the
  // rows of its Performance table that their scope names.
  const PERF = {
    all: { scope: 'perfScopeAll', memory: -56, cpu: -31, throughput: 16 },
    android: { scope: 'perfScopeAndroid', memory: -49, cpu: -31, throughput: null },
    windows: { scope: 'perfScopeWindows', memory: -67, cpu: -13, throughput: 5 },
    macos: { scope: 'perfScopeMacos', memory: -67, cpu: -35, throughput: 11 },
    linux: { scope: 'perfScopeLinux', memory: -49, cpu: -25, throughput: 17 },
  };

  function signedPercent(value) {
    const whole = Math.round(value);
    return `${whole > 0 ? '+' : whole < 0 ? '−' : ''}${Math.abs(whole)}%`;
  }

  return {
    REPO,
    FIRST_PAGE,
    STRINGS,
    PERF,
    parseChangelog,
    translate,
    formatDate,
    signedPercent,
    changelogMeta,
    fillText,
    escapeHtml,
    timelineHtml,
  };
})();
