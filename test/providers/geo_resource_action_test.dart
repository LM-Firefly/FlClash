import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/core_mocks.dart';
import '../helpers/glyph_finders.dart';
import '../helpers/host.dart';
import '../helpers/test_app.dart';

Future<ProviderContainer> _pumpGeoResourceAction(
  WidgetTester tester,
  CoreController core,
) async {
  final container = ProviderContainer(
    overrides: [coreHandlerProvider.overrideWithValue(core)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: HostApp(
        navigatorKey: globalState.navigatorKey,
        builder: (context, child) {
          globalState.measure = Measure.of(context, 1);
          return BannerHost(stacked: false, topInset: 0, child: child!);
        },
        home: const SizedBox(),
      ),
    ),
  );
  return container;
}

void main() {
  hostWidgets('passive updates change progress without surfacing messages', (
    tester,
  ) async {
    final mocks = coreMocks();
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;
    final subscription = container.listen<bool>(
      isUpdatingProvider(key),
      (_, _) {},
    );
    addTearDown(subscription.close);

    action.handleCoreUpdate('MMDB', ResourcePhase.updating, '');

    expect(container.read(isUpdatingProvider(key)), isTrue);

    action.handleCoreUpdate('MMDB', ResourcePhase.failed, 'background failure');
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);
    expect(find.text('background failure'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a failure is kept until another download or the Core goes', (
    tester,
  ) async {
    final mocks = coreMocks();
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final status = container.read(coreStatusProvider.notifier);
    status.value = CoreStatus.connected;
    final action = container.read(geoResourceActionProvider.notifier);
    Map<GeoResource, String> failures() => container.read(geoFailuresProvider);

    action.handleCoreUpdate('ASN', ResourcePhase.failed, 'refused');
    expect(failures(), {GeoResource.ASN: 'refused'});
    action.handleCoreUpdate('ASN', ResourcePhase.updating, '');
    expect(failures(), isEmpty);

    action.handleCoreUpdate('ASN', ResourcePhase.failed, 'refused');
    status.value = CoreStatus.disconnected;
    await tester.pump();
    expect(failures(), isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  hostWidgets('a manually skipped update is shown as info', (tester) async {
    final mocks = coreMocks();
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await action.updateGeoResource(GeoResource.MMDB);

    expect(container.read(isUpdatingProvider(key)), isTrue);

    action.handleCoreUpdate('MMDB', ResourcePhase.unchanged, '');
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);
    expect(
      find.text(currentAppLocalizations.geoSkipped(GeoResource.MMDB.name)),
      findsOneWidget,
    );
    expect(find.byGlyph(AppGlyphs.checkCircle), findsNothing);
    expect(find.byGlyph(AppGlyphs.error), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  hostWidgets('a manual update cut short by a newer config shows nothing', (
    tester,
  ) async {
    final mocks = coreMocks();
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await action.updateGeoResource(GeoResource.MMDB);
    action.handleCoreUpdate('MMDB', ResourcePhase.failed, resourceSuperseded);
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);
    expect(find.text(resourceSuperseded), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  hostWidgets('a rejected manual request clears progress', (tester) async {
    final mocks = coreMocks();
    widgetStore.run.answers['resources.update'] = (_) =>
        throw const CoreMethodException(
          code: 'rejected',
          message: 'unknown geo resource',
        );
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await expectLater(
      action.updateGeoResource(GeoResource.MMDB),
      throwsA(
        isA<CoreMethodException>().having(
          (error) => error.message,
          'message',
          'unknown geo resource',
        ),
      ),
    );

    expect(container.read(isUpdatingProvider(key)), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  hostWidgets('a repeated manual request stays one operation', (tester) async {
    final mocks = coreMocks();
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await action.updateGeoResource(GeoResource.MMDB);
    action.handleCoreUpdate('MMDB', ResourcePhase.updating, '');
    await action.updateGeoResource(GeoResource.MMDB);

    expect(container.read(isUpdatingProvider(key)), isTrue);

    action.handleCoreUpdate('MMDB', ResourcePhase.updated, '');
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  hostWidgets('a request the Core turns down leaves a running update be', (
    tester,
  ) async {
    final mocks = coreMocks();
    var requests = 0;
    widgetStore.run.answers['resources.update'] = (_) {
      if (requests++ > 0) {
        throw const CoreMethodException(
          code: 'rejected',
          message: 'geo update refused',
        );
      }
      return null;
    };
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await action.updateGeoResource(GeoResource.MMDB);
    await expectLater(
      action.updateGeoResource(GeoResource.MMDB),
      throwsA(isA<CoreMethodException>()),
    );

    expect(container.read(isUpdatingProvider(key)), isTrue);

    action.handleCoreUpdate('MMDB', ResourcePhase.updated, '');
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);
    expect(
      find.text(currentAppLocalizations.geoUpdated(GeoResource.MMDB.name)),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  hostWidgets('a core disconnect drops the pending geo operation', (
    tester,
  ) async {
    final mocks = coreMocks();
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await action.updateGeoResource(GeoResource.MMDB);

    expect(container.read(isUpdatingProvider(key)), isTrue);

    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);

    action.handleCoreUpdate('MMDB', ResourcePhase.updated, '');
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  hostWidgets('the stale sweep preserves late manual completion', (
    tester,
  ) async {
    final mocks = coreMocks();
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    container.read(updatingActionProvider.notifier);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await action.updateGeoResource(GeoResource.MMDB);
    await tester.pump(updatingStaleTimeout + updatingSweepInterval);

    expect(container.read(isUpdatingProvider(key)), isFalse);

    action.handleCoreUpdate('MMDB', ResourcePhase.updated, '');
    await tester.pump();

    expect(
      find.text(currentAppLocalizations.geoUpdated(GeoResource.MMDB.name)),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  hostWidgets('a manual update failure is surfaced as an error', (
    tester,
  ) async {
    final mocks = coreMocks();
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);

    await action.updateGeoResource(GeoResource.MMDB);
    action.handleCoreUpdate('MMDB', ResourcePhase.failed, 'download failed');
    await tester.pump();

    expect(find.text('download failed'), findsOneWidget);
    final banner = find
        .ancestor(
          of: find.text('download failed'),
          matching: find.byType(Surface),
        )
        .first;
    expect(
      tester.widget<Surface>(banner).color,
      Theme.of(tester.element(banner)).colorScheme.errorContainer,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  hostWidgets('an update that announces no success still reports failure', (
    tester,
  ) async {
    final mocks = coreMocks();
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);
    final key = GeoResource.MMDB.updatingKey;

    await action.quietly(() async => []);
    action.handleCoreUpdate('MMDB', ResourcePhase.updated, '');
    action.handleCoreUpdate('ASN', ResourcePhase.failed, 'download failed');
    await tester.pump();

    expect(container.read(isUpdatingProvider(key)), isFalse);
    expect(
      find.text(currentAppLocalizations.geoUpdated(GeoResource.MMDB.name)),
      findsNothing,
    );
    expect(find.text('download failed'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  hostWidgets('leaving the connected Core clears manual feedback', (
    tester,
  ) async {
    final mocks = coreMocks();
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    final action = container.read(geoResourceActionProvider.notifier);

    await action.updateGeoResource(GeoResource.MMDB);
    container.read(coreStatusProvider.notifier).value = CoreStatus.connecting;
    action.handleCoreUpdate('MMDB', ResourcePhase.updated, '');
    await tester.pump();

    expect(
      find.text(currentAppLocalizations.geoUpdated(GeoResource.MMDB.name)),
      findsNothing,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
