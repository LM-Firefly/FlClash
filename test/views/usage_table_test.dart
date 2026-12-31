import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/usage.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/usage/usage.dart';
import 'package:fl_clash/views/usage/usage_detail.dart';
import 'package:fl_clash/views/usage/usage_table.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';
import '../helpers/pump_until.dart';
import '../helpers/test_app.dart';

const _mobile = 400.0;
const _laptop = 760.0;
const _desktop = 1200.0;

final _noon = () {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day, 12).toUtc();
}();

UsageSample _sample(
  String app, {
  String? domain,
  bool direct = false,
  int up = 1024,
  int down = 1024,
}) => UsageSample(
  slot: _noon,
  app: app,
  domain: domain ?? '$app.example',
  host: '',
  node: direct ? 'DIRECT' : 'HK',
  direct: direct,
  up: up,
  down: down,
);

bool _shows(Finder finder) => finder.evaluate().isNotEmpty;

void _resize(WidgetTester tester, double width) {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
}

/// The page [width] wide in a window of [window].
Future<void> _pump(
  WidgetTester tester, {
  required double width,
  required double window,
  Set<HostFeature>? features,
  required String shows,
}) async {
  _resize(tester, width);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    TestApp(
      overrides: [
        packageIconSourceProvider.overrideWithValue(null),
        viewSizeProvider.overrideWithBuild((_, _) => Size(window, 1600)),
        hostFeaturesProvider.overrideWithValue(
          features ?? HostFeature.of(HostKind.desktop),
        ),
      ],
      child: const UsageView(),
    ),
  );
  await pumpUntil(tester, () => _shows(find.text(shows)));
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

final _segments = find.byType(ConnectedButtonGroup);
final _rows = find.byType(RecordTableCells<UsageRank>);

List<String> _labels(WidgetTester tester) => [
  for (final button in tester.widgetList<ConnectedButton>(
    find.descendant(of: _segments, matching: find.byType(ConnectedButton)),
  ))
    button.semanticLabel,
];

Future<void> _pick(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: _segments, matching: find.text(label)));
  await tester.pump();
}

List<String> _headers(WidgetTester tester) => [
  for (final cell in tester.widgetList<RecordHeaderCell>(
    find.byType(RecordHeaderCell),
  ))
    cell.label,
];

String _first(WidgetTester tester) =>
    tester.widget<RecordTableCells<UsageRank>>(_rows.first).item.name;

void main() {
  useTemporaryAppPaths();

  for (final (width, window, columns) in [
    (400.0, _mobile, null),
    (480.0, _desktop, ['Name', 'Share', 'Total']),
    (690.0, _laptop, ['Name', 'Share', 'Download', 'Upload', 'Total']),
    (
      1000.0,
      _desktop,
      ['Name', 'Share', 'Proxy', 'Direct', 'Download', 'Upload', 'Total'],
    ),
  ]) {
    hostWidgets('$width of a $window window shows $columns', (tester) async {
      await widgetStore.putUsage([_sample('browser')]);
      await _pump(tester, width: width, window: window, shows: 'browser');

      if (columns == null) {
        expect(find.byType(UsageTable), findsNothing);
        expect(find.byType(UsageRankRow), findsWidgets);
      } else {
        expect(find.byType(UsageRankRow), findsNothing);
        expect(_headers(tester), columns);
        await _pick(tester, 'Nodes');
        await pumpUntil(tester, () => _shows(find.text('HK')));
        expect(_headers(tester), [
          for (final column in columns)
            if (column != 'Proxy' && column != 'Direct') column,
        ]);
      }
      await _close(tester);
    });
  }

  hostWidgets('what was proxied and what went direct add up to the total', (
    tester,
  ) async {
    await widgetStore.putUsage([
      _sample('browser', down: 2048),
      _sample('browser', direct: true, up: 2048, down: 3072),
    ]);
    await _pump(tester, width: 1000, window: _desktop, shows: 'browser');

    final texts = find.descendant(of: _rows, matching: find.byType(Text));
    expect(
      tester.widgetList<Text>(texts).map((text) => text.data),
      containsAllInOrder(['100%', '3 KB', '5 KB', '5 KB', '3 KB', '8 KB']),
    );
    await _close(tester);
  });

  hostWidgets('a sort finds a name that is past the limit by total', (
    tester,
  ) async {
    await widgetStore.putUsage([
      for (var index = 0; index < 2001; index++)
        _sample('app', domain: 'd$index.example', up: 1, down: 1000),
      _sample('app', domain: 'uploads.example', up: 900, down: 0),
    ]);
    await _pump(tester, width: 1000, window: _desktop, shows: 'app');
    await _pick(tester, 'Domains');
    await pumpUntil(tester, () => _first(tester) == 'd0.example');

    await tester.tap(find.text('Upload'));
    await pumpUntil(tester, () => _first(tester) == 'uploads.example');
    await tester.tap(find.text('Upload'));
    await pumpUntil(tester, () => _first(tester) == 'd0.example');
    await _close(tester);
  });

  hostWidgets('each button counts the names of the period', (tester) async {
    await widgetStore.putUsage([
      _sample('browser'),
      _sample('mail', direct: true),
      _sample('mail', domain: 'cdn.example'),
    ]);
    await _pump(tester, width: 480, window: _desktop, shows: 'mail');

    final texts = find.descendant(of: _segments, matching: find.byType(Text));
    expect(tester.widgetList<Text>(texts).map((text) => text.data), [
      '2',
      'Apps',
      '3',
      'Domains',
      '2',
      'Nodes',
    ]);
    await _close(tester);
  });

  for (final (name, features, namesApps) in [
    ('the desktop', HostFeature.of(HostKind.desktop), true),
    ('iOS', HostFeature.of(HostKind.tunnelExtension), false),
    (
      'HarmonyOS',
      HostFeature.of(HostKind.tunnelExtension, isOhos: true),
      false,
    ),
  ]) {
    hostWidgets('$name ${namesApps ? 'lists' : 'leaves out'} apps', (
      tester,
    ) async {
      final apps = namesApps ? findsOneWidget : findsNothing;
      await widgetStore.putUsage([_sample('mail')]);
      await _pump(
        tester,
        width: 400,
        window: _mobile,
        features: features,
        shows: 'HK',
      );
      expect(find.text('Apps'), apps);
      expect(find.text('Domains'), findsOneWidget);

      await tester.tap(find.text('mail.example'));
      final sheet = find.byType(UsageDetailSheet);
      Finder inSheet(String text) =>
          find.descendant(of: sheet, matching: find.text(text));
      await pumpUntil(tester, () => _shows(inSheet('Nodes')));
      expect(inSheet('Apps'), apps);
      await _close(tester);

      await _pump(
        tester,
        width: 1000,
        window: _desktop,
        features: features,
        shows: namesApps ? 'mail' : 'mail.example',
      );
      expect(_labels(tester), [if (namesApps) 'Apps', 'Domains', 'Nodes']);
      await _close(tester);
    });
  }
}
