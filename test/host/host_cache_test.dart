import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/host/host_cache.dart';
import 'package:fl_clash/host/host_client.dart';
import 'package:flutter_test/flutter_test.dart';

import '../core/api/fake_channel.dart';

/// What the host's own tests hold it to.
Object? wire(String name) =>
    json.decode(File('services/host/tests/wire/$name.json').readAsStringSync());

final flag = HostTopic<bool>('flag', (json) => json as bool);
final tables = HostTopic<Map<String, int>>(
  'tables',
  (json) => (json as Map).cast<String, int>(),
);

void main() {
  late FakeFrameChannel channel;
  late HostClient client;
  late HostCache cache;
  late List<bool?> seen;

  Future<void> open(int sub, Object snapshot) async {
    await pumpEventQueue();
    channel.answer(channel.lastCall('host.hello')['id'], wire('hello'));
    await pumpEventQueue();
    channel.answer(channel.lastCall('state.watch')['id'], {
      'sub': sub,
      'snapshot': snapshot,
    });
    await pumpEventQueue();
  }

  Map<String, Object?> update(int rev, bool value) => {
    'rev': rev,
    'topics': {'flag': value},
  };

  setUp(() {
    channel = FakeFrameChannel();
    client = HostClient(channel, clientVersion: '1.0.0');
    cache = HostCache(client, [flag, tables]);
    seen = [];
    final value = cache.of(flag);
    value.addListener(() => seen.add(value.value));
    addTearDown(client.close);
  });

  final HostCall<void> set = (
    method: 'flag.set',
    params: const {},
    decode: (_) {},
  );

  Future<int> turnOn() => cache.change(cache.of(flag), (_) => true, (
    method: 'flag.set',
    params: {'value': true},
    decode: (result) => result as int,
  ));

  test('the frames the host sends are read', () async {
    final updates = (wire('updates') as List).cast<JsonMap>();
    unawaited(cache.follow().catchError((_) {}));
    await open(1 << 32, updates.first);
    expect(cache.of(tables).value, isEmpty);

    channel.event(1 << 32, [updates.last]);
    expect(cache.of(tables).value, {'scripts': 1});
  });

  test('an edit shows at once and never falls back on the way', () async {
    unawaited(cache.follow().catchError((_) {}));
    await open(1, update(3, false));
    final result = turnOn();
    expect(cache.of(flag).value, isTrue);
    await pumpEventQueue();

    channel.event(1, [update(4, false)]);
    channel.answer(channel.lastCall('flag.set')['id'], {'rev': 5, 'result': 9});
    expect(await result, 9);
    channel.event(1, [update(5, true)]);
    expect(seen, [false, true]);

    channel.event(1, [update(6, false)]);
    expect(seen, [false, true, false], reason: 'the edit is gone');
  });

  test('an update may arrive before the answer it belongs to', () async {
    unawaited(cache.follow().catchError((_) {}));
    await open(1, update(3, false));
    final result = turnOn();
    await pumpEventQueue();
    channel.event(1, [update(5, false)]);
    channel.answer(channel.lastCall('flag.set')['id'], {'rev': 5, 'result': 0});
    await result;
    expect(cache.of(flag).value, isFalse, reason: 'the host decided otherwise');
  });

  test('a refused edit goes back to what the host says', () async {
    unawaited(cache.follow().catchError((_) {}));
    await open(1, update(3, false));
    final result = turnOn();
    await pumpEventQueue();
    channel.fail(channel.lastCall('flag.set')['id'], {
      'code': -32016,
      'message': 'disk full',
      'data': {'kind': 'unavailable', 'target': 'storage'},
    });
    await expectLater(result, throwsA(isA<CoreMethodException>()));
    expect(seen, [false, true, false]);
  });

  test('a change to settle completes once its update shows', () async {
    unawaited(cache.follow().catchError((_) {}));
    await open(1, update(3, false));
    bool? shown;
    unawaited(cache.settle(set).then((_) => shown = cache.of(flag).value));
    await pumpEventQueue();
    channel.answer(channel.lastCall('flag.set')['id'], {
      'rev': 5,
      'result': null,
    });
    await pumpEventQueue();
    expect(shown, isNull);

    channel.event(1, [update(5, true)]);
    await pumpEventQueue();
    expect(shown, isTrue);
  });

  test('a change to settle does not outlive the session', () async {
    unawaited(cache.follow().catchError((_) {}));
    await open(1, update(3, false));
    final settled = cache.settle(set);
    await pumpEventQueue();
    channel.answer(channel.lastCall('flag.set')['id'], {
      'rev': 5,
      'result': null,
    });
    await pumpEventQueue();
    await client.close();
    await settled;
  });

  group('rows', () {
    late List<Completer<List<int>>> reads;
    late HostRows<List<int>> rows;

    List<int> moveFirst(int row, List<int> rows) => [
      if (rows.contains(row)) row,
      for (final other in rows)
        if (other != row) other,
    ];

    Future<void> edit(
      String method,
      List<int> Function(List<int> rows) apply,
    ) async {
      unawaited(
        cache
            .change(rows, apply, (
              method: method,
              params: const {},
              decode: (_) {},
            ))
            .catchError((_) {}),
      );
      await pumpEventQueue();
    }

    void answer(String method, int rev) => channel.answer(
      channel.lastCall(method)['id'],
      {'rev': rev, 'result': null},
    );

    Future<void> read(List<int> stored) async {
      reads.removeAt(0).complete(stored);
      await pumpEventQueue();
    }

    setUp(() async {
      reads = [];
      rows = HostRows(cache, () => (reads..add(Completer())).last.future);
      unawaited(cache.follow().catchError((_) {}));
      await open(1, update(3, false));
      unawaited(rows.read());
      await read([1, 2, 3]);
    });

    test('two moves hold while an earlier read comes in', () async {
      unawaited(rows.read());
      await edit('first', (rows) => moveFirst(3, rows));
      await edit('second', (rows) => moveFirst(2, rows));
      final seen = <List<int>>[];
      rows.addListener(() => seen.add(rows.value!));

      await read([1, 2, 3]);
      answer('first', 4);
      answer('second', 5);
      await pumpEventQueue();
      channel.event(1, [update(5, false)]);
      unawaited(rows.read());
      await read([2, 3, 1]);

      expect(seen.toSet().map((rows) => rows.join()).toSet(), {'231'});
      unawaited(rows.read());
      await read([9]);
      expect(rows.value, [9], reason: 'neither edit is left');
    });

    test('a refused edit leaves the one after it', () async {
      await edit('first', (rows) => moveFirst(3, rows));
      await edit('second', (rows) => rows.where((row) => row != 1).toList());
      expect(rows.value, [3, 2]);

      channel.fail(channel.lastCall('first')['id'], {
        'code': -32016,
        'message': 'disk full',
        'data': {'kind': 'unavailable', 'target': 'storage'},
      });
      await pumpEventQueue();
      expect(rows.value, [2, 3]);
    });

    test('a read that began before the answer leaves the edit', () async {
      await edit('first', (rows) => moveFirst(3, rows));
      unawaited(rows.read());
      answer('first', 4);
      channel.event(1, [update(4, false)]);
      await read([1, 2, 3]);
      expect(rows.value, [3, 1, 2]);
    });

    test('an older read does not replace a newer one', () async {
      unawaited(rows.read());
      channel.event(1, [update(4, false)]);
      unawaited(rows.read());
      final older = reads.removeAt(0);
      await read([1]);
      older.complete([1, 2, 3]);
      await pumpEventQueue();
      expect(rows.value, [1]);
    });
  });
}
