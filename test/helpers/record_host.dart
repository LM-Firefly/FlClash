import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:flutter_test/flutter_test.dart';

import '../core/api/fake_channel.dart';
import 'host.dart' show noRecords;

/// A host of which only the streams answer, with the records a test gives it.
final class RecordHost {
  final _channel = FakeFrameChannel();
  JsonMap kept = noRecords;

  /// The error that answers a check of a config, or null for one it takes.
  Future<JsonMap?> Function()? refusal;
  int _sub = 1;
  int? _open;

  RecordHost() {
    _channel.sentListener = _answer;
    host = AppHost(_channel, version: 'test');
    addTearDown(() => host = null);
  }

  bool get isRead => _open != null;

  int get reads => _channel.calls('records.watch').length;

  /// What the app gave it to keep.
  Iterable<Object?> get logged =>
      _channel.calls('records.log').map((call) => call['params']);

  int get checks => _channel.calls('resources.make_config').length;

  void tell(List<Object?> changes) => _channel.event(_open!, changes);

  /// As to one that fell too far behind.
  void resync() =>
      _channel.event(_open!, const [], extra: const {'resync': true});

  Future<void> _answer(JsonMap message) async {
    final id = message['id'];
    if (message case {
      'method': r'$/cancel',
      'params': {'id': final Object cancelled},
    } when cancelled == _channel.lastCall('records.watch')['id']) {
      _open = null;
    }
    if (id == null) {
      return;
    }
    if (message['method'] == 'resources.make_config') {
      if (await refusal?.call() case final error?) {
        return _channel.fail(id, error);
      }
    }
    _channel.answer(id, switch (message['method']) {
      'host.hello' => json.decode(
        File('services/host/tests/wire/hello.json').readAsStringSync(),
      ),
      'records.watch' => {'sub': _open = ++_sub, 'snapshot': kept},
      'delays.watch' => {'sub': ++_sub, 'snapshot': const <Object?>[]},
      final String method when method.endsWith('.watch') => {'sub': ++_sub},
      _ => const {'rev': 0, 'result': null},
    });
  }
}
