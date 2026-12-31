import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:fl_clash/core/api/core_client.dart';
import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';

import 'fake_channel.dart';

Future<void> settle() => Future<void>.delayed(Duration.zero);

JsonMap _object(Object? value) => value as JsonMap;

(int, String?) _eventWithIsolate(JsonMap event) =>
    (event['n'] as int, Isolate.current.debugName);

Map<String, Object?> _limits(int maxMessage) => {
  'limits': {'maxMessage': maxMessage, 'maxBatchBytes': 65536},
};

final _tooLarge = throwsA(
  isA<CoreMethodException>().having(
    (error) => error.code,
    'code',
    'payload_too_large',
  ),
);

/// Lets pending microtasks run but no event, such as an isolate's result.
Future<void> _runMicrotasks() async {
  for (var turn = 0; turn < 20; turn++) {
    await Future<void>.value();
  }
}

void main() {
  late FakeFrameChannel channel;
  late CoreClient client;

  setUp(() {
    channel = FakeFrameChannel();
    client = CoreClient(channel, clientVersion: '1.2.3');
  });

  tearDown(() async {
    await client.close();
    await channel.close();
  });

  group('hello', () {
    test('says hello once per session with the protocol range', () async {
      final first = client.ready();
      await settle();
      final hello = channel.lastCall('core.hello');
      expect(hello['params'], {
        'protocol': {'min': 1, 'max': 1},
        'client': {'name': 'flclash', 'version': '1.2.3'},
      });
      channel.answerHello();
      expect((await first).version, '1.0.0');
      await client.ready();
      expect(channel.calls('core.hello'), hasLength(1));
      expect(client.session?.version, '1.0.0');
    });
  });

  group('call', () {
    Future<Future<Object?>> callStatus({Duration? timeout}) async {
      final result = client.call<Object?>(
        'engine.state',
        decode: (result) => _object(result)['state'] as String,
        timeout: timeout,
      );
      await settle();
      channel.answerHello();
      await settle();
      return result;
    }

    test('sends the request and decodes the result', () async {
      final result = await callStatus();
      final request = channel.lastCall('engine.state');
      expect(request, isNot(contains('params')));
      channel.answer(request['id'], {'state': 'running'});
      expect(await result, 'running');
    });

    test(
      'raises the kind of an error answer, narrowed by its reason',
      () async {
        final result = await callStatus();
        final id = channel.lastCall('engine.state')['id'];
        channel.fail(id, {
          'code': -32000,
          'message': 'rule set is empty',
          'data': {'kind': 'rejected', 'reason': 'rule_set_empty'},
        });
        await expectLater(
          result,
          throwsA(
            isA<CoreMethodException>()
                .having((error) => error.code, 'code', 'rule_set_empty')
                .having((error) => error.kind, 'kind', 'rejected'),
          ),
        );
      },
    );

    test('cancels the call in the Core when it times out', () async {
      final result = await callStatus(
        timeout: const Duration(milliseconds: 40),
      );
      final id = channel.lastCall('engine.state')['id'];
      await expectLater(result, throwsA(isA<TimeoutException>()));
      expect(channel.lastCall(r'$/cancel')['params'], {'id': id});
      channel.answer(id, {'state': 'late'});
      await settle();
    });

    test('fails calls in flight when the session is lost', () async {
      final result = await callStatus();
      unawaited(channel.close());
      await expectLater(
        result,
        throwsA(
          isA<CoreMethodException>().having(
            (error) => error.isCoreUnavailable,
            'isCoreUnavailable',
            isTrue,
          ),
        ),
      );
    });

    test('reports a result the decoder cannot read as invalid', () async {
      final result = await callStatus();
      final id = channel.lastCall('engine.state')['id'];
      channel.answer(id, {'unexpected': true});
      await expectLater(
        result,
        throwsA(
          isA<CoreMethodException>().having(
            (error) => error.code,
            'code',
            'invalid_response',
          ),
        ),
      );
    });

    test('decodes a large response off the UI isolate', () async {
      final result = client.call<(int, String?)>(
        'connection.list',
        decode: (result) => (
          (_object(result)['items'] as List).length,
          Isolate.current.debugName,
        ),
      );
      await settle();
      channel.answerHello();
      await settle();
      final id = channel.lastCall('connection.list')['id'];
      final items = List.generate(3000, (index) => 'connection-$index-padding');
      final frame = utf8.encode(
        json.encode({
          'jsonrpc': '2.0',
          'id': id,
          'result': {'items': items},
        }),
      );
      expect(frame.length, greaterThan(coreOffloadBytes));
      channel.pushRaw(Uint8List.fromList(frame));
      final (count, isolateName) = await result;
      expect(count, 3000);
      expect(isolateName, isNot('main'));
    });

    test('a large response it fails to decode is not decoded again', () async {
      final result = client.call<Object?>(
        'connection.list',
        decode: (_) => throw StateError('${Isolate.current.debugName}'),
      );
      await settle();
      channel.answerHello();
      await settle();
      final id = channel.lastCall('connection.list')['id'];
      final items = List.generate(3000, (index) => 'connection-$index-padding');
      channel.pushRaw(
        Uint8List.fromList(
          utf8.encode(
            json.encode({
              'jsonrpc': '2.0',
              'id': id,
              'result': {'items': items},
            }),
          ),
        ),
      );
      await expectLater(
        result,
        throwsA(
          isA<CoreMethodException>()
              .having((error) => error.code, 'code', 'invalid_response')
              .having(
                (error) => error.details,
                'details',
                isNot(contains('main')),
              ),
        ),
      );
    });

    test('sends a large request after the encoding and in order', () async {
      final ready = client.ready();
      await settle();
      channel.answerHello();
      await ready;
      final text = 'x' * coreOffloadBytes;
      final large = client.call<Object?>(
        'mitm.readModule',
        params: {'text': text},
        decode: (result) => result,
      );
      final small = client.call<Object?>(
        'engine.state',
        decode: (result) => result,
      );
      await _runMicrotasks();
      expect(channel.calls('mitm.readModule'), isEmpty);
      expect(channel.calls('engine.state'), isEmpty);
      while (channel.calls('engine.state').isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final methods = [for (final message in channel.sent) message['method']];
      expect(methods.sublist(methods.length - 2), [
        'mitm.readModule',
        'engine.state',
      ]);
      expect(
        (channel.lastCall('mitm.readModule')['params'] as Map)['text'],
        text,
      );
      channel
        ..answer(channel.lastCall('mitm.readModule')['id'], 'read')
        ..answer(channel.lastCall('engine.state')['id'], 'state');
      expect(await large, 'read');
      expect(await small, 'state');
    });

    test('drops a large request the session lost while encoding', () async {
      final first = client.ready();
      await settle();
      channel.answerHello();
      await first;
      final large = client.call<Object?>(
        'mitm.readModule',
        params: {'text': 'x' * coreOffloadBytes},
        decode: (result) => result,
      );
      final failed = expectLater(large, throwsA(isA<CoreMethodException>()));
      await _runMicrotasks();
      unawaited(channel.close());
      await failed;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(channel.calls('mitm.readModule'), isEmpty);
    });

    test('fails a call above the session limit at once and sends nothing, '
        'and the session goes on', () async {
      final ready = client.ready();
      await settle();
      channel.answerHello(extra: _limits(200));
      await ready;
      await expectLater(
        client.call<Object?>(
          'config.apply',
          params: {'text': 'x' * 200},
          decode: (result) => result,
          timeout: const Duration(seconds: 2),
        ),
        _tooLarge,
      );
      expect(channel.calls('config.apply'), isEmpty);
      final small = client.call<Object?>(
        'engine.state',
        decode: (result) => result,
      );
      await settle();
      channel.answer(channel.lastCall('engine.state')['id'], 'state');
      expect(await small, 'state');
    });

    test('fails a large call above the session limit once it is encoded '
        'and sends nothing', () async {
      final ready = client.ready();
      await settle();
      channel.answerHello(extra: _limits(coreOffloadBytes + 100));
      await ready;
      await expectLater(
        client.call<Object?>(
          'mitm.readModule',
          params: {'text': 'x' * (coreOffloadBytes + 100)},
          decode: (result) => result,
          timeout: const Duration(seconds: 5),
        ),
        _tooLarge,
      );
      expect(channel.calls('mitm.readModule'), isEmpty);
    });

    test('logs an error answer it cannot tie to a call', () async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      addTearDown(() => debugPrint = original);
      channel.push({
        'jsonrpc': '2.0',
        'id': null,
        'error': {
          'code': -32017,
          'message': 'a message of 9 bytes is larger than 8',
          'data': {'kind': 'payload_too_large', 'limit': 8},
        },
      });
      expect(logs.single, contains('a message of 9 bytes is larger than 8'));
    });

    test('decodes a small response on the calling isolate', () async {
      final result = client.call<String?>(
        'engine.state',
        decode: (_) => Isolate.current.debugName,
      );
      await settle();
      channel.answerHello();
      await settle();
      channel.answer(channel.lastCall('engine.state')['id'], {});
      expect(await result, 'main');
    });
  });

  group('watch', () {
    Future<(Stream<WatchFrame<JsonMap, int>>, int)> open({
      Map<String, Object?>? params,
      int? maxBatchMs,
    }) async {
      final stream = client.watch<JsonMap, int>(
        'traffic.watch',
        params: params,
        decodeSnapshot: _object,
        decodeEvent: (event) => event['n'] as int,
        maxBatchMs: maxBatchMs,
      );
      return (stream, 0);
    }

    Future<int> answerOpen({Object? snapshot = const {'total': 1}}) async {
      await settle();
      channel.answerHello();
      await settle();
      final request = channel.lastCall('traffic.watch');
      channel.answer(request['id'], {'sub': 7, 'snapshot': snapshot});
      await settle();
      return request['id'] as int;
    }

    test('opens on listen with the options and gives its credit once it '
        'has the sub', () async {
      final (stream, _) = await open(
        params: {'intervalMs': 1000},
        maxBatchMs: 250,
      );
      expect(channel.calls('traffic.watch'), isEmpty);
      final frames = <WatchFrame<JsonMap, int>>[];
      final subscription = stream.listen(frames.add);
      await answerOpen();
      expect(channel.lastCall('traffic.watch')['params'], {
        'intervalMs': 1000,
        'credit': 0,
        'maxBatchMs': 250,
      });
      expect(channel.lastCall(r'$/credit')['params'], {'sub': 7, 'n': 4});
      expect(frames.single.snapshot, {'total': 1});
      await subscription.cancel();
    });

    test('delivers events and gives credit back in chunks', () async {
      final (stream, _) = await open();
      final frames = <WatchFrame<JsonMap, int>>[];
      final subscription = stream.listen(frames.add);
      await answerOpen();
      channel.event(7, [
        {'n': 1},
        {'n': 2},
      ]);
      expect(frames.last.events, [1, 2]);
      expect(channel.calls(r'$/credit'), hasLength(1));
      channel.event(
        7,
        [
          {'n': 3},
        ],
        extra: {'dropped': 4},
      );
      expect(frames.last.dropped, 4);
      expect(channel.lastCall(r'$/credit')['params'], {'sub': 7, 'n': 2});
      await subscription.cancel();
    });

    test('withholds credit while paused and returns it on resume', () async {
      final (stream, _) = await open();
      final subscription = stream.listen((_) {});
      await answerOpen();
      subscription.pause();
      for (var index = 0; index < 3; index++) {
        channel.event(7, [
          {'n': index},
        ]);
      }
      expect(channel.calls(r'$/credit'), hasLength(1));
      subscription.resume();
      await settle();
      expect(channel.lastCall(r'$/credit')['params'], {'sub': 7, 'n': 3});
      await subscription.cancel();
    });

    test('cancels the subscription in the Core when cancelled', () async {
      final (stream, _) = await open();
      final subscription = stream.listen((_) {});
      final id = await answerOpen();
      await subscription.cancel();
      expect(channel.lastCall(r'$/cancel')['params'], {'id': id});
      channel.event(7, [
        {'n': 1},
      ]);
    });

    test('reads a large snapshot off the UI isolate', () async {
      final stream = client.watch<(int, String?), int>(
        'connection.watch',
        decodeSnapshot: (snapshot) => (
          (_object(snapshot)['items'] as List).length,
          Isolate.current.debugName,
        ),
        decodeEvent: (event) => event['n'] as int,
      );
      final opened = Completer<(int, String?)?>();
      final subscription = stream.listen((frame) {
        if (!opened.isCompleted) {
          opened.complete(frame.snapshot);
        }
      });
      await settle();
      channel.answerHello();
      await settle();
      final id = channel.lastCall('connection.watch')['id'];
      final items = List.generate(3000, (index) => 'connection-$index-padding');
      final frame = utf8.encode(
        json.encode({
          'jsonrpc': '2.0',
          'id': id,
          'result': {
            'sub': 7,
            'snapshot': {'items': items},
          },
        }),
      );
      expect(frame.length, greaterThan(coreOffloadBytes));
      channel.pushRaw(Uint8List.fromList(frame));

      final (count, isolateName) = (await opened.future)!;
      expect(count, 3000);
      expect(isolateName, isNot('main'));
      expect(channel.lastCall(r'$/credit')['params'], {'sub': 7, 'n': 4});
      await subscription.cancel();
    });

    List<List<int>> eventsOf(List<WatchFrame<JsonMap, int>> frames) => [
      for (final frame in frames)
        if (frame.events.isNotEmpty) frame.events,
    ];

    final padding = 'x' * coreEventOffloadBytes;

    Future<void> until(bool Function() done) async {
      while (!done()) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    test('decodes a large event off the UI isolate and takes what follows '
        'after it', () async {
      final (stream, _) = await open();
      final frames = <WatchFrame<JsonMap, int>>[];
      final subscription = stream.listen(frames.add);
      await answerOpen();
      var answered = false;
      final call = client
          .call<Object?>('engine.state', decode: (result) => result)
          .then((_) => answered = true);
      await settle();

      channel.event(7, [
        {'n': 1, 'padding': padding},
      ]);
      channel.event(7, [
        {'n': 2},
      ]);
      channel.answer(channel.lastCall('engine.state')['id'], null);
      await _runMicrotasks();

      expect(eventsOf(frames), isEmpty);
      expect(answered, isFalse);
      await call;
      expect(eventsOf(frames), [
        [1],
        [2],
      ]);
      await subscription.cancel();
    });

    test('a large frame it cannot read holds nothing back', () async {
      final (stream, _) = await open();
      final frames = <WatchFrame<JsonMap, int>>[];
      final subscription = stream.listen(frames.add);
      await answerOpen();

      channel.pushRaw(Uint8List.fromList(utf8.encode(padding)));
      channel.event(7, [
        {'n': 2},
      ]);
      await until(() => eventsOf(frames).isNotEmpty);

      expect(eventsOf(frames), [
        [2],
      ]);
      await subscription.cancel();
    });

    test('runs decodeEvent off the UI isolate for a large event', () async {
      final frames = <WatchFrame<JsonMap, (int, String?)>>[];
      final subscription = client
          .watch<JsonMap, (int, String?)>(
            'traffic.watch',
            decodeSnapshot: _object,
            decodeEvent: _eventWithIsolate,
          )
          .listen(frames.add);
      await settle();
      channel.answerHello();
      await settle();
      channel.answer(channel.lastCall('traffic.watch')['id'], {'sub': 7});
      await settle();

      channel.push({
        'jsonrpc': '2.0',
        'method': r'$/event',
        'params': {
          'sub': 7,
          'dropped': 3,
          'data': [
            {'n': 42, 'padding': padding},
          ],
        },
      });
      await until(() => frames.any((frame) => frame.events.isNotEmpty));

      final batch = frames.last;
      expect(batch.dropped, 3);
      expect(batch.events, hasLength(1));
      expect(batch.events.single.$1, 42);
      expect(batch.events.single.$2, isNot(Isolate.current.debugName));
      await subscription.cancel();
    });

    test(
      'falls back when a large event decoder cannot cross isolates',
      () async {
        final unsendable = ReceivePort();
        addTearDown(unsendable.close);
        final frames = <WatchFrame<JsonMap, int>>[];
        final subscription = client
            .watch<JsonMap, int>(
              'traffic.watch',
              decodeSnapshot: _object,
              decodeEvent: (event) {
                unsendable.sendPort;
                return event['n'] as int;
              },
            )
            .listen(frames.add);
        await settle();
        channel.answerHello();
        await settle();
        channel.answer(channel.lastCall('traffic.watch')['id'], {'sub': 7});
        await settle();

        channel.event(7, [
          {'n': 9, 'padding': padding},
        ]);
        channel.event(7, [
          {'n': 10},
        ]);
        await until(() => eventsOf(frames).any((batch) => batch.contains(10)));

        expect(eventsOf(frames), [
          [9],
          [10],
        ]);
        await subscription.cancel();
      },
    );

    test(
      'keeps valid items when one item in a large event fails to decode',
      () async {
        final (stream, _) = await open();
        final frames = <WatchFrame<JsonMap, int>>[];
        final subscription = stream.listen(frames.add);
        await answerOpen();

        channel.event(7, [
          {'n': 1, 'padding': padding},
          {'n': 'bad'},
          {'n': 3},
        ]);
        await until(() => eventsOf(frames).isNotEmpty);

        expect(eventsOf(frames), [
          [1, 3],
        ]);
        await subscription.cancel();
      },
    );

    test('handles a large resync event decoded off the UI isolate', () async {
      final (stream, _) = await open();
      final frames = <WatchFrame<JsonMap, int>>[];
      final subscription = stream.listen(frames.add);
      await answerOpen();

      channel.push({
        'jsonrpc': '2.0',
        'method': r'$/event',
        'params': {'sub': 7, 'resync': true, 'padding': padding},
      });
      await until(() => channel.calls('traffic.watch').length == 2);
      channel.answer(channel.calls('traffic.watch').last['id'], {
        'sub': 8,
        'snapshot': {'total': 5},
      });
      await settle();

      expect(frames.last.snapshot, {'total': 5});
      expect(frames.last.resynced, isTrue);
      await subscription.cancel();
    });

    test(
      'drops an in-flight large event when the watch is cancelled',
      () async {
        final (stream, _) = await open();
        final frames = <WatchFrame<JsonMap, int>>[];
        final subscription = stream.listen(frames.add);
        await answerOpen();
        final creditsBefore = channel.calls(r'$/credit').length;

        channel.event(7, [
          {'n': 1, 'padding': padding},
        ]);
        await subscription.cancel();
        final call = client.call<Object?>(
          'engine.state',
          decode: (result) => result,
        );
        await settle();
        channel.answer(channel.lastCall('engine.state')['id'], null);
        await call;

        expect(eventsOf(frames), isEmpty);
        expect(channel.calls(r'$/credit').length, creditsBefore);
      },
    );

    group('encoded', () {
      Future<(List<WatchFrame<EncodedSnapshot, int>>, List<Object>, int)>
      listen() async {
        final frames = <WatchFrame<EncodedSnapshot, int>>[];
        final errors = <Object>[];
        final subscription = client
            .watchEncoded<int>(
              'traffic.watch',
              decodeEvent: (event) => event['n'] as int,
            )
            .listen(frames.add, onError: errors.add);
        addTearDown(subscription.cancel);
        await settle();
        channel.answerHello();
        await settle();
        final id = channel.lastCall('traffic.watch')['id'] as int;
        return (frames, errors, id);
      }

      for (final (size, text) in [
        ('small', 'x'),
        ('large', 'x' * coreOffloadBytes),
      ]) {
        test('takes the sub off a $size answer and leaves the snapshot to '
            'its reader', () async {
          final (frames, _, id) = await listen();

          channel.answer(id, {
            'sub': 7,
            'snapshot': {'text': text},
          });
          await settle();
          channel.event(7, [
            {'n': 1},
          ]);

          expect(channel.lastCall(r'$/credit')['params'], {'sub': 7, 'n': 4});
          expect(frames.first.snapshot!.decode(), {'text': text});
          expect(frames.last.events, [1]);
        });
      }

      test('reports the error the Core answers with', () async {
        final (frames, errors, id) = await listen();

        channel.fail(id, {
          'code': -32000,
          'message': 'no',
          'data': {'kind': 'unsupported'},
        });
        await settle();

        expect((errors.single as CoreMethodException).code, 'unsupported');
        expect(frames, isEmpty);
      });

      test('fails on an answer with no snapshot after its sub', () async {
        final (frames, errors, id) = await listen();

        channel.answer(id, {'sub': 7});
        await settle();

        expect((errors.single as CoreMethodException).code, 'invalid_response');
        expect(frames, isEmpty);
        expect(channel.calls(r'$/cancel').map((call) => call['params']), [
          {'id': id},
        ]);
      });
    });

    test('opens again after a resync and says so', () async {
      final (stream, _) = await open();
      final frames = <WatchFrame<JsonMap, int>>[];
      final subscription = stream.listen(frames.add);
      await answerOpen();
      channel.push({
        'jsonrpc': '2.0',
        'method': r'$/event',
        'params': {'sub': 7, 'resync': true},
      });
      await Future<void>.delayed(const Duration(milliseconds: 120));
      final reopened = channel.calls('traffic.watch').last;
      expect(channel.calls('traffic.watch'), hasLength(2));
      channel.answer(reopened['id'], {
        'sub': 8,
        'snapshot': {'total': 9},
      });
      await settle();
      expect(frames.last.snapshot, {'total': 9});
      expect(frames.last.resynced, isTrue);
      channel.event(8, [
        {'n': 5},
      ]);
      expect(frames.last.events, [5]);
      await subscription.cancel();
    });

    test('ends with an error when the session is lost', () async {
      final (stream, _) = await open();
      final errors = <Object>[];
      final done = Completer<void>();
      stream.listen((_) {}, onError: errors.add, onDone: done.complete);
      await answerOpen();
      unawaited(channel.close());
      await done.future;
      expect(errors.single, isA<CoreMethodException>());
    });

    test(
      'ends with an error when its open is above the session limit',
      () async {
        final (stream, _) = await open(params: {'filter': 'x' * 200});
        final errors = <Object>[];
        stream.listen((_) {}, onError: errors.add);
        await settle();
        channel.answerHello(extra: _limits(200));
        await settle();
        expect(
          (errors.single as CoreMethodException).code,
          'payload_too_large',
        );
        expect(channel.calls('traffic.watch'), isEmpty);
      },
    );

    for (final (size, snapshot) in [
      ('small', 'x'),
      ('large', 'x' * coreOffloadBytes),
    ]) {
      test('cancels in the Core an open whose $size answer it cannot '
          'read', () async {
        final (stream, _) = await open();
        final failed = Completer<Object>();
        stream.listen((_) {}, onError: failed.complete);

        final id = await answerOpen(snapshot: snapshot);

        expect(
          (await failed.future as CoreMethodException).code,
          'invalid_response',
        );
        expect(channel.calls(r'$/cancel').map((call) => call['params']), [
          {'id': id},
        ]);
      });
    }

    test('reports a failed open as an error', () async {
      final (stream, _) = await open();
      final errors = <Object>[];
      stream.listen((_) {}, onError: errors.add);
      await settle();
      channel.answerHello();
      await settle();
      channel.fail(channel.lastCall('traffic.watch')['id'], {
        'code': -32000,
        'message': 'no',
        'data': {'kind': 'unsupported'},
      });
      await settle();
      expect((errors.single as CoreMethodException).code, 'unsupported');
    });

    test('ends with an error when the session is lost while it waits to '
        'open again after a resync', () async {
      final (stream, _) = await open();
      final errors = <Object>[];
      stream.listen((_) {}, onError: errors.add);
      await answerOpen();
      channel.push({
        'jsonrpc': '2.0',
        'method': r'$/event',
        'params': {'sub': 7, 'resync': true},
      });
      unawaited(channel.close());
      await settle();
      expect(errors.single, isA<CoreMethodException>());

      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(channel.calls('traffic.watch'), hasLength(1));
    });

    test('ends with an error as soon as the client closes while it waits '
        'for the Core', () async {
      final stream = client.watch<JsonMap, int>(
        'traffic.watch',
        decodeEvent: (event) => event['n'] as int,
      );
      final errors = <Object>[];
      stream.listen((_) {}, onError: errors.add);
      await settle();

      await client.close();
      await settle();

      expect(errors.single, isA<CoreMethodException>());
    });

    test('skips an event it cannot read and still gives the credit '
        'back', () async {
      final (stream, _) = await open();
      final frames = <WatchFrame<JsonMap, int>>[];
      final subscription = stream.listen(frames.add);
      await answerOpen();
      channel.event(7, [
        {'n': 'not a number'},
        {'n': 1},
      ]);
      channel.event(7, [
        {'n': 2},
      ]);
      expect(frames.map((frame) => frame.events), [
        isEmpty,
        [1],
        [2],
      ]);
      expect(channel.lastCall(r'$/credit')['params'], {'sub': 7, 'n': 2});
      await subscription.cancel();
    });
  });
}
