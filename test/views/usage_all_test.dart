import 'dart:async';

import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/host/generated/host_api.dart';
import 'package:fl_clash/models/usage_period.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/usage.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/usage/usage.dart';
import 'package:fl_clash/views/usage/usage_all.dart';
import 'package:fl_clash/views/usage/usage_detail.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../helpers/app_paths.dart';
import '../helpers/pump_until.dart';
import '../helpers/glyph_finders.dart';
import '../helpers/host.dart';
import '../helpers/test_app.dart';

final _noon = () {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day, 12);
}();

UsageSample _sample(
  String app, {
  String? domain,
  String node = 'HK',
  int up = 1024,
}) => UsageSample(
  slot: _noon.toUtc(),
  app: app,
  domain: domain ?? '$app.example',
  host: '',
  node: node,
  direct: node == 'DIRECT',
  up: up,
  down: 1024,
);

bool _shows(Finder finder) => finder.evaluate().isNotEmpty;

Future<void> _pump(
  WidgetTester tester, {
  List<Override> overrides = const [],
  Locale? locale,
  String entry = 'All apps',
}) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    TestApp(
      locale: locale,
      overrides: [
        packageIconSourceProvider.overrideWithValue(null),
        ...overrides,
      ],
      child: const UsageView(),
    ),
  );
  await pumpUntil(tester, () => _shows(find.text(entry)));
}

Finder _titled(String title) =>
    find.descendant(of: find.byType(UsageAllView), matching: find.text(title));

Future<void> _openAll(WidgetTester tester, Finder entry, String title) async {
  await tester.ensureVisible(entry);
  await tester.pump();
  await tester.tap(entry);
  await pumpUntil(tester, () => _shows(_titled(title)));
  await tester.pump(const Duration(seconds: 1));
  await tester.tap(find.byGlyph(AppGlyphs.search));
  await pumpUntil(tester, () => _shows(find.byType(EditableText)));
}

Future<void> _search(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(EditableText), text);
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  useTemporaryAppPaths();

  hostWidgets('a section with more names than it shows opens all of them', (
    tester,
  ) async {
    await widgetStore.putUsage([
      for (var index = 0; index < 7; index++)
        _sample('app$index', up: 1024 * (index + 1)),
    ]);
    await _pump(tester);
    await pumpUntil(tester, () => _shows(find.text('All domains')));

    expect(find.text('7'), findsNWidgets(2));
    expect(find.text('All nodes'), findsNothing);

    await tester.tap(find.text('All apps'));
    await pumpUntil(
      tester,
      () =>
          _shows(find.text('app0')) && find.text('app2').evaluate().length == 1,
    );

    expect(find.byType(UsageAllView), findsOneWidget);
    expect(_titled('Apps'), findsOneWidget);
    expect(_titled('Today'), findsOneWidget);
    for (var index = 0; index < 7; index++) {
      expect(find.text('app$index'), findsOneWidget);
    }
    expect(
      tester.getTopLeft(find.text('app6')).dy,
      lessThan(tester.getTopLeft(find.text('app0')).dy),
    );

    await tester.tap(find.text('app2'));
    final sheet = find.byType(UsageDetailSheet);
    await pumpUntil(
      tester,
      () => _shows(
        find.descendant(of: sheet, matching: find.text('app2.example')),
      ),
    );

    await _close(tester);
  });

  hostWidgets('a search narrows all names to those holding its terms', (
    tester,
  ) async {
    await widgetStore.putUsage([
      for (var index = 0; index < 6; index++) _sample('app$index'),
      _sample('mail', domain: 'mail.example'),
    ]);
    await _pump(tester);
    await pumpUntil(tester, () => _shows(find.text('All domains')));
    await _openAll(tester, find.text('All domains'), 'Domains');
    await pumpUntil(tester, () => _shows(find.text('app0.example')));

    await _search(tester, 'MAIL ex');
    await pumpUntil(
      tester,
      () =>
          _shows(find.text('mail.example')) &&
          !_shows(find.text('app0.example')),
    );

    await _search(tester, 'nothing');
    await pumpUntil(
      tester,
      () =>
          _shows(find.text('No matching results')) &&
          !_shows(find.text('mail.example')),
    );

    await _close(tester);
  });

  hostWidgets('apps and nodes are found by the name they are shown as', (
    tester,
  ) async {
    await widgetStore.putUsage([
      for (var index = 0; index < 5; index++)
        _sample('app$index', node: 'node$index'),
      _sample('com.example.mail', node: 'DIRECT'),
    ]);
    await _pump(
      tester,
      overrides: [
        appLabelProvider(
          'com.example.mail',
        ).overrideWithValue(const AsyncData('Post')),
      ],
    );
    await pumpUntil(tester, () => _shows(find.text('All nodes')));

    await _openAll(tester, find.text('All apps'), 'Apps');
    await _search(tester, 'post');
    await pumpUntil(
      tester,
      () => _shows(find.text('Post')) && !_shows(find.text('app0')),
    );

    Navigator.of(tester.element(find.byType(UsageAllView))).pop();
    await pumpUntil(tester, () => !_shows(find.byType(UsageAllView)));
    await _openAll(tester, find.text('All nodes'), 'Nodes');
    await _search(tester, 'dire');
    await pumpUntil(
      tester,
      () => _shows(find.text('Direct')) && !_shows(find.text('node0')),
    );

    await _close(tester);
  });

  hostWidgets('a node is found by a word only its translation holds', (
    tester,
  ) async {
    await widgetStore.putUsage([
      for (var index = 0; index < 5; index++)
        _sample('app$index', node: 'node$index'),
      _sample('mail', node: 'DIRECT'),
    ]);
    await _pump(tester, locale: const Locale('zh'), entry: '全部应用');
    await pumpUntil(tester, () => _shows(find.text('全部节点')));

    await _openAll(tester, find.text('全部节点'), '节点');
    await _search(tester, '直连');
    final rows = find.byType(UsageRankRow);
    await pumpUntil(
      tester,
      () =>
          _shows(find.descendant(of: rows, matching: find.text('直连'))) &&
          !_shows(find.text('node0')),
    );

    await _close(tester);
  });

  hostWidgets('a search that cannot be read says so, not the last list', (
    tester,
  ) async {
    await widgetStore.putUsage([
      for (var index = 0; index < 6; index++) _sample('app$index'),
    ]);
    await _pump(tester);
    await pumpUntil(tester, () => _shows(find.text('All domains')));
    await _openAll(tester, find.text('All domains'), 'Domains');
    await pumpUntil(tester, () => _shows(find.text('app0.example')));

    await _search(tester, 'app1');
    await pumpUntil(
      tester,
      () =>
          _shows(find.text('app1.example')) &&
          !_shows(find.text('app0.example')),
    );

    widgetStore.run.answers['usage.ranking'] = (_) =>
        throw const CoreMethodException(
          code: 'internal',
          message: 'unreadable',
        );
    await _search(tester, 'bad');
    await pumpUntil(tester, () => _shows(find.text('Error')));

    expect(find.text('app1.example'), findsNothing);

    widgetStore.run.answers.clear();
    await _search(tester, 'app2');
    await pumpUntil(tester, () {
      expect(find.text('app1.example'), findsNothing);
      return _shows(find.text('app2.example'));
    });

    await _close(tester);
  });

  test('all names stop at the limit and say there are more', () async {
    final state = await useTestHost();
    final day = usageDay(_noon);
    await state.putUsage([
      for (var index = 0; index <= usageAllLimit + 1; index++)
        _sample('app', domain: 'd$index.example', node: 'n$index', up: index),
    ]);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    Future<UsageAll> read(UsageDimension dimension, [String query = '']) {
      final read = Completer<UsageAll>();
      container.listen(usageAllProvider(dimension, day, day, query), (_, next) {
        if (next case AsyncData(:final value) when !read.isCompleted) {
          read.complete(value);
        }
      }, fireImmediately: true);
      return read.future;
    }

    final domains = await read(UsageDimension.domain);
    expect(domains.rows, hasLength(usageAllLimit));
    expect(domains.more, isTrue);
    expect(domains.rows.first.name, 'd${usageAllLimit + 1}.example');
    final [(_, asked)] = [
      for (final call in state.calls)
        if (call.$1 == 'usage.ranking') call,
    ];
    expect(asked, containsPair('limit', usageAllLimit + 1));
    final nodes = await read(UsageDimension.node);
    expect(nodes.rows, hasLength(usageAllLimit));
    expect(nodes.more, isTrue);
    expect(nodes.rows.first.name, 'n${usageAllLimit + 1}');
    final searched = await read(UsageDimension.domain, 'd1999');
    expect(searched.rows.map((row) => row.name), ['d1999.example']);
    expect(searched.more, isFalse);
    final apps = await read(UsageDimension.app);
    expect(apps.rows, hasLength(1));
    expect(apps.more, isFalse);
  });

  test('a query let go reads no more', () async {
    final state = await useTestHost();
    await state.putUsage([_sample('app')]);
    int reads() =>
        state.calls.where((call) => call.$1 == 'usage.ranking').length;
    final day = usageDay(_noon);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final provider = usageNamesProvider(UsageDimension.domain, day, day, 'app');
    final subscription = container.listen(provider, (_, _) {});
    await container.read(provider.future);
    await state.putUsage([_sample('app')]);
    await pumpEventQueue();
    expect(reads(), 2);

    subscription.close();
    await pumpEventQueue();
    await state.putUsage([_sample('app')]);
    await pumpEventQueue();

    expect(reads(), 2);
  });
}
