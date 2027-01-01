import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/proxies/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' hide context;

import '../helpers/core_mocks.dart';
import '../helpers/host.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';

ExternalProvider _provider(
  String name, {
  String type = 'Proxy',
  int count = 3,
  DateTime? updateAt,
  String? path,
  bool awaitsCore = false,
}) => ExternalProvider(
  name: name,
  type: type,
  count: count,
  vehicleType: 'HTTP',
  updateAt: updateAt ?? DateTime.utc(2026),
  path: path,
  awaitsCore: awaitsCore,
);

void main() {
  late CoreMocks mocks;
  late Directory home;

  setUp(() {
    mocks = coreMocks();
    home = Directory.systemTemp.createTempSync('flclash-providers-');
    addTearDown(() => home.deleteSync(recursive: true));
  });

  Future<void> pump(
    WidgetTester tester,
    List<ExternalProvider> providers,
  ) async {
    const size = Size(1400, 1000);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        coreHasConfigProvider.overrideWithValue(false),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = size;
    addTearDown(container.listen(providersProvider, (_, _) {}).close);
    container.read(providersProvider.notifier).value = providers;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: HostScaffold(
            body: CustomScrollView(
              slivers: [
                ExternalProvidersSliver(title: 'Group', providers: providers),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  hostWidgets('says what each lacks where no Core runs, and offers nothing '
      'that needs one', (tester) async {
    final never = DateTime.fromMillisecondsSinceEpoch(0);
    await pump(tester, [
      _provider('missing', count: 0, updateAt: never),
      _provider('through', count: 0, updateAt: never, awaitsCore: true),
      _provider(
        'there',
        path: (File(
          join(home.path, 'there.yaml'),
        )..writeAsStringSync('proxies: []')).path,
      ),
      _provider('rules', type: 'Rule', count: 0),
    ]);

    final l10n = currentAppLocalizations;
    expect(find.text(l10n.providerNotDownloaded), findsOneWidget);
    expect(find.text(l10n.providerAwaitsStart), findsOneWidget);
    expect(find.text(l10n.proxiesCount(3, '3')), findsOneWidget);
    expect(find.textContaining('rule'), findsOneWidget);

    PopupMenuItem item(String label) => tester
        .widget<ContextMenuRegion>(
          find.ancestor(
            of: find.text('through'),
            matching: find.byType(ContextMenuRegion),
          ),
        )
        .menuItems!
        .singleWhere((item) => item.label == label);
    expect(item(l10n.upload).onPressed, isNull);
    expect(item(l10n.sync).onPressed, isNull);

    bool canRead() =>
        tester
            .widget<DecorationListItem>(
              find.ancestor(
                of: find.text('there'),
                matching: find.byType(DecorationListItem),
              ),
            )
            .onPressed !=
        null;
    for (var i = 0; i < 100 && !canRead(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(canRead(), isTrue);

    final updated = <String>[];
    widgetStore.run.answers['resources.update_provider'] = (params) {
      updated.add(params['name']! as String);
      return null;
    };
    when(() => mocks.api.provider(any(), any())).thenAnswer((_) async => null);
    await tester.tap(find.byTooltip(l10n.update));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(updated, isNot(contains('through')));
    expect(updated, contains('missing'));
    await tester.pumpAndSettle();
  });
}
