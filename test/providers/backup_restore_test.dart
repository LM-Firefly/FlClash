import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:riverpod/riverpod.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

import '../helpers/app_paths.dart';
import '../helpers/backup_archive.dart';
import '../helpers/core_mocks.dart';
import '../helpers/host.dart';
import '../helpers/module_reads.dart';
import '../helpers/on_demand.dart';
import '../helpers/settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory home;
  late File archive;
  late TestState store;
  late ProviderContainer container;

  const bodyU = '#!name=U\n[MITM]\nskip-server-cert-verify = true';
  const bodyV = '#!name=V\n[MITM]\nskip-server-cert-verify = true';

  ProviderContainer moduleContainer() {
    final mocks = coreMocks();
    stubModuleReads(mocks.api, (text, _) {
      expect(text, anyOf(bodyU, bodyV));
      return moduleRead(
        asksConsent: true,
        meta: {'name': text == bodyU ? 'U' : 'V'},
      );
    });
    final container = ProviderContainer(
      overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
    );
    keepSettings(container);
    return container;
  }

  setUpAll(() {
    loadAppLocalizations(const Locale('en'));
  });

  setUp(() async {
    home = await Directory.systemTemp.createTemp('backup-restore-');
    addTearDown(() => home.delete(recursive: true));
    await useAppPaths(home);
    archive = File(join(home.path, 'source.zip'));
    store = await useBackupHost();
    container = moduleContainer();
    addTearDown(container.dispose);
  });

  Future<void> restore(RestoreOption option) => container
      .read(backupActionProvider.notifier)
      .restore(option, file: archive.path);

  for (final option in RestoreOption.values) {
    test('negative version with empty database via ${option.name}', () async {
      final empty = join(home.path, 'empty.sqlite');
      store.sql('VACUUM INTO ?', [empty]);
      await writeBackupOf(
        archive.path,
        config: const {
          'version': -1,
          'excludeSSIDs': ['incoming'],
        },
        database: empty,
      );
      const profile = Profile(
        id: 9,
        label: 'Target',
        autoUpdateDuration: Duration.zero,
      );
      await store.putProfiles([profile]);
      final file = File(await appPath.getProfilePath('9'));
      await file.safeWriteAsString('kept');
      pauseIn(container, ['target']);
      CoreMethodException? failure;
      try {
        await restore(option);
      } on CoreMethodException catch (error) {
        failure = error;
      }
      await store.reopen();
      expect(store.profiles, [profile]);
      expect(container.read(onDemandSettingProvider), pausedIn(['target']));
      expect(await file.readAsString(), 'kept');
      expect(
        userFacingErrorMessage(failure!, currentAppLocalizations),
        currentAppLocalizations.invalidBackupFile,
      );
    });
  }

  for (final (version, message) in [
    (0, () => currentAppLocalizations.invalidBackupFile),
    (31, () => currentAppLocalizations.backupFromNewerVersion),
  ]) {
    test('a database of version $version is refused by name', () async {
      final copy = join(home.path, 'copy.sqlite');
      store.sql('VACUUM INTO ?', [copy]);
      sqlite3.open(copy)
        ..execute('PRAGMA user_version = $version')
        ..close();
      await writeBackupOf(
        archive.path,
        config: const {'version': 1},
        database: copy,
      );

      await expectLater(
        restore(RestoreOption.all),
        throwsA(
          isA<CoreMethodException>().having(
            (error) => userFacingErrorMessage(error, currentAppLocalizations),
            'message',
            message(),
          ),
        ),
      );
    });
  }

  final trusted = MitmModule(
    id: 7,
    name: 'U',
    url: 'https://example.invalid/u',
    asksConsent: true,
    accepted: true,
    lastUpdateTime: DateTime(2026),
  );
  final untrusted = trusted.copyWith(
    name: 'V',
    url: 'https://example.invalid/v',
    enabled: false,
    accepted: null,
  );

  Future<File> backUpThenReplace(
    MitmModule? installed, {
    MitmModule? incoming,
  }) async {
    final module = incoming ?? trusted;
    final body = File(join(await appPath.mitmModulesDirPath, trusted.fileName));
    if (module.isRemote) await body.safeWriteAsString(bodyU);
    await store.putModules([module]);
    await container.read(backupActionProvider.notifier).backup((source) async {
      await File(source).copy(archive.path);
      return true;
    });
    if (installed == null) {
      await host.client.tell('modules.delete', {'id': module.id});
    } else {
      await store.putModules([installed]);
    }
    await body.safeWriteAsString(installed?.url == trusted.url ? bodyU : bodyV);
    return body;
  }

  Future<void> checkModule(File body, MitmModule expected, String? text) async {
    final installed = await host.client.mitmModules();
    expect(installed.single.copyWith(icon: null), expected);
    final reader = moduleContainer();
    try {
      reader
          .read(patchClashConfigProvider.notifier)
          .update(
            (state) => state.copyWith(
              geoAutoUpdate: false,
              mitm: state.mitm.copyWith(enable: true),
            ),
          );
      final enabled = await reader
          .listen(enabledMitmModulesProvider.future, (_, _) {})
          .read();
      expect(enabled.isNotEmpty, text == bodyU);
      expect(await body.exists() ? await body.readAsString() : null, text);
      if (enabled.isNotEmpty) {
        expect(enabled.single.details.read.meta.name, 'U');
      }
    } finally {
      reader.dispose();
    }
  }

  for (final option in RestoreOption.values) {
    test('different remote source cannot inherit consent via '
        '${option.name}', () async {
      final body = await backUpThenReplace(untrusted);
      await checkModule(body, untrusted, bodyV);
      await restore(option);
      await checkModule(body, trusted, null);
      await store.reopen();
      await checkModule(body, trusted, null);
    });
  }

  test('same remote source keeps its body', () async {
    final body = await backUpThenReplace(
      trusted.copyWith(enabled: false, accepted: false),
    );
    await restore(RestoreOption.all);
    await checkModule(body, trusted, bodyU);
    await store.reopen();
    await checkModule(body, trusted, bodyU);
  });

  test('module rollback restores the prior body', () async {
    final body = await backUpThenReplace(untrusted);
    store.sql(
      "CREATE TRIGGER abort_restore BEFORE INSERT ON mitm_modules BEGIN SELECT RAISE(ABORT, 'stop restore'); END",
    );
    await expectLater(
      restore(RestoreOption.onlyProfiles),
      throwsA(predicate((error) => error.toString().contains('stop restore'))),
    );
    await checkModule(body, untrusted, bodyV);
    await store.reopen();
    await checkModule(body, untrusted, bodyV);
  });

  test('a missing local module cannot adopt a remote body', () async {
    final local = trusted.copyWith(url: null);
    final body = await backUpThenReplace(untrusted, incoming: local);
    await restore(RestoreOption.all);
    await store.reopen();
    await checkModule(body, local, null);
  });

  for (final installed in [null, untrusted.copyWith(url: null)]) {
    test(
      'remote restore rejects a ${installed == null ? 'stray' : 'local'} body',
      () async {
        final body = await backUpThenReplace(installed);
        await restore(RestoreOption.onlyProfiles);
        await store.reopen();
        await checkModule(body, trusted, null);
      },
    );
  }
}
