import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/core/tunnel/core_tunnel.dart';
import 'package:fl_clash/core/tunnel/host.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/host_channel.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/providers/app_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';

import '../core/api/fake_channel.dart';
import '../helpers/app_paths.dart';
import '../helpers/fake_tunnel.dart';
import '../helpers/host.dart';
import '../helpers/phone.dart';
import '../helpers/preferences.dart';
import '../plugins/code_forge/support.dart' show initEditorNative;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory home;

  setUpAll(() async {
    runAsPhone();
    home = Directory.systemTemp.createTempSync('flclash-app-data-');
    await useAppPaths(home);
  });

  tearDownAll(() {
    if (home.existsSync()) home.deleteSync(recursive: true);
  });

  test('clears what a startup failure left behind without the Core', () async {
    await mockPreferences({'version': 7});
    final databaseFile = File(join(home.path, 'database.sqlite'))
      ..writeAsStringSync('not a database');
    final profilesDir = Directory(join(await appPath.profilesPath, '1'))
      ..createSync(recursive: true);
    final script = File(await appPath.getScriptPath('5'))
      ..createSync(recursive: true);
    await expectLater(useTestHost(), throwsA(isA<CoreMethodException>()));

    await clearAppData();

    expect(await preferences.hosted(), isEmpty);
    expect(
      databaseFile.existsSync(),
      isFalse,
      reason:
          'a database that does not open is '
          'the file most likely to be why startup failed',
    );
    expect(profilesDir.parent.existsSync(), isFalse);
    expect(script.existsSync(), isFalse);
  });

  test('clears settings that cannot be read, and all else', () async {
    final store = await mockUnreadablePreferences();
    final databaseFile = File(join(home.path, 'database.sqlite'))
      ..writeAsStringSync('');
    await initEditorNative();
    host = null;
    addTearDown(() => host = null);
    await startHost();
    await expectLater(host.open(), throwsA(isA<CoreMethodException>()));

    await clearAppData();

    expect(store.isCleared, isTrue);
    expect(databaseFile.existsSync(), isFalse);
  });

  test(
    'asks nothing of the host before what the app kept is cleared',
    () async {
      final store = await mockUnreadablePreferences();
      final sent = <bool>[];
      final channel = FakeFrameChannel();
      channel.sentListener = (message) {
        sent.add(store.isCleared);
        channel.fail(message['id'], {
          'code': -32011,
          'message': 'in use',
          'data': {'kind': 'unavailable', 'reason': 'storage'},
        });
      };
      host = AppHost(channel, version: 'test');
      addTearDown(() => host = null);

      store.clears = false;
      await expectLater(clearAppData(), throwsStateError);
      expect(sent, isEmpty);

      store.clears = true;
      await expectLater(clearAppData(), throwsA(isA<CoreMethodException>()));
      expect(sent, [true]);
    },
  );

  test('fails when no host can start', () async {
    await mockPreferences();
    final file = File(join(home.path, 'no directory'))..createSync();
    addTearDown(file.deleteSync);
    await useAppPaths(Directory(file.path));
    addTearDown(() => useAppPaths(home));
    host = null;

    await expectLater(clearAppData(), throwsA(anything));
  });

  test(
    'does not wait for a watcher of the usage database paused with its page',
    () async {
      await mockPreferences();
      await useTestHost();
      final read = Completer<void>();
      final watcher = host
          .watchUsage(() => host.client.usageRecorded())
          .listen((_) => read.complete());
      addTearDown(watcher.cancel);
      await read.future;
      watcher.pause();

      await clearAppData().timeout(const Duration(seconds: 5));

      for (final path in [
        join(home.path, 'database.sqlite'),
        join(home.path, 'usage.sqlite'),
      ]) {
        expect(File(path).existsSync(), isFalse);
      }
    },
  );

  group('a Core in an extension', () {
    late FakeTunnelHost host;
    late File header;
    late Directory bodies;

    setUp(() async {
      await mockPreferences({'version': 7});
      await useTestHost();
      host = tunnelHost = FakeTunnelHost(connectedAt(1));
      addTearDown(() => tunnelHost = null);
      header = File(join(home.path, 'accepted.json'))..writeAsStringSync('{}');
      bodies = Directory(join(home.path, 'accepted'))..createSync();
    });

    test('forgets the config it could start by itself', () async {
      await clearAppData();

      expect((host.stops, host.clears), (1, 1));
      expect(header.existsSync(), isFalse);
      expect(bodies.existsSync(), isFalse);
      expect(await preferences.hosted(), isEmpty);
    });

    test('keeps everything while it goes on running', () async {
      host.stopError = const TunnelStopTimeout();

      await expectLater(clearAppData(), throwsA(isA<TunnelStopTimeout>()));

      expect(header.existsSync(), isTrue);
      expect(await preferences.hosted(), {'version': 7});
    });
  });
}
