import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' show join;
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/host.dart';
import '../helpers/module_reads.dart';
import '../helpers/test_profiles.dart';

void main() {
  late Directory home;
  late TestState store;
  late ProviderContainer container;
  late CoreMocks mocks;
  final old = DateTime.utc(2000);
  String url(String key) => 'https://files.example/$key';

  setUpAll(() {
    loadAppLocalizations(const Locale('en'));
    globalState.packageInfo = PackageInfo(
      appName: 'FlClash',
      packageName: 'com.follow.clash',
      version: '1.0.0',
      buildNumber: '1',
    );
  });

  setUp(() async {
    home = await Directory.systemTemp.createTemp('resources');
    addTearDown(() => home.delete(recursive: true));
    await useAppPaths(home);
    store = await useTestHost();
    store.run.answers['resources.update_all'] = (_) => const [];
    mocks = coreMocks();
    final profile = Profile.normal().copyWith(scriptId: 2);
    container = ProviderContainer(
      overrides: [
        currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
        profilesProvider.overrideWith(
          () => TestProfiles([profile, Profile.normal().copyWith(scriptId: 2)]),
        ),
        coreHandlerProvider.overrideWith((_) => mocks.controller),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.listen(patchClashConfigProvider, (_, _) {});
  });

  Future<Script> scriptOf(int id) async =>
      (await host.client.scripts()).singleWhere((item) => item.id == id);

  Future<MitmModule> moduleOf(int id) async =>
      (await host.client.mitmModules()).singleWhere((item) => item.id == id);

  group('WSF01', () {
    late ScriptsAction action;
    late Script b;
    late File file;
    setUp(() async {
      action = container.read(scriptsActionProvider.notifier);
      b = Script(
        id: 2,
        label: 'B',
        order: 1,
        url: url('u'),
        lastUpdateTime: old,
      );
      file = File(await b.path);
      await file.writeAsStringAtomically('old');
      await store.putScripts([
        b.copyWith(id: 1, label: 'A', order: 0, url: url('a')),
        b,
      ]);
    });

    test(
      'creating, editing and deleting a remote script owns one file',
      () async {
        await action.save('Imported', 'before', url: url('v'));
        final added = (await host.client.scripts()).singleWhere(
          (row) => row.label == 'Imported',
        );
        await action.save('Changed', 'after', id: added.id);
        final row = await scriptOf(added.id);
        expect(
          (row.label, row.url, await row.content),
          ('Changed', url('v'), 'after'),
        );
        await action.deleteScript(row.id);
        await action.save('Late', 'late', id: row.id);
        expect(
          (await host.client.scripts()).where((item) => item.id == row.id),
          isEmpty,
        );
        expect(await File(await row.path).exists(), isFalse);
      },
    );

    test('failed deletion keeps the file, bindings and database row', () async {
      store.sql(
        "CREATE TRIGGER stop_delete BEFORE DELETE ON scripts BEGIN SELECT RAISE(ABORT, 'blocked'); END",
      );
      await expectLater(action.deleteScript(2), throwsA(anything));
      expect(await file.readAsString(), 'old');
      expect((await scriptOf(2)).label, 'B');
      expect(container.read(profilesProvider).map((p) => p.scriptId), [2, 2]);
    });

    test(
      'a failed write leaves the previous script and does not block the next save',
      () async {
        store.sql(
          "CREATE TRIGGER stop_write BEFORE UPDATE ON scripts BEGIN SELECT RAISE(ABORT, 'blocked'); END",
        );
        await expectLater(action.save('Bad', 'bad', id: 2), throwsA(anything));
        expect(await file.readAsString(), 'old');
        store.sql('DROP TRIGGER stop_write');
        await action.save('Good', 'ok', id: 2);
        expect(await file.readAsString(), 'ok');
      },
    );
  });
  group('WSF03', () {
    late MitmModulesAction action;
    late MitmModule b;
    late File file;
    late MockCoreApi api;

    setUp(() async {
      api = mocks.api;
      stubModuleReads(
        api,
        (_, _) => moduleRead(rules: [moduleRule(1, 'FINAL', 'DIRECT')]),
      );
      b = MitmModule(
        id: 2,
        name: 'B',
        url: url('u'),
        order: 1,
        lastUpdateTime: old,
        accepted: true,
      );
      await store.putModules([
        b.copyWith(id: 1, name: 'A', url: url('a'), order: 0),
        b,
      ]);
      container.listen(mitmModulesProvider, (_, _) {});
      await container.read(mitmModulesProvider.future);
      action = container.read(mitmModulesActionProvider.notifier);
      file = File(join(await appPath.mitmModulesDirPath, b.fileName));
      await file.writeAsStringAtomically('old');
    });

    test('a failed read is tried again, further apart each time', () async {
      await file.writeAsStringAtomically('plain');
      final clock = Stopwatch()..start();
      final reads = <Duration>[];
      stubModuleReads(api, (_, _) {
        reads.add(clock.elapsed);
        if (reads.length != 3) throw StateError('busy');
        return moduleRead();
      });
      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
      final recovered = Completer<void>();
      final content = mitmModuleContentProvider(b.id);
      container.listen(content, (_, next) {
        if (next is AsyncData && next.value != null && !recovered.isCompleted) {
          recovered.complete();
        }
      }, onError: (_, _) {});
      await expectLater(container.read(content.future), throwsStateError);
      expect(reads, hasLength(1));

      await recovered.future.timeout(const Duration(seconds: 15));

      expect(reads, hasLength(3));
      expect(
        reads[2] - reads[1],
        greaterThan(const Duration(milliseconds: 1500)),
      );
      expect(await container.read(content.future), isNotNull);
    });

    for (final answer in [true, false, null]) {
      test('F2153 an answer about U leaves the module at V alone '
          '(answer: $answer)', () async {
        final reviewed = b.copyWith(
          enabled: false,
          accepted: null,
          asksConsent: answer != null,
        );
        await store.putModules([
          reviewed.copyWith(url: url('v'), asksConsent: false),
        ]);
        final taken = answer == null
            ? await action.turnOnWithoutPrompt(reviewed) != null
            : await action.recordConsent(reviewed, agreed: answer);
        expect(taken, isFalse);
        final row = await moduleOf(b.id);
        expect((row.url, row.enabled, row.accepted), (url('v'), false, null));
      });
    }

    test('turning one on keeps what a refresh found in it', () async {
      final reviewed = b.copyWith(enabled: false, asksConsent: false);
      await store.putModules([reviewed.copyWith(scripts: 2)]);
      expect(await action.turnOnWithoutPrompt(reviewed), isNotNull);
      final row = await moduleOf(b.id);
      expect((row.enabled, row.scripts), (true, 2));
    });

    test(
      'an answer still applies after a refresh of the same source',
      () async {
        final reviewed = b.copyWith(
          enabled: false,
          accepted: null,
          asksConsent: true,
        );
        await store.putModules([
          reviewed.copyWith(
            name: 'Refreshed',
            lastUpdateTime: DateTime.utc(2001),
          ),
        ]);
        expect(await action.recordConsent(reviewed, agreed: true), isTrue);
        final row = await moduleOf(b.id);
        expect(
          (row.name, row.enabled, row.accepted, row.asksConsent),
          ('Refreshed', true, true, true),
        );
      },
    );

    test('a local edit keeps current attachments', () async {
      final local = b.copyWith(url: null);
      await store.putModules([local]);
      await action.attach(local, 'own.js', [1, 2, 3]);
      await action.edit(local, 'stale');
      await store.reopen();
      expect(await file.readAsString(), 'stale');
      expect((await host.client.mitmModules()).last.resources.keys, ['own.js']);
    });
  });
}
