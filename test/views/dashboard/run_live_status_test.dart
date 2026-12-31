import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status.dart';
import 'package:fl_clash/views/dashboard/widgets/run_live_status.dart';
import 'package:fl_clash/views/dashboard/widgets/run_phase.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/core_mocks.dart';
import '../../helpers/test_app.dart';

class _CountedBook extends ConnectionBook {
  var counts = 0;
  var scans = 0;

  @override
  int get count {
    counts++;
    return super.count;
  }

  @override
  Iterable<TrackerInfo> get open {
    scans++;
    return super.open;
  }
}

void main() {
  testWidgets('the figures of the cards rest while the app is out of sight, '
      'and are read at once as it comes back', (tester) async {
    var memoryReads = 0;
    final mocks = coreMocks();
    when(() => mocks.api.stats(view: StatsView.summary)).thenAnswer((_) async {
      memoryReads++;
      return const CoreMemoryStats(rss: 4096);
    });
    final book = _CountedBook();
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        connectionBookProvider.overrideWithValue(book),
      ],
    );
    addTearDown(container.dispose);
    final scope = LiveStatusCardScope(
      ask: () {},
      neutral: const Color(0xFF808080),
      expansion: const AlwaysStoppedAnimation(0),
      listOpen: false,
      toggleList: () {},
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Consumer(
            builder: (context, ref, _) => Column(
              children: [
                for (final status in const <LiveStatus>[
                  CoreRunStatus(CorePhase.running),
                  TakeoverStatus(TakeoverKind.tun, TakeoverPhase.on),
                ])
                  SizedBox(
                    width: 300,
                    height: 200,
                    child: status.cardOf(context, ref, scope).hero,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    ({int counts, int scans, int memory}) reads() =>
        (counts: book.counts, scans: book.scans, memory: memoryReads);
    final first = reads();
    expect(first.counts, greaterThan(0));
    expect(first.scans, greaterThan(0));
    expect(first.memory, 1);

    for (var second = 0; second < 2; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(reads(), (
      counts: first.counts + 2,
      scans: first.scans + 2,
      memory: 2,
    ));

    final visible = container.read(appVisibleProvider.notifier);
    visible.shown = false;
    final hidden = reads();
    for (var second = 0; second < 10; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(reads(), hidden);

    visible.shown = true;
    await tester.pump();
    expect(reads(), (
      counts: hidden.counts + 1,
      scans: hidden.scans + 1,
      memory: hidden.memory + 1,
    ));
    await tester.pump(const Duration(seconds: 1));
    expect(book.counts, hidden.counts + 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
