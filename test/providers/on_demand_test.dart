import 'dart:async';

import 'package:fl_clash/host/wifi_permission.dart';
import 'package:fl_clash/models/config.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/on_demand.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:riverpod/riverpod.dart';
import 'package:system/system.dart';

import '../helpers/on_demand.dart';

class _AskedPermissions extends LocationPermissions {
  _AskedPermissions(this._answer);

  final Future<WifiSsidPermission> Function(String call) _answer;

  @override
  WifiPermission get wifi =>
      (check: () => _answer('check'), request: () => _answer('request'));
}

class _Permissions extends Fake implements PermissionsApi {
  _Permissions(this._exempt, this._request);

  final Stream<bool> _exempt;
  final Future<void> Function() _request;

  @override
  Stream<bool> batteryExempt() => _exempt;

  @override
  Future<void> requestBatteryExemption() => _request();
}

class _AndroidBatteryOptimizationIgnored extends BatteryOptimizationIgnored {
  _AndroidBatteryOptimizationIgnored(this.permissions);

  @override
  final PermissionsApi permissions;
}

void main() {
  group('location permission', () {
    late ProviderContainer container;
    late List<String> calls;

    late Future<WifiSsidPermission> Function(String call) handler;

    void answer(Future<WifiSsidPermission> Function(String call) next) =>
        handler = next;

    ProviderContainer asking([List<Override> overrides = const []]) {
      return ProviderContainer(
        overrides: [
          locationPermissionsProvider.overrideWith(
            () => _AskedPermissions((call) {
              calls.add(call);
              return handler(call);
            }),
          ),
          ...overrides,
        ],
      );
    }

    ProviderContainer excluding(List<String> ssids) =>
        asking([onDemandSettingProvider.overrideWithValue(pausedIn(ssids))]);

    LocationPermissions notifier() {
      return container.read(locationPermissionsProvider.notifier);
    }

    setUp(() {
      calls = [];
      container = excluding(const ['Office Wi-Fi']);
    });

    tearDown(() => container.dispose());

    test('asks for the permission once a network is excluded', () async {
      answer(
        (call) async => switch (call) {
          'check' => WifiSsidPermission.denied,
          _ => WifiSsidPermission.granted,
        },
      );

      await notifier().refresh();

      expect(calls, ['check', 'request']);
      expect(
        container.read(locationPermissionsProvider),
        WifiSsidPermission.granted,
      );
    });

    test('a Developer build neither checks nor requests location', () async {
      container.dispose();
      container = asking([
        onDemandSettingProvider.overrideWithValue(
          pausedIn(const ['Office Wi-Fi']),
        ),
        isDeveloperBuildProvider.overrideWithValue(true),
      ]);
      answer((_) async => WifiSsidPermission.granted);

      await notifier().refresh();

      expect(calls, isEmpty);
      expect(container.read(locationPermissionsProvider), isNull);
    });

    test('a permission is unknown until a check is over, and one that fails '
        'counts as denied', () async {
      final checked = Completer<WifiSsidPermission>();
      answer((_) => checked.future);
      final refreshed = notifier().refresh();
      expect(container.read(locationPermissionsProvider), isNull);

      checked.completeError(PlatformException(code: 'UNAVAILABLE'));
      await refreshed;
      expect(
        container.read(locationPermissionsProvider),
        WifiSsidPermission.denied,
      );

      answer((_) async => WifiSsidPermission.granted);
      await notifier().refresh();
      answer((_) async => throw PlatformException(code: 'UNAVAILABLE'));
      await notifier().refresh();
      expect(
        container.read(locationPermissionsProvider),
        WifiSsidPermission.granted,
      );
    });

    test('nothing is asked while no network is excluded', () async {
      container.dispose();
      container = excluding(const []);
      answer((_) async => WifiSsidPermission.denied);

      await notifier().refresh();

      expect(calls, ['check']);
    });

    test('auto-requests at most once per session while denied', () async {
      answer((_) async => WifiSsidPermission.denied);

      await notifier().refresh();
      await notifier().refresh();

      expect(calls.where((call) => call == 'request').length, 1);
    });

    test('turning on demand off re-arms the auto-request', () async {
      container.dispose();
      container = asking();
      answer((_) async => WifiSsidPermission.denied);

      await notifier().refresh();
      pauseIn(container, ['Office']);
      await notifier().refresh();
      await notifier().refresh();
      container.read(onDemandSettingProvider.notifier).value = const OnDemand();
      await notifier().refresh();
      pauseIn(container, ['Office']);
      await notifier().refresh();

      expect(calls.where((call) => call == 'request').length, 2);
    });

    test('a failed auto-request is retried on the next refresh', () async {
      answer((call) async {
        if (call == 'request') {
          throw PlatformException(code: 'IN_PROGRESS');
        }
        return WifiSsidPermission.denied;
      });

      await expectLater(notifier().refresh(), completes);
      await notifier().refresh();

      expect(calls.where((call) => call == 'request').length, 2);
    });

    test('a check keeps a permanent denial until it sees the grant', () async {
      container.dispose();
      container = excluding(const []);
      var checked = WifiSsidPermission.denied;
      answer(
        (call) async => switch (call) {
          'request' => WifiSsidPermission.permanentlyDenied,
          _ => checked,
        },
      );

      await notifier().request();
      await notifier().refresh();
      expect(
        container.read(locationPermissionsProvider),
        WifiSsidPermission.permanentlyDenied,
      );

      checked = WifiSsidPermission.granted;
      await notifier().refresh();
      expect(
        container.read(locationPermissionsProvider),
        WifiSsidPermission.granted,
      );
    });

    test('a request made while one is showing answers null', () async {
      final prompt = Completer<WifiSsidPermission>();
      answer((_) => prompt.future);

      final first = notifier().request();
      final second = await notifier().request();
      prompt.complete(WifiSsidPermission.granted);

      expect(second, isNull);
      expect(await first, WifiSsidPermission.granted);
      expect(calls, ['request']);
    });
  });

  group('battery optimization', () {
    late ProviderContainer container;
    late StreamController<bool> exempt;
    late Future<void> Function() ask;
    var requests = 0;

    Future<void> watch() async {
      container.listen(batteryOptimizationIgnoredProvider, (_, _) {});
      await pumpEventQueue();
    }

    bool? ignored() => container.read(batteryOptimizationIgnoredProvider).value;

    setUp(() {
      requests = 0;
      ask = () async {};
      exempt = StreamController<bool>()..add(false);
      container = ProviderContainer(
        overrides: [
          batteryOptimizationIgnoredProvider.overrideWith(
            () => _AndroidBatteryOptimizationIgnored(
              _Permissions(exempt.stream, () {
                requests++;
                return ask();
              }),
            ),
          ),
        ],
      );
    });

    tearDown(() {
      container.dispose();
      unawaited(exempt.close());
    });

    test('follows the allowlist while watched and stops after', () async {
      await watch();
      expect(ignored(), isFalse);

      exempt.add(true);
      await pumpEventQueue();
      expect(ignored(), isTrue);

      container.dispose();
      await pumpEventQueue();
      expect(exempt.hasListener, isFalse);
      container = ProviderContainer();
    });

    test(
      'a request waits for the user and the answer comes from the stream',
      () async {
        ask = () async => exempt.add(true);
        await watch();

        await container
            .read(batteryOptimizationIgnoredProvider.notifier)
            .request();
        await pumpEventQueue();

        expect(requests, 1);
        expect(ignored(), isTrue);
      },
    );

    test('a second tap while the prompt is up asks once', () async {
      final prompt = Completer<void>();
      ask = () => prompt.future;
      await watch();
      final notifier = container.read(
        batteryOptimizationIgnoredProvider.notifier,
      );

      final first = notifier.request();
      await notifier.request();
      prompt.complete();
      await first;

      expect(requests, 1);
    });

    test('coming back to the app leaves the state to the stream', () async {
      await watch();

      container.read(appVisibleProvider.notifier).value = false;
      container.read(appVisibleProvider.notifier).value = true;
      await pumpEventQueue();

      expect(requests, 0);
      expect(ignored(), isFalse);
    });

    test('a platform without the prompt counts as exempt', () async {
      container.dispose();
      container = ProviderContainer();

      await watch();

      expect(ignored(), isTrue);
      expect(exempt.hasListener, isFalse);
    });
  });
}
