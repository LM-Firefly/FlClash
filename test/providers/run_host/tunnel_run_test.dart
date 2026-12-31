import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/core/tunnel/host.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/run_host/tunnel_run.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_paths.dart';
import '../../helpers/core_mocks.dart';
import '../../helpers/fake_core_here.dart';
import '../../helpers/fake_tunnel.dart';
import '../../helpers/host.dart';

const _apply = {
  'source': {'document': 'mode: rule'},
};

const _neverPaused = {'paused': false, 'resumed': false};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeTunnelHost system;
  late FakeCoreHere here;
  late TestState state;
  late ProviderContainer container;
  late TunnelRun run;
  late List<String?> lost;

  int? up() => container.read(tunnelUpProvider)?.endpoint.epoch;

  Iterable<Map<String, Object?>> told() => state.calls
      .where((call) => call.$1 == 'run.observed')
      .map((call) => call.$2! as Map<String, Object?>);

  Iterable<Object> asked() => state.calls
      .where((call) => call.$1 == 'run.pending' || call.$1 == 'run.observed')
      .map(
        (call) => call.$1 == 'run.pending'
            ? (call.$2! as Map<String, Object?>)['running']!
            : call.$2!,
      );

  Map<String, Object?> carried(int number) => {
    'number': number,
    'apply': _apply,
    'options': FakeRun.vpnOptions,
    'pausesHere': false,
  };

  Map<String, Object?> runOf(int epoch, {int? startedWith}) => {
    'startedAt': epoch,
    'tunnelUp': true,
    'startedWith': ?startedWith,
    'endpoint': {'address': 'c.sock', 'token': 'token-$epoch'},
    ..._neverPaused,
  };

  const nothing = {'tunnelUp': false, ..._neverPaused};

  Future<void> until(bool Function() reached) async {
    for (var turn = 0; !reached(); turn++) {
      if (turn == 400) fail('not reached');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  setUp(() async {
    loadAppLocalizations(const Locale('en'));
    final root = await Directory.systemTemp.createTemp('fl_clash_tunnel_');
    addTearDown(() => root.delete(recursive: true));
    await useAppPaths(root);
    state = await useTestHost();
    var number = 40;
    state.run.answers['run.compose'] = (_) => carried(++number);
    system = FakeTunnelHost();
    here = FakeCoreHere();
    lost = [];
    final tunnel = Provider(
      (ref) => TunnelRun(ref, system, here, onLost: lost.add),
    );
    container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(coreMocks().controller),
        coreHostingProvider.overrideWithValue(TunnelHosting(system)),
        mcpHandedStateProvider.overrideWithBuild((_, _) => 'made once'),
      ],
    );
    globalState.container = container;
    addTearDown(container.dispose);
    run = container.read(tunnel);
  });

  test('a start carries the config the host made and tells it so', () async {
    await run.open();
    await run.setRunning(true);
    await pumpEventQueue();

    expect(system.started.single, _apply);
    final answered = system.kept.single;
    state.run.showVpnOptions(FakeRun.vpnOptions);
    await pumpEventQueue();
    final shown = await container.read(tunnelStandingProvider.future);
    expect(answered.revision, shown!.revision);
    expect(told(), [nothing, runOf(1, startedWith: 41)]);

    await run.setRunning(true);
    expect(system.started, hasLength(1), reason: 'it is up already');
  });

  test('an extension is told what the host left for MCP', () async {
    final kind = System().hostKind;
    addTearDown(() => System().hostKind = kind);
    System().hostKind = HostKind.tunnelExtension;
    await run.open();
    state.run.showVpnOptions(FakeRun.vpnOptions);
    await pumpEventQueue();
    expect(system.kept.last.mcp, 'made once');
  });

  test('a config that cannot be made starts nothing and says why', () async {
    state.run.answers['run.compose'] = (_) =>
        throw const CoreMethodException(code: 'rejected', message: 'no x');
    await run.open();
    await expectLater(
      run.setRunning(true),
      throwsA(isA<CoreMethodException>()),
    );
    expect(system.started, isEmpty);

    state.run.answers['run.compose'] = (_) => carried(1);
    await run.setRunning(true);
    expect(system.started, hasLength(1));
  });

  test('refused settings start nothing and leave the run that is up', () async {
    const refused = {
      'tunnel': {'refused': 'address', 'address': 'x'},
    };
    await run.open();
    await run.setRunning(true);
    state.run.answers['run.compose'] = (_) => {
      ...carried(50),
      'options': {...FakeRun.vpnOptions, ...refused},
    };
    await expectLater(run.restartCore(), throwsA(isA<MessageException>()));
    expect(system.started, hasLength(1));
    expect(up(), 1);

    final network = system.kept.last.network;
    state.run.showVpnOptions({...FakeRun.vpnOptions, ...refused});
    await until(() => system.kept.last.network == null);
    container
        .read(patchClashConfigProvider.notifier)
        .update((state) => state.copyWith(mode: Mode.global));
    await until(() => system.kept.last.onDemand.mode == Mode.global);
    expect(system.kept.last.network, isNull);

    state.run.showVpnOptions(FakeRun.vpnOptions);
    await until(() => system.kept.last.network == network);
    expect(system.kept.last.onDemand.mode, Mode.global);
  });

  test('a run found up is taken over, though no Core opens here', () async {
    system.current = connectedAt(7);
    here.error = StateError('no library');
    await expectLater(run.open(), throwsStateError);
    await run.restore(autoRun: true);
    await pumpEventQueue();
    expect(up(), 7);
    expect(told(), [runOf(7)]);
    expect(system.started, isEmpty);

    here.error = null;
    await run.open();
    expect(here.attached, 2);
  });

  test('a run the system starts is taken over', () async {
    await run.open();
    await run.setRunning(true);
    system.endRun();
    expect(up(), isNull);
    system.report(connectedAt(9));
    await pumpEventQueue();
    expect(up(), 9);
    expect(told().skip(2), [nothing, nothing, runOf(9)]);
  });

  test('only the end of the run that is up counts', () async {
    system.current = connectedAt(2);
    await run.open();
    system.end(const TunnelLost(1));
    expect(up(), 2);
    expect(lost, isEmpty);

    system.endRun((epoch) => TunnelLost(epoch, code: 'killed'));
    await pumpEventQueue();
    expect(up(), isNull);
    expect(lost, ['killed']);
    expect(told().last, nothing);
    expect(system.started, isEmpty);
  });

  test('a stop is not a loss, and one that fails leaves the run', () async {
    system.current = connectedAt(4);
    await run.open();
    system.stopError = const TunnelStopTimeout();
    await expectLater(run.setRunning(false), throwsA(isA<TunnelStopTimeout>()));
    await pumpEventQueue();
    expect(up(), 4);
    expect(told().last, runOf(4));

    system.stopError = null;
    await run.setRunning(false);
    await pumpEventQueue();
    expect(up(), isNull);
    expect(told().last, nothing);
    expect(lost, isEmpty);
  });

  test('a start or a stop drops why the run before was lost', () async {
    await run.open();
    for (final running in [false, true]) {
      container.read(coreStopReasonProvider.notifier).value = 'lost';
      await run.setRunning(running);
      expect(container.read(coreStopReasonProvider), isNull);
    }
  });

  test('a start that fails says so and is over', () async {
    await run.open();
    system.startError = const TunnelStartException('memory', 'out of memory');
    await expectLater(
      run.setRunning(true),
      throwsA(isA<TunnelStartException>()),
    );
    expect(up(), isNull);

    system.startError = null;
    await run.setRunning(true);
    expect(up(), 1);
  });

  test('a start is told as it is asked, before anything is up', () async {
    await run.open();
    system.hold = Completer();
    final started = run.setRunning(true);
    await until(() => system.current is TunnelConnecting);
    await pumpEventQueue();
    expect(asked(), [nothing, true]);
    system.hold!.complete();
    await started;
    await pumpEventQueue();
    expect(asked().last, runOf(1, startedWith: 41));
  });

  test('a start or a stop that fails is told what runs after all', () async {
    await run.open();
    system.startError = const TunnelStartException('denied', 'no consent');
    await expectLater(
      run.setRunning(true),
      throwsA(isA<TunnelStartException>()),
    );
    await pumpEventQueue();
    expect(asked().skip(1), [true, nothing]);

    system.startError = null;
    await run.setRunning(true);
    await pumpEventQueue();
    system.stopError = const TunnelStopTimeout();
    state.calls.clear();
    await expectLater(run.setRunning(false), throwsA(isA<TunnelStopTimeout>()));
    await pumpEventQueue();
    expect(asked(), [false, runOf(1, startedWith: 42)]);
  });

  test('a command that ends late leaves the later one asked', () async {
    final first = Completer<Object?>();
    final second = Completer<Object?>();
    state.run.answers['run.compose'] = (_) => first.future;
    await run.open();
    final early = run.setRunning(true);
    await pumpEventQueue();
    await run.setRunning(false);
    state.run.answers['run.compose'] = (_) => second.future;
    final late = run.setRunning(true);
    first.complete(carried(1));
    await early;
    await pumpEventQueue();
    expect(asked(), [nothing, true, false, nothing, true]);
    second.complete(carried(2));
    await late;
  });

  test('a tunnel found down is told, and one connecting is not', () async {
    system.current = const TunnelConnecting();
    await run.open();
    await pumpEventQueue();
    expect(told(), isEmpty);

    system.report(const TunnelDisconnected());
    await pumpEventQueue();
    expect(told(), [nothing]);
  });

  test('a start the user takes back ends quietly', () async {
    await run.open();
    system.hold = Completer();
    final started = run.setRunning(true);
    await until(() => system.current is TunnelConnecting);
    await run.setRunning(false);
    await started;
    expect(up(), isNull);
  });

  test('a start taken back before it is asked for starts nothing', () async {
    final made = Completer<Object?>();
    state.run.answers['run.compose'] = (_) => made.future;
    await run.open();
    final started = run.setRunning(true);
    await pumpEventQueue();
    await run.setRunning(false);
    made.complete(carried(1));
    await started;
    expect(system.started, isEmpty);
  });

  test('a restart shows the host one run after the other', () async {
    await run.open();
    await run.setRunning(true);
    await run.restartCore();
    await pumpEventQueue();
    expect(system.started, hasLength(2));
    expect(told(), [
      nothing,
      runOf(1, startedWith: 41),
      runOf(2, startedWith: 42),
    ]);

    await run.restartFrom((epoch: 1, network: ''));
    expect(system.started, hasLength(2), reason: 'that run is gone');
    await run.restartFrom((epoch: 2, network: ''));
    expect(system.started, hasLength(3));
  });

  for (final (autoRun, status, starts) in [
    (true, const TunnelDisconnected(), 1),
    (true, const TunnelConnecting(), 0),
    (true, connectedAt(6), 0),
    (false, const TunnelDisconnected(), 0),
  ]) {
    test('auto-run $autoRun with the tunnel $status', () async {
      system.current = status;
      await run.open();
      await run.restore(autoRun: autoRun);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(system.started, hasLength(starts));
    });
  }

  test('the app opens without waiting for consent', () async {
    system.hold = Completer();
    await run.open();
    await run.restore(autoRun: true);
    await until(() => system.current is TunnelConnecting);
    system.hold!.complete();
    await until(() => up() != null);
  });

  test('settings reach the runs the system starts', () async {
    await run.open();
    state.run.showVpnOptions(FakeRun.vpnOptions);
    await until(() => system.kept.isNotEmpty);
    final before = system.kept.last;
    final network = FakeRun.vpnOptions['tunnel']! as TunnelNetwork;
    state.run.showVpnOptions({
      ...FakeRun.vpnOptions,
      'tunnel': network.copyWith(mtu: 1400),
    });
    await until(() => system.kept.last.revision != before.revision);
    expect(system.started, isEmpty);
  });

  test('the usage of a run is given to the host after it ended', () async {
    await run.open();
    await run.setRunning(true);
    system.usage.kept.add('7.json');
    system.endRun();
    await until(() => state.calls.any((call) => call.$1 == 'usage.import'));
    expect(state.calls.lastWhere((call) => call.$1 == 'usage.import').$2, {
      'files': ['7.json'],
    });
  });

  test('the host is told again of a run the app comes back to', () async {
    system.current = connectedAt(3);
    await run.open();
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(state);
    }
    await pumpEventQueue();
    expect(told(), [runOf(3), runOf(3)]);
  });
  test('a system that judges the network is followed by the host', () async {
    system
      ..systemJudges = true
      ..current = const TunnelDisconnected(held: true);
    await run.open();
    system.seen(const TunnelNetworkSeen((kind: 'wifi', ssid: 'home')));
    await pumpEventQueue();

    expect(told().last, {...nothing, 'held': true});
    expect(state.calls.lastWhere((call) => call.$1 == 'run.network').$2, {
      'kind': 'wifi',
      'ssid': 'home',
    });
    await run.restore(autoRun: true);
    await run.setRunning(true);
    expect(system.started, isEmpty, reason: 'the system starts it itself');

    await run.resume(on: true);
    expect(state.calls.last.$1, 'run.resume');
    expect(system.resumed, isEmpty);
  });

  for (final judges in [true, false]) {
    test('the rules pause for a system that judges: $judges', () async {
      system
        ..systemJudges = judges
        ..current = const TunnelDisconnected(held: true);
      await run.open();
      state.run
        ..showVpnOptions(FakeRun.vpnOptions)
        ..show({'running': true, 'suspended': true});
      const rules = [
        {'kind': null, 'ssid': null, 'action': 'pause'},
      ];
      for (final (told, paused) in [
        ({'rules': rules, 'paused': true}, true),
        ({'rules': rules, 'paused': false}, false),
        (null, false),
      ]) {
        state.run.showOnDemand(told);
        await pumpEventQueue();
        expect(system.kept.last.onDemand.rules, told?['rules']);
        expect(system.kept.last.paused, judges ? paused : null);
      }
    });
  }

  test('a start the network pauses is left to the system', () async {
    system.systemJudges = true;
    state.run.answers['run.compose'] = (_) => {
      ...carried(1),
      'pausesHere': true,
    };
    await run.open();

    await run.setRunning(true);

    expect(system.holds, [true]);
  });

  test('a change under a held tunnel is left for its next start', () async {
    system
      ..systemJudges = true
      ..current = const TunnelDisconnected(held: true);
    await run.open();
    await pumpEventQueue();
    expect(system.left, isEmpty);

    state.run.show({'config_edits': 1});
    await pumpEventQueue();

    expect(system.left.single, _apply);
  });

  test('a change while a held start is on its way is left too', () async {
    system.systemJudges = true;
    state.run.answers['run.compose'] = (_) {
      state.run.show({'config_edits': 1});
      return {...carried(1), 'pausesHere': true};
    };
    await run.open();

    await run.setRunning(true);
    await pumpEventQueue();

    expect(system.holds, [true]);
    expect(system.left, hasLength(1));
  });

  test('a run the system takes down is never told as merely stopped', () async {
    system
      ..systemJudges = true
      ..current = connectedAt(7);
    await run.open();
    await pumpEventQueue();
    final before = told().length;

    system
      ..end(const TunnelStopped(7))
      ..report(const TunnelDisconnected(held: true));
    await pumpEventQueue();

    expect(told().skip(before), everyElement({...nothing, 'held': true}));
    expect(told().length, greaterThan(before));
  });
}
