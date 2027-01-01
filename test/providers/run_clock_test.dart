import 'package:clock/clock.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/shown_run.dart';

class _RecordingCommonAction extends CommonAction {
  var feed = TrafficFeed.off;

  @override
  void setTrafficFeed(TrafficFeed feed) => this.feed = feed;
}

void main() {
  /// Built on the fake clock of its test, whose time it reads.
  ProviderContainer build() {
    final container = ProviderContainer(
      overrides: [
        runStateProvider.overrideWith(ShownRun.new),
        commonActionProvider.overrideWith(_RecordingCommonAction.new),
      ],
    );
    addTearDown(container.dispose);
    container.read(runClockProvider);
    return container;
  }

  void start(ProviderContainer container) => container.shownRun.showCore(
    CoreStatus.connected,
    {'running': true, 'started_at': clock.now().millisecondsSinceEpoch},
  );

  TrafficFeed feedOf(ProviderContainer container) =>
      (container.read(commonActionProvider.notifier) as _RecordingCommonAction)
          .feed;

  int? timeOf(ProviderContainer container) => container.read(runTimeProvider);

  void sample(
    ProviderContainer container, [
    Traffic traffic = const Traffic(),
  ]) => container.read(trafficsProvider.notifier).addTraffic(traffic);

  void setVisible(ProviderContainer container, bool visible) =>
      container.read(appVisibleProvider.notifier).shown = visible;

  void light(ProviderContainer container, bool lit) =>
      container.read(screensSeenProvider.notifier).value = lit;

  testWidgets('feeds traffic only while the app is visible', (tester) async {
    final container = build();
    start(container);
    expect(feedOf(container), TrafficFeed.everySecond);
    await tester.pump(const Duration(seconds: 2));
    expect(timeOf(container), 2000);

    setVisible(container, false);
    expect(feedOf(container), TrafficFeed.off);
    await tester.pump(const Duration(seconds: 5));
    expect(timeOf(container), 2000);
    expect(container.read(isStartProvider), isTrue);

    setVisible(container, true);
    await tester.pump(const Duration(seconds: 1));
    expect(feedOf(container), TrafficFeed.everySecond);
    expect(timeOf(container), 8000);

    container.shownRun.showCore(CoreStatus.connected);
    expect(feedOf(container), TrafficFeed.off);
    expect(timeOf(container), isNull);
  });

  testWidgets('starts from when the host says the run began', (tester) async {
    final container = build();
    final now = clock.now();
    container.shownRun.showCore(CoreStatus.connected, {
      'running': true,
      'started_at': now
          .subtract(const Duration(hours: 1))
          .millisecondsSinceEpoch,
    });

    expect(timeOf(container), const Duration(hours: 1).inMilliseconds);
  });

  testWidgets('a run from before the clock was built is followed', (
    tester,
  ) async {
    final container = build();
    container.invalidate(runClockProvider);
    start(container);
    container.read(runClockProvider.notifier).follow();

    expect(timeOf(container), 0);
    expect(feedOf(container), TrafficFeed.everySecond);
  });

  testWidgets('moves with each sample, and on its own once they stop', (
    tester,
  ) async {
    final container = build();
    start(container);
    await tester.pump(const Duration(milliseconds: 2600));
    expect(timeOf(container), 2000);

    sample(container);
    expect(timeOf(container), 3000);
    await tester.pump(const Duration(milliseconds: 1400));
    expect(timeOf(container), 3000);
    await tester.pump(const Duration(milliseconds: 200));
    expect(timeOf(container), 4000);
    await tester.pump(const Duration(seconds: 1));
    expect(timeOf(container), 5000);
  });

  testWidgets('moves a second for each sample, however late it lands', (
    tester,
  ) async {
    final container = build();
    start(container);
    final shown = <int?>[];
    for (final gap in const [600, 800, 1200, 800, 1200, 100]) {
      await tester.pump(Duration(milliseconds: gap));
      sample(container);
      shown.add(timeOf(container));
    }

    expect(shown, [1000, 2000, 3000, 4000, 5000, 5000]);
  });

  testWidgets('a lost Core stops it for good', (tester) async {
    final container = build();
    start(container);
    await tester.pump(const Duration(seconds: 2));
    container.shownRun.showCore(CoreStatus.disconnected);
    await tester.pump(const Duration(seconds: 3));

    expect(timeOf(container), isNull);
    expect(feedOf(container), TrafficFeed.off);
    expect(container.read(isStartProvider), isFalse);
  });

  testWidgets('a start while hidden waits for the app to be shown', (
    tester,
  ) async {
    final container = build();
    setVisible(container, false);
    start(container);
    await tester.pump(const Duration(seconds: 3));
    expect(timeOf(container), isNotNull);
    expect(feedOf(container), TrafficFeed.off);

    setVisible(container, true);
    expect(feedOf(container), TrafficFeed.everySecond);
  });

  testWidgets('dark screens stop the feed, keeping the last sample', (
    tester,
  ) async {
    final container = build();
    start(container);
    expect(feedOf(container), TrafficFeed.everySecond);
    const last = Traffic(up: 2048, down: 4096);
    sample(container, last);

    light(container, false);
    expect(feedOf(container), TrafficFeed.off);
    await tester.pump(const Duration(seconds: 3));
    expect(container.read(trafficsProvider).list.last, last);
    light(container, true);
    expect(
      feedOf(container),
      TrafficFeed.everySecond,
      reason: 'back at once, no debounce',
    );

    light(container, false);
    setVisible(container, false);
    light(container, true);
    expect(feedOf(container), TrafficFeed.off);
    setVisible(container, true);
    expect(feedOf(container), TrafficFeed.everySecond);
  });

  group('the traffic shown', () {
    const traffic = Traffic(up: 10, down: 20);

    void seed(ProviderContainer container) {
      container.read(totalTrafficProvider.notifier).value = traffic;
      sample(container, traffic);
    }

    testWidgets('is cleared as the run ends', (tester) async {
      final container = build();
      start(container);
      seed(container);
      container.shownRun.showCore(CoreStatus.connected);

      expect(container.read(totalTrafficProvider), const Traffic());
      expect(container.read(trafficsProvider).list, isEmpty);
    });

    testWidgets('is cleared for another run, not for the same', (tester) async {
      final container = build();
      start(container);
      seed(container);
      start(container);
      expect(container.read(totalTrafficProvider), traffic);

      await tester.pump(const Duration(seconds: 1));
      start(container);
      expect(container.read(totalTrafficProvider), const Traffic());
      expect(container.read(trafficsProvider).list, isEmpty);
    });
  });
}
