import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/views/dashboard/widgets/connections_table.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/shown_run.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<void> pumpCard(WidgetTester tester, {double height = 260}) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 700,
              height: height,
              child: const DashboardDensityScope(
                density: DashboardDensity.standard,
                scale: 1,
                child: ConnectionsTableCard(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('each table keeps its column widths under its own name', (
    tester,
  ) async {
    await pumpCard(tester);
    for (final (tab, id) in [
      ('Live connections', 'dashboard.connections'),
      ('Recent requests', 'dashboard.requests'),
      ('DNS queries', 'dashboard.dns'),
    ]) {
      await tester.tap(find.text(tab));
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        tester.allStates.whereType<TableColumnWidthsMixin>().single.tableId,
        id,
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('an empty table names what is missing, and says that it fills '
      'after a start only until then', (tester) async {
    container.listen(runTimeProvider, (_, _) {});
    // Too low for the badge the second time.
    for (final (height, badges) in [(260.0, 1), (150.0, 0)]) {
      for (final started in [false, true]) {
        container.showRunTime(started ? 1 : null);
        await pumpCard(tester, height: height);
        for (final (tab, title) in [
          ('Live connections', 'No Connections yet'),
          ('Recent requests', 'No Requests yet'),
          ('DNS queries', 'No DNS queries yet'),
        ]) {
          await tester.tap(find.text(tab));
          await tester.pump(const Duration(milliseconds: 400));

          expect(find.text(title), findsOneWidget);
          expect(
            find.text('Start to see them here'),
            started ? findsNothing : findsOneWidget,
          );
          expect(find.byType(ShapeBadge), findsNWidgets(badges));
          expect(
            tester.getRect(find.text(title)).bottom,
            lessThanOrEqualTo(height),
          );
          expect(tester.takeException(), isNull);
        }
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });
}
