import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

import 'models.dart';
import 'package:prism_ui/prism_ui.dart';

part 'generated/config.freezed.dart';
part 'generated/config.g.dart';

const defaultBypassDomain = [
  '*zhihu.com',
  '*zhimg.com',
  '*jd.com',
  '100ime-iat-api.xfyun.cn',
  '*360buyimg.com',
  'localhost',
  '*.local',
  '127.*',
  '10.*',
  '172.16.*',
  '172.17.*',
  '172.18.*',
  '172.19.*',
  '172.20.*',
  '172.21.*',
  '172.22.*',
  '172.23.*',
  '172.24.*',
  '172.25.*',
  '172.26.*',
  '172.27.*',
  '172.28.*',
  '172.29.*',
  '172.30.*',
  '172.31.*',
  '192.168.*',
];

/// WinINet's entry for every host without a dot; the other platforms leave it
/// out when they write the list.
const windowsLocalBypass = '<local>';

/// `%mixed-port%` is replaced with the mixed port when the script is served.
const defaultPacScript = '''function FindProxyForURL(url, host) {
  if (isPlainHostName(host)) {
    return "DIRECT";
  }
  return "PROXY 127.0.0.1:%mixed-port%; SOCKS5 127.0.0.1:%mixed-port%; DIRECT";
}
''';

const defaultUserAgents = ['clash-verge/v2.4.2', 'ClashforWindows/0.19.23'];

const defaultFilters = [
  Filter(
    label: 'Hong Kong',
    regex: r'(?i)🇭🇰|港|(?<![a-z])hk(?![a-z])|hong\s*kong',
  ),
  Filter(
    label: 'Taiwan',
    regex: r'(?i)🇹🇼|台湾|台灣|台北|新北|彰化|(?<![a-z])tw(?![a-z])|taiwan',
  ),
  Filter(
    label: 'Japan',
    regex: r'(?i)🇯🇵|日本|东京|東京|大阪|埼玉|(?<![a-z])jp(?![a-z])|japan|tokyo|osaka',
  ),
  Filter(
    label: 'Singapore',
    regex: r'(?i)🇸🇬|新加坡|狮城|獅城|(?<![a-z])sg(?![a-z])|singapore',
  ),
  Filter(
    label: 'United States',
    regex:
        r'(?i)🇺🇸|美国|美國|美西|美东|美東|洛杉矶|圣何塞|西雅图|硅谷|纽约'
        r'|(?<![a-z])usa?(?![a-z])|united\s*states',
  ),
  Filter(
    label: 'South Korea',
    regex: r'(?i)🇰🇷|韩国|韓國|首尔|首爾|(?<![a-z])kr(?![a-z])|korea|seoul',
  ),
  Filter(
    label: 'United Kingdom',
    regex:
        r'(?i)🇬🇧|英国|英國|伦敦|倫敦|(?<![a-z])(uk|gb)(?![a-z])'
        r'|united\s*kingdom|britain|london',
  ),
  Filter(
    label: 'Remaining Traffic',
    regex: r'(?i)剩余|剩餘|已用|流量\s*[:：]|traffic|remaining',
  ),
  Filter(label: 'Expiry Date', regex: r'(?i)到期|过期|過期|有效期|expir'),
  Filter(label: 'Traffic Reset', regex: r'(?i)重置|reset'),
  Filter(
    label: 'Website & Notices',
    regex:
        r'(?i)官网|官網|网址|網址|域名|公告|套餐|客服|群组|群組|频道|頻道'
        r'|website|telegram|(?<![a-z])tg(?![a-z])',
  ),
];

const defaultAuthenticationProps = AuthenticationProps();
const defaultAccessControlProps = AccessControlProps();

HotKeyAction _defaultHotKeyAction(HotAction action, PhysicalKeyboardKey key) {
  return HotKeyAction(
    action: action,
    key: key.usbHidUsage,
    modifiers: const {KeyboardModifier.control, KeyboardModifier.alt},
  );
}

// Windows reports AltGr as Ctrl+Alt, and every letter is an AltGr character
// on some layout (@ on German Q, ś on Polish S), so a default there would fire
// while the user types.
final List<HotKeyAction> defaultHotKeyActions = system.isWindows
    ? const []
    : [
        _defaultHotKeyAction(HotAction.view, PhysicalKeyboardKey.keyV),
        _defaultHotKeyAction(HotAction.start, PhysicalKeyboardKey.keyS),
        _defaultHotKeyAction(HotAction.mode, PhysicalKeyboardKey.keyM),
        _defaultHotKeyAction(HotAction.proxy, PhysicalKeyboardKey.keyP),
        _defaultHotKeyAction(HotAction.delayTest, PhysicalKeyboardKey.keyD),
      ];

const List<DashboardWidget> defaultDashboardWidgets = [
  DashboardWidget.currentOutbound,
  DashboardWidget.networkSpeed,
  DashboardWidget.outboundMode,
  DashboardWidget.vpnButton,
  DashboardWidget.networkTakeover,
  DashboardWidget.intranetIp,
  DashboardWidget.serviceStatus,
  DashboardWidget.profiles,
  DashboardWidget.proxyGroups,
  DashboardWidget.connectionStats,
];

const List<DashboardWidget> dashboardSlotWidgets = [
  DashboardWidget.intranetIp,
  DashboardWidget.profiles,
  DashboardWidget.serviceStatus,
  DashboardWidget.memoryInfo,
  DashboardWidget.usageToday,
];

const dashboardSlotCount = 4;

const List<DashboardWidget> defaultDashboardSlots = [
  DashboardWidget.intranetIp,
  DashboardWidget.profiles,
  DashboardWidget.serviceStatus,
  DashboardWidget.memoryInfo,
];

/// The four column grid has no hole to leave, so [dashboardSlotWidgets] fill it.
List<DashboardWidget> dashboardSlotsFromJson(List<dynamic>? dashboardSlots) {
  final byName = DashboardWidget.values.asNameMap();
  final slots = <DashboardWidget>{
    for (final name in dashboardSlots ?? const [])
      if (dashboardSlotWidgets.contains(byName[name])) byName[name]!,
    ...dashboardSlotWidgets,
  };
  return slots.take(dashboardSlotCount).toList();
}

const List<DashboardSwitchKind> defaultDashboardSwitches = [
  DashboardSwitchKind.systemProxy,
  DashboardSwitchKind.tun,
];

List<DashboardSwitchKind> dashboardSwitchesFromJson(
  List<dynamic>? dashboardSwitches,
) {
  final byName = DashboardSwitchKind.cells.asNameMap();
  final switches = <DashboardSwitchKind>{
    ...?dashboardSwitches?.map((name) => byName[name]).nonNulls,
    ...defaultDashboardSwitches,
  };
  return switches.take(defaultDashboardSwitches.length).toList();
}

@freezed
abstract class Filter with _$Filter {
  const factory Filter({required String label, required String regex}) =
      _Filter;

  factory Filter.fromJson(Map<String, Object?> json) => _$FilterFromJson(json);
}

@freezed
abstract class AppSettingProps with _$AppSettingProps {
  const factory AppSettingProps({
    String? locale,
    @Default(defaultDashboardWidgets) List<DashboardWidget> dashboardWidgets,
    @Default(defaultDashboardSlots)
    @JsonKey(fromJson: dashboardSlotsFromJson)
    List<DashboardWidget> dashboardSlots,
    @Default(defaultDashboardSwitches)
    @JsonKey(fromJson: dashboardSwitchesFromJson)
    List<DashboardSwitchKind> dashboardSwitches,
    @Default(StatusCardStyle.bloom) StatusCardStyle statusCardStyle,
    @Default(true) bool statusCardExitAddress,
    @Default(false) bool memoryTrend,
    @Default(false) bool onlyStatisticsProxy,
    @Default(true) bool trafficStatistics,
    @Default(true) bool showNotificationStopAction,
    @Default(false) bool autoLaunch,
    @Default(false) bool silentLaunch,
    @Default(false) bool autoRun,
    @Default(false) bool openLogs,
    @Default(true) bool closeConnections,
    @Default(defaultDelayTestTimeout) int delayTestTimeout,
    @Default(TabAnimation.fade) TabAnimation tabAnimation,
    @Default(true) bool floatingNavigationBar,
    @Default(true) bool autoCheckUpdate,
    @Default(UpdateChannel.stable) UpdateChannel updateChannel,
    @Default(true) bool sidebarExpanded,
    @Default(0) int acceptedDisclaimerVersion,
    @Default(true) bool minimizeOnExit,
    @Default(false) bool hidden,
    @Default(false) bool developerMode,
    @Default(true) bool showTrayTitle,
    @Default(true) bool monochromeTrayIcon,
    @Default(true) bool checkCertificate,
    @Default(defaultUserAgents) List<String> userAgents,
    @Default(defaultFilters) List<Filter> filters,
    @Default(false) bool hideIp,
    @Default(false) bool editorLineWrap,
    @Default(EditorFontSize.standard) EditorFontSize editorFontSize,
    @Default([]) List<String> serviceOrder,
    @Default([]) List<String> disabledServices,
    @Default({}) Map<String, Map<String, double>> tableColumnWidths,
    @Default(UsagePeriod.day) UsagePeriod usagePeriod,
    @Default(RequestsViewProps()) RequestsViewProps requestsView,
  }) = _AppSettingProps;

  factory AppSettingProps.fromJson(Map<String, Object?> json) =>
      _$AppSettingPropsFromJson(json);
}

@freezed
abstract class RequestsViewProps with _$RequestsViewProps {
  const factory RequestsViewProps({
    @Default(RequestsSegment.connections) RequestsSegment segment,
    @Default({}) Map<RequestsSegment, RecordFilterProps> filters,
  }) = _RequestsViewProps;

  factory RequestsViewProps.fromJson(Map<String, Object?> json) =>
      _$RequestsViewPropsFromJson(json);
}

extension RequestsViewPropsExt on RequestsViewProps {
  RecordFilterProps filtersOf(RequestsSegment segment) =>
      filters[segment] ?? const RecordFilterProps();
}

@freezed
abstract class RecordFilterProps with _$RecordFilterProps {
  const factory RecordFilterProps({
    /// The name in the list's own status enum; null keeps all.
    String? status,
    @Default(ConnectionOrder.time) ConnectionOrder order,
    @Default([]) List<ConditionProps> conditions,
    @Default([]) List<FacetProps> facets,
  }) = _RecordFilterProps;

  factory RecordFilterProps.fromJson(Map<String, Object?> json) =>
      _$RecordFilterPropsFromJson(json);
}

@freezed
abstract class ConditionProps with _$ConditionProps {
  const factory ConditionProps({
    /// The name in the list's own field enum.
    required String field,
    required String value,
    @Default(false) bool excludes,
    @Default(ConditionMatch.contains) ConditionMatch match,
    @JsonKey(unknownEnumValue: JsonKey.nullForUndefinedEnumValue)
    DecryptionOutcome? outcome,
  }) = _ConditionProps;

  factory ConditionProps.fromJson(Map<String, Object?> json) =>
      _$ConditionPropsFromJson(json);
}

@freezed
abstract class FacetProps with _$FacetProps {
  const factory FacetProps({
    required RecordFacetKind kind,
    required String value,
  }) = _FacetProps;

  factory FacetProps.fromJson(Map<String, Object?> json) =>
      _$FacetPropsFromJson(json);
}

@freezed
abstract class AccessControlProps with _$AccessControlProps {
  const factory AccessControlProps({
    @Default(false) bool enable,
    @Default(AccessControlMode.rejectSelected) AccessControlMode mode,
    @Default([]) List<String> acceptList,
    @Default([]) List<String> rejectList,
    @Default(AccessSortType.none) AccessSortType sort,
    @Default(true) bool isFilterSystemApp,
    @Default(true) bool isFilterNonInternetApp,
  }) = _AccessControlProps;

  factory AccessControlProps.fromJson(Map<String, Object?> json) =>
      _$AccessControlPropsFromJson(json);
}

extension AccessControlPropsExt on AccessControlProps {
  List<String> get currentList => switch (mode) {
    AccessControlMode.acceptSelected => acceptList,
    AccessControlMode.rejectSelected => rejectList,
  };

  AccessControlProps copyWithNewList(List<String> value) => switch (mode) {
    AccessControlMode.acceptSelected => copyWith(acceptList: value),
    AccessControlMode.rejectSelected => copyWith(rejectList: value),
  };
}

@freezed
abstract class WindowProps with _$WindowProps {
  const factory WindowProps({
    @Default(0) double width,
    @Default(0) double height,
    double? top,
    double? left,
    double? scale,
    @Default(false) bool maximized,
  }) = _WindowProps;

  factory WindowProps.fromJson(Map<String, Object?> json) =>
      _$WindowPropsFromJson(json);
}

/// Four dashboard columns at full density beside the expanded sidebar, with
/// room for the Windows and Linux title bar.
const defaultWindowSize = Size(1280, 880);

extension WindowPropsExt on WindowProps {
  Size? get savedSize {
    final size = Size(width, height);
    return size.isEmpty ? null : size;
  }

  Size get size => savedSize ?? defaultWindowSize;
}

@freezed
abstract class VpnProps with _$VpnProps {
  const factory VpnProps({
    @Default(true) bool enable,
    @Default(true) bool systemProxy,
    @Default(false) bool ipv6,
    @Default(true) bool allowBypass,
    @Default(false) bool dnsHijacking,
    @Default('') String inet4Address,
    @Default('') String inet6Address,
    @Default(defaultAccessControlProps) AccessControlProps accessControlProps,
  }) = _VpnProps;

  factory VpnProps.fromJson(Map<String, Object?> json) =>
      _$VpnPropsFromJson(json);
}

@freezed
abstract class AuthenticationProps with _$AuthenticationProps {
  const factory AuthenticationProps({
    @Default(false) bool enable,
    @Default('') String username,
    @Default('') String password,
  }) = _AuthenticationProps;

  factory AuthenticationProps.fromJson(Map<String, Object?> json) =>
      _$AuthenticationPropsFromJson(json);
}

@freezed
abstract class NetworkProps with _$NetworkProps {
  const factory NetworkProps({
    @Default(true) bool systemProxy,
    @Default(defaultBypassDomain) List<String> bypassDomain,
    @Default(false) bool pacMode,
    @Default(defaultPacScript) String pacScript,
    @Default(true) bool bypassPrivateRoute,
    @Default(false) bool appendSystemDns,
    @Default(defaultAuthenticationProps) AuthenticationProps authentication,
  }) = _NetworkProps;

  factory NetworkProps.fromJson(Map<String, Object?> json) =>
      _$NetworkPropsFromJson(json);
}

@freezed
abstract class ProxiesStyleProps with _$ProxiesStyleProps {
  const factory ProxiesStyleProps({
    @Default(ProxiesType.list) ProxiesType type,
    @Default(ProxiesSortType.none) ProxiesSortType sortType,
    @Default(ProxiesLayout.standard) ProxiesLayout layout,
    @Default(ProxiesIconStyle.filled) ProxiesIconStyle iconStyle,
    @Default(ProxyCardType.standard) ProxyCardType cardType,
    @Default(false) bool hideTimeoutProxies,
  }) = _ProxiesStyleProps;

  factory ProxiesStyleProps.fromJson(Map<String, Object?> json) =>
      _$ProxiesStylePropsFromJson(json);
}

@freezed
abstract class TextScale with _$TextScale {
  const factory TextScale({
    @Default(false) bool enable,
    @Default(1.0) double scale,
  }) = _TextScale;

  factory TextScale.fromJson(Map<String, Object?> json) =>
      _$TextScaleFromJson(json);
}

@freezed
abstract class ThemeProps with _$ThemeProps {
  const factory ThemeProps({
    int? primaryColor,
    @Default(defaultPrimaryColors) List<int> primaryColors,
    @Default(ThemeMode.system) ThemeMode themeMode,
    @Default(ColorStyle.vivid) ColorStyle colorStyle,
    @Default(false) bool pureBlack,
    @Default(false) bool sidebarBlur,
    @Default(false) bool filledPrefixIcons,
    @Default(ListStyle.divided) ListStyle listStyle,
    @Default(LiquidGlassMode.none) LiquidGlassMode liquidGlass,
    @Default(TextScale()) TextScale textScale,
    // `fontFamily` held the names of a removed enum, which old configs may
    // still carry.
    @JsonKey(name: 'systemFontFamily') String? fontFamily,
    // Worked out of the rest, for a window that opens before Dart runs.
    int? pageLight,
    int? pageDark,
  }) = _ThemeProps;

  factory ThemeProps.fromJson(Map<String, Object?> json) =>
      _$ThemePropsFromJson(json);
}

@freezed
abstract class TailscaleInbound with _$TailscaleInbound {
  const factory TailscaleInbound({
    @Default([]) List<int> tcp,
    @Default([]) List<int> udp,
  }) = _TailscaleInbound;

  factory TailscaleInbound.fromJson(Map<String, Object?> json) =>
      _$TailscaleInboundFromJson(json);
}

@freezed
abstract class Tailscale with _$Tailscale {
  const factory Tailscale({
    @Default(false) bool enable,
    @Default('') String hostname,
    @Default('') String authKey,
    @Default('') String controlUrl,
    @Default(false) bool ephemeral,
    @Default(false) bool acceptRoutes,
    @Default('') String exitNode,
    @Default(TailscaleInbound()) TailscaleInbound inbound,
  }) = _Tailscale;

  factory Tailscale.fromJson(Map<String, Object?> json) =>
      _$TailscaleFromJson(json);
}

@freezed
abstract class Mcp with _$Mcp {
  const factory Mcp({
    @Default(false) bool enable,
    @Default(defaultMcpPort) @JsonKey(fromJson: _mcpPortFromJson) int port,
    @Default(false) bool allowLan,
    @Default(false) bool allowTailscale,
    @Default('') String token,
    @Default(false) bool allowEditing,
  }) = _Mcp;

  factory Mcp.fromJson(Map<String, Object?> json) => _$McpFromJson(json);
}

const defaultMcpPort = 9191;
const minMcpPort = 1024;
const maxMcpPort = 65535;

int _mcpPortFromJson(Object? json) {
  final port = (json! as num).toInt();
  return port >= minMcpPort && port <= maxMcpPort ? port : defaultMcpPort;
}

enum OnDemandAction { run, pause }

@freezed
abstract class OnDemandNetwork with _$OnDemandNetwork {
  const factory OnDemandNetwork({
    required String ssid,
    required OnDemandAction action,
  }) = _OnDemandNetwork;

  factory OnDemandNetwork.fromJson(Map<String, Object?> json) =>
      _$OnDemandNetworkFromJson(json);
}

@freezed
abstract class OnDemand with _$OnDemand {
  const factory OnDemand({
    @Default(false) bool enable,
    @Default([]) List<OnDemandNetwork> networks,
    @Default(OnDemandAction.run) OnDemandAction wifi,
    @Default(OnDemandAction.run) OnDemandAction cellular,
    @Default(OnDemandAction.run) OnDemandAction ethernet,
  }) = _OnDemand;

  factory OnDemand.fromJson(Map<String, Object?> json) =>
      _$OnDemandFromJson(json);
}

extension OnDemandExt on OnDemand {
  OnDemandNetwork? named(String? ssid) =>
      networks.where((network) => network.ssid == ssid).firstOrNull;

  OnDemand setNamed(String ssid, OnDemandAction action) => copyWith(
    networks: named(ssid) == null
        ? [...networks, OnDemandNetwork(ssid: ssid, action: action)]
        : [
            for (final network in networks)
              network.ssid == ssid
                  ? OnDemandNetwork(ssid: ssid, action: action)
                  : network,
          ],
  );

  OnDemand removeNamed(String ssid) => copyWith(
    networks: [
      for (final network in networks)
        if (network.ssid != ssid) network,
    ],
  );
}

const tailscaleOutbound = 'TAILSCALE';

List<String> meshOutboundsOf(bool tailscale) => [
  if (tailscale) tailscaleOutbound,
];
