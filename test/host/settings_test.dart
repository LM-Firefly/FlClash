import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bridge/bridge.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/host_cache.dart';
import 'package:fl_clash/host/host_channel.dart';
import 'package:fl_clash/host/settings.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' show join;
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';
import '../helpers/on_demand.dart';
import '../helpers/phone.dart';
import '../helpers/preferences.dart';

class _Bridge extends Fake implements RustLibApi {
  String? given;
  int opened = 0;

  @override
  Stream<String> crateApiHostHostLog() => const Stream.empty();

  @override
  HostLink crateApiHostHostLinkOpen({
    required String data,
    required String files,
    required String cache,
    required String build,
    String? former,
    CoreDevice? core,
  }) {
    opened++;
    given = former;
    throw StateError('no host');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory home;
  late List<String> logged;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('settings');
    addTearDown(() => home.delete(recursive: true));
    await useAppPaths(home);
    logged = [];
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) => logged.add(message ?? '');
    addTearDown(() => debugPrint = print);
  });

  ProviderContainer buildContainer() {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container;
  }

  group('the settings the pages see', () {
    test('are what is stored, and go back there', () async {
      final store = await useTestHost({
        'config': json.encode({
          'excludeSSIDs': ['home'],
        }),
        'version': 1,
      });
      final container = buildContainer();
      expect(container.read(onDemandSettingProvider), pausedIn(['home']));

      pauseIn(container, ['home', 'work']);
      expect(
        container.read(onDemandSettingProvider),
        pausedIn(['home', 'work']),
      );
      await host.flushSettings();

      expect(store.storedConfig, isNot(contains('excludeSSIDs')));
      expect(
        store.storedConfig['onDemand'],
        containsPair('networks', [
          {'ssid': 'home', 'action': 'pause'},
          {'ssid': 'work', 'action': 'pause'},
        ]),
      );
    });

    test('are saved for each of the groups', () async {
      final store = await useTestHost();
      final container = buildContainer();
      const dav = DAVProps(
        uri: 'https://dav.example',
        user: 'u',
        password: 'p',
      );
      container.read(currentProfileIdProvider.notifier).value = 7;
      container.read(davSettingProvider.notifier).value = dav;
      container
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith.tun(enable: true));
      container
          .read(windowSettingProvider.notifier)
          .update((state) => state.copyWith(width: 900));
      container
          .read(themeSettingProvider.notifier)
          .update((state) => state.copyWith(primaryColor: 0xFF123456));
      await host.flushSettings();

      T held<T>(HostTopic<T> topic) =>
          topic.decode(store.storedConfig[topic.name]);
      expect(held(currentProfileTopic), 7);
      expect(container.read(davSettingProvider), dav);
      expect(held(davTopic)?.uri, dav.uri);
      expect(held(patchClashTopic), container.read(patchClashConfigProvider));
      expect(held(windowTopic), container.read(windowSettingProvider));
      expect(held(themeTopic), container.read(themeSettingProvider));
      expect(store.stored['config'], isNot(contains('"p"')));

      container.read(davSettingProvider.notifier).value = null;
      await host.flushSettings();
      expect(store.storedConfig['davProps'], isNull);
    });

    test('only send what an edit changed', () async {
      final store = await useTestHost();
      final container = buildContainer();
      store.calls.clear();

      container
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(allowLan: !state.allowLan));
      await host.flushSettings();

      final edit = store.calls.firstWhere((call) => call.$1 == 'settings.edit');
      expect((edit.$2! as JsonMap)['set'], {
        '/patchClashConfig/allow-lan': true,
      });
    });

    test('go back when the host refuses an edit', () async {
      await useTestHost();
      final held = host.cache.of(onDemandTopic);
      final before = held.value;

      final edit = host.cache.change(
        held,
        (_) => const OnDemand(enable: true),
        (
          method: 'settings.edit',
          params: {
            'set': {'/onDemand': 7},
          },
          decode: (_) {},
        ),
      );
      expect(held.value, const OnDemand(enable: true));

      await expectLater(edit, throwsA(isA<CoreMethodException>()));
      expect(held.value, before);
    });
  });

  test('an unusable port is replaced, and told', () async {
    await useTestHost({
      'config': json.encode({
        'patchClashConfig': {'mixed-port': 0},
      }),
      'version': 1,
    });

    expect(host.cache.of(portResetTopic).value, 0);
    expect(
      buildContainer().read(patchClashConfigProvider).mixedPort,
      defaultMixedPort,
    );
  });

  test('the login of the app is made once', () async {
    final store = await useTestHost();
    final made = store.stored['host_credential']! as String;
    expect(made, matches(RegExp(r'^\w{16}:\w{32}$')));
  });

  group('a store that takes nothing', () {
    test('does not keep the app from starting, which can tell of it', () async {
      final store = TestState.on(home)..isFull = true;
      addTearDown(store.erase);

      await store.open();

      expect(host.cache.of(unsavedTopic).value, contains('.json'));
      expect(store.stored, isEmpty);
    });

    test('is told of, and takes the change once it can', () async {
      final store = await useTestHost();
      final container = buildContainer();
      store.isFull = true;
      pauseIn(container, ['home']);

      await expectLater(host.flushSettings(), throwsA(anything));
      await pumpEventQueue();
      expect(container.read(onDemandSettingProvider), pausedIn(['home']));
      expect(logged.join('\n'), contains('The settings were not saved: '));

      store.isFull = false;
      await host.flushSettings();
      expect(
        store.storedConfig['onDemand'],
        containsPair('networks', [
          {'ssid': 'home', 'action': 'pause'},
        ]),
      );
    });
  });

  group('damaged settings', () {
    late TestState store;

    setUp(() => store = TestState.on(home, {'config': '{oops', 'version': 1}));

    test('fail the start and stay as they are', () async {
      await expectLater(
        store.open(),
        throwsA(predicate((error) => areSettingsDamaged(error!))),
      );

      expect(store.stored, isEmpty);
      expect(await hasDatabase, isFalse);
    });

    test('are the only thing a reset takes', () async {
      runAsPhone();
      await mockPreferences({
        'config': '{oops',
        'version': 1,
        'boot_record': '{"failureCount": 2}',
      });
      await expectLater(store.open(), throwsA(anything));

      File(join(home.path, 'shared_preferences.json')).writeAsStringSync('{');

      await resetSettings();

      expect(await preferences.hosted(), isEmpty);
      expect(store.stored, isEmpty);
      expect((await preferences.getBootRecord())?.failureCount, 2);
    });

    test('are not what another failure is', () async {
      File(join(home.path, databaseFileName)).writeAsStringSync('no database');
      final store = TestState.on(home);

      await expectLater(
        store.open(),
        throwsA(predicate((error) => !areSettingsDamaged(error!))),
      );
      await expectLater(resetSettings(), throwsA(isA<CoreMethodException>()));
    });
  });

  test('an edit of one MITM setting leaves the CA the host recorded', () {
    const held = PatchClashConfig(mitm: Mitm(trustedFingerprint: 'old'));
    final edited = held.copyWith(mitm: held.mitm.copyWith(enable: true));
    expect(settingChanges('patchClashConfig', held, edited), {
      '/patchClashConfig/mitm/enable': true,
    });
  });

  group('what the app kept of the settings itself', () {
    late _Bridge bridge;

    setUp(() {
      if (isRustLibInitialized) RustLib.dispose();
      RustLib.initMock(api: bridge = _Bridge());
      addTearDown(RustLib.dispose);
      runAsPhone();
    });

    test('is given to the host, and stays as it is', () async {
      const kept = {'config': '{}', 'version': 1};
      await mockPreferences(kept);
      await expectLater(startHost(), throwsStateError);
      expect(json.decode(bridge.given!), kept);
      expect(await preferences.hosted(), kept);
    });

    test('is not said to be nothing where it cannot be read', () async {
      await mockUnreadablePreferences();
      await expectLater(startHost(), throwsStateError);
      expect(bridge.opened, 1);
      expect(bridge.given, isNull);
    });

    test('is not given to a host that only erases', () async {
      await mockPreferences({'config': '{}'});
      await expectLater(startHost(erases: true), throwsStateError);
      expect(bridge.opened, 1);
      expect(bridge.given, isNull);
    });
  });
}
