import 'dart:async';

import 'package:fl_clash/enum/enum.dart';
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
      final size = isMobile ? const Size(390, 900) : const Size(1400, 900);
      tester.view.physicalSize = size;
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
      container.read(viewSizeProvider.notifier).value = size;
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

    testWidgets('a pull while a profile is being added still updates all, '
        'shown in the gap while the bar shows the adding', (tester) async {
      await pump(tester, isMobile: true);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProfilesView)),
      );
      bool barLoading() =>
          tester.widget<LoadingBar>(find.byType(LoadingBar)).active;
      final gap = find.descendant(
        of: find.byType(PullRefresh),
        matching: find.byType(ActivityIndicator),
      );
      final adding = container.read(
        loadingProvider(LoadingTag.profiles).notifier,
      )..start();
      await tester.pump();
      expect(barLoading(), isTrue);

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(ProfileItem)),
      );
      for (var i = 0; i < 50; i++) {
        await gesture.moveBy(const Offset(0, 8));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(
        container.read(loadingProvider(LoadingTag.profilesRefresh)),
        isTrue,
      );
      expect(gap, findsOneWidget);
      expect(barLoading(), isTrue);

      unawaited(adding.stop());
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 1));
      expect(gap, findsNothing);
      expect(barLoading(), isFalse);
    });
  });
}
