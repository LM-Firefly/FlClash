import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/core/api/dto.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/run.dart';
import 'package:flutter_test/flutter_test.dart';

import '../core/api/fake_channel.dart';
import '../helpers/app_paths.dart';
import '../helpers/host.dart';

void main() {
  useTemporaryAppPaths();

  test('the app opens from the first snapshot the host sends', () async {
    Object? wire(String name) => json.decode(
      File('services/host/tests/wire/$name.json').readAsStringSync(),
    );
    final first = wire('first')! as JsonMap;
    final channel = FakeFrameChannel();
    channel.sentListener = (message) async {
      await pumpEventQueue();
      final result = switch (message['method']) {
        'host.hello' => wire('hello'),
        'state.watch' => {'sub': 1, 'snapshot': first},
        'settings.flush' => {'rev': first['rev'], 'result': null},
        _ => null,
      };
      if (result != null) {
        channel.answer(message['id'], result);
      }
    };
    final host = AppHost(channel, version: '1.0.0');
    addTearDown(host.close);

    await host.open().timeout(const Duration(seconds: 5));
    expect(host.cache.of(runTopic).value?.running, isFalse);
  });

  test('a watch reads nothing while its page is covered, and once '
      'after', () async {
    final state = await useTestHost();
    var reads = 0;
    final seen = <int>[];
    final watch = host.watchUsage(() async => ++reads).listen(seen.add);
    addTearDown(watch.cancel);
    await pumpEventQueue();
    expect(seen, [1]);

    watch.pause();
    for (var write = 0; write < 3; write++) {
      await state.putUsage([]);
      await pumpEventQueue();
    }
    expect(reads, 1);

    watch.resume();
    await pumpEventQueue();
    expect(seen, [1, 2]);

    watch.pause();
    watch.resume();
    await pumpEventQueue();
    expect(reads, 2);
  });
}
