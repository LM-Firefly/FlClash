import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/host/wifi_permission.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system/system.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';

class _Permissions extends Fake implements PermissionsApi {
  WifiNamePermission answer = WifiNamePermission.granted;

  @override
  Future<WifiNamePermission> wifiName() async => answer;

  @override
  Future<WifiNamePermission> requestWifiName() async => answer;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Android answers with the permission every platform has', () async {
    final android = _Permissions();
    final permission = androidWifiPermission(android);

    for (final (answer, expected) in [
      (WifiNamePermission.granted, WifiSsidPermission.granted),
      (WifiNamePermission.denied, WifiSsidPermission.denied),
      (
        WifiNamePermission.permanentlyDenied,
        WifiSsidPermission.permanentlyDenied,
      ),
    ]) {
      android.answer = answer;
      expect(await permission.check(), expected);
      expect(await permission.request(), expected);
    }
  });

  test('the host answers for itself, and prompts only when asked to', () async {
    final sample = File('services/host/tests/wire/wifi_permissions.json');
    final names = json.decode(sample.readAsStringSync()) as List;
    final root = Directory.systemTemp.createTempSync('wifi_permission');
    addTearDown(() => root.deleteSync(recursive: true));
    await useAppPaths(root, temp: root);
    final state = await useTestHost();
    for (final (index, expected) in WifiSsidPermission.values.indexed) {
      for (final asks in [false, true]) {
        state.run.answers['wifi.permission'] = (params) {
          expect(params['asks'], asks);
          return names[index];
        };
        expect(await host.client.wifiPermission(asks: asks), expected);
      }
    }
    expect(names, hasLength(WifiSsidPermission.values.length));
  });
}
