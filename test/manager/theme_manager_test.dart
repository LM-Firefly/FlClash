import 'dart:math' as math;

import 'package:fl_clash/manager/theme_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

void main() {
  testWidgets('a theme setting the theme does not read keeps the same theme', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final themes = <ThemeData>[];
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (_, ref, _) {
            ref.watch(themeSettingProvider);
            themes.add(watchAppTheme(ref, Brightness.dark));
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    void update(ThemeProps Function(ThemeProps props) change) {
      final notifier = container.read(themeSettingProvider.notifier);
      notifier.value = change(notifier.value);
    }

    update((props) => props.copyWith(sidebarBlur: !props.sidebarBlur));
    await tester.pump();
    update((props) => props.copyWith(pureBlack: !props.pureBlack));
    await tester.pump();

    expect(themes, hasLength(3));
    expect(themes[1], same(themes[0]));
    expect(themes[2], isNot(same(themes[1])));
  });

  for (final ohos in [true, false]) {
    testWidgets(
      ohos
          ? 'nothing offers to paste on HarmonyOS'
          : 'the app offers to paste elsewhere',
      (tester) async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        late bool canPaste;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: WidgetsApp(
              color: const Color(0xFF000000),
              builder: (context, _) => wrapAppScopes(
                context,
                ThemeManager(
                  isOhos: ohos,
                  child: Builder(
                    builder: (context) {
                      canPaste = PasteScope.canPasteOf(context);
                      return const SizedBox.shrink();
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        expect(canPaste, !ohos);
      },
    );

    testWidgets(
      ohos
          ? 'the keyboard inset moves to where HarmonyOS says it ends up'
          : 'the keyboard inset is where the system says',
      (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..viewPadding = const FakeViewPadding(bottom: 30)
          ..padding = const FakeViewPadding(bottom: 30);
        addTearDown(tester.view.reset);
        final container = ProviderContainer();
        addTearDown(container.dispose);
        late double keyboard;
        late double padding;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: WidgetsApp(
              color: const Color(0xFF000000),
              builder: (context, _) => wrapAppScopes(
                context,
                ThemeManager(
                  isOhos: ohos,
                  child: Builder(
                    builder: (context) {
                      keyboard = MediaQuery.viewInsetsOf(context).bottom;
                      padding = MediaQuery.paddingOf(context).bottom;
                      return const SizedBox.shrink();
                    },
                  ),
                ),
              ),
            ),
          ),
        );

        Future<void> report(double inset) async {
          tester.view
            ..viewInsets = FakeViewPadding(bottom: inset)
            ..padding = FakeViewPadding(bottom: inset > 0 ? 0 : 30);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
        }

        await report(300);
        final rising = keyboard;
        expect(rising, ohos ? inExclusiveRange(0, 300) : 300);
        expect(padding, ohos ? math.max(0, 30 - rising) : 0);

        await report(0);
        expect(keyboard, ohos ? inExclusiveRange(0, rising) : 0);

        await tester.pumpAndSettle();
        expect(keyboard, 0);
        expect(padding, 30);
      },
    );
  }

  testWidgets(
    'a list follows the finger past 10 dp on iOS alone, and at once in every '
    'mobile view',
    (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(400, 800);
      addTearDown(tester.view.reset);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final controller = ScrollController(initialScrollOffset: 500);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: WidgetsApp(
            color: const Color(0xFF000000),
            builder: (context, _) => wrapAppScopes(
              context,
              ThemeManager(
                isOhos: false,
                child: ScrollConfiguration(
                  behavior: const BaseScrollBehavior(),
                  child: ListView.builder(
                    controller: controller,
                    itemExtent: 60,
                    itemBuilder: (_, index) => GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {},
                      child: Text('$index'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final ios = defaultTargetPlatform == TargetPlatform.iOS;

      final finger = await tester.startGesture(const Offset(200, 400));
      await finger.moveBy(const Offset(0, -11));
      await finger.moveBy(const Offset(0, -1));
      expect(controller.offset, ios ? 501 : 500);

      await finger.moveBy(const Offset(0, -7));
      final started = controller.offset;
      expect(started, ios ? 508 : 500);
      await finger.moveBy(const Offset(0, -1));
      expect(controller.offset, started + 1);
      await finger.up();
      await tester.pumpAndSettle();
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
}
