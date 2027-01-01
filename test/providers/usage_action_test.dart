import 'dart:async';

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/fake_tunnel.dart';
import '../helpers/host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTemporaryAppPaths();

  late TestState state;
  late List<String> asked;

  setUp(() async {
    state = await useTestHost();
    asked = [];
    for (final method in ['usage.collect', 'usage.import']) {
      state.run.answers[method] = (params) {
        asked.add([method, ...?params['files'] as List?].join(' '));
        return null;
      };
    }
  });

  UsageAction action(CoreHosting hosting, {bool connected = true}) {
    final container = ProviderContainer(
      overrides: [coreHostingProvider.overrideWithValue(hosting)],
    );
    addTearDown(container.dispose);
    container.read(coreStatusProvider.notifier).value = connected
        ? CoreStatus.connected
        : CoreStatus.disconnected;
    return container.read(usageActionProvider.notifier);
  }

  for (final hosting in [const ChildProcessHosting(), androidHosting]) {
    test(
      'the host takes from the Core of $hosting, once there is one',
      () async {
        await action(hosting, connected: false).collect();
        expect(asked, isEmpty);

        final usage = action(hosting);
        await usage.collect();
        await usage.storeLast();

        expect(asked, ['usage.collect']);
      },
    );
  }

  test('what an extension kept is given to the host, also when its step '
      'fails', () async {
    final system = FakeTunnelHost();
    final spool = system.usage..kept.addAll(['9.json', '10.json']);
    final usage = action(TunnelHosting(system));
    for (final fails in [false, true]) {
      asked.clear();
      spool.onTake = () async => fails ? throw StateError('no take') : null;
      await usage.collect();
      expect(asked, ['usage.import 9.json 10.json']);
    }
    expect(spool.takes, 2);

    asked.clear();
    spool.kept.clear();
    await usage.storeKept();
    expect(asked, isEmpty);
  });

  test('what an extension kept is stored with no Core to reach', () async {
    final system = FakeTunnelHost()..usage.kept.add('7.json');

    await action(TunnelHosting(system), connected: false).storeKept();

    expect(asked, ['usage.import 7.json']);
  });

  test('a step under way ends before the data is cleared, and none follows '
      'it', () async {
    final step = Completer<void>();
    final system = FakeTunnelHost();
    system.usage
      ..kept.add('9.json')
      ..onTake = () => step.future;
    final usage = action(TunnelHosting(system));
    unawaited(usage.collect());
    await pumpEventQueue();
    var closed = false;
    final closing = usage.close().then((_) => closed = true);
    await pumpEventQueue();
    expect(closed, isFalse);

    step.complete();
    await closing;
    expect(asked, ['usage.import 9.json']);
    await usage.collect();
    expect(system.usage.takes, 1);
  });
}
