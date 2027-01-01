import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' show join;
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';

void main() {
  const iconSet = IconSet(id: 1, name: 'Qure', url: 'https://a.test/qure.json');
  late TestState store;
  late IconSetsAction action;

  useTemporaryAppPaths();

  setUpAll(() => loadAppLocalizations(const Locale('en')));

  setUp(() async {
    store = await useTestHost();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    action = container.read(iconSetsActionProvider.notifier);
  });

  test('an import falls back to the name of its file', () async {
    final asked = <(Object?, Object?, Object?, String?)>[];
    store.run.answers['resources.add'] = (params) async {
      expect(params['kind'], 'icon_set');
      final row = params['row']! as JsonMap;
      final file = params['file'] as String?;
      final text = file == null
          ? null
          : File(join(await appPath.homeDirPath, file)).readAsStringSync();
      asked.add((row['name'], row['url'], params['fallback'], text));
      return null;
    };

    await action.importUrl(iconSet.url);
    await action.importUrl('https://a.test/', name: 'Mine');
    await action.importContent('My icons.json', utf8.encode('{}'));

    expect(asked, [
      ('', iconSet.url, 'qure', null),
      ('Mine', 'https://a.test/', currentAppLocalizations.iconSets, null),
      ('', '', 'My icons', '{}'),
    ]);
  });

  test('a new URL is downloaded, and a new name alone is an edit', () async {
    final asked = <JsonMap>[];
    store.run.answers['resources.move'] = asked.add;
    await store.putIconSets([iconSet]);

    await action.edit(iconSet, 'Moved', url: 'https://b.test/');
    await action.edit(iconSet, iconSet.name, url: 'https://b.test/');
    const item = {'kind': 'icon_set', 'id': 1};
    expect(asked, [
      {'item': item, 'url': 'https://b.test/', 'name': 'Moved'},
      {'item': item, 'url': 'https://b.test/'},
    ]);

    await action.edit(iconSet, 'Renamed');
    expect((await host.client.iconSets()).single.name, 'Renamed');
    await host.client.tell('icon_sets.delete', {'id': iconSet.id});
    await action.edit(iconSet, 'Late');
    expect(await host.client.iconSets(), isEmpty);
  });

  test('a document that is no icon set says so', () async {
    store.run.answers['resources.update'] = (_) =>
        throw const CoreMethodException(
          code: 'invalid_params',
          message: 'not an icon set',
          details: {'kind': 'invalid_params', 'path': 'icon_set'},
        );
    await expectLater(
      action.sync(iconSet),
      throwsA(
        isA<MessageException>().having(
          (error) => error.message,
          'message',
          currentAppLocalizations.invalidIconSet,
        ),
      ),
    );
  });
}
