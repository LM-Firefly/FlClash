import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/error_message.dart';
import 'package:fl_clash/core/tunnel/host.dart';
import 'package:fl_clash/core/tunnel/ios.dart';
import 'package:fl_clash/core/tunnel/snapshot.dart';
import 'package:fl_clash/core/tunnel/snapshot_host.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers/fake_tunnel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('$packageName/tunnel');
  const events = EventChannel('$packageName/tunnel/snapshots');
  const platform = IosTunnelPlatform();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockStreamHandler(events, null);
  });

  test('reads the state and the record the extension wrote', () async {
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          sink.success({'vpn': 'connecting', 'record': null});
          sink.success({'vpn': 'connected', 'record': '{'});
          sink.success({
            'vpn': 'connected',
            'record':
                '{"run":{"epoch":4,"request":"q","token":"t","startedAt":3,'
                '"network":"r"},"ends":[]}',
          });
          sink.endOfStream();
        },
      ),
    );

    final snapshots = await platform.snapshots.toList();

    expect(snapshots.map((snapshot) => snapshot.vpn), [
      TunnelVpn.connecting,
      TunnelVpn.connected,
      TunnelVpn.connected,
    ]);
    expect(snapshots.map((snapshot) => snapshot.record?.run?.epoch), [
      null,
      null,
      4,
    ]);
  });

  test(
    'a start hands over the request and keeps the code of a refusal',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (calls.length > 1) {
          throw PlatformException(code: 'permission', message: 'Not allowed');
        }
        return null;
      });

      await platform.start('q');
      expect((calls.single.method, calls.single.arguments), ('start', 'q'));
      await expectLater(
        platform.start('r'),
        throwsA(
          isA<TunnelStartException>()
              .having((error) => error.code, 'code', 'permission')
              .having(
                (error) =>
                    userFacingErrorMessage(error, currentAppLocalizations),
                'shown',
                currentAppLocalizations.tunnelPermissionNotGranted,
              )
              .having((error) => error.message, 'message', 'Not allowed'),
        ),
      );
    },
  );

  // The Core reads the whole struct of its own build, past the end of a shorter one.
  test('the start options have the fields of the Core', () {
    List<(String, String)> fieldsOf(
      String path,
      String opening,
      RegExp field,
      (String, String) Function(RegExpMatch field) read,
    ) {
      final source = File(path).readAsStringSync();
      final start = source.indexOf(opening);
      expect(start, isNonNegative, reason: '$opening in $path');
      final body = source
          .substring(start + opening.length, source.indexOf('\n}', start))
          .replaceAll(RegExp(r'//.*'), '');
      expect(
        body.replaceAll(field, '').trim(),
        isEmpty,
        reason: 'a field of $path in a type this test cannot compare',
      );
      return [for (final match in field.allMatches(body)) read(match)];
    }

    String snakeCase(String name) => name.replaceAllMapped(
      RegExp('[A-Z]'),
      (letter) => '_${letter[0]!.toLowerCase()}',
    );

    final core = fieldsOf(
      'concord/bins/ios/src/abi.rs',
      'pub struct ConcordIosOptions {',
      RegExp(r'pub (\w+): ([ui])(\d+),'),
      (field) => (field[1]!, '${field[2] == 'u' ? 'uint' : 'int'}${field[3]}'),
    );
    expect(core, contains(('memory_limit', 'uint64')));
    expect(
      fieldsOf(
        'ios/Concord/Concord.h',
        'typedef struct ConcordIosOptions {',
        RegExp(r'(u?int\d+)_t (\w+);'),
        (field) => (field[2]!, field[1]!),
      ),
      core,
    );
    expect(
      fieldsOf(
        'lib/core/tunnel/ios.dart',
        'final class _ConcordIosOptions extends Struct {',
        RegExp(r'@(U?[Ii]nt\d+)\(\)\s+external int (\w+);'),
        (field) => (snakeCase(field[2]!), field[1]!.toLowerCase()),
      ),
      core,
    );
  });

  test('a build without the app group has no shared directory', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    await expectLater(
      platform.sharedDirectory(),
      throwsA(isA<NoSharedDirectoryException>()),
    );

    messenger.setMockMethodCallHandler(channel, (_) async => '/group');
    expect(await platform.sharedDirectory(), '/group');
  });

  group('a system that judges the network', () {
    late Directory shared;
    late FakeTunnelPlatform platform;
    late SnapshotTunnelHost host;

    const apply = <String, Object?>{'source': 'x'};
    const held = (held: true, network: null);
    const free = (held: false, network: null);

    List<String> inputs() => [
      for (final entry in Directory(p.join(shared.path, 'tunnel')).listSync())
        p.basename(entry.path),
    ];

    setUp(() {
      shared = Directory.systemTemp.createTempSync('tunnel_ruled');
      addTearDown(() => shared.deleteSync(recursive: true));
      platform = FakeTunnelPlatform(shared.path)..systemJudges = true;
      host = SnapshotTunnelHost(platform);
      addTearDown(host.events.listen((_) {}).cancel);
    });

    test('a tunnel it holds down is still stopped', () async {
      platform
        ..report(.disconnected, null, held)
        ..onStop = () => platform.report(.disconnected, null, free);
      await pumpEventQueue();

      await host.stop();

      expect(platform.calls, ['stop']);
    });

    test('a start that keeps failing can be stopped in the app', () async {
      platform.onStop = () => platform.report(.disconnected, null, free);
      platform.onStart = (id) => platform
        ..report(.connecting, null, free)
        ..report(
          .disconnected,
          recordOf(failure: (request: id, code: 'tun', message: 'no')),
          held,
        );

      await expectLater(
        host.start(apply),
        throwsA(
          isA<TunnelStartException>().having(
            (error) => error.code,
            'code',
            'tun',
          ),
        ),
      );
      expect(platform.calls, ['start', 'stop'], reason: 'on demand is off');

      platform
        ..report(.disconnected, null, held)
        ..report(.connecting, null, free);
      await pumpEventQueue();
      await host.stop();
      expect(platform.calls.last, 'stop');
    });

    test('a start its network pauses is left to it', () async {
      expect(await host.start(apply, held: true), isNull);

      expect(platform.calls, ['hold']);
      expect(inputs(), ['start-${platform.requests.single}.json']);
    });

    test('a start it takes down for the network is no failure', () async {
      platform.onStart = (id) => platform
        ..report(.connecting, null, free)
        ..report(.disconnected, null, held);

      expect(await host.start(apply), isNull);
      expect(platform.calls, ['start']);
    });

    test('it is given the rules whether or not anything runs', () async {
      await host.keep(standingOf());

      expect(platform.calls, ['standing']);
    });

    test('what the last process left in the file is written over', () async {
      await host.keep(standingOf(statistics: false));
      platform = FakeTunnelPlatform(shared.path)..systemJudges = true;
      host = SnapshotTunnelHost(platform);

      await host.keep(standingOf());

      expect(platform.calls, ['standing']);
    });

    Map<String, Object?> left() {
      final name = inputs().singleWhere((name) => name.startsWith('start-'));
      final file = File(p.join(shared.path, 'tunnel', name));
      return (json.decode(file.readAsStringSync()) as Map)['apply']
          as Map<String, Object?>;
    }

    Future<Map<String, Object?>> Function() composes(String source) =>
        () async => {'source': source};

    Future<void> holds() async {
      await host.start(apply, held: true);
      platform.report(.disconnected, null, held);
      await pumpEventQueue();
    }

    test('the start left for it takes the last change', () async {
      await holds();
      final slow = Completer<Map<String, Object?>>();

      final first = host.leave(() => slow.future);
      final second = host.leave(composes('b'));
      await pumpEventQueue();
      slow.complete({'source': 'a'});
      await Future.wait([first, second]);

      expect(left(), {'source': 'b'});
    });

    test('a change that cannot be composed leaves no start', () async {
      await holds();

      await expectLater(
        host.leave(() async => throw const FormatException('no')),
        throwsFormatException,
      );

      expect(inputs().where((name) => name.startsWith('start-')), isEmpty);
    });

    test('a stop does not wait for a change and leaves it out', () async {
      platform.onStop = () => platform.report(.disconnected, null, free);
      await holds();

      final leaving = host.leave(
        () => Completer<Map<String, Object?>>().future,
      );
      await pumpEventQueue();
      await host.stop();
      await leaving;

      expect(left(), apply, reason: 'what a stop removes is native');
    });

    test('nothing is composed for a tunnel it does not hold', () async {
      var composed = 0;

      await host.leave(() async => {'source': '${++composed}'});

      expect(composed, 0);
    });
  });
}
