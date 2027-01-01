import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status.dart';
import 'package:fl_clash/views/dashboard/widgets/memory_info.dart';
import 'package:fl_clash/views/dashboard/widgets/run_live_status.dart';
import 'package:fl_clash/views/dashboard/widgets/run_phase.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/test_app.dart';

ProviderContainer _connected(CoreMocks mocks) {
  final container = ProviderContainer(
    overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
  );
  addTearDown(container.dispose);
  container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
  return container;
}

Widget _app(ProviderContainer container, Widget child) =>
    UncontrolledProviderScope(
      container: container,
      child: TestApp(
        locale: const Locale('en'),
        homeBuilder: (child) => HostScaffold(body: child),
        child: child,
      ),
    );

Widget _card(ProviderContainer container, int Function() core) => _app(
  container,
  MediaQuery(
    data: const MediaQueryData(disableAnimations: true),
    child: SizedBox(
      width: 380,
      child: MemoryInfo(
        coreInProcess: false,
        memoryReader: () async => MemorySnapshot.resolve(
          rss: 200 << 20,
          core: CoreMemoryStats(rss: core()),
          coreInProcess: false,
        ),
      ),
    ),
  ),
);

Finder get _memoryGraph => find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter.runtimeType.toString() == '_MemoryTrend',
);

Finder _graphRange(String start) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.label == '$start – Now',
);

void main() {
  testWidgets('a Core the system gives no figure for leaves the total out', (
    tester,
  ) async {
    final container = _connected(coreMocks());
    var core = 0;
    await tester.pumpWidget(_card(container, () => core));
    await tester.pumpAndSettle();
    List<int> shares() => [
      for (final segment
          in tester.widget<ProportionBar>(find.byType(ProportionBar)).segments)
        segment.value,
    ];
    expect(find.text('200 MB', findRichText: true), findsOneWidget);
    expect(find.text('—', findRichText: true), findsNWidgets(2));
    expect(shares(), isEmpty);

    core = 56 << 20;
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('256 MB', findRichText: true), findsOneWidget);
    expect(find.text('56 MB', findRichText: true), findsOneWidget);
    expect(find.text('—', findRichText: true), findsNothing);
    expect(shares(), [200 << 20, 56 << 20]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the trend has no point for a Core without a figure', (
    tester,
  ) async {
    final container = _connected(coreMocks());
    container
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(memoryTrend: true));
    var core = 0;
    await tester.pumpWidget(_card(container, () => core));
    Future<void> next() async {
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
    }

    await tester.pump();
    await next();
    expect(find.text('—', findRichText: true), findsOneWidget);
    expect(tester.renderObject(_memoryGraph), isNot(paints..circle()));

    core = 56 << 20;
    await next();
    await next();
    expect(find.text('256 MB', findRichText: true), findsOneWidget);
    expect(tester.renderObject(_memoryGraph), paints..circle());
    expect(_graphRange('1s ago'), findsOneWidget);

    core = 0;
    await next();
    expect(find.text('—', findRichText: true), findsOneWidget);
    expect(tester.renderObject(_memoryGraph), paints..circle());
    expect(_graphRange('1s ago'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a release measures nothing once the Core has no figure', (
    tester,
  ) async {
    final mocks = coreMocks();
    var core = 56 << 20;
    when(() => mocks.api.releaseMemory()).thenAnswer((_) async => core = 0);
    final container = _connected(mocks);
    await tester.pumpWidget(_card(container, () => core));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MemoryInfo));
    await tester.pumpAndSettle();
    Finder inSheet(String text) => find.descendant(
      of: find.byType(MemoryDetailSheet),
      matching: find.text(text),
    );
    expect(inSheet('256'), findsOneWidget);

    await tester.tap(find.byTooltip('Release memory'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Memory release requested'), findsOneWidget);
    expect(inSheet('256'), findsNothing);
    expect(inSheet('—'), findsWidgets);
    final bar = tester.widget<ProportionBar>(
      find.descendant(
        of: find.byType(MemoryDetailSheet),
        matching: find.byType(ProportionBar),
      ),
    );
    expect(bar.segments, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  });

  for (final (rss, body) in [
    (0, 'The app is connected to the core'),
    (56 << 20, 'Using 56 MB of memory'),
  ]) {
    testWidgets('a running core that reads $rss bytes says "$body"', (
      tester,
    ) async {
      final mocks = coreMocks();
      when(
        () => mocks.api.stats(view: StatsView.summary),
      ).thenAnswer((_) async => CoreMemoryStats(rss: rss));
      await tester.pumpWidget(
        _app(
          _connected(mocks),
          Consumer(
            builder: (context, ref, _) => Text(
              const CoreRunStatus(CorePhase.running)
                  .cardOf(
                    context,
                    ref,
                    LiveStatusCardScope(
                      ask: () {},
                      neutral: const Color(0xFF808080),
                      expansion: kAlwaysDismissedAnimation,
                      listOpen: false,
                      toggleList: () {},
                    ),
                  )
                  .body,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text(body), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    });
  }
}
