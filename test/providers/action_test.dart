import 'dart:io';

import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/core/backend.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/host.dart';
import '../helpers/test_profiles.dart';

void main() {
  useTemporaryAppPaths();

  group('ProfilesAction', () {
    test('deleting a profile removes its file and the source written for '
        'it', () async {
      final store = await useTestHost();
      final custom = Profile.normal(label: 'Custom');
      final kept = Profile.normal(label: 'Kept');
      final mocks = coreMocks();
      Future<File> write(String path) async => File(path)
        ..createSync(recursive: true)
        ..writeAsStringSync('proxies: []');
      final file = await write(await appPath.getProfilePath('${custom.id}'));
      final source = await write(
        '${await appPath.profilesPath}/sources/${custom.id}.yaml',
      );
      final keptSource = await write(
        '${await appPath.profilesPath}/sources/${kept.id}.yaml',
      );
      final container = ProviderContainer(
        overrides: [
          currentProfileIdProvider.overrideWithBuild((_, _) => kept.id),
          coreHandlerProvider.overrideWithValue(mocks.controller),
          setupActionProvider.overrideWith(_RecordingSetup.new),
        ],
      );
      addTearDown(container.dispose);

      await store.putProfiles([custom, kept]);
      await container
          .read(profilesActionProvider.notifier)
          .deleteProfile(custom.id);

      expect(file.existsSync(), isFalse);
      expect(source.existsSync(), isFalse);
      expect(keptSource.existsSync(), isTrue);
    });

    test('keeps edited profile data when remote update fails', () async {
      final original = Profile.normal(label: 'old label', url: 'bad-url');
      final edited = original.copyWith(
        label: 'new label',
        url: 'still-bad-url',
      );
      final container = ProviderContainer(
        overrides: [
          currentProfileIdProvider.overrideWithBuild((_, _) => null),
          profilesProvider.overrideWith(() => TestProfiles([original])),
        ],
      );
      addTearDown(container.dispose);

      expect(
        container.read(profilesProvider).getProfile(original.id),
        original,
      );

      final action = container.read(profilesActionProvider.notifier);
      await action.saveProfile(edited);
      await expectLater(action.updateProfile(edited), throwsA(anything));

      final profile = container.read(profilesProvider).getProfile(original.id);
      expect(profile?.label, edited.label);
      expect(profile?.url, edited.url);
    });
  });

  group('ScriptsAction', () {
    late TestState store;
    setUp(() async {
      final root = await Directory.systemTemp.createTemp('scripts_action');
      addTearDown(() => root.delete(recursive: true));
      await useAppPaths(root);
      store = await useTestHost();
    });

    ProviderContainer scriptsContainer() {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      return container;
    }

    Script script(int id, {String? url}) => Script(
      id: id,
      label: 'Script $id',
      lastUpdateTime: DateTime(2026),
      url: url,
    );

    test('saving a stored script gives it the new label', () async {
      final action = scriptsContainer().read(scriptsActionProvider.notifier);
      await store.putScripts([script(2), script(1)]);

      expect(await action.save('Second', 'two', id: 2), isTrue);
      expect(await action.save('First', 'one', id: 1), isTrue);

      expect((await host.client.scripts()).map((item) => item.label), [
        'First',
        'Second',
      ]);
    });

    test('updateScript fails with what the host says of it', () async {
      store.run.answers['resources.update'] = (_) =>
          throw const CoreMethodException(
            code: 'rejected',
            message: 'no',
            details: {'kind': 'rejected', 'reason': 'request_failed'},
          );

      await expectLater(
        scriptsContainer()
            .read(scriptsActionProvider.notifier)
            .updateScript(script(1, url: 'bad-url')),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('SetupAction', () {
    test('begins with a Core that is there and is given no config', () async {
      final store = await useTestHost();
      final container = ProviderContainer(
        overrides: [
          coreHostingProvider.overrideWithValue(const ChildProcessHosting()),
        ],
      );
      addTearDown(container.dispose);
      var hasBegun = false;
      final begun = container
          .read(setupActionProvider.notifier)
          .begin(afterCrash: false)
          .then((_) => hasBegun = true);
      store.run.show({'core': 'connected', 'session': 1, 'applying': true});
      await pumpEventQueue();
      expect(hasBegun, isFalse);
      store.run.show({'applying': false});
      await begun.timeout(const Duration(seconds: 5));
    });
  });

  group('GeoResourceAction', () {
    test('GeoResource has correct updatingKey', () {
      expect(GeoResource.MMDB.updatingKey, 'geo_resource_MMDB');
      expect(GeoResource.ASN.updatingKey, 'geo_resource_ASN');
      expect(GeoResource.GEOSITE.updatingKey, 'geo_resource_GEOSITE');
    });

    test('IsUpdating provider works with geo resource key', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final key = GeoResource.MMDB.updatingKey;
      expect(container.read(isUpdatingProvider(key)), false);

      final operation = container
          .read(updatingKeysProvider.notifier)
          .start(key);
      expect(container.read(isUpdatingProvider(key)), true);

      container.read(updatingKeysProvider.notifier).stop(key, operation);
      expect(container.read(isUpdatingProvider(key)), false);
    });

    test('asks the host for a manual resource update', () async {
      final store = await useTestHost();
      final mocks = coreMocks();
      final container = ProviderContainer(
        overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
      );
      addTearDown(container.dispose);
      final action = container.read(geoResourceActionProvider.notifier);

      await action.updateGeoResource(GeoResource.MMDB);

      expect(store.given('resources.update'), [
        {'kind': 'geo', 'id': 'MMDB'},
      ]);
    });

    test('propagates a failed manual update request', () async {
      final store = await useTestHost();
      store.run.answers['resources.update'] = (_) =>
          throw const CoreMethodException(code: 'internal', message: 'no');
      final mocks = coreMocks();
      final container = ProviderContainer(
        overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
      );
      addTearDown(container.dispose);
      final action = container.read(geoResourceActionProvider.notifier);

      await expectLater(
        action.updateGeoResource(GeoResource.MMDB),
        throwsA(isA<CoreMethodException>()),
      );
    });

    test('updates valid resource URLs and rejects malformed URLs', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final action = container.read(geoResourceActionProvider.notifier);

      expect(
        () => action.updateGeoResourceUrl(GeoResource.MMDB, 'not-a-url'),
        throwsA(isA<ArgumentError>()),
      );

      const url = 'https://example.com/Country.mmdb';
      action.updateGeoResourceUrl(GeoResource.MMDB, url);
      expect(
        container.read(patchClashConfigProvider).geoXUrl[GeoResource.MMDB],
        url,
      );
    });
  });
}

class _RecordingSetup extends SetupAction {
  final running = <bool>[];

  @override
  Future<void> setRunning(bool running) async {
    this.running.add(running);
  }
}
