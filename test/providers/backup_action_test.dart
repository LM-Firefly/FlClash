import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart' show iconSetsProvider;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:riverpod/riverpod.dart';

import '../drift/database.dart' show Database, DatabaseSnapshot;
import '../helpers/app_paths.dart';
import '../helpers/backup_archive.dart';
import '../helpers/host.dart';
import '../helpers/on_demand.dart';
import '../helpers/settings.dart';

Profile _profile(int id, String label) =>
    Profile(id: id, label: label, autoUpdateDuration: Duration.zero);

Matcher _refusedWith(String message) => throwsA(
  isA<CoreMethodException>().having(
    (error) => userFacingErrorMessage(error, currentAppLocalizations),
    'message',
    message,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestState store;
  late Directory home;

  setUpAll(() async {
    loadAppLocalizations(const Locale('en'));
    home = Directory.systemTemp.createTempSync('flclash-backup-action-');
    await useAppPaths(home);
  });

  tearDownAll(() {
    if (home.existsSync()) home.deleteSync(recursive: true);
  });

  setUp(() async {
    store = await useBackupHost();
  });

  // AppStateManager's listen keeps the settings alive while a restore awaits.
  ProviderContainer buildContainer() {
    final container = ProviderContainer();
    keepSettings(container);
    addTearDown(container.dispose);
    return container;
  }

  BackupAction actionOf(ProviderContainer container) =>
      container.read(backupActionProvider.notifier);

  group('backup and restore round trip', () {
    late Directory kept;

    setUp(() {
      kept = Directory.systemTemp.createTempSync('flclash-backup-kept-');
      addTearDown(() => kept.deleteSync(recursive: true));
    });

    Set<String> workDirs() {
      final temp = Directory(join(home.path, 'temp'));
      final left = temp.existsSync() ? temp.listSync() : <FileSystemEntity>[];
      return {for (final entity in left) basename(entity.path)};
    }

    Future<String> backupToKept(BackupAction action) async {
      final keptPath = join(kept.path, 'kept.zip');
      final delivered = await action.backup((archivePath) async {
        File(archivePath).copySync(keptPath);
        return true;
      });
      expect(delivered, isTrue);
      return keptPath;
    }

    Future<String> archiveWith({
      List<String>? sql,
      Map<String, Object?> config = const {'version': 1},
      List<int>? bytes,
    }) async {
      final file = File(join(kept.path, 'database.sqlite'));
      if (sql != null) {
        final db = Database.onFile(file);
        try {
          await db.customSelect('SELECT 1').get();
          for (final statement in sql) {
            await db.customStatement(statement);
          }
        } finally {
          await db.close();
        }
        bytes = await file.readAsBytes();
      }
      return writeBackup(join(kept.path, 'source.zip'), {
        'config.json': utf8.encode(json.encode(config)),
        'database.sqlite': ?bytes,
      });
    }

    Future<void> seedTarget() async {
      await store.putProfiles([_profile(9, 'Target')]);
    }

    Future<void> restoreInto(String source) async {
      await seedTarget();
      await actionOf(buildContainer()).restore(RestoreOption.all, file: source);
    }

    const script =
        "INSERT INTO scripts (id, label, last_update_time) VALUES (3, 'Good', 1)";
    const broken =
        'INSERT INTO profiles (id, type, label, url, extend_type, '
        'auto_update_duration_millis, auto_update, selected_map, unfold_set) '
        "VALUES (2, 'future', 'Future', '', 'standard', 0, 1, '{}', '[]')";

    for (final (name, sql) in <(String, List<String>?)>[
      ('no database', null),
      ('empty database', []),
      ('old empty database', ['PRAGMA user_version = 26']),
      ('one script', [script]),
    ]) {
      test('restore $name', () async {
        await restoreInto(await archiveWith(sql: sql));
        expect(
          store.profiles.map((item) => item.id),
          sql == null ? [9] : isEmpty,
        );
        expect(
          (await host.client.scripts()).map((item) => item.id),
          sql?.contains(script) == true ? [3] : isEmpty,
        );
      });
    }

    for (final (name, sql) in [
      ('a profile', [script, broken]),
      (
        'an icon set',
        [
          script,
          "INSERT INTO icon_sets (id, name, url, icons) VALUES (4, 'Broken', '', '{')",
        ],
      ),
    ]) {
      test('$name that cannot be read refuses the backup', () async {
        final source = await archiveWith(sql: sql);
        await expectLater(
          restoreInto(source),
          _refusedWith(currentAppLocalizations.backupUnreadable),
        );
        expect(store.profiles.map((item) => item.id), [9]);
        expect(await host.client.scripts(), isEmpty);
      });
    }

    test('a backup from before the database replaces the rows', () async {
      final source = await archiveWith(
        config: const {
          'scripts': [
            {'id': 'old', 'label': 'Old', 'content': 'function main() {}'},
          ],
        },
      );
      await restoreInto(source);
      expect(store.profiles, isEmpty);
      expect((await host.client.scripts()).single.label, 'Old');
    });

    for (final (name, sql, bytes) in <(String, List<String>?, List<int>?)>[
      ('truncated', null, [1, 2, 3]),
      ('uninitialized', ['PRAGMA user_version = 0'], null),
      (
        'invalid rule',
        ["INSERT INTO rules (id, rule_action) VALUES (1, 'FUTURE')"],
        null,
      ),
    ]) {
      test('rejects $name before changing the target', () async {
        final source = await archiveWith(sql: sql, bytes: bytes);
        await seedTarget();
        final file = File(await appPath.getProfilePath('9'))
          ..createSync(recursive: true)
          ..writeAsStringSync('kept');
        final target = buildContainer();
        pauseIn(target, ['keep']);
        await expectLater(
          actionOf(target).restore(RestoreOption.all, file: source),
          throwsA(anything),
        );
        expect(store.profiles.map((item) => item.id), [9]);
        expect(file.readAsStringSync(), 'kept');
        expect(target.read(onDemandSettingProvider), pausedIn(['keep']));
      });
    }

    const oldSet = IconSet(id: 7, name: 'Kept');
    const remote = IconSet(
      id: 8,
      name: 'Subscription',
      order: 2,
      url: 'https://example.invalid/icons.json',
      icons: [IconSetIcon(name: 'Foo', url: 'https://example.invalid/foo.png')],
    );
    test(
      'local and subscribed icon sets survive a full backup and reopen',
      () async {
        final source = buildContainer();
        final subscription = source.listen(iconSetsProvider, (_, _) {});
        await source.read(iconSetsProvider.future);
        await store.putIconSets([
          IconSet(
            id: 7,
            name: 'Local',
            icons: const [IconSetIcon(name: 'A', url: 'https://a.test/a.png')],
            lastUpdateTime: DateTime(2026),
          ),
        ]);
        subscription.close();
        await store.putIconSets([remote]);
        final before = await host.client.iconSets();
        final archive = await backupToKept(actionOf(source));
        await host.client.tell('icon_sets.delete', {'id': remote.id});
        await store.putIconSets([oldSet]);
        await restoreInto(archive);
        expect(await host.client.iconSets(), before);
      },
    );

    const insertSet =
        "INSERT INTO icon_sets (id, name, url, icons) VALUES (8, 'Updated', '', '[]')";
    for (final (name, sql, option, expected)
        in <(String, List<String>, RestoreOption, List<String>)>[
          (
            'missing table',
            ['DROP TABLE icon_sets', 'PRAGMA user_version = 16'],
            RestoreOption.all,
            ['Subscription', 'Kept'],
          ),
          (
            'rewound version',
            [insertSet, 'PRAGMA user_version = 16'],
            RestoreOption.all,
            ['Updated'],
          ),
          ('empty table', [], RestoreOption.all, []),
          (
            'profiles only',
            [insertSet],
            RestoreOption.onlyProfiles,
            ['Subscription', 'Kept'],
          ),
          ('replace', [insertSet], RestoreOption.all, ['Updated']),
        ]) {
      test('restore icons with $name', () async {
        final archive = await archiveWith(sql: sql);
        await store.putIconSets([oldSet, remote]);
        await actionOf(buildContainer()).restore(option, file: archive);
        expect(
          (await host.client.iconSets()).map((item) => item.name),
          expected,
        );
      });
    }

    test('an aborted restore rolls the icon replacement back', () async {
      final archive = await archiveWith(sql: [insertSet, script]);
      await seedTarget();
      await store.putIconSets([oldSet]);
      store.sql(
        "CREATE TRIGGER fail BEFORE INSERT ON scripts BEGIN SELECT RAISE(ABORT, 'stop'); END",
      );
      await expectLater(
        actionOf(buildContainer()).restore(RestoreOption.all, file: archive),
        throwsA(predicate((error) => error.toString().contains('stop'))),
      );
      expect(store.profiles.map((item) => item.id), [9]);
      expect(await host.client.iconSets(), [oldSet]);
    });

    test('a settings archive skips module checks and file cleanup', () async {
      final archive = await archiveWith(
        config: const {
          'version': 1,
          'excludeSSIDs': ['from backup'],
        },
      );
      final module = MitmModule(
        id: 19,
        name: 'Missing file',
        lastUpdateTime: DateTime(2026),
      );
      await store.putModules([module]);
      store.sql('UPDATE mitm_modules SET asks_consent = 0');
      final file =
          File(join(await appPath.mitmModulesDirPath, 'unlisted.sgmodule'))
            ..createSync(recursive: true)
            ..writeAsStringSync('kept');
      addTearDown(() => file.safeDelete());
      final target = buildContainer();
      await actionOf(target).restore(RestoreOption.all, file: archive);
      expect(file.existsSync(), isTrue);
      expect(await host.client.mitmModules(), [module]);
      expect(target.read(onDemandSettingProvider), pausedIn(['from backup']));
    });

    test('restores the rows, files and settings a backup carries', () async {
      await store.putProfiles([_profile(1, 'Backed up')]);
      final profileFile = File(await appPath.getProfilePath('1'))
        ..createSync(recursive: true)
        ..writeAsStringSync('proxies: []');
      final source = buildContainer();
      pauseIn(source, ['home-wifi']);
      final archivePath = await backupToKept(actionOf(source));

      await host.client.tell('profiles.delete', {'id': 1});
      expect(profileFile.existsSync(), isFalse);
      final target = buildContainer();
      await actionOf(target).restore(RestoreOption.all, file: archivePath);

      expect(store.profiles.map((item) => item.label), ['Backed up']);
      expect(profileFile.readAsStringSync(), 'proxies: []');
      expect(target.read(onDemandSettingProvider), pausedIn(['home-wifi']));
      expect(workDirs(), isEmpty);
    });

    test('brings back the attachments of local modules and leaves other '
        'files to the Core', () async {
      final module = MitmModule(
        id: 9,
        name: 'Mine',
        resources: const {'own.json': 'own.json'},
        lastUpdateTime: DateTime(2026),
      );
      await store.putModules([module]);
      File(join(home.path, 'mitm', 'modules', module.fileName))
        ..createSync(recursive: true)
        ..writeAsStringSync('[Map Local]\n^https://a data="own.json"\n');
      final resources = join(home.path, 'mitm', 'resources');
      final own = File(join(resources, 'own.json'))
        ..createSync(recursive: true)
        ..writeAsStringSync('{}');
      final archivePath = await backupToKept(actionOf(buildContainer()));

      own.deleteSync();
      final stale = File(join(resources, 'stale.json'))..writeAsStringSync('');
      final target = buildContainer();
      await actionOf(target).restore(RestoreOption.all, file: archivePath);

      expect(own.readAsStringSync(), '{}');
      expect(stale.existsSync(), isTrue);
    });

    test('removes the work directory when delivery fails', () async {
      final container = buildContainer();

      await expectLater(
        actionOf(
          container,
        ).backup((_) async => throw const SocketException('offline')),
        throwsA(isA<SocketException>()),
      );

      expect(workDirs(), isEmpty);
    });

    test('an unreadable archive is reported and changes nothing', () async {
      await store.putProfiles([_profile(9, 'Pre-existing')]);
      final bogus = File(join(kept.path, 'bogus.zip'))
        ..writeAsStringSync('not a zip');
      final container = buildContainer();

      await expectLater(
        actionOf(container).restore(RestoreOption.all, file: bogus.path),
        _refusedWith(currentAppLocalizations.invalidBackupFile),
      );

      final stored = store.profiles;
      expect(stored.map((item) => item.label), ['Pre-existing']);
      expect(workDirs(), isEmpty);
    });

    test(
      'an archive with too many entries reports the specific limit',
      () async {
        final tooMany = await writeBackupOf(
          join(kept.path, 'many.zip'),
          config: {'version': 1},
          files: {
            for (var i = 0; i < maxBackupFiles; i++) 'profiles/$i.yaml': '',
          },
        );
        final container = buildContainer();

        await expectLater(
          actionOf(container).restore(RestoreOption.all, file: tooMany),
          _refusedWith(
            currentAppLocalizations.backupTooManyFiles(maxBackupFiles),
          ),
        );
        expect(workDirs(), isEmpty);
      },
    );

    test('an entry that inflates past its declared size is refused', () async {
      const declared = 16;
      final lying = await writeBackup(join(kept.path, 'lying.zip'), {
        'config.json': utf8.encode(json.encode({'version': 1})),
        'profiles/1.yaml': Uint8List(1 << 20),
      });
      final bytes = File(lying).readAsBytesSync();
      final view = ByteData.sublistView(bytes);
      for (var i = 0; i + 4 <= bytes.length; i++) {
        final signature = view.getUint32(i, Endian.little);
        final sizeAt = switch (signature) {
          0x04034b50 => i + 22,
          0x02014b50 => i + 24,
          _ => null,
        };
        if (sizeAt != null &&
            view.getUint32(sizeAt, Endian.little) == 1 << 20) {
          view.setUint32(sizeAt, declared, Endian.little);
        }
      }
      File(lying).writeAsBytesSync(bytes);
      final container = buildContainer();

      await expectLater(
        actionOf(container).restore(RestoreOption.all, file: lying),
        _refusedWith(currentAppLocalizations.invalidBackupFile),
      );
      expect(workDirs(), isEmpty);
    });
  });

  Future<String> settingsOf(Map<String, Object?> config) => writeBackupOf(
    join(home.path, 'settings.zip'),
    config: {'version': 1, ...config},
  );

  Future<void> restoreSettings(
    ProviderContainer target,
    Map<String, Object?> config,
  ) async => actionOf(
    target,
  ).restore(RestoreOption.all, file: await settingsOf(config));

  /// A backup as the app wrote it before the host did.
  Future<String> backupOf(
    DatabaseSnapshot snapshot, {
    Map<String, Object?> configMap = const {},
    Map<String, String> files = const {},
  }) async {
    final copy = File(join(home.path, 'copy.sqlite'));
    final database = Database.onFile(copy);
    await database.customStatement('PRAGMA foreign_keys = OFF');
    await database.restore(snapshot);
    // Which the restore above drops where their profile is not in the backup.
    await database.batch(
      (b) => database.proxyGroupsDao.putAllWithBatch(b, snapshot.proxyGroups),
    );
    await database.close();
    try {
      return await writeBackupOf(
        join(home.path, 'rows.zip'),
        config: {'version': 1, ...configMap},
        database: copy.path,
        files: files,
      );
    } finally {
      copy.deleteSync();
    }
  }

  group('a restore writes the database', () {
    test('inserts the profiles the backup carries', () async {
      final container = buildContainer();

      await actionOf(container).restore(
        RestoreOption.onlyProfiles,
        file: await backupOf(
          DatabaseSnapshot(
            complete: true,
            profiles: [_profile(1, 'From backup')],
          ),
        ),
      );

      final stored = store.profiles;
      expect(stored.map((item) => item.label), ['From backup']);
    });

    test('a restore drops profiles the backup omits', () async {
      final container = buildContainer();
      await store.putProfiles([_profile(9, 'Pre-existing')]);
      await actionOf(container).restore(
        RestoreOption.onlyProfiles,
        file: await backupOf(
          DatabaseSnapshot(
            complete: true,
            profiles: [_profile(1, 'From backup')],
          ),
        ),
      );

      final stored = store.profiles;
      expect(stored.map((item) => item.label), ['From backup']);
    });

    test('a restore drops the cache of a provider it replaced', () async {
      const dropped = ClashProvider(
        id: 5,
        label: 'Dropped',
        url: 'https://example.com/dropped.yaml',
      );
      const kept = ClashProvider(id: 6, label: 'Kept');
      await store.putRuleSets([dropped, kept]);
      for (final path in [
        await dropped.path,
        '${await dropped.path}.mrs',
        await kept.path,
      ]) {
        File(path).createSync(recursive: true);
      }
      final container = buildContainer();
      await actionOf(container).restore(
        RestoreOption.onlyProfiles,
        file: await backupOf(
          const DatabaseSnapshot(complete: true, clashProviders: [kept]),
        ),
      );

      expect(File(await dropped.path).existsSync(), isFalse);
      expect(File('${await dropped.path}.mrs').existsSync(), isFalse);
      expect(File(await kept.path).existsSync(), isTrue);
    });

    test('rows that fail to restore take their files back out', () async {
      final replaced = File(await appPath.getProfilePath('41'))
        ..createSync(recursive: true)
        ..writeAsStringSync('current');
      final added = File(await appPath.getProfilePath('42'));
      final data = await backupOf(
        DatabaseSnapshot(
          complete: true,
          profiles: [_profile(41, 'One'), _profile(42, 'Two')],
        ),
        files: {
          for (final id in [41, 42]) 'profiles/$id.yaml': 'from backup',
        },
      );
      store.sql(
        'CREATE TRIGGER refuse_profiles BEFORE INSERT ON profiles '
        "BEGIN SELECT RAISE(ABORT, 'refused'); END",
      );

      await expectLater(
        actionOf(
          buildContainer(),
        ).restore(RestoreOption.onlyProfiles, file: data),
        throwsA(anything),
      );

      expect(replaced.readAsStringSync(), 'current');
      expect(added.existsSync(), isFalse);
    });

    test('a backup carrying proxy groups writes them', () async {
      final container = buildContainer();

      await actionOf(container).restore(
        RestoreOption.onlyProfiles,
        file: await backupOf(
          const DatabaseSnapshot(
            complete: true,
            profiles: [Profile(id: 7, autoUpdateDuration: Duration.zero)],
            proxyGroups: [
              ProxyGroup(
                id: 1,
                profileId: 7,
                name: 'Selector',
                type: GroupType.Selector,
              ),
            ],
          ),
        ),
      );

      final stored = await host.client.proxyGroups(7);
      expect(stored.map((item) => item.name), ['Selector']);
    });
  });

  group('a restore writes the settings providers', () {
    test('restores every settings provider the config carries', () async {
      final configMap = {
        'currentProfileId': 42,
        'appSettingProps': {'autoLaunch': true},
        'patchClashConfig': {'mixed-port': 7899},
      };

      final target = buildContainer();
      await restoreSettings(target, configMap);

      expect(target.read(currentProfileIdProvider), 42);
      expect(target.read(appSettingProvider).autoLaunch, isTrue);
      expect(target.read(patchClashConfigProvider).mixedPort, 7899);
    });

    test(
      'a backup holding a mixed port of 0 restores the default and says so',
      () async {
        final configMap = {
          'patchClashConfig': {'mixed-port': 0},
        };
        final banners = <String>[];
        final print = debugPrint;
        debugPrint = (message, {wrapWidth}) => banners.add(message ?? '');
        addTearDown(() => debugPrint = print);
        final target = buildContainer();
        target
            .read(patchClashConfigProvider.notifier)
            .update((state) => state.copyWith(mixedPort: 7899));

        await restoreSettings(target, configMap);

        expect(
          target.read(patchClashConfigProvider).mixedPort,
          defaultMixedPort,
        );
        expect(
          banners,
          contains(
            '[APP] banner: The mixed port cannot be 0, so it was set back to 7890',
          ),
        );
      },
    );

    test('keeps the bound WebDAV account when the backup has none', () async {
      final configMap = {'davProps': null};
      const dav = DAVProps(uri: 'https://dav.example', user: 'me');
      final target = buildContainer();
      target.read(davSettingProvider.notifier).value = dav;

      await restoreSettings(target, configMap);

      expect(target.read(davSettingProvider), dav);
    });

    test('keeps this device\'s Tailscale inbound ports', () async {
      const theirs = TailscaleInbound(tcp: [22], udp: [53]);
      const own = TailscaleInbound(tcp: [8080]);
      final configMap = {
        'tailscale': const Tailscale(enable: true, inbound: theirs).toJson(),
      };

      for (final kept in [own, const TailscaleInbound()]) {
        final target = buildContainer();
        target
            .read(tailscaleSettingProvider.notifier)
            .update((state) => state.copyWith(inbound: kept));

        await restoreSettings(target, configMap);

        expect(target.read(tailscaleSettingProvider).enable, isTrue);
        expect(target.read(tailscaleSettingProvider).inbound, kept);
      }
    });

    test('keeps the picked apps when the backup lists none', () async {
      final configMap = {'vpnProps': const VpnProps().toJson()};
      const picked = AccessControlProps(
        enable: true,
        mode: AccessControlMode.acceptSelected,
        acceptList: ['com.example.browser'],
      );
      final target = buildContainer();
      target
          .read(vpnSettingProvider.notifier)
          .update((state) => state.copyWith(accessControlProps: picked));

      await restoreSettings(target, configMap);

      expect(target.read(vpnSettingProvider).accessControlProps, picked);
    });

    test('takes the apps a backup lists from another phone', () async {
      const listed = AccessControlProps(
        enable: true,
        rejectList: ['com.example.bank'],
      );
      final configMap = {
        'vpnProps': const VpnProps(accessControlProps: listed).toJson(),
      };
      final target = buildContainer();
      target
          .read(vpnSettingProvider.notifier)
          .update(
            (state) => state.copyWith(
              accessControlProps: const AccessControlProps(
                acceptList: ['com.example.browser'],
              ),
            ),
          );

      await restoreSettings(target, configMap);

      expect(target.read(vpnSettingProvider).accessControlProps, listed);
    });

    test('leaves the settings untouched for an onlyProfiles restore', () async {
      final configMap = {'currentProfileId': 42};

      final target = buildContainer();
      final before = target.read(currentProfileIdProvider);

      await actionOf(target).restore(
        RestoreOption.onlyProfiles,
        file: await backupOf(
          DatabaseSnapshot(complete: true, profiles: [_profile(1, 'P')]),
          configMap: configMap,
        ),
      );

      expect(target.read(currentProfileIdProvider), before);
      expect(store.profiles, hasLength(1));
    });
  });

  group('a config with unreadable values', () {
    test('restores the rest without keeping a dropped profile', () async {
      final container = buildContainer();
      await store.putProfiles([_profile(9, 'Pre-existing')]);
      container.read(currentProfileIdProvider.notifier).value = 9;
      await actionOf(container).restore(
        RestoreOption.all,
        file: await backupOf(
          DatabaseSnapshot(
            complete: true,
            profiles: [_profile(1, 'From backup')],
          ),
          configMap: const {
            'currentProfileId': 'not an int',
            'appSettingProps': {'hideIp': true},
          },
        ),
      );

      final stored = store.profiles;
      expect(stored.map((item) => item.label), ['From backup']);
      expect(container.read(currentProfileIdProvider), isNull);
      expect(container.read(appSettingProvider).hideIp, true);
    });
  });
}
