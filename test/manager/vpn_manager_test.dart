import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/backend.dart';
import 'package:fl_clash/manager/vpn_manager.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/run.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/banner.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/fake_tunnel.dart';
import '../helpers/shown_run.dart';
import '../helpers/test_app.dart';
import '../helpers/vpn_options.dart';

class _RestartRecordingSetupAction extends SetupAction {
  int restarts = 0;
  final restarted = <int>[];

  @override
  Future<void> restartTunnel(TunnelRestartTarget target) async =>
      restarted.add(target.epoch);

  @override
  Future<void> restartVpn() async => restarts++;
}

class _RefusableOptions extends VpnOptionsOfSettings {
  void take(VpnTunnel tunnel, {bool allowBypass = false}) =>
      state = state!.copyWith(tunnel: tunnel, allowBypass: allowBypass);
}

void main() {
  late ProviderContainer container;
  late _RestartRecordingSetupAction setupAction;

  late CoreHosting hosting;

  setUp(() {
    hosting = const ChildProcessHosting();
    setupAction = _RestartRecordingSetupAction();
    container = ProviderContainer(
      overrides: [
        setupActionProvider.overrideWith(() => setupAction),
        coreHostingProvider.overrideWith((_) => hosting),
        vpnOptionsStateProvider.overrideWith(_RefusableOptions.new),
        runStateProvider.overrideWith(ShownRun.new),
      ],
    );
    globalState.container = container;
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
  });

  tearDown(() => container.dispose());

  Future<void> pumpVpnManager(WidgetTester tester) async {
    container.listen(vpnOptionsStateProvider, (_, _) {});
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: HostApp(
          navigatorKey: globalState.navigatorKey,
          builder: (_, child) {
            return BannerHost(
              stacked: false,
              topInset: 0,
              child: VpnManager(child: child!),
            );
          },
          home: const SizedBox(),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
  }

  Future<void> outlastTip(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 7));
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> drainTimers(WidgetTester tester) async {
    await outlastTip(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  }

  void showRun({required bool isStale}) => container.shownRun.show({
    'running': true,
    'ready': true,
    'stale': isStale,
  });

  void updateVpn(VpnProps Function(VpnProps state) update) {
    container.read(vpnSettingProvider.notifier).update(update);
  }

  Finder tip() => find.text(currentAppLocalizations.vpnConfigChangeDetected);

  testWidgets('each change of what the VPN runs with asks for a restart', (
    tester,
  ) async {
    await pumpVpnManager(tester);
    showRun(isStale: false);
    await settle(tester);
    expect(tip(), findsNothing);

    showRun(isStale: true);
    await settle(tester);
    expect(tip(), findsOneWidget);
    await outlastTip(tester);
    expect(tip(), findsNothing);

    updateVpn((state) => state.copyWith(ipv6: !state.ipv6));
    await settle(tester);
    expect(tip(), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(tip());
    await tester.pump();
    expect(setupAction.restarts, 1);
    await drainTimers(tester);
  });

  testWidgets('an app opened on a VPN that is out of date offers the restart', (
    tester,
  ) async {
    showRun(isStale: true);
    await pumpVpnManager(tester);
    await settle(tester);
    expect(tip(), findsOneWidget);
    await drainTimers(tester);
  });

  testWidgets('a network the extension does not run asks for a restart', (
    tester,
  ) async {
    hosting = TunnelHosting(FakeTunnelHost());
    container.invalidate(coreHostingProvider);
    await pumpVpnManager(tester);
    updateVpn((state) => state.copyWith(ipv6: !state.ipv6));
    await settle(tester);
    expect(tip(), findsNothing);

    final standing = (await container.read(tunnelStandingProvider.future))!;
    container.read(tunnelUpProvider.notifier).value = connectedAt(
      3,
      network: standing.revision!,
    );
    await settle(tester);
    expect(tip(), findsNothing);

    updateVpn((state) => state.copyWith(ipv6: !state.ipv6));
    await settle(tester);
    expect(tip(), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(tip());
    await tester.pump();
    expect(setupAction.restarted, [3]);
    await drainTimers(tester);
  });

  testWidgets('settings a VPN that is up cannot take are told once', (
    tester,
  ) async {
    hosting = TunnelHosting(FakeTunnelHost());
    container.invalidate(coreHostingProvider);
    await pumpVpnManager(tester);
    final options =
        container.read(vpnOptionsStateProvider.notifier) as _RefusableOptions;
    final usable = container.read(vpnOptionsStateProvider)!.tunnel;
    const refused = VpnTunnel.addressRefused(address: 'x');
    final told = find.text(currentAppLocalizations.tunnelAddressRefused('x'));

    options.take(refused);
    await settle(tester);
    expect(told, findsNothing, reason: 'the start will say it');

    final standing = (await container.read(tunnelStandingProvider.future))!;
    expect(standing.network, isNull);
    options.take(usable);
    final revision = (await container.read(
      tunnelStandingProvider.future,
    ))!.revision!;
    container.read(tunnelUpProvider.notifier).value = connectedAt(
      3,
      network: revision,
    );
    await settle(tester);
    options.take(refused);
    await settle(tester);
    expect(told, findsOneWidget);
    await outlastTip(tester);
    expect(told, findsNothing);

    options.take(refused, allowBypass: true);
    await settle(tester);
    expect(told, findsNothing);

    options.take(usable);
    await settle(tester);
    expect(tip(), findsNothing);
    options.take(refused);
    await settle(tester);
    expect(told, findsOneWidget);
    expect(setupAction.restarted, isEmpty);
    await drainTimers(tester);
  });
}
