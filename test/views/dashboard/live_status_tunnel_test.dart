import 'package:fl_clash/core/backend.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/dashboard/widgets/live_status.dart';
import 'package:fl_clash/views/dashboard/widgets/run_live_status.dart';
import 'package:fl_clash/views/dashboard/widgets/run_phase.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_tunnel.dart';
import '../../helpers/shown_run.dart';

void main() {
  for (final (hosting, up, core, lost, shown) in [
    (
      TunnelHosting(FakeTunnelHost()),
      null,
      CoreStatus.disconnected,
      null,
      const <CorePhase>[],
    ),
    (
      TunnelHosting(FakeTunnelHost()),
      null,
      CoreStatus.disconnected,
      'killed',
      const [CorePhase.stopped],
    ),
    (
      TunnelHosting(FakeTunnelHost()),
      connectedAt(2),
      CoreStatus.disconnected,
      'killed',
      const [CorePhase.starting],
    ),
    (
      TunnelHosting(FakeTunnelHost()),
      connectedAt(1),
      CoreStatus.disconnected,
      null,
      const [CorePhase.starting],
    ),
    (
      TunnelHosting(FakeTunnelHost()),
      connectedAt(1),
      CoreStatus.connected,
      null,
      const [CorePhase.running],
    ),
    (
      const ChildProcessHosting(),
      null,
      CoreStatus.disconnected,
      null,
      const [CorePhase.stopped],
    ),
  ]) {
    testWidgets(
      '$hosting with ${up == null ? 'no run' : 'a run'} and its '
      'Core ${core.name}${lost == null ? '' : ' after a loss'} shows $shown',
      (tester) async {
        final container = ProviderContainer(
          overrides: [coreHostingProvider.overrideWithValue(hosting)],
        );
        addTearDown(container.dispose);
        container.read(coreStatusProvider.notifier).value = core;
        container.showRunTime(up == null ? null : 1);
        container.read(tunnelUpProvider.notifier).value = up;
        container.read(coreStopReasonProvider.notifier).value = lost;
        late List<LiveStatus> statuses;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: Consumer(
              builder: (_, ref, _) {
                statuses = watchLiveStatuses(ref);
                return const SizedBox();
              },
            ),
          ),
        );
        expect([
          for (final status in statuses.whereType<CoreRunStatus>())
            status.phase,
        ], shown);
      },
    );
  }
}
