import 'dart:io';

import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/core/tunnel/core_tunnel.dart';
import 'package:fl_clash/core/tunnel/snapshot_host.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';

import '../helpers/app_paths.dart';
import '../helpers/fake_tunnel.dart';

void main() {
  late Directory app;
  late Directory shared;
  final home = AppPath.homeDirectory;

  setUp(() {
    app = Directory.systemTemp.createTempSync('path_roots_app');
    shared = Directory.systemTemp.createTempSync('path_roots_shared');
  });

  tearDown(() {
    AppPath.homeDirectory = home;
    tunnelHost = null;
    app.deleteSync(recursive: true);
    shared.deleteSync(recursive: true);
  });

  Future<List<String>> appOwned() => Future.wait([
    appPath.dataDirPath.then((path) => join(path, 'database.sqlite')),
  ]);

  Future<List<String>> coreRead() => Future.wait([
    appPath.homeDirPath,
    appPath.profilesPath,
    appPath.getProfilePath('7'),
    appPath.scriptsDirPath,
    appPath.ruleProviderCacheDirPath,
  ]);

  test('an extension platform shares the Core home and nothing else', () async {
    useTunnelPlatform(FakeTunnelPlatform(shared.path));
    await useAppPaths(app);

    expect(tunnelHost, isA<SnapshotTunnelHost>());
    final homePath = join(shared.path, 'home');
    expect(await appPath.homeDirPath, homePath);
    for (final path in await coreRead()) {
      expect(
        path == homePath || isWithin(homePath, path),
        isTrue,
        reason: path,
      );
    }
    for (final path in await appOwned()) {
      expect(dirname(path), app.path);
    }
  });

  test('a portable copy keeps its data and its cache in its folder', () async {
    await useAppPaths(app);
    final data = join(shared.path, 'user');
    final cache = join(shared.path, 'cache');
    appPath.keepIn(data: data, cache: cache);

    expect(await appPath.cacheDirPath, cache);
    expect(await appPath.tempDirPath, join(data, 'temp'));
    for (final path in [...await appOwned(), ...await coreRead()]) {
      expect(path == data || isWithin(data, path), isTrue, reason: path);
    }
  });

  test('the other platforms keep one directory for both', () async {
    await useAppPaths(app);

    expect(await appPath.homeDirPath, app.path);
    for (final path in [...await appOwned(), ...await coreRead()]) {
      expect(
        path == app.path || isWithin(app.path, path),
        isTrue,
        reason: path,
      );
    }
  });
}
