@Timeout(Duration(minutes: 1))
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:bridge/bridge.dart';
import 'package:fl_clash/host/host_channel.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';

class _Host extends Fake implements HostLink {
  final Future<bool> _quit;

  _Host(this._quit);

  @override
  Stream<Uint8List> frames() => const Stream.empty();

  @override
  HostDirectories? portable() => null;

  @override
  Future<bool> quit() => _quit;
}

class _Bridge extends Fake implements RustLibApi {
  final quit = Completer<bool>();
  final cleared = Completer<void>();
  int clears = 0;

  @override
  Future<HostLink> crateApiHostHostLinkConnect({
    HostDirectories? system,
    required String version,
    required String app,
    required String programs,
    CoreDevice? core,
    required FutureOr<void> Function() copies,
  }) async => _Host(quit.future);

  @override
  Future<void> crateApiHostClearLeftProxy() {
    clears++;
    return cleared.future;
  }
}

/// On its own, as a host stays lost for the whole isolate.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Bridge bridge;
  late TestState state;

  setUp(() async {
    final home = await Directory.systemTemp.createTemp('lost_host');
    addTearDown(() => home.delete(recursive: true));
    await useAppPaths(home);
    if (isRustLibInitialized) RustLib.dispose();
    RustLib.initMock(api: bridge = _Bridge());
    addTearDown(RustLib.dispose);
    await startHost();
    // Refuses `host.quit`, as one that is gone does.
    state = await useTestHost();
  });

  test('an exit before the loss is told still clears the proxy', () async {
    state.run.show({'proxy_is_ours': true});
    await pumpEventQueue();
    var ended = false;
    final exit = exitHost().then((_) => ended = true);
    await pumpEventQueue();
    expect((ended, bridge.clears), (false, 0));

    bridge.quit.complete(false);
    await pumpEventQueue();
    expect((ended, bridge.clears), (false, 1));

    bridge.cleared.complete();
    await exit;
  });

  test('an exit after a restart that failed ends the new host', () async {
    bridge.quit.complete(false);
    await hostLost;
    state.channel.calls.clear();
    await exitHost();
    expect(
      [for (final (method, _) in state.channel.calls) method],
      ['host.quit'],
    );
  });
}
