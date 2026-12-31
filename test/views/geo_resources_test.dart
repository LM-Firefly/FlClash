import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/resources.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' hide context;
import 'package:prism_ui/prism_ui.dart';

import '../helpers/app_paths.dart';
import '../helpers/glyph_finders.dart';
import '../helpers/host.dart';
import '../helpers/test_app.dart';
import '../helpers/test_database_providers.dart';

void main() {
  // The files are read on the real event loop, outside fake-async.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  hostWidgets('a geo file tells whether it is missing, on its way or failed', (
    tester,
  ) async {
    final home = Directory.systemTemp.createTempSync('flclash-geo-');
    addTearDown(() => home.deleteSync(recursive: true));
    await useAppPaths(home);
    final container = ProviderContainer(
      overrides: [
        iconSetsProvider.overrideWith(() => TestIconSets(const [])),
        clashProvidersProvider.overrideWith(() => TestClashProviders(const [])),
        scriptsProvider.overrideWith(() => TestScripts(const [])),
        mitmModulesProvider.overrideWith(() => TestMitmModules(const [])),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    final file = File(join(home.path, ASN));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: ResourcesView()),
      ),
    );
    final l10n = currentAppLocalizations;
    final asn = find.ancestor(
      of: find.text('ASN'),
      matching: find.byType(DecorationListItem),
    );
    Finder inAsn(String text) =>
        find.descendant(of: asn, matching: find.text(text));
    Finder offers(String key) =>
        find.descendant(of: asn, matching: find.byKey(ValueKey(key)));

    await settle(tester);
    expect(offers('download'), findsOneWidget);
    expect(find.text(l10n.geoFileMissing), findsNWidgets(2));

    final updating = container.read(updatingKeysProvider.notifier);
    final operation = updating.start(GeoResource.ASN.updatingKey);
    await settle(tester);
    expect(inAsn(l10n.mitmModuleUpdating), findsOneWidget);
    expect(offers('download'), findsNothing);

    updating.stop(GeoResource.ASN.updatingKey, operation);
    widgetStore.run.showUpdateFailures({
      GeoResource.ASN.updatingKey: 'refused',
    });
    await settle(tester);
    expect(inAsn(l10n.updateFailedTap), findsOneWidget);
    expect(offers('retry'), findsOneWidget);

    file.writeAsBytesSync([1]);
    widgetStore.run.showUpdateFailures(const {});
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: ResourcesView()),
      ),
    );
    await settle(tester);
    expect(asn, findsOneWidget);
    expect(inAsn(l10n.asnNotDownloaded), findsNothing);
    expect(offers('download'), findsNothing);
  });

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final home = Directory.systemTemp.createTempSync('flclash-geo-');
    addTearDown(() => home.deleteSync(recursive: true));
    await useAppPaths(home);
    File(join(home.path, MMDB)).writeAsBytesSync([0]);
    final container = ProviderContainer(
      overrides: [
        iconSetsProvider.overrideWith(() => TestIconSets(const [])),
        clashProvidersProvider.overrideWith(() => TestClashProviders(const [])),
        scriptsProvider.overrideWith(() => TestScripts(const [])),
        mitmModulesProvider.overrideWith(() => TestMitmModules(const [])),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          homeBuilder: (child) =>
              BannerHost(stacked: false, topInset: 0, child: child),
          child: const ResourcesView(),
        ),
      ),
    );
    await settle(tester);
  }

  hostWidgets('a row keeps its height as it updates and fails, and tells why', (
    tester,
  ) async {
    final key = GeoResource.MMDB.updatingKey;
    final asked = <Object?>[];
    final run = widgetStore.run;
    run.answers['resources.update'] = (params) async {
      asked.add(params);
      return null;
    };
    await pumpPage(tester);
    final l10n = currentAppLocalizations;
    final item = find.ancestor(
      of: find.text('MMDB'),
      matching: find.byType(DecorationListItem),
    );
    Finder inItem(String text) =>
        find.descendant(of: item, matching: find.text(text));
    final height = tester.getSize(item).height;
    Future<void> shows(String text) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        expect(tester.getSize(item).height, height, reason: text);
      }
      await settle(tester);
      expect(tester.getSize(item).height, height, reason: text);
      expect(inItem(text), findsOneWidget);
    }

    run.showUpdating({key});
    await shows(l10n.mitmModuleUpdating);
    run.showUpdateFailures({key: 'no such host'});
    run.showUpdating({});
    await shows(l10n.updateFailedTap);

    await tester.tap(inItem(l10n.updateFailedTap));
    await tester.pumpAndSettle();
    expect(find.text('no such host'), findsOneWidget);
    run.showUpdateFailures({});
    await tester.tap(find.text(l10n.retry));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(inItem(l10n.mitmModuleUpdating), findsOneWidget);
    await settle(tester);
    await settle(tester);
    expect(asked, [
      {'kind': 'geo', 'id': 'MMDB'},
    ]);
    expect(inItem(l10n.mitmModuleUpdating), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  hostWidgets('an update of all tells once how many failed, and which', (
    tester,
  ) async {
    widgetStore.run.answers['resources.update_all'] = (_) => const [
      {
        'item': 'geo_resource_ASN',
        'message': 'no such host',
        'data': {'kind': 'internal'},
      },
    ];
    await pumpPage(tester);
    final l10n = currentAppLocalizations;
    await tester.tap(find.byGlyph(AppGlyphs.sync));
    final banner = find.text(l10n.failedCount(1));
    await settle(tester);
    expect(banner, findsOneWidget);
    expect(find.text('no such host'), findsNothing);

    await tester.tap(banner);
    await tester.pumpAndSettle();
    expect(find.text('no such host'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets(
    'a row updated out of sight shows its new size once scrolled to',
    (tester) async {
      const size = Size(1000, 600);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final home = Directory.systemTemp.createTempSync('flclash-far-');
      addTearDown(() => home.deleteSync(recursive: true));
      await useAppPaths(home);

      final script = Script(
        id: 9,
        label: 'Far script',
        url: 'https://example.com/a.js',
        lastUpdateTime: DateTime(2026),
      );
      late final File file;
      await tester.runAsync(() async => file = File(await script.path));
      file
        ..createSync(recursive: true)
        ..writeAsBytesSync([0]);

      final container = ProviderContainer(
        overrides: [
          iconSetsProvider.overrideWith(() => TestIconSets(const [])),
          clashProvidersProvider.overrideWith(
            () => TestClashProviders([
              for (var i = 0; i < 60; i++)
                ClashProvider(
                  id: 100 + i,
                  label: 'Set $i',
                  url: 'https://example.com/$i.yaml',
                ),
            ]),
          ),
          scriptsProvider.overrideWith(() => TestScripts([script])),
          mitmModulesProvider.overrideWith(() => TestMitmModules(const [])),
        ],
      );
      addTearDown(container.dispose);
      globalState.container = container;
      container.read(viewSizeProvider.notifier).update((_) => size);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(child: ResourcesView()),
        ),
      );
      await settle(tester);
      expect(find.text('ASN'), findsOneWidget);
      expect(find.text('Far script'), findsNothing);

      final updatingKeys = container.read(updatingKeysProvider.notifier);
      final operation = updatingKeys.start(script.updatingKey);
      await settle(tester);
      file.writeAsBytesSync(List.filled(2048, 0));
      updatingKeys.stop(script.updatingKey, operation);
      await settle(tester);

      await tester.scrollUntilVisible(
        find.text('Far script'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);

      expect(find.text(2048.traffic.show), findsOneWidget);
      expect(find.text(1.traffic.show), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
