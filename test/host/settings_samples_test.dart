import 'dart:convert';

import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../database/state_commands.dart' show expectStateSample;
import 'recipe_settings.dart';

/// The settings `services/host` is held to. `former`, `upgraded` and `stores`
/// are what this app made of an earlier version's store while it read that
/// itself, and stay as they are.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the overrides of a profile', () {
    expectStateSample('settings', settingsSample());
  });

  test('every setting', () {
    expectStateSample('settings/every', everySetting());
  });

  test('the defaults of each platform', () {
    expectStateSample('settings/platforms', {
      'dashboardWidgets': _names(defaultDashboardWidgets),
      'bypassDomain': defaultBypassDomain,
      'bypassDomain on Windows': [...defaultBypassDomain, windowsLocalBypass],
      'hotKeyActions': json.decode(json.encode(defaultHotKeyActions)),
      'hotKeyActions on Windows': const <Object?>[],
    });
  });
}

List<String> _names(Iterable<Enum> values) => [
  for (final value in values) value.name,
];
