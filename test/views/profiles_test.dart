import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/profiles.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

void main() {
  testWidgets(
    'ProfileItem defers context menu creation to menuBuilder until opened',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      globalState.container = container;

      const profile = Profile(
        id: 1,
        label: 'Main',
        url: 'https://example.com/sub.yaml',
        autoUpdateDuration: Duration.zero,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            child: HostScaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  height: 100,
                  child: ProfileItem(
                    profile: profile,
                    groupValue: 1,
                    onChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final region = tester.widget<ContextMenuRegion>(
        find.byType(ContextMenuRegion),
      );
      expect(region.menuItems, isNull);
      expect(region.menuBuilder, isNotNull);

      final center = tester.getCenter(find.byType(ProfileItem));
      final gesture = await tester.startGesture(
        center,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    },
  );

  group('bar', () {
    const profile = Profile(
      id: 1,
      label: 'Main',
      url: 'https://example.com/sub.yaml',
      autoUpdateDuration: Duration.zero,
    );

    Future<void> pump(WidgetTester tester, {required bool isMobile}) async {
      tester.view.physicalSize = isMobile
          ? const Size(390, 900)
          : const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(() => TestProfiles([profile])),
        ],
      );
      addTearDown(container.dispose);
      globalState.container = container;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(child: ProfilesView()),
        ),
      );
      await tester.pump();
    }

    Finder tip(String message) => find.byTooltip(message);

    testWidgets('a phone updates by a pull, not a button', (tester) async {
      await pump(tester, isMobile: true);

      expect(tip('Update'), findsNothing);
      expect(tip('Sort profiles'), findsOneWidget);
      expect(tip('Profile resources'), findsOneWidget);
      expect(tip('Add profile'), findsOneWidget);
      expect(
        tester.widget<PullRefresh>(find.byType(PullRefresh)).enabled,
        true,
      );
    });

    testWidgets('a desktop keeps its update button, the rest folds', (
      tester,
    ) async {
      await pump(tester, isMobile: false);

      expect(
        tester.widget<PullRefresh>(find.byType(PullRefresh)).enabled,
        false,
      );
      expect(tip('Update'), findsOneWidget);
      expect(tip('Profile resources'), findsNothing);
      await tester.tap(tip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Profile resources'), findsOneWidget);
    });

    testWidgets('the resources button opens the resources page', (
      tester,
    ) async {
      await pump(tester, isMobile: true);

      await tester.tap(tip('Profile resources'));
      await tester.pumpAndSettle();

      expect(find.text('Basic'), findsOneWidget);
      expect(find.text('Added rules'), findsOneWidget);
    });
  });
}
