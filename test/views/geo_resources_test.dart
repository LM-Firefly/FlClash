import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/resources.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' hide context;
import 'package:prism_ui/prism_ui.dart';

import '../helpers/app_paths.dart';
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

  testWidgets('a geo file tells whether it is missing, on its way or failed', (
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
    Finder sync() =>
        find.descendant(of: asn, matching: find.byKey(const ValueKey('sync')));

    await settle(tester);
    expect(sync(), findsOneWidget);
    expect(find.text(l10n.geoFileMissing), findsNWidgets(2));

    final updating = container.read(updatingKeysProvider.notifier);
    final operation = updating.start(GeoResource.ASN.updatingKey);
    await settle(tester);
    expect(inAsn(l10n.mitmResourceFetching), findsOneWidget);
    expect(sync(), findsNothing);

    updating.stop(GeoResource.ASN.updatingKey, operation);
    container
        .read(geoFailuresProvider.notifier)
        .put(GeoResource.ASN, 'refused');
    await settle(tester);
    expect(inAsn(l10n.downloadFailedReason('refused')), findsOneWidget);
    expect(sync(), findsOneWidget);

    file.writeAsBytesSync([1]);
    container.read(geoFailuresProvider.notifier).clear(GeoResource.ASN);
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
    expect(sync(), findsNothing);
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
