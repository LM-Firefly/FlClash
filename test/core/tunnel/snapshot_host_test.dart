@Timeout(Duration(seconds: 10))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/core/tunnel/host.dart';
import 'package:fl_clash/core/tunnel/snapshot.dart';
import 'package:fl_clash/core/tunnel/snapshot_host.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers/fake_tunnel.dart';

Matcher _failsWith(String code) => throwsA(
  isA<TunnelStartException>().having((error) => error.code, 'code', code),
);

void main() {
  late Directory shared;
  late FakeTunnelPlatform platform;
  late SnapshotTunnelHost host;
  late List<TunnelEvent> events;

  const apply = <String, Object?>{'source': 'x'};

  List<String> inputs() => [
    for (final entry in Directory(p.join(shared.path, 'tunnel')).listSync())
      p.basename(entry.path),
  ];

  void comesUp(int epoch) => platform.onStart = (id) => platform
    ..report(.connecting)
    ..report(.connected, recordOf(up: epoch, request: id));

  Future<bool> settles(Future<void> future) async {
    var settled = false;
    unawaited(
      future.then((_) => settled = true, onError: (_) => settled = true),
    );
    await pumpEventQueue();
    return settled;
  }

  setUp(() {
    shared = Directory.systemTemp.createTempSync('tunnel_host');
    addTearDown(() => shared.deleteSync(recursive: true));
    platform = FakeTunnelPlatform(shared.path);
    host = SnapshotTunnelHost(platform);
    events = [];
    addTearDown(host.events.listen(events.add).cancel);
  });

  test('the extension is sent to an input that is whole', () async {
    platform.onStart = (id) {
      final directory = p.join(shared.path, 'tunnel');
      expect(
        json.decode(
          File(p.join(directory, 'start-$id.json')).readAsStringSync(),
        ),
        {'apply': apply},
      );
      expect(
        json.decode(
          File(p.join(directory, 'standing.json')).readAsStringSync(),
        ),
        {
          'network': isA<Map<String, Object?>>(),
          'revision': standingOf().revision,
          'statistics': true,
          'onDemand': {'rules': null, 'mode': 'rule'},
        },
      );
      platform.report(.connected, recordOf(up: 3, request: id));
    };
    await host.keep(standingOf());

    expect(await host.start(apply), 3);
    expect(events.last, isA<TunnelConnected>());
  });

  test('no name the extension reads is written to in place', () async {
    final writes = <String>[];
    platform.onStart = (id) =>
        platform.report(.connected, recordOf(up: 3, request: id));

    await IOOverrides.runZoned(() async {
      await host.keep(standingOf());
      await host.start(apply);
    }, createFile: (path) => _NamedFile(path, writes));

    final names = writes.map(p.basename);
    expect(names, hasLength(2));
    expect(names, everyElement(endsWith('.tmp')));
    expect(
      inputs(),
      unorderedEquals([
        'standing.json',
        'start-${platform.requests.single}.json',
      ]),
    );
  });

  test('an input that could not be put in place starts nothing', () async {
    File(p.join(shared.path, 'tunnel')).writeAsStringSync('');

    await expectLater(host.start(apply), throwsA(isA<FileSystemException>()));
    expect(platform.calls, isEmpty);
  });

  test('each start has an input of its own and removes the last', () async {
    comesUp(1);
    platform.onStop = () =>
        platform.report(.disconnected, recordOf(ends: {1: null}));
    await host.start(apply);
    comesUp(2);
    await host.start(apply);

    expect(platform.requests.toSet(), hasLength(2));
    expect(inputs(), ['start-${platform.requests.last}.json']);
  });

  test('a run is ended and the tunnel down before the next start', () async {
    comesUp(1);
    await host.start(apply);
    platform.calls.clear();

    final next = host.start(apply);
    await pumpEventQueue();
    platform.report(.disconnecting, recordOf(ends: {1: null}));
    await pumpEventQueue();
    expect(events.whereType<TunnelStopped>(), hasLength(1));
    expect(platform.calls, ['stop']);

    comesUp(2);
    platform.report(.disconnected, recordOf(ends: {1: null}));
    expect(await next, 2);
    expect(platform.calls, ['stop', 'start']);
  });

  test('what is set while the run before ends stays', () async {
    comesUp(1);
    await host.keep(standingOf());
    await host.start(apply);

    final next = host.start(apply);
    await pumpEventQueue();
    final set = standingOf(statistics: false);
    await host.keep(set);
    platform.report(.disconnected, recordOf(ends: {1: null}));
    await next;

    final standing = File(p.join(shared.path, 'tunnel', 'standing.json'));
    expect(standing.readAsStringSync(), json.encode(set));
  });

  test('a stop returns only once the tunnel is down', () async {
    comesUp(1);
    await host.start(apply);

    final stopped = host.stop();
    platform.report(.disconnecting, recordOf(ends: {1: null}));
    expect(await settles(stopped), isFalse);
    platform.report(.disconnected, recordOf(ends: {1: null}));
    expect(await settles(stopped), isTrue);
  });

  test('a run that left no record of a stop asked for is stopped', () async {
    comesUp(1);
    await host.start(apply);
    platform.onStop = () => platform.report(.disconnected, recordOf(up: 1));

    await host.stop();
    expect(events.whereType<TunnelEnd>().single, isA<TunnelStopped>());
  });

  test('stopping what is down asks nothing of the system', () async {
    await host.stop();
    expect(platform.calls, isEmpty);
  });

  test('a stop the system refuses is reported', () async {
    comesUp(1);
    await host.start(apply);
    platform.stopError = StateError('refused');

    await expectLater(host.stop(), throwsStateError);
    expect(events.whereType<TunnelEnd>(), isEmpty);
  });

  test('being down before it was seen connecting is no failure', () async {
    final asked = platform.asked;
    final started = host.start(apply);
    await asked;
    platform.report(.disconnected);
    expect(await settles(started), isFalse);

    platform
      ..report(.connecting)
      ..report(.connected, recordOf(up: 4, request: platform.requests.single));
    expect(await started, 4);
  });

  group('a run the system began, seen only once a start reaches it,', () {
    void reachesARun({void Function(String id)? then}) => platform
      ..onStart = ((_) {
        platform
          ..onStart = then
          ..report(.connecting)
          ..report(.connected, recordOf(up: 3));
      })
      ..onStop = () =>
          platform.report(.disconnected, recordOf(ends: {3: null}));

    test('is ended, and the start is asked over', () async {
      reachesARun(
        then: (id) => platform
          ..report(.connecting)
          ..report(.connected, recordOf(up: 4, request: id)),
      );

      expect(await host.start(apply), 4);
      expect(platform.calls, ['start', 'stop', 'start']);
      expect(platform.requests.toSet(), hasLength(2));
      expect(inputs(), contains('start-${platform.requests.last}.json'));
      expect(events.map((event) => event.runtimeType).toList().sublist(1), [
        TunnelConnecting,
        TunnelConnected,
        TunnelStopped,
        TunnelDisconnected,
        TunnelConnecting,
        TunnelConnected,
      ]);
    });

    test('leaves the second start to tell why it failed', () async {
      reachesARun(
        then: (id) => platform.report(
          .connecting,
          recordOf(failure: (request: id, code: 'apply', message: 'no')),
        ),
      );

      await expectLater(host.start(apply), _failsWith('apply'));
      expect(platform.calls, ['start', 'stop', 'start']);
    });

    test('is not followed by a start once the user stops', () async {
      reachesARun();
      final ending = Completer<void>();
      platform.onStop = ending.complete;
      final failure = expectLater(
        host.start(apply),
        _failsWith(TunnelStartException.cancelledCode),
      );
      await ending.future;

      final stopped = host.stop();
      platform.report(.disconnected, recordOf(ends: {3: null}));
      await Future.wait([failure, stopped]);
      expect(platform.calls, ['start', 'stop']);
      expect(events.last, const TunnelDisconnected());
    });

    test('is asked over once only', () async {
      reachesARun(
        then: (_) => platform
          ..report(.connecting)
          ..report(.connected, recordOf(up: 5)),
      );

      await expectLater(host.start(apply), _failsWith('ended'));
      expect(platform.calls, ['start', 'stop', 'start']);
    });
  });

  test('going down after connecting is a failure', () async {
    platform.onStart = (_) => platform
      ..report(.connecting)
      ..report(.disconnected);

    await expectLater(host.start(apply), _failsWith('ended'));
    expect(events.whereType<TunnelEnd>(), isEmpty);
  });

  test('only the failure of this request counts', () async {
    TunnelRecord failed(String request) =>
        recordOf(failure: (request: request, code: 'apply', message: 'no'));

    platform.onStart = (_) => platform.report(.connecting, failed('another'));
    final asked = platform.asked;
    final started = host.start(apply);
    await asked;
    expect(await settles(started), isFalse);
    platform.report(.connecting, failed(platform.requests.single));
    await expectLater(started, _failsWith('apply'));
  });

  test('a stop cancels the start under way and those behind it', () async {
    platform
      ..onStart = ((_) => platform.report(.connecting))
      ..onStop = () => platform.report(.disconnected);
    final asked = platform.asked;
    final failures = [
      for (var index = 0; index < 2; index++)
        expectLater(host.start(apply), throwsA(isA<TunnelStartException>())),
    ];
    await asked;
    await pumpEventQueue();
    expect(platform.calls, ['start']);

    await host.stop();
    await Future.wait(failures);
    expect(platform.calls, ['start', 'stop']);
    expect(events.whereType<TunnelEnd>(), isEmpty);
  });

  test('a cancelled start that never connected does not hold on', () async {
    final asked = platform.asked;
    final failure = expectLater(
      host.start(apply),
      _failsWith(TunnelStartException.cancelledCode),
    );
    await asked;

    await host.stop();
    await failure;
    expect(platform.calls, ['start', 'stop']);
  });

  for (final (name, refusal) in [
    ('', null),
    (', though the stop is refused', StateError('refused')),
  ]) {
    test('a start nobody answers is given up and taken down$name', () async {
      final host = SnapshotTunnelHost(
        platform = FakeTunnelPlatform(shared.path)..stopError = refusal,
        startTimeout: const Duration(milliseconds: 20),
      );

      await expectLater(
        host.start(apply),
        _failsWith(TunnelStartException.timeoutCode),
      );
      expect(platform.calls, ['start', 'stop']);
    });
  }

  test('clearing ends the run and leaves nothing of it', () async {
    comesUp(1);
    platform.onStop = () =>
        platform.report(.disconnected, recordOf(ends: {1: null}));
    await host.start(apply);
    final tunnel = Directory(p.join(shared.path, 'tunnel'));
    Directory(p.join(tunnel.path, 'usage')).createSync();

    await host.clear();

    expect(platform.calls, ['start', 'stop']);
    expect(tunnel.existsSync(), isFalse);
    await host.keep(standingOf());
    expect(inputs(), ['standing.json']);
  });

  test('a run that goes on is not cleared', () async {
    final host = SnapshotTunnelHost(
      platform = FakeTunnelPlatform(shared.path),
      stopTimeout: const Duration(milliseconds: 20),
    );
    comesUp(1);
    await host.start(apply);

    await expectLater(host.clear(), throwsA(isA<TunnelStopTimeout>()));
    expect(inputs(), isNotEmpty);
  });

  test('a stop the tunnel does not follow throws', () async {
    final host = SnapshotTunnelHost(
      platform = FakeTunnelPlatform(shared.path),
      stopTimeout: const Duration(milliseconds: 20),
    );
    comesUp(1);
    await host.start(apply);

    await expectLater(host.stop(), throwsA(isA<TunnelStopTimeout>()));
  });

  test('what a start or a stop did is told before it returns', () async {
    comesUp(1);
    platform.onStop = () => platform
      ..report(.disconnecting, recordOf(ends: {1: null}))
      ..report(.disconnected, recordOf(ends: {1: null}));

    await host.start(apply);
    expect(events.last, isA<TunnelConnected>());
    await host.stop();
    expect(events.whereType<TunnelStopped>(), hasLength(1));
    expect(events.last, isA<TunnelDisconnected>());
  });

  test('the batches of a run are listed once its last is kept', () async {
    final spool = Directory(p.join(shared.path, 'tunnel', 'usage'));
    void keep(String name) =>
        File(p.join(spool.path, name)).writeAsStringSync(name);
    comesUp(1);
    await host.start(apply);
    expect(await host.usage.listUsage(), isEmpty);

    await spool.create(recursive: true);
    keep('9.json');
    keep('10.json.tmp');
    platform.report(.disconnecting, recordOf(ends: {1: null}));
    await pumpEventQueue();
    final listed = host.usage.listUsage();
    await pumpEventQueue();
    keep('10.json');
    platform.report(.disconnected, recordOf(ends: {1: null}));

    expect(await listed, ['9.json', '10.json']);
    expect(await host.usage.usageDirectory(), spool.path);
  });

  test('a tunnel with no record of its run is taken down', () async {
    platform.report(.connected);
    await pumpEventQueue();

    expect(events, [isA<TunnelDisconnected>()]);
    expect(platform.calls, ['stop']);
  });

  test('a run that ends by itself is not asked to stop', () async {
    comesUp(1);
    await host.start(apply);
    platform.calls.clear();
    platform.report(.connected, recordOf(ends: {1: 'tun'}));
    await pumpEventQueue();

    expect(events.whereType<TunnelLost>().single.code, 'tun');
    expect(platform.calls, isEmpty);
  });

  test('a listener gets the present and not an end before it', () async {
    comesUp(1);
    await host.start(apply);
    platform.report(.disconnected, recordOf(ends: {1: null}));
    await pumpEventQueue();

    final late = <TunnelEvent>[];
    addTearDown(host.events.listen(late.add).cancel);
    await pumpEventQueue();
    expect(late, [isA<TunnelDisconnected>()]);
  });

  test('the extension hears of a changed standing while it is up', () async {
    await host.keep(standingOf());
    expect(platform.calls, isEmpty);

    comesUp(1);
    await host.start(apply);
    platform.calls.clear();
    await host.keep(standingOf());
    expect(platform.calls, isEmpty);
    await host.keep(standingOf(statistics: false));
    expect(platform.calls, ['standing']);
  });

  test('what changed while the tunnel came up is told once it is up', () async {
    final file = File(p.join(shared.path, 'tunnel', 'standing.json'));
    await host.keep(standingOf(mcp: 'old token'));
    platform.onStart = (_) => platform.report(.connecting);
    final asked = platform.asked;
    final up = host.start(apply);
    final request = await asked;
    platform.calls.clear();

    await host.keep(standingOf(mcp: 'new token'));
    expect(platform.calls, isEmpty);
    platform.report(.connected, recordOf(up: 1, request: request));
    await up;
    expect(platform.calls, ['standing']);
    expect(json.decode(file.readAsStringSync())['mcp'], 'new token');

    platform.report(
      .connected,
      recordOf(up: 1, request: request, mcpFault: 'other'),
    );
    await pumpEventQueue();
    expect(platform.calls, ['standing']);
  });

  test('what the extension was not told is told at the next chance', () async {
    comesUp(1);
    await host.keep(standingOf(mcp: 'lan'));
    await host.start(apply);
    await pumpEventQueue();
    platform
      ..calls.clear()
      ..standingError = TimeoutException('lost');
    await expectLater(
      host.keep(standingOf()),
      throwsA(isA<TimeoutException>()),
    );
    expect(platform.calls, ['standing']);

    platform.report(.connected, recordOf(up: 1));
    await pumpEventQueue();
    expect(platform.calls, ['standing', 'standing']);

    platform.standingError = null;
    await host.keep(standingOf());
    expect(platform.calls, ['standing', 'standing', 'standing']);
    await host.keep(standingOf());
    platform.report(.connected, recordOf(up: 1, mcpFault: 'other'));
    await pumpEventQueue();
    expect(platform.calls, hasLength(3), reason: 'it was told');
  });

  test('one that was up before the app is told only what is kept', () async {
    platform.report(.connected, recordOf(up: 1));
    await pumpEventQueue();
    expect(platform.calls, isEmpty);
    await host.keep(standingOf());
    expect(platform.calls, ['standing']);
  });

  test('a refused network leaves the one kept, and the rest is told', () async {
    final file = File(p.join(shared.path, 'tunnel', 'standing.json'));
    await host.keep(refusedStanding(mode: Mode.global));
    expect(file.existsSync(), isFalse);

    await host.keep(standingOf());
    comesUp(1);
    await host.start(apply);
    platform.calls.clear();
    await host.keep(refusedStanding(mode: Mode.global));
    expect(platform.calls, ['standing']);
    expect(json.decode(file.readAsStringSync()), {
      ...json.decode(json.encode(standingOf())) as Map<String, Object?>,
      'onDemand': {'rules': null, 'mode': 'global'},
    });

    await host.keep(standingOf(mtu: 1400));
    expect(file.readAsStringSync(), json.encode(standingOf(mtu: 1400)));
  });
}

class _NamedFile implements File {
  final File _file;
  final List<String> _writes;

  _NamedFile(String path, this._writes)
    : _file = Zone.root.run(() => File(path));

  @override
  String get path => _file.path;

  @override
  Directory get parent => _file.parent;

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) {
    _writes.add(path);
    return _file.writeAsString(
      contents,
      mode: mode,
      encoding: encoding,
      flush: flush,
    );
  }

  @override
  Future<File> rename(String newPath) => _file.rename(newPath);

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      _file.delete(recursive: recursive);

  @override
  Future<bool> exists() => _file.exists();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
