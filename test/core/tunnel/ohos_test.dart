@Timeout(Duration(seconds: 10))
library;

import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/tunnel/host.dart';
import 'package:fl_clash/core/tunnel/ohos.dart';
import 'package:fl_clash/core/tunnel/snapshot.dart';
import 'package:fl_clash/core/tunnel/snapshot_host.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('$packageName/tunnel');
  const events = EventChannel('$packageName/tunnel/snapshots');
  const platform = OhosTunnelPlatform();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const apply = <String, Object?>{'source': 'x'};

  late MockStreamHandlerEventSink sink;
  late void Function(String id) onStart;
  late SnapshotTunnelHost host;
  late List<TunnelEvent> seen;

  /// What `TunnelWatch.ts` reports, with the text `RunStore.ts` writes.
  void report(
    TunnelVpn vpn, {
    (int epoch, String? request)? run,
    List<int> killed = const [],
  }) => sink.success({
    'vpn': vpn.name,
    'record': json.encode({
      'run': run == null
          ? null
          : {
              'epoch': run.$1,
              'request': run.$2,
              'token': 't',
              'startedAt': 1,
              'network': 'r',
            },
      'ends': [
        for (final epoch in killed)
          {'epoch': epoch, 'reason': 'lost', 'code': 'killed'},
      ],
      'failure': null,
    }),
  });

  setUp(() async {
    final shared = Directory.systemTemp.createTempSync('tunnel_ohos');
    addTearDown(() => shared.deleteSync(recursive: true));
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (_, started) {
          sink = started;
          report(.disconnected);
        },
      ),
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'sharedDirectory':
          return shared.path;
        case 'start':
          onStart(call.arguments as String);
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockStreamHandler(events, null);
    });
    host = SnapshotTunnelHost(platform);
    seen = [];
    addTearDown(host.events.listen(seen.add).cancel);
  });

  test('a start the system refuses leaves the tunnel down', () async {
    onStart = (_) {
      report(.connecting);
      report(.disconnected);
      throw PlatformException(code: '16000050', message: 'Internal error.');
    };

    await expectLater(
      host.start(apply),
      throwsA(
        isA<TunnelStartException>()
            .having((error) => error.code, 'code', '16000050')
            .having((error) => error.message, 'message', 'Internal error.'),
      ),
    );
    expect(seen.map((event) => event.runtimeType), [
      TunnelDisconnected,
      TunnelConnecting,
      TunnelDisconnected,
    ]);
  });

  test('a killed run ends once, before the process that follows it', () async {
    late String asked;
    onStart = (id) {
      asked = id;
      report(.connecting);
      report(.connected, run: (1, id));
    };
    expect(await host.start(apply), 1);

    report(.disconnected, run: (1, asked));
    report(.connecting, run: (1, asked));
    report(.connecting, killed: [1]);
    report(.connected, run: (5, null), killed: [1]);
    await pumpEventQueue();

    expect(seen.map((event) => event.runtimeType), [
      TunnelDisconnected,
      TunnelConnecting,
      TunnelConnected,
      TunnelLost,
      TunnelDisconnected,
      TunnelConnecting,
      TunnelConnected,
    ]);
    expect((seen[3] as TunnelLost).epoch, 1);
    expect((seen.last as TunnelConnected).endpoint.epoch, 5);
  });
}
