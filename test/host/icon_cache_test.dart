import 'dart:io';

import 'package:fl_clash/core/api/errors.dart';
import 'package:fl_clash/host/icon_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';

import '../helpers/app_paths.dart';
import '../helpers/host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory temp;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('icon_cache');
    temp = Directory(join(root.path, 'temp'))..createSync();
    addTearDown(() => root.deleteSync(recursive: true));
    await useAppPaths(root, temp: temp);
  });

  test('a stale icon shows first and stays when no newer one comes', () async {
    final state = await useTestHost();
    String keep(String text) =>
        (File(join(root.path, text))..writeAsStringSync(text)).path;
    state.run.answers['icons.get'] = (_) => {
      'file': keep('old'),
      'stale': true,
    };
    Future<List<String>> shown() =>
        readIcon('https://example.com/a').map(String.fromCharCodes).toList();

    state.run.answers['icons.refresh'] = (_) => keep('new');
    expect(await shown(), ['old', 'new']);
    state.run.answers['icons.refresh'] = (_) => null;
    expect(await shown(), ['old']);
    state.run.answers['icons.refresh'] = (_) =>
        throw const CoreMethodException(code: 'rejected', message: 'offline');
    expect(await shown(), ['old']);
  });

  test('the former cache goes, with the index that has the URLs', () async {
    for (final path in [
      'temp/libCachedImageData/icon.png',
      'libCachedImageData.db',
      'libCachedImageData.json',
      'database.sqlite',
      'temp/other',
    ]) {
      File(join(root.path, path)).createSync(recursive: true);
    }
    await deleteFormerIconCache();
    final left = root.listSync(recursive: true).whereType<File>();
    expect(left.map((file) => basename(file.path)).toSet(), {
      'database.sqlite',
      'other',
    });
  });
}
