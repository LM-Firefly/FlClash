import 'dart:convert';

import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/models/models.dart';

import 'host_cache.dart';

HostTopic<T> _group<T>(String name, T Function(JsonMap json) read) =>
    HostTopic(name, (json) => read(json! as JsonMap));

final appSettingTopic = _group('appSettingProps', AppSettingProps.fromJson);
final windowTopic = _group('windowGeometry', WindowProps.fromJson);
final vpnTopic = _group('vpnProps', VpnProps.fromJson);
final networkTopic = _group('networkProps', NetworkProps.fromJson);
final themeTopic = _group('themeProps', ThemeProps.fromJson);
final proxiesStyleTopic = _group(
  'proxiesStyleProps',
  ProxiesStyleProps.fromJson,
);
final patchClashTopic = _group('patchClashConfig', PatchClashConfig.fromJson);
final tailscaleTopic = _group('tailscale', Tailscale.fromJson);
final mcpTopic = _group('mcp', Mcp.fromJson);
final davTopic = HostTopic<DAVProps?>(
  'davProps',
  (json) => json == null ? null : DAVProps.fromJson(json as JsonMap),
);
final currentProfileTopic = HostTopic<int?>(
  'currentProfileId',
  (json) => json as int?,
);
final hotKeysTopic = HostTopic<List<HotKeyAction>>(
  'hotKeyActions',
  (json) => [
    for (final action in json! as List)
      HotKeyAction.fromJson(action as JsonMap),
  ],
);
final onDemandTopic = _group('onDemand', OnDemand.fromJson);

/// The port stored before this start, when nothing can listen on it.
final portResetTopic = HostTopic<Object?>('port_reset', (json) => json);

/// Why the last changes are not saved.
final unsavedTopic = HostTopic<String?>('unsaved', (json) => json as String?);

final settingsTopics = <HostTopic<Object?>>[
  appSettingTopic,
  windowTopic,
  vpnTopic,
  networkTopic,
  themeTopic,
  proxiesStyleTopic,
  patchClashTopic,
  tailscaleTopic,
  mcpTopic,
  davTopic,
  currentProfileTopic,
  hotKeysTopic,
  onDemandTopic,
  portResetTopic,
  unsavedTopic,
];

/// What turns [held] into [value], by the paths `settings.edit` takes.
JsonMap settingChanges(String group, Object? held, Object? value) {
  final [before, after] = [
    for (final value in [held, value]) json.decode(json.encode(value)),
  ];
  if (before is! JsonMap || after is! JsonMap) {
    return {'/$group': after};
  }
  return {
    for (final MapEntry(:key, :value) in after.entries)
      if (json.encode(value) != json.encode(before[key]))
        // The host writes one of its settings, which the rest is not to undo.
        if ((key, before[key]) case ('mitm', final JsonMap held))
          ...settingChanges('$group/$key', held, value)
        else
          '/$group/$key': value,
  };
}
