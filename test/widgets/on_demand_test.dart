import 'dart:async';

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/host/wifi_permission.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/on_demand.dart';
import 'package:fl_clash/providers/run.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/on_demand.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/on_demand.dart';
import '../helpers/shown_run.dart';
import '../helpers/test_app.dart';

class _ResumeCalls extends SetupAction {
  final resumes = <bool>[];

  @override
  void build() {}

  @override
  Future<void> resume({required bool on}) async => resumes.add(on);
}

class _TestOnDemand extends OnDemandSetting {
  _TestOnDemand(this._initial);

  final OnDemand _initial;

  @override
  OnDemand build() => _initial;
}

class _TestLocationPermissions extends LocationPermissions {
  _TestLocationPermissions(this._initial);

  final WifiSsidPermission? _initial;
  Future<WifiSsidPermission> Function() answer = () async =>
      WifiSsidPermission.denied;
  int requests = 0;

  @override
  WifiPermission get wifi => (
    check: () async => _initial ?? WifiSsidPermission.denied,
    request: () {
      requests++;
      return answer();
    },
  );

  @override
  WifiSsidPermission? build() => _initial;
}

class _TestBatteryOptimizationIgnored extends BatteryOptimizationIgnored {
  _TestBatteryOptimizationIgnored(this._initial);

  final bool _initial;
  int requests = 0;

  @override
  Stream<bool> build() => Stream.value(_initial);

  @override
  Future<void> request() async {
    requests++;
    state = const AsyncData(true);
  }
}

void main() {
  late ProviderContainer container;

  _TestLocationPermissions location() =>
      container.read(locationPermissionsProvider.notifier)
          as _TestLocationPermissions;

  Future<void> pumpView(
    WidgetTester tester, {
    WifiSsidPermission? permission = WifiSsidPermission.denied,
    bool isAndroid = false,
    bool isMacOS = false,
    bool isWindows = false,
    OnDemand? onDemand,
    Size size = const Size(1400, 1000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    container = ProviderContainer(
      overrides: [
        onDemandSettingProvider.overrideWith(
          () => _TestOnDemand(onDemand ?? pausedIn(['Home'])),
        ),
        runStateProvider.overrideWith(ShownRun.new),
        setupActionProvider.overrideWith(_ResumeCalls.new),
        locationPermissionsProvider.overrideWith(
          () => _TestLocationPermissions(permission),
        ),
        batteryOptimizationIgnoredProvider.overrideWith(
          () => _TestBatteryOptimizationIgnored(false),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: OnDemandView(
            isAndroid: isAndroid,
            isMacOS: isMacOS,
            isWindows: isWindows,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a run that goes on is only paused by choosing to pause', (
    tester,
  ) async {
    await pumpView(tester);
    container.shownRun.show({
      'network': {'kind': 'wifi', 'ssid': 'Home'},
      'resumed': true,
    });
    await tester.pumpAndSettle();
    final setup = container.read(setupActionProvider.notifier) as _ResumeCalls;
    Future<void> choose(String action) async {
      await tester.tap(find.widgetWithText(ConnectedButton, action));
      await tester.pumpAndSettle();
    }

    OnDemandAction atHome() =>
        container.read(onDemandSettingProvider).networks.single.action;

    await choose('Pause');
    expect(setup.resumes, [false]);
    expect(atHome(), OnDemandAction.pause);

    await choose('Run');
    expect(setup.resumes, [false]);
    expect(atHome(), OnDemandAction.run);
  });

  testWidgets('the network in use is set by its own name, or with the others '
      'while none is named', (tester) async {
    await pumpView(tester, onDemand: const OnDemand(enable: true));
    Future<void> joins(String? ssid) async {
      container.shownRun.show({
        'network': {'kind': 'wifi', 'ssid': ssid},
      });
      await tester.pumpAndSettle();
    }

    OnDemand setting() => container.read(onDemandSettingProvider);
    final pause = find.widgetWithText(ConnectedButton, 'Pause');

    await joins(null);
    await tester.tap(pause);
    await tester.pumpAndSettle();
    expect(setting(), const OnDemand(enable: true, wifi: OnDemandAction.pause));

    await joins('Home');
    await tester.tap(find.widgetWithText(ConnectedButton, 'Run'));
    await tester.pumpAndSettle();
    expect(setting().wifi, OnDemandAction.pause);
    expect(setting().networks, const [
      OnDemandNetwork(ssid: 'Home', action: OnDemandAction.run),
    ]);

    await joins(null);
    expect(pause, findsNothing);
  });

  testWidgets('a Wi-Fi is added as the one in use, to do what others do not', (
    tester,
  ) async {
    await pumpView(tester, onDemand: const OnDemand(enable: true));
    container.shownRun.show({
      'network': {'kind': 'wifi', 'ssid': 'Office'},
    });
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add Wi-Fi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(container.read(onDemandSettingProvider), pausedIn(['Office']));
  });

  testWidgets('no network is made up before a run tells of one', (
    tester,
  ) async {
    await pumpView(tester);
    expect(find.text('No network'), findsNothing);
    expect(find.text('Not running'), findsNothing);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('its rules are set while it is off, with nothing asked and the '
      'run left alone', (tester) async {
    await pumpView(
      tester,
      isAndroid: true,
      onDemand: pausedIn(['Home']).copyWith(enable: false),
    );
    expect(find.text('No network'), findsNothing);
    container.shownRun.show({
      'network': {'kind': 'wifi', 'ssid': 'Home'},
      'resumed': true,
    });
    await tester.pumpAndSettle();
    expect(find.text('Ignore battery optimization'), findsNothing);
    expect(find.text('Cannot read the Wi-Fi name'), findsNothing);
    final wiFi = tester.getTopLeft(find.text('Other Wi-Fi'));

    for (final action in ['Run', 'Pause']) {
      await tester.tap(find.widgetWithText(ConnectedButton, action));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Other Wi-Fi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pause').last);
    await tester.pumpAndSettle();
    final setup = container.read(setupActionProvider.notifier) as _ResumeCalls;
    expect(setup.resumes, isEmpty);
    final off = container.read(onDemandSettingProvider);
    expect(off, pausedIn(['Home']).copyWith(enable: false, wifi: .pause));
    expect(tester.getTopLeft(find.text('Other Wi-Fi')), wiFi);

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(container.read(onDemandSettingProvider), off.copyWith(enable: true));
    expect(find.text('Ignore battery optimization'), findsOneWidget);
    expect(find.text('Cannot read the Wi-Fi name'), findsOneWidget);
  });

  testWidgets('no permission is asked for before it was looked up', (
    tester,
  ) async {
    await pumpView(tester, isMacOS: true, permission: null);
    expect(find.text('Cannot read the Wi-Fi name'), findsNothing);
    expect(find.text('Authorize'), findsNothing);

    await location().refresh();
    await tester.pumpAndSettle();
    expect(find.text('Authorize'), findsOneWidget);
  });

  testWidgets('a refused location request leaves the permission as it was', (
    tester,
  ) async {
    await pumpView(tester, isMacOS: true);
    location().answer = () async =>
        throw PlatformException(code: 'UNAVAILABLE');

    await tester.tap(find.text('Authorize'));
    await tester.pumpAndSettle();

    expect(
      container.read(locationPermissionsProvider),
      WifiSsidPermission.denied,
    );
    expect(find.text('Authorize'), findsOneWidget);
  });

  testWidgets('a location request the host could not make is told', (
    tester,
  ) async {
    await pumpView(tester, isWindows: true);
    location().answer = () async =>
        throw const CoreMethodException(code: 'internal', message: 'no answer');

    await tester.tap(find.text('Authorize'));
    await tester.pumpAndSettle();

    expect(find.textContaining('no answer'), findsOneWidget);
    expect(find.text('Authorize'), findsOneWidget);
  });

  testWidgets('a second tap while the location request waits asks only once', (
    tester,
  ) async {
    final answer = Completer<WifiSsidPermission>();
    await pumpView(tester, isMacOS: true);
    location().answer = () => answer.future;
    container.read(viewSizeProvider.notifier).value = const Size(1400, 1000);

    await tester.tap(find.text('Authorize'));
    await tester.pump();
    await tester.tap(find.text('Authorize'));
    await tester.pump();
    answer.complete(WifiSsidPermission.permanentlyDenied);
    await tester.pumpAndSettle();

    expect(location().requests, 1);
    expect(find.text('Location permission required'), findsOneWidget);
  });

  testWidgets('Windows refused location access offers the settings', (
    tester,
  ) async {
    await pumpView(tester, isWindows: true);
    location().answer = () async => WifiSsidPermission.permanentlyDenied;

    await tester.tap(find.text('Authorize'));
    await tester.pumpAndSettle();

    expect(find.text('Location permission required'), findsOneWidget);
    expect(find.text('Go'), findsOneWidget);
  });

  testWidgets('Android also asks to be left out of battery optimization', (
    tester,
  ) async {
    await pumpView(tester, isAndroid: true);

    expect(find.text('Ignore battery optimization'), findsOneWidget);
    expect(find.text('Cannot read the Wi-Fi name'), findsOneWidget);
  });

  testWidgets('the battery item asks, and leaves once the app is exempt', (
    tester,
  ) async {
    await pumpView(tester, isAndroid: true);

    await tester.tap(find.text('Ignore battery optimization'));
    await tester.pumpAndSettle();

    final notifier =
        container.read(batteryOptimizationIgnoredProvider.notifier)
            as _TestBatteryOptimizationIgnored;
    expect(notifier.requests, 1);
    expect(find.text('Ignore battery optimization'), findsNothing);
  });
}
