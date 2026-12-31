// ignore_for_file: constant_identifier_names

import 'package:collection/collection.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/widgets.dart';

import 'layout.dart';
import 'system.dart';

/// Subscription servers match it in the User-Agent.
const appName = 'FlClash';

/// The status card's glow while su is granted stays off until the card shows
/// something that needs root again.
const suAccessGlowShown = false;

const packageName = 'com.follow.clash';

/// `AT_LOGIN` in `services/host/src/desktop/autostart/mod.rs`.
const atLoginArgument = '--login';
const maxTextScale = 1.4;
const minTextScale = 0.8;

const developerBuild = bool.fromEnvironment('DEVELOPER');

const disclaimerVersion = 1;

/// Depends on [context]'s text scaler, so the caller rebuilds when the system
/// font scale changes.
double systemTextScaleOf(BuildContext context) {
  MediaQuery.textScalerOf(context);
  return WidgetsBinding.instance.platformDispatcher.textScaleFactor;
}

/// Milliseconds one manual delay test may take. The Core uses the longest
/// health-check timeout the config declares for the address instead.
const delayTestTimeoutOptions = [500, 1000, 2000, 5000, 8000];

const defaultDelayTestTimeout = 8000;

const delayTimedOutValue = -1;

const maxConcurrentImports = 4;
const maxConcurrentIconLoads = 8;

/// The largest well an app's icon fills: a desktop detail header's.
const appIconExtent = 52.0;

const renderThrottleDuration = Duration(milliseconds: 300);
const defaultUpdateDuration = Duration(days: 1);
const MMDB = 'GEOIP.metadb';
const ASN = 'ASN.mmdb';
const GEOSITE = 'GEOSITE.dat';

final double kHeaderHeight = getWindowHeaderHeight(
  isDesktop: system.isDesktop,
  isMacOS: system.isMacOS,
);
const profilesDirectoryName = 'profiles';
const coreTempDirectoryName = 'temp';
const providersDirectoryName = 'providers';
const rulesProviderDirectoryName = 'rules';

/// The Core reads the CA here, and map-local files only from `resources`.
const mitmDirectoryName = 'mitm';
const mitmModulesDirectoryName = 'modules';

/// By the key the host knows each app's User-Agent by.
const mitmModuleUserAgents = {
  'surge': 'Surge',
  'loon': 'Loon',
  'shadowrocket': 'Shadowrocket',
  'stash': 'Stash',
  'quantumult-x': 'Quantumult X',
};

const localhost = '127.0.0.1';
const bootRecordKey = 'boot_record';
const repository = 'concord-net/FlClash';
const maxMobileWidth = 600;
const maxLaptopWidth = 840;
const defaultTestUrl = 'https://www.gstatic.com/generate_204';

const shareLinkSchemes = {
  'hysteria',
  'hysteria2',
  'hy2',
  'hysteria2+realm',
  'hy2+realm',
  'tuic',
  'trojan',
  'vless',
  'vmess',
  'ss',
  'ssr',
  'socks',
  'socks5',
  'socks5h',
  'anytls',
  'naive+https',
  'naive+quic',
  'mierus',
};

const stringListEquality = ListEquality<String>();
const intListEquality = ListEquality<int>();
const profileListEquality = ListEquality<Profile>();
const customProxiesEquality = ListEquality<CustomProxy>();
const stringAndStringMapEntryListEquality =
    ListEquality<MapEntry<String, String>>();
const keyboardModifierListEquality = SetEquality<KeyboardModifier>();

const proxiesListStoreKey = PageStorageKey<String>('proxies_list');
const toolsStoreKey = PageStorageKey<String>('tools');
const profilesStoreKey = PageStorageKey<String>('profiles');
const resourcesStoreKey = PageStorageKey<String>('resources');
const usageStoreKey = PageStorageKey<String>('usage');

const defaultPrimaryColor = 0xFFF44847;

const maxLogsLength = 1024;
const maxRequestsLength = 2000;
const maxDnsQueriesLength = 1024;

/// How long the Core may hold back what these lists are filled with.
const recordsGatheredMs = 1000;

const pausedMaxLogsLength = maxLogsLength * 2;
const pausedMaxDnsQueriesLength = maxDnsQueriesLength * 2;

const trafficSampleLength = 30;

// The app's own red, then iOS 27's system colors but the deeper blue of
// earlier iOS, in the order of the macOS accent colors, without the system red
// that looks the same as the app's.
const defaultPrimaryColors = [
  defaultPrimaryColor,
  0xFF007AFF,
  0xFFCB30E0,
  0xFFFF2D55,
  0xFFFF8D28,
  0xFFFFCC00,
  0xFF34C759,
  0xFF8E8E93,
];

const scriptTemplate = '''
const main = (config) => {
  return config;
}''';

const databaseFileName = 'database.sqlite';
