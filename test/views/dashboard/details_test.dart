import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/views/dashboard/widgets/memory_info.dart';
import 'package:fl_clash/views/dashboard/widgets/usage_today.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../helpers/host_scaffold.dart';
import '../../helpers/test_app.dart';

void main() {
  for (final density in [DashboardDensity.compact, DashboardDensity.standard]) {
    for (final card in [
      MemoryInfo(memoryReader: () async => const MemorySnapshot(app: 1024)),
      const UsageTodayCard(),
    ]) {
      testWidgets(
        '${card.runtimeType} $density hits the whole details button',
        (tester) async {
          final rtl = density.isCompact;
          await tester.pumpWidget(
            TestApp(
              overrides: [
                appSettingProvider.overrideWithBuild(
                  (_, _) => const AppSettingProps(trafficStatistics: false),
                ),
              ],
              child: HostScaffold(
                body: Center(
                  child: Directionality(
                    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                    child: SizedBox(
                      width: density.isCompact ? 193 : 300,
                      height: density.isCompact ? 176 : 208,
                      child: DashboardDensityScope(
                        density: density,
                        scale: 1,
                        child: card,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final button = find.descendant(
            of: find.byType(DashboardIconButton),
            matching: find.byType(IconButton),
          );
          final bounds = tester.getRect(button);
          final tile = tester.getRect(find.byWidget(card));
          final inset = dashboardCardPadding(density);
          expect(bounds.size, const Size.square(32));
          expect(bounds.center.dy - tile.top, inset.top + 12);
          expect(
            rtl ? bounds.center.dx - tile.left : tile.right - bounds.center.dx,
            inset.right + 8,
          );
          final target = tester.renderObject(button);
          final inner = bounds.deflate(1);
          for (final point in [
            inner.centerRight,
            inner.centerLeft,
            inner.topCenter,
            inner.bottomCenter,
          ]) {
            expect(
              tester.hitTestOnBinding(point).path.map((entry) => entry.target),
              contains(target),
              reason: 'at $point',
            );
          }
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }
}
