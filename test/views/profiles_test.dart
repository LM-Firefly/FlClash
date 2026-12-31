import 'dart:async';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/home.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/profiles.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart'
    show CustomSemanticsAction, SemanticsAction;
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/host.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

/// Holds the update of every subscription the page asks the host for.
class _PendingUpdate {
  final pending = Completer<void>();
  var started = 0;

  _PendingUpdate() {
    widgetStore.run.answers['resources.update_profiles'] = (_) async {
      started++;
      await pending.future;
      return const [];
    };
  }
}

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
      type: ProfileType.url,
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

    int Function() countClicks(WidgetTester tester) {
      final messenger = tester.binding.defaultBinaryMessenger;
      var clicks = 0;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate' &&
            call.arguments == 'HapticFeedbackType.selectionClick') {
          clicks++;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      return () => clicks;
    }

    hostWidgets('screen reader update confirms once and ignores a busy retry', (
      tester,
    ) async {
      final update = _PendingUpdate();
      await pump(tester, isMobile: true);
      final clicks = countClicks(tester);

      Future<void> ask() async {
        final node = tester.getSemantics(find.byType(RefreshScrollView));
        final id = node.getSemanticsData().customSemanticsActionIds!.single;
        expect(CustomSemanticsAction.getAction(id)?.label, 'Update');
        tester.semantics.performAction(
          find.semantics.byPredicate((other) => other.id == node.id),
          SemanticsAction.customAction,
          args: id,
        );
        await tester.pump();
      }

      await ask();
      expect(update.started, 1);
      expect(clicks(), 1);
      await ask();
      expect(update.started, 1);
      expect(clicks(), 1);
      update.pending.complete();
      await tester.pumpAndSettle();
    });

    Finder tip(String message) => find.byTooltip(message);

    for (final (timing, submitted, settled) in [
      ('before rebound cancels the pull', false, false),
      ('after two frames keeps the started update', true, false),
      ('after settling keeps the started update', true, true),
    ]) {
      hostWidgets(
        'leaving $timing and restores the list before the return snapshot',
        (tester) async {
          final update = _PendingUpdate();
          final container = ProviderContainer(
            overrides: [
              testViewSize(tester, const Size(390, 800)),
              profilesProvider.overrideWith(() => TestProfiles([profile])),
              navigationItemsStateProvider.overrideWithValue(
                NavigationItemsState(
                  value: [
                    NavigationItem(
                      glyph: AppGlyphs.dashboard,
                      label: PageLabel.dashboard,
                      builder: (_) => const ProfilesView(),
                    ),
                    NavigationItem(
                      glyph: AppGlyphs.tools,
                      label: PageLabel.tools,
                      builder: (_) => const Text('other page'),
                    ),
                  ],
                ),
              ),
            ],
          );
          addTearDown(container.dispose);
          globalState.container = container;
          container
              .read(appSettingProvider.notifier)
              .update((s) => s.copyWith(tabAnimation: TabAnimation.fade));
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const TestApp(
                includeNavigatorKey: false,
                child: HomePage(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final grid = find.byType(RefreshScrollView);
          final position = tester
              .widget<RefreshScrollView>(grid)
              .controller
              .position;
          final rest = tester.getTopLeft(find.byType(ProfileItem)).dy;
          final gesture = await tester.startGesture(
            tester.getCenter(find.byType(ProfileItem)),
          );
          for (var i = 0; i < 42; i++) {
            await gesture.moveBy(const Offset(0, 8));
            await tester.pump(const Duration(milliseconds: 16));
          }
          await gesture.up();
          if (submitted) {
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 16));
            expect(update.started, 1);
          }
          if (settled) {
            for (var i = 0; i < 60; i++) {
              await tester.pump(const Duration(milliseconds: 16));
            }
            expect(
              tester.getTopLeft(find.byType(ProfileItem)).dy,
              greaterThan(rest),
            );
          }
          final pages = container.read(currentPageLabelProvider.notifier);
          pages.toPage(PageLabel.tools);
          await tester.pumpAndSettle();
          expect(find.text('other page'), findsOneWidget);
          expect(update.started, submitted ? 1 : 0);
          expect(position.pixels, position.minScrollExtent, reason: 'leaving');
          update.pending.complete();
          await tester.pump();
          await tester.pump(const Duration(seconds: 2));
          pages.toPage(PageLabel.dashboard);
          await tester.pump();
          expect(
            position.pixels,
            position.minScrollExtent,
            reason: 'first frame',
          );
          await tester.pump(const Duration(milliseconds: 50));
          final snapshot = tester.widget<SnapshotWidget>(
            find
                .ancestor(of: grid, matching: find.byType(SnapshotWidget))
                .first,
          );
          expect(snapshot.controller.allowSnapshotting, isTrue);
          expect(position.pixels, position.minScrollExtent);
          expect(tester.getTopLeft(find.byType(ProfileItem)).dy, rest);
          await tester.pumpAndSettle();
          expect(tester.getTopLeft(find.byType(ProfileItem)).dy, rest);
          expect(update.started, submitted ? 1 : 0);
          expect(tester.takeException(), isNull);
        },
      );
    }
    hostWidgets('a phone updates by a pull, not a button', (tester) async {
      await pump(tester, isMobile: true);

      expect(tip('Update'), findsNothing);
      expect(tip('Sort profiles'), findsOneWidget);
      expect(tip('Profile resources'), findsOneWidget);
      expect(tip('Add profile'), findsOneWidget);
      expect(find.byType(SliverRefresh, skipOffstage: false), findsOneWidget);
    });

    hostWidgets('a desktop reports subscription refresh in the bar', (
      tester,
    ) async {
      await pump(tester, isMobile: false);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProfilesView)),
      );
      final refresh = container.read(
        loadingProvider(LoadingTag.profilesRefresh).notifier,
      )..start();
      await tester.pump();
      expect(tester.widget<LoadingBar>(find.byType(LoadingBar)).active, isTrue);
      unawaited(refresh.stop());
      await tester.pumpAndSettle();
      expect(
        tester.widget<LoadingBar>(find.byType(LoadingBar)).active,
        isFalse,
      );
    });

    hostWidgets('a wide bar keeps all four profile actions', (tester) async {
      await pump(tester, isMobile: false);

      expect(find.byType(SliverRefresh, skipOffstage: false), findsNothing);
      expect(tip('Update'), findsOneWidget);
      expect(tip('Profile resources'), findsOneWidget);
      expect(tip('Sort profiles'), findsOneWidget);
      expect(tip('Add profile'), findsOneWidget);
      expect(tip('More'), findsNothing);
    });

    hostWidgets('the resources button opens the resources page', (
      tester,
    ) async {
      await pump(tester, isMobile: true);

      await tester.tap(tip('Profile resources'));
      await tester.pumpAndSettle();

      expect(find.text('Basic'), findsOneWidget);
      expect(find.text('Added rules'), findsOneWidget);
    });

    hostWidgets(
      'a phone shows a pull in the list and reserves the bar for adding',
      (tester) async {
        final update = _PendingUpdate();
        await pump(tester, isMobile: true);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ProfilesView)),
        );
        bool barLoading() =>
            tester.widget<LoadingBar>(find.byType(LoadingBar)).active;
        final gap = find.descendant(
          of: find.byType(SliverRefresh),
          matching: find.byType(ActivityIndicator),
        );
        final clicks = countClicks(tester);
        final gesture = await tester.startGesture(
          tester.getCenter(find.byType(ProfileItem)),
        );
        for (var i = 0; i < 50; i++) {
          await gesture.moveBy(const Offset(0, 8));
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(gap, findsOneWidget);
        final node = tester.getSemantics(gap);
        expect(node, isSemantics(label: 'Update', isLiveRegion: false));
        expect(clicks(), 1);
        await gesture.moveBy(const Offset(0, -200));
        await tester.pump();
        await gesture.moveBy(const Offset(0, 200));
        await tester.pump();
        await gesture.up();
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }

        expect(
          container.read(loadingProvider(LoadingTag.profilesRefresh)),
          isTrue,
        );
        expect(update.started, 1);
        expect(clicks(), 1);
        expect(gap, findsOneWidget);
        expect(tester.getSemantics(gap).id, node.id);
        expect(
          node,
          isSemantics(label: 'Updating profiles', isLiveRegion: true),
        );
        expect(barLoading(), isFalse);
        final adding = container.read(
          loadingProvider(LoadingTag.profiles).notifier,
        )..start();
        await tester.pump();
        expect(barLoading(), isTrue);

        update.pending.complete();
        unawaited(adding.stop());
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 1));
        expect(gap, findsNothing);
        expect(find.bySemanticsLabel('Updating profiles'), findsNothing);
        expect(barLoading(), isFalse);
      },
    );
  });
}
