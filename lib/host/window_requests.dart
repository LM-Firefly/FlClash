import 'dart:ui' show Locale;

import 'package:fl_clash/core/api/dto.dart' show JsonMap;
import 'package:fl_clash/enum/enum.dart';

import 'generated/host_api.dart';
import 'host_client.dart';

export 'generated/host_api.dart'
    show
        HostApi,
        Left,
        WindowRequest,
        WindowRequestExit,
        WindowRequestPicked,
        WindowRequestShowProxies,
        WindowRequestShowWindow,
        WindowRequestToggleWindow;

/// What the app that ended with its window hidden showed. Only the app reads it.
final class LeftPage {
  final PageLabel label;
  final Map<String, double> scrolls;

  const LeftPage(this.label, this.scrolls);

  LeftPage.fromJson(JsonMap json)
    : label = PageLabel.values.asNameMap()[json['page']] ?? PageLabel.dashboard,
      scrolls = {
        for (final MapEntry(:key, :value)
            in (json['scrolls'] as JsonMap).entries)
          key: (value as num).toDouble(),
      };

  JsonMap toJson() => {'page': label.name, 'scrolls': scrolls};
}

Left left = const Left(first: true);

extension LeftThere on Left {
  LeftPage? get shown => switch (page) {
    final JsonMap page => LeftPage.fromJson(page),
    _ => null,
  };

  PageLabel get label => asked is WindowRequestShowProxies
      ? PageLabel.proxies
      : shown?.label ?? PageLabel.dashboard;
}

extension WindowRequests on HostClient {
  Stream<WindowRequest> windowRequests() =>
      open(uiWatch).expand((frame) => frame.events);

  /// What the app speaks, for what the host shows while the settings name none.
  Future<void> showLanguage(Locale locale) =>
      send(HostApi.uiLanguage(language: locale.toLanguageTag()));

  /// No hotkey does anything for as long as this is listened to.
  Stream<void> recordHotKey() =>
      watch<void, void>('hotkeys.recording', decodeEvent: (_) {});
}
