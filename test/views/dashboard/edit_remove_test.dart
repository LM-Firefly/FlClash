import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/dashboard.dart';
import 'package:fl_clash/views/dashboard/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

void main() {
  // The cards sway for as long as they are edited, so nothing settles.
  Future<void> settle(WidgetTester tester) async {
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('a card removed stays out though another is dragged as it goes', (
    tester,
  ) async {
    const size = Size(412, 1400);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = size;
    container
        .read(appSettingProvider.notifier)
        .update(
          (state) => state.copyWith(
            dashboardWidgets: const [
              DashboardWidget.currentOutbound,
              DashboardWidget.networkSpeed,
              DashboardWidget.memoryInfo,
              DashboardWidget.profiles,
            ],
          ),
        );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          child: DashboardView(platform: SupportPlatform.Android),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Edit'));
    await settle(tester);
    final card = find.byType(MemoryInfo);
    final fall =
        tester.getRect(find.byType(ProfilesCard)).bottom -
        tester.getRect(card).bottom;

    await tester.tap(find.byTooltip('Remove Network speed'));
    await tester.pump();
    final gesture = await tester.startGesture(tester.getCenter(card));
    await tester.pump(const Duration(milliseconds: 110));
    await gesture.moveBy(Offset(0, fall));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(NetworkSpeedCard), findsOneWidget);
    await settle(tester);
    await gesture.up();
    await settle(tester);

    expect(container.read(appSettingProvider).dashboardWidgets, const [
      DashboardWidget.currentOutbound,
      DashboardWidget.profiles,
      DashboardWidget.memoryInfo,
    ]);
    expect(find.byType(NetworkSpeedCard), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });
}
