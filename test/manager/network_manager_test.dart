import 'package:fl_clash/common/system.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/manager/network_manager.dart';
import 'package:fl_clash/providers/on_demand.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host.dart';
import '../helpers/test_app.dart';

class _Permissions extends LocationPermissions {
  void grant() => state = WifiSsidPermission.granted;
}

void main() {
  for (final (kind, permissionsTold) in [
    (HostKind.desktop, 1),
    (HostKind.android, 0),
  ]) {
    hostWidgets('$kind: hands on every report, two alike too', (tester) async {
      system.hostKind = kind;
      addTearDown(() => system.hostKind = HostKind.desktop);
      final run = widgetStore.run;
      final told = <JsonMap>[];
      run.answers['run.wifi_permission'] = told.add;
      final permissions = _Permissions();
      final seen = <NetworkState>[];
      await tester.pumpWidget(
        TestApp(
          wrapInProviderScope: true,
          overrides: [
            locationPermissionsProvider.overrideWith(() => permissions),
          ],
          child: NetworkManager(
            onNetworkChanged: seen.add,
            child: const SizedBox(),
          ),
        ),
      );

      for (final number in [1, 2]) {
        run.showNetwork({'number': number, 'wifi': true, 'vpn': false});
        await tester.pumpAndSettle();
      }
      ProviderScope.containerOf(
        tester.element(find.byType(NetworkManager)),
      ).read(locationPermissionsProvider);
      permissions.grant();
      await tester.pumpAndSettle();

      expect(seen, [(wifi: true, vpn: false), (wifi: true, vpn: false)]);
      expect(told, hasLength(permissionsTold));
    });
  }
}
