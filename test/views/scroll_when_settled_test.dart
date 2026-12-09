import 'package:fl_clash/views/proxies/common.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ScrollController controller;
  late ValueNotifier<double> height;

  Future<void> pumpScrollView(WidgetTester tester) async {
    controller = ScrollController();
    height = ValueNotifier(1000);
    addTearDown(controller.dispose);
    addTearDown(height.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ValueListenableBuilder(
          valueListenable: height,
          builder: (_, value, _) => SingleChildScrollView(
            controller: controller,
            child: SizedBox(height: value, width: 100),
          ),
        ),
      ),
    );
  }

  testWidgets('scrolls once the extent holds still, not while it grows', (
    tester,
  ) async {
    await pumpScrollView(tester);
    final extents = <double>[];
    var done = 0;

    scrollWhenSettled(
      controllerOf: () => controller,
      scroll: () => extents.add(controller.position.maxScrollExtent),
      done: () => done++,
    );
    await tester.pump();
    height.value = 2000;
    await tester.pump();

    expect(extents, isEmpty);
    expect(done, 0);

    await tester.pump();

    expect(extents, [2000 - controller.position.viewportDimension]);
    expect(done, 1);
  });

  testWidgets('gives up without scrolling when the view is gone', (
    tester,
  ) async {
    await pumpScrollView(tester);
    var scrolled = false;
    var done = 0;

    scrollWhenSettled(
      controllerOf: () => null,
      scroll: () => scrolled = true,
      done: () => done++,
    );
    await tester.pump();

    expect(scrolled, isFalse);
    expect(done, 1);
  });

  testWidgets('waits for a controller that has no position yet', (
    tester,
  ) async {
    controller = ScrollController();
    addTearDown(controller.dispose);
    var scrolled = 0;

    scrollWhenSettled(
      controllerOf: () => controller,
      scroll: () => scrolled++,
      done: () {},
    );
    await tester.pump();
    await tester.pump();
    expect(scrolled, 0);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SingleChildScrollView(
          controller: controller,
          child: const SizedBox(height: 1000, width: 100),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(scrolled, 1);
  });
}
