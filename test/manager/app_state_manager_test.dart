import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/manager/app_manager.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host.dart';
import '../helpers/test_app.dart';

class _Address extends Fake implements InterfaceAddress {
  _Address(this.address);

  @override
  final String address;

  @override
  InternetAddressType get type => InternetAddressType.IPv4;
}

class _Wifi extends Fake implements NetworkInterface {
  _Wifi(String address) : addresses = [_Address(address)];

  @override
  final List<InterfaceAddress> addresses;

  @override
  String get name => 'wlan0';
}

void _pass(WidgetTester tester, List<AppLifecycleState> states) =>
    states.forEach(tester.binding.handleAppLifecycleStateChanged);

void _leave(WidgetTester tester) => _pass(tester, const [
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused,
]);

void _return(WidgetTester tester) => _pass(tester, const [
  AppLifecycleState.hidden,
  AppLifecycleState.inactive,
  AppLifecycleState.resumed,
]);

void main() {
  for (final (kind, shown) in [
    (HostKind.tunnelExtension, ['192.0.2.7', '192.0.2.8', '']),
    (HostKind.android, ['192.0.2.7', '192.0.2.7', '192.0.2.7']),
    (HostKind.desktop, ['192.0.2.7', '192.0.2.7', '192.0.2.7']),
  ]) {
    hostWidgets('$kind: the LAN address at opening and at each return', (
      tester,
    ) async {
      system.hostKind = kind;
      final lister = listNetworkInterfaces;
      addTearDown(() {
        system.hostKind = HostKind.desktop;
        listNetworkInterfaces = lister;
      });
      var interfaces = [_Wifi('192.0.2.7')];
      listNetworkInterfaces = ({bool includeLoopback = false}) async =>
          interfaces;
      await tester.pumpWidget(
        const TestApp(
          wrapInProviderScope: true,
          child: AppStateManager(child: SizedBox()),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AppStateManager)),
      );
      await tester.pump();
      final seen = [container.read(localIpProvider)];

      for (final next in [
        [_Wifi('192.0.2.8')],
        <_Wifi>[],
      ]) {
        interfaces = next;
        _leave(tester);
        _return(tester);
        await tester.pump();
        expect(container.read(localIpProvider), seen.last);
        await tester.pump(commonDuration);
        seen.add(container.read(localIpProvider));
      }

      expect(seen, shown);
    });
  }

  hostWidgets('beside an extension the host is told whether the app is seen', (
    tester,
  ) async {
    system.hostKind = HostKind.tunnelExtension;
    addTearDown(() => system.hostKind = HostKind.desktop);
    List<Object?> told() => [
      for (final (method, params) in widgetStore.channel.calls)
        if (method == 'ui.shown') (params! as Map)['shown'],
    ];
    await tester.pumpWidget(
      const TestApp(
        wrapInProviderScope: true,
        child: AppStateManager(child: SizedBox()),
      ),
    );
    await tester.pump(commonDuration);
    expect(told(), [true]);
    _leave(tester);
    await tester.pump(commonDuration);
    expect(told(), [true, false]);
    _return(tester);
    await tester.pump(commonDuration);
    expect(told(), [true, false, true]);
  });
}
