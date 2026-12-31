import 'dart:async';
import 'dart:math';

import 'package:fl_clash/host/host_cache.dart';
import 'package:fl_clash/host/host_client.dart';
import 'package:flutter_test/flutter_test.dart';

import '../core/api/fake_channel.dart';

final _number = HostTopic<int>('number', (json) => json as int);

/// Answers as `services/host` does: commands in turn, and one update holding
/// the latest value for each batch of credit.
class _Host {
  final FakeFrameChannel channel;
  final List<Map<String, Object?>> _calls = [];
  final List<void Function()> _answers = [];
  int rev = 1;
  int number = 0;
  int? _sub;
  int _credit = 0;
  int _sent = 0;

  _Host(this.channel) {
    channel.sentListener = _receive;
  }

  void _receive(Map<String, Object?> call) {
    final params = call['params'] as Map?;
    switch (call['method']) {
      case 'host.hello':
        channel.answer(call['id'], {
          'protocol': 1,
          'client': 1,
          'limits': {'maxMessage': 1 << 20, 'maxBatchBytes': 51200},
        });
      case 'state.watch':
        _sub = call['id']! as int;
        _credit = params!['credit'] as int? ?? 0;
        channel.answer(call['id'], {'sub': _sub, 'snapshot': _take()});
      case r'$/credit':
        if (params!['sub'] == _sub) _credit += params['n'] as int;
      case 'number.set':
        _calls.add(call);
    }
  }

  Map<String, Object?> _take() {
    _sent = rev;
    return {
      'rev': rev,
      'topics': {'number': number},
    };
  }

  void set(int value) {
    if (value != number) rev++;
    number = value;
  }

  void work(Random random) {
    if (_calls.isEmpty) return;
    final call = _calls.removeAt(0);
    if (random.nextInt(4) == 0) {
      _answers.add(
        () => channel.fail(call['id'], {
          'code': -32016,
          'message': 'disk full',
          'data': {'kind': 'unavailable'},
        }),
      );
      return;
    }
    final asked = (call['params']! as Map)['value'] as int;
    set(random.nextInt(4) == 0 ? number : asked);
    final answered = rev;
    _answers.add(
      () => channel.answer(call['id'], {'rev': answered, 'result': null}),
    );
  }

  void answer() {
    if (_answers.isNotEmpty) _answers.removeAt(0)();
  }

  void update() {
    if (_sub case final sub? when _credit > 0 && _sent < rev) {
      _credit--;
      channel.event(sub, [_take()]);
    }
  }

  void settle(Random random) {
    while (_calls.isNotEmpty) {
      work(random);
    }
    while (_answers.isNotEmpty) {
      answer();
    }
    update();
  }
}

void main() {
  for (var seed = 0; seed < 60; seed++) {
    test('whatever happens, it ends with what the host says ($seed)', () async {
      final random = Random(seed);
      final channel = FakeFrameChannel();
      final host = _Host(channel);
      final client = HostClient(channel, clientVersion: '1.0.0');
      addTearDown(client.close);
      final cache = HostCache(client, [_number]);
      final value = cache.of(_number);
      unawaited(cache.follow().catchError((_) {}));
      await pumpEventQueue();
      for (var step = 0; step < 80; step++) {
        switch (random.nextInt(9)) {
          case 0 || 1 || 2:
            final asked = random.nextInt(100);
            unawaited(
              cache
                  .change(value, (_) => asked, (
                    method: 'number.set',
                    params: {'value': asked},
                    decode: (_) {},
                  ))
                  .catchError((_) {}),
            );
            expect(value.value, asked);
          case 3 || 4:
            host.work(random);
          case 5 || 6:
            host.answer();
          case 7:
            host.update();
          case 8:
            host.set(random.nextInt(100));
        }
        await pumpEventQueue(times: random.nextInt(4));
      }

      for (var round = 0; round < 3; round++) {
        await pumpEventQueue();
        host.settle(random);
      }
      await pumpEventQueue();
      expect(value.value, host.number);

      host.set(host.number + 1);
      host.update();
      await pumpEventQueue();
      expect(value.value, host.number, reason: 'no edit is left over it');
    });
  }
}
