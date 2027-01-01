import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/config.dart';
import 'package:prism_ui/color.dart';

/// The words of the settings that decide no config, by where they stand.
final Map<String, List<Object?>> otherWords = {
  'locale': [null, 'en'],
  'dashboard': [for (final it in DashboardWidget.values) it.name],
  'dashboard switches': [for (final it in DashboardSwitchKind.cells) it.name],
  'status card': [for (final it in StatusCardStyle.values) it.name],
  'tab animation': [for (final it in TabAnimation.values) it.name],
  'update channel': [for (final it in UpdateChannel.values) it.name],
  'editor font': [for (final it in EditorFontSize.values) it.name],
  'usage': [for (final it in UsagePeriod.values) it.name],
  'requests': [for (final it in RequestsSegment.values) it.name],
  'access': [for (final it in AccessControlMode.values) it.name],
  'access order': [for (final it in AccessSortType.values) it.name],
  'proxies': [for (final it in ProxiesType.values) it.name],
  'proxies order': [for (final it in ProxiesSortType.values) it.name],
  'proxies layout': [for (final it in ProxiesLayout.values) it.name],
  'icons': [for (final it in ProxiesIconStyle.values) it.name],
  'cards': [for (final it in ProxyCardType.values) it.name],
  'theme': ['system', 'light', 'dark'],
  'color style': [for (final it in ColorStyle.values) it.name],
  'glass': [for (final it in LiquidGlassMode.values) it.name],
  'list style': [for (final it in ListStyle.values) it.name],
  'on demand': [for (final it in OnDemandAction.values) it.name],
  'controller': [for (final it in ExternalControllerStatus.values) it.value],
};
