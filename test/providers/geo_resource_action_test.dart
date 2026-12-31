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
  hostWidgets('a manually skipped update is shown as info', (tester) async {
    final mocks = coreMocks();
    final container = await _pumpGeoResourceAction(tester, mocks.controller);
    final action = container.read(geoResourceActionProvider.notifier);

    await action.updateGeoResource(GeoResource.MMDB);

    action.handleCoreUpdate('MMDB', ResourcePhase.unchanged);
    await tester.pump();

    expect(
      find.text(currentAppLocalizations.geoSkipped(GeoResource.MMDB.name)),
      findsOneWidget,
    );
    expect(find.byGlyph(AppGlyphs.checkCircle), findsNothing);
    expect(find.byGlyph(AppGlyphs.error), findsNothing);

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
    action.handleCoreUpdate('MMDB', ResourcePhase.unchanged);
    await tester.pump();

    expect(
      find.text(currentAppLocalizations.geoSkipped(GeoResource.MMDB.name)),
      findsNothing,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
