import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/core/backend.dart';
import 'package:fl_clash/core/service_probe.dart' show routedOutbound;
import 'package:fl_clash/core/tunnel/host.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/run_host/tunnel_run.dart';
import 'package:fl_clash/host/probes.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/widgets/current_outbound.dart';
import 'package:fl_clash/views/dashboard/widgets/current_outbound_toggle.dart';
import 'package:fl_clash/views/dashboard/widgets/run_phase.dart';
import 'package:fl_clash/views/dashboard/widgets/run_status.dart';
import 'package:fl_clash/views/dashboard/widgets/status_card.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_core_here.dart';
import '../../helpers/fake_tunnel.dart';
import '../../helpers/host.dart';
import '../../helpers/host_scaffold.dart';
import '../../helpers/shown_run.dart';
import '../../helpers/test_app.dart';
import '../../helpers/test_profiles.dart';

class _WatchedIps extends OutboundIpProbe {
  final watched = <String>[];

  @override
  Map<String, ExitEntry> build() => const {};

  @override
  void watch(String target) => watched.add(target);

  @override
  void unwatch(String target) {}
}

class _RecordingSetupAction extends SetupAction {
  final requests = <bool>[];

  @override
  Future<void> setRunning(bool running) async => requests.add(running);
}

class _TunnelSetupAction extends SetupAction {
  _TunnelSetupAction(this.system);

  final FakeTunnelHost system;
  late final run = TunnelRun(ref, system, FakeCoreHere(), onLost: (_) {});

  @override
  Future<void> setRunning(bool running) => run.setRunning(running);
}

Future<void> _pumpCard(WidgetTester tester, ProviderContainer container) async {
  globalState.container = container;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const TestApp(
        child: HostScaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 380,
              child: DashboardDensityScope(
                density: DashboardDensity.mobile,
                scale: 1,
                child: StatusCard(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  for (final (name, pending, since, core, running, starting, phase) in [
    (
      'a start asked',
      true,
      null,
      CoreStatus.disconnected,
      true,
      true,
      CorePhase.starting,
    ),
    (
      'a stop asked',
      false,
      1,
      CoreStatus.connected,
      false,
      false,
      CorePhase.idle,
    ),
    (
      'a restart',
      true,
      1,
      CoreStatus.disconnected,
      true,
      false,
      CorePhase.starting,
    ),
    (
      'nothing asked',
      null,
      1,
      CoreStatus.connected,
      true,
      false,
      CorePhase.running,
    ),
  ]) {
    testWidgets('$name moves the button and the phase', (tester) async {
      _WatchedIps? ips;
      late _RecordingSetupAction action;
      final container = ProviderContainer(
        overrides: [
          coreHostingProvider.overrideWithValue(
            TunnelHosting(FakeTunnelHost()),
          ),
          initProvider.overrideWithBuild((_, _) => true),
          profilesProvider.overrideWith(() => TestProfiles(const [])),
          outboundIpProbeProvider.overrideWith(() => ips = _WatchedIps()),
          setupActionProvider.overrideWith(
            () => action = _RecordingSetupAction(),
          ),
          runStateProvider.overrideWithBuild(
            (_, _) => runWith({
              'running': since != null,
              'pending_run': pending,
              'resumed': pending == false,
            }),
          ),
          runTimeProvider.overrideWithBuild((_, _) => since),
          coreStatusProvider.overrideWithBuild((_, _) => core),
        ],
      );
      addTearDown(container.dispose);
      await _pumpCard(tester, container);

      final header = tester.widget<StatusCardHeader>(
        find.byType(StatusCardHeader),
      );
      expect((header.running, header.starting), (running, starting));
      expect(container.read(corePhaseProvider), phase);
      if (pending == false) {
        expect(find.byType(RunTimeStatusContent), findsOneWidget);
        expect(ips?.watched ?? const [], isEmpty);
      }
      await tester.tap(find.byType(BloomStartToggle));
      await tester.pump();
      expect(action.requests, [!running]);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('a tunnel that is down shows the exit address of the device', (
    tester,
  ) async {
    _WatchedIps? ips;
    final container = ProviderContainer(
      overrides: [
        coreHostingProvider.overrideWithValue(TunnelHosting(FakeTunnelHost())),
        initProvider.overrideWithBuild((_, _) => true),
        profilesProvider.overrideWith(() => TestProfiles(const [])),
        outboundIpProbeProvider.overrideWith(() => ips = _WatchedIps()),
      ],
    );
    addTearDown(container.dispose);
    await _pumpCard(tester, container);
    expect(find.byType(ExitStatusContent), findsOneWidget);
    expect(ips!.watched, [routedOutbound]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (name, opensHeld, canResume) in [
    ('before the app opens', true, true),
    ('while the app is open', false, true),
    ('in a network without a name', true, false),
  ]) {
    hostWidgets('a VPN the system holds down $name can be stopped', (
      tester,
    ) async {
      const held = TunnelDisconnected(held: true);
      final system = FakeTunnelHost(opensHeld ? held : connectedAt(1))
        ..systemJudges = true;
      Object? toldHeld;
      widgetStore.run.answers['run.observed'] = (params) {
        toldHeld = params['held'];
        return null;
      };
      final container = ProviderContainer(
        overrides: [
          coreHostingProvider.overrideWithValue(TunnelHosting(system)),
          initProvider.overrideWithBuild((_, _) => true),
          profilesProvider.overrideWith(() => TestProfiles(const [])),
          outboundIpProbeProvider.overrideWith(_WatchedIps.new),
          appSettingProvider.overrideWithBuild(
            (_, _) => const AppSettingProps(statusCardExitAddress: false),
          ),
          setupActionProvider.overrideWith(() => _TunnelSetupAction(system)),
        ],
      );
      addTearDown(container.dispose);
      await _pumpCard(tester, container);
      final action =
          container.read(setupActionProvider.notifier) as _TunnelSetupAction;
      await action.run.open();
      if (!opensHeld) {
        system
          ..end(const TunnelStopped(1))
          ..report(held);
      }
      for (var turn = 0; toldHeld != true && turn < 20; turn++) {
        await tester.pump();
      }
      expect(toldHeld, isTrue);
      widgetStore.run.show({
        'running': true,
        'suspended': true,
        'can_resume': canResume,
      });
      await tester.pumpAndSettle();

      final l = currentAppLocalizations;
      expect(find.text(l.notRunning), findsNothing);
      expect(find.text(l.suspended), findsOneWidget);

      await tester.tap(find.byType(BloomStartToggle));
      await tester.pumpAndSettle();
      expect(
        find.text(l.resumeHere),
        canResume ? findsOneWidget : findsNothing,
      );
      await tester.tap(find.text(l.stop));
      await tester.pumpAndSettle();
      expect(system.stops, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final (name, running, pending, isTimed) in [
    ('that runs has no time', true, null, false),
    ('being stopped has the time of none', true, false, true),
    ('being started has the time of none', false, true, true),
  ]) {
    testWidgets('a run without a start time $name', (tester) async {
      final container = ProviderContainer(
        overrides: [
          coreHostingProvider.overrideWithValue(
            TunnelHosting(FakeTunnelHost()),
          ),
          initProvider.overrideWithBuild((_, _) => true),
          profilesProvider.overrideWith(() => TestProfiles(const [])),
          appSettingProvider.overrideWithBuild(
            (_, _) => const AppSettingProps(statusCardExitAddress: false),
          ),
          runStateProvider.overrideWithBuild(
            (_, _) => runWith({'running': running, 'pending_run': pending}),
          ),
        ],
      );
      addTearDown(container.dispose);
      await _pumpCard(tester, container);

      expect(find.text('00:00:00'), isTimed ? findsOneWidget : findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
