import 'package:clock/clock.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/run_host/run_ticker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('RunTicker ticks every second and stops cleanly on disable', (
    tester,
  ) async {
    int? runTime;
    final feeds = <TrafficFeed>[];
    final ticker = RunTicker(
      onFeedChanged: feeds.add,
      readRunTime: () => runTime,
      writeRunTime: (value) => runTime = value,
    );

    ticker.follow(clock.now(), visible: true);
    expect(feeds, [TrafficFeed.everySecond]);
    expect(runTime, 0);

    await tester.pump(const Duration(seconds: 1));
    expect(runTime, 1000);

    await tester.pump(const Duration(seconds: 1));
    expect(runTime, 2000);

    ticker.follow(null, visible: true);
    expect(runTime, isNull);
    expect(feeds.last, TrafficFeed.off);

    await tester.pump(const Duration(seconds: 3));
    expect(runTime, isNull);
  });

  testWidgets(
    'tickWithTraffic debounces beats within 500ms and resumes self-tick after 1500ms',
    (tester) async {
      int? runTime;
      final ticker = RunTicker(
        onFeedChanged: (_) {},
        readRunTime: () => runTime,
        writeRunTime: (value) => runTime = value,
      );

      ticker.follow(clock.now(), visible: true);
      expect(runTime, 0);

      await tester.pump(const Duration(milliseconds: 300));
      ticker.tickWithTraffic();
      expect(runTime, 0);

      await tester.pump(const Duration(milliseconds: 700));
      ticker.tickWithTraffic();
      expect(runTime, 1000);

      await tester.pump(const Duration(milliseconds: 1400));
      expect(runTime, 1000);

      await tester.pump(const Duration(milliseconds: 100));
      expect(runTime, 2000);

      await tester.pump(const Duration(seconds: 1));
      expect(runTime, 3000);

      ticker.stop();
    },
  );

  testWidgets('a run out of sight shows its time once and ticks again in '
      'sight', (tester) async {
    int? runTime;
    final feeds = <TrafficFeed>[];
    final ticker = RunTicker(
      onFeedChanged: feeds.add,
      readRunTime: () => runTime,
      writeRunTime: (value) => runTime = value,
    );

    ticker.follow(clock.now(), visible: false);
    expect(feeds, [TrafficFeed.off]);
    expect(runTime, 0);
    await tester.pump(const Duration(seconds: 3));
    expect(runTime, 0);

    ticker.sync(visible: true);
    expect(feeds.last, TrafficFeed.everySecond);
    expect(runTime, 3000);
    await tester.pump(const Duration(seconds: 1));
    expect(runTime, 4000);

    ticker.stop();
  });
}
