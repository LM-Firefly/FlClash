import 'dart:async';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/home.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

void main() {
  testWidgets('a tab switch moves the pages it brings on', (tester) async {
    tester.view.physicalSize = const Size(500, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer(
      overrides: [
        navigationItemsStateProvider.overrideWithValue(
          NavigationItemsState(
            value: [
              NavigationItem(
                glyph: AppGlyphs.dashboard,
                label: PageLabel.dashboard,
                builder: (_) => const Text('page:dashboard'),
              ),
              NavigationItem(
                glyph: AppGlyphs.tools,
                label: PageLabel.tools,
                builder: (_) => const Text('page:tools'),
              ),
            ],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(500, 800);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(includeNavigatorKey: false, child: HomePage()),
      ),
    );
    await tester.pump();
    bool moves(String page) => isRouteMoving(tester.element(find.text(page)));
    expect(moves('page:dashboard'), isFalse);

    container.read(currentPageLabelProvider.notifier).toPage(PageLabel.tools);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(moves('page:tools'), isTrue);

    await tester.pumpAndSettle();
    expect(moves('page:tools'), isFalse);
  });

  testWidgets('a page switched to while it refreshes keeps turning', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final refresh = Completer<void>();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final container = ProviderContainer(
      overrides: [
        navigationItemsStateProvider.overrideWithValue(
          NavigationItemsState(
            value: [
              NavigationItem(
                glyph: AppGlyphs.dashboard,
                label: PageLabel.dashboard,
                builder: (_) => RefreshScrollView(
                  controller: scroll,
                  padding: EdgeInsets.zero,
                  semanticChildCount: 1,
                  glyph: AppGlyphs.bolt,
                  onRefresh: () => refresh.future,
                  sliver: const SliverToBoxAdapter(
                    child: SizedBox(height: 100, child: Text('row')),
                  ),
                ),
              ),
              NavigationItem(
                glyph: AppGlyphs.tools,
                label: PageLabel.tools,
                builder: (_) => const Text('page:tools'),
              ),
            ],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(500, 800);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(includeNavigatorKey: false, child: HomePage()),
      ),
    );
    await tester.pump();
    bool still(Finder page) => tester
        .widget<SnapshotWidget>(
          find.ancestor(of: page, matching: find.byType(SnapshotWidget)).first,
        )
        .controller
        .allowSnapshotting;
    Future<void> settle() async {
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    Future<void> switchTo(PageLabel label) async {
      container.read(currentPageLabelProvider.notifier).toPage(label);
      for (var frame = 0; frame < 5; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    final row = find.text('row', skipOffstage: false);
    await tester.drag(find.text('row'), const Offset(0, 400));
    await settle();
    final held = tester.getTopLeft(row).dy;
    expect(held, greaterThan(0));

    await switchTo(PageLabel.tools);
    expect(still(row), isTrue);
    expect(still(find.text('page:tools')), isTrue);
    await settle();

    await switchTo(PageLabel.dashboard);
    expect(still(row), isFalse);
    refresh.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(still(row), isFalse);
    expect(tester.getTopLeft(row).dy, lessThan(held));
    await tester.pumpAndSettle();

    await switchTo(PageLabel.tools);
    await settle();
    await switchTo(PageLabel.dashboard);
    expect(still(row), isTrue);
    await tester.pumpAndSettle();
  });
}
