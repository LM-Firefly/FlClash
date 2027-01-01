import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/mitm_module_file.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/host.dart';
import '../helpers/module_reads.dart';

/// The Core's reading of each module text is given as [reads].
void main() {
  late TestState store;
  late Map<String, JsonMap Function(Map<String, String> arguments)> reads;
  late CoreMocks mocks;
  late Directory home;
  late ProviderContainer container;

  setUpAll(() => loadAppLocalizations(const Locale('en')));

  setUp(() async {
    home = await Directory.systemTemp.createTemp('mitm_modules_action');
    addTearDown(() => home.delete(recursive: true));
    await useAppPaths(home);
    store = await useTestHost();
    reads = {};
    mocks = coreMocks();
    stubModuleReads(mocks.api, (text, arguments) {
      final read = reads[text];
      if (read == null) {
        throw StateError('No reading for: $text');
      }
      return read(arguments);
    });
    container = ProviderContainer(
      overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.listen(mitmModulesProvider, (_, _) {});
  });

  MitmModulesAction action() =>
      container.read(mitmModulesActionProvider.notifier);

  Future<List<MitmModule>> stored() async {
    await pumpEventQueue();
    return host.client.mitmModules();
  }

  Future<String> resourcesPath() async =>
      join(await appPath.homeDirPath, mitmDirectoryName, 'resources');

  Future<List<String>> files(Future<String> path) async {
    final directory = Directory(await path);
    if (!await directory.exists()) {
      return const [];
    }
    final entries = await directory.list().toList();
    return [for (final entry in entries) basename(entry.path)]..sort();
  }

  test('the host adds, updates and moves a module, and its row is what comes '
      'back', () async {
    const url = 'https://m.test/a.sgmodule';
    final asked = <JsonMap>[];
    final row = MitmModule(
      id: 1,
      name: 'Its own',
      url: url,
      lastUpdateTime: DateTime(2026),
    );
    store.run.answers.addAll({
      'resources.add': (params) async {
        asked.add(params);
        final id = (params['row'] as JsonMap)['id'] as int;
        await store.putModules([row.copyWith(id: id)]);
        return null;
      },
      'resources.update': asked.add,
      'resources.move': asked.add,
    });

    final added = await action().addFromUrl(url, '');
    expect(added.name, 'Its own');
    expect(await action().updateModule(added), added);
    expect(await action().changeUrl(added, '$url?b', ''), added);

    final item = {'kind': 'module', 'id': added.id};
    expect(asked.first['kind'], 'module');
    expect((asked.first['row'] as JsonMap)['url'], url);
    expect(asked.skip(1), [
      item,
      {'item': item, 'url': '$url?b', 'userAgent': ''},
    ]);
  });

  test(
    'deleting a module removes its attachments, not one another names',
    () async {
      const text = '#!name=Mine\n';
      reads[text] = (_) => moduleRead(meta: const {'name': 'Mine'});
      final mine = await action().create(text);
      final other = await action().create(text);
      await action().attach(mine, 'own.js', 'a'.codeUnits);
      await action().attach(mine, 'shared.js', 'b'.codeUnits);
      await action().attach(other, 'shared.js', 'b'.codeUnits);
      final shared = mitmAttachments(
        (await stored()).firstWhere((item) => item.id == other.id),
      )['shared.js']!;

      await action().deleteModule(
        (await stored()).firstWhere((item) => item.id == mine.id),
      );

      expect(await files(resourcesPath()), [shared]);
    },
  );

  test(
    'a module with scripts is added off and keeps the user choice',
    () async {
      const text = '[Argument]\nExtra = switch,false\n[Script]\n';
      reads[text] = (arguments) => moduleRead(
        arguments: const [
          {
            'name': 'Extra',
            'kind': {'type': 'switch'},
            'number': false,
            'default': 'false',
            'line': 2,
          },
        ],
        resources: [
          scriptResource('https://m.test/sample.js', 4),
          if (arguments['Extra'] == 'true')
            scriptResource('https://m.test/extra.js', 5),
        ],
        declaredScripts: const [4, 5],
      );

      await action().create(text);
      final added = (await stored()).single;
      expect(added.enabled, isFalse);
      expect(added.scripts, 2);

      await container
          .read(mitmModulesProvider.notifier)
          .changeShown(added.copyWith(enabled: true, accepted: true));
      await action().setArguments((await stored()).single, const {
        'Extra': 'true',
      });

      final changed = (await stored()).single;
      expect(changed.enabled, isTrue);
      expect(changed.arguments, {'Extra': 'true'});
    },
  );

  test(
    'an edit that brings scripts turns off a module never agreed to',
    () async {
      const rewrite = '[URL Rewrite]\n^https://a - reject\n';
      const script =
          '[Script]\nA = type=cron,cronexp="0 * * * *",script-path=a.js\n';
      reads[rewrite] = (_) => moduleRead(
        views: {
          'url-rewrite': [
            lineEntry(
              2,
              const MitmLineView.urlRewrite(
                pattern: '^https://a',
                action: 'reject',
              ),
            ),
          ],
        },
      );
      reads[script] = (_) => moduleRead(
        declaredScripts: const [2],
        ignored: const [
          {
            'line': 2,
            'text': 'A = type=cron,cronexp="0 * * * *",script-path=a.js',
            'reason': 'noAttachment',
          },
        ],
      );
      final local = await action().create(rewrite);
      await container
          .read(mitmModulesProvider.notifier)
          .changeShown(local.copyWith(enabled: true));

      final edited = (await action().edit((await stored()).single, script))!;

      expect(edited.enabled, isFalse);
      expect(container.read(mitmModulesToAgreeProvider).single.id, edited.id);
    },
  );

  group('values that declare a new script', () {
    const script = 'https://m.test/a.js';

    setUp(() async {
      const text = '''
#!arguments=Line:
[rewrite_local]
{{{Line}}}
^https://a url reject
''';
      reads[text] = (arguments) => moduleRead(
        format: 'quantumult-x',
        arguments: const [
          {
            'name': 'Line',
            'kind': {'type': 'text'},
            'number': false,
            'default': '',
            'line': 1,
          },
        ],
        resources: [if (arguments['Line'] != null) scriptResource(script, 3)],
        declaredScripts: [if (arguments['Line'] != null) 3],
        views: {
          'url-rewrite': [
            lineEntry(
              4,
              const MitmLineView.urlRewrite(
                pattern: '^https://a',
                action: 'reject',
              ),
            ),
          ],
        },
      );
      await action().create(text);
    });

    Future<MitmModule?> declare(MitmModule module) => action().setArguments(
      module,
      {'Line': '^https://b url script-response-body $script'},
    );

    test('turn off a module never agreed to', () async {
      final module = (await stored()).single;
      expect(module.enabled, isTrue);

      final returned = await declare(module);

      final changed = (await stored()).single;
      expect(returned, changed);
      expect(changed.enabled, isFalse);
      expect(changed.scripts, 1);
      expect(container.read(mitmModulesToAgreeProvider).single.id, changed.id);
    });

    test('never leave a module never agreed to on with them', () async {
      final module = (await stored()).single;
      final seen = <MitmModule>[];
      container.listen(
        mitmModulesProvider,
        (_, next) => seen.addAll(next.value ?? const []),
      );

      await declare(module);

      expect(seen, isNotEmpty);
      expect(
        seen.where(
          (item) => item.enabled && item.arguments.containsKey('Line'),
        ),
        isEmpty,
      );
    });

    test('keep a module agreed to on', () async {
      await container
          .read(mitmModulesProvider.notifier)
          .changeShown((await stored()).single.copyWith(accepted: true));

      await declare((await stored()).single);

      final changed = (await stored()).single;
      expect(changed.enabled, isTrue);
      expect(changed.scripts, 1);
    });
  });

  test('a new module goes first and may start empty', () async {
    reads['Sample'] = (_) => moduleRead(
      meta: const {'name': 'Sample'},
      rules: [moduleRule(1, 'FINAL', 'DIRECT')],
    );
    await action().create('Sample');

    reads['#!name=Mine\n[URL Rewrite]\n'] = (_) =>
        moduleRead(meta: const {'name': 'Mine'});
    final created = await action().create('#!name=Mine\n[URL Rewrite]\n');

    final modules = await stored();
    expect(modules.map((item) => item.name), ['Mine', 'Sample']);
    expect(modules.first.isRemote, isFalse);
    expect(modules.first.enabled, isTrue);
    expect(
      await File(
        join(await appPath.mitmModulesDirPath, created.fileName),
      ).readAsString(),
      '#!name=Mine\n[URL Rewrite]\n',
    );
  });

  test('an attachment outlasts an edit until it is removed', () async {
    const withOwn =
        '#!name=Mine\n[Script]\nOwn = type=http-request,pattern=a,script-path=own.js\n';
    reads['#!name=Mine\n'] = (_) => moduleRead(meta: const {'name': 'Mine'});
    reads[withOwn] = (_) =>
        moduleRead(meta: const {'name': 'Mine'}, declaredScripts: const [3]);
    final local = await action().create('#!name=Mine\n');
    await action().attach(local, 'own.js', r'$done()'.codeUnits);

    await action().edit((await stored()).single, withOwn);
    final edited = (await stored()).single;
    expect(mitmAttachments(edited).keys, ['own.js']);
    expect(edited.scripts, 1);

    await action().detach(edited, 'own.js');
    await host.client.tell('state.sweep');

    expect(mitmAttachments((await stored()).single), isEmpty);
    expect(await files(resourcesPath()), isEmpty);
  });

  test('an attachment replaced under its name leaves no old copy', () async {
    reads['#!name=Mine\n'] = (_) => moduleRead(meta: const {'name': 'Mine'});
    final local = await action().create('#!name=Mine\n');
    await action().attach(local, 'own.js', 'one'.codeUnits);

    await action().attach((await stored()).single, 'own.js', 'two'.codeUnits);

    final kept = mitmAttachments((await stored()).single)['own.js'];
    expect(await files(resourcesPath()), [kept]);
  });

  test('the Core says whether a module is a Stash override', () async {
    reads['name: Mine\n'] = (_) =>
        moduleRead(format: 'stash', meta: const {'name': 'Mine'});
    reads['#!name=Mine\n'] = (_) => moduleRead(meta: const {'name': 'Mine'});
    final module = await action().create('name: Mine\n');

    expect(await action().isStashOverride(module, 'name: Mine\n'), isTrue);
    expect(await action().isStashOverride(module, '#!name=Mine\n'), isFalse);
    expect(await action().isStashOverride(module, 'http: {}\n'), isFalse);
  });

  test(
    'a captured response mapped locally reads from its attachment',
    () async {
      final line = mitmMapLocalLine(
        'https://a.test/ad.json?id=1',
        file: 'ad.json',
        contentType: 'application/json',
      );
      final text = mitmAddLine('#!name=Mine\n', mitmMapLocalSection, line);
      reads[text] = (_) => moduleRead(meta: const {'name': 'Mine'});
      final created = await action().create(text);
      await action().attach(created, 'ad.json', '{"ad":0}'.codeUnits);

      final saved = (await stored()).single;
      final kept = saved.resources['ad.json']!;
      expect(
        await File(
          join(await appPath.mitmModulesDirPath, saved.fileName),
        ).readAsString(),
        contains('data=ad.json'),
      );
      expect(mitmAttachments(saved), {'ad.json': kept});
      expect(
        await File(join(await resourcesPath(), kept)).readAsString(),
        '{"ad":0}',
      );
    },
  );

  group('with the Core unavailable', () {
    const unavailable = CoreMethodException(
      code: 'core_unavailable',
      message: 'Core is not connected',
    );

    void coreDown() => stubModuleReads(mocks.api, (_, _) => throw unavailable);

    test('editing a module fails and keeps it as it was', () async {
      reads['Ads'] = (_) => moduleRead();
      final added = await action().create('Ads');
      final before = (await stored()).single;
      final path = join(await appPath.mitmModulesDirPath, added.fileName);
      final text = await File(path).readAsString();
      coreDown();

      await expectLater(
        action().edit(before, '#!name=Edited\n'),
        throwsA(unavailable),
      );

      expect((await stored()).single, before);
      expect(await File(path).readAsString(), text);
    });

    test('the error says the Core is not running', () {
      expect(
        userFacingErrorMessage(unavailable, currentAppLocalizations),
        currentAppLocalizations.coreUnavailableTip,
      );
    });
  });
}
