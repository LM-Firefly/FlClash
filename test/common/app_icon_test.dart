import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:fl_clash/common/app_icon.dart';
import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:system/system.dart';

class _Apps extends Fake implements InstalledAppsApi {
  _Apps(this._iconFile);

  final Future<String> Function(String packageName) _iconFile;

  @override
  Future<String> iconFile(String packageName) => _iconFile(packageName);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an app is known by its executable, else by its package', () {
    expect(
      appIconIdOf(
        const Metadata(
          process: 'Google Chrome Helper',
          processPath: '/Applications/Google Chrome.app/Contents/MacOS/x',
        ),
      ),
      '/Applications/Google Chrome.app/Contents/MacOS/x',
    );
    expect(appIconIdOf(const Metadata(process: 'com.a')), 'com.a');
    expect(appIconIdOf(const Metadata()), isEmpty);
  });

  group('AndroidAppIconSource', () {
    test('requests every package icon from Android only once', () async {
      var asked = 0;
      final source = AndroidAppIconSource(
        _Apps((name) async {
          asked++;
          return '/icons/$name.png';
        }),
      );
      final results = await Future.wait([
        source.getPackageIcon('com.a'),
        source.getPackageIcon('com.a'),
      ]);
      final cached = await source.getPackageIcon('com.a');

      expect(asked, 1);
      expect(results.first, isNotNull);
      expect(cached, same(results.first));
      expect(source.getCachedPackageIcon('com.a'), same(results.first));

      await source.getPackageIcon('com.b');

      expect(asked, 2);
    });

    test('an icon that cannot be had falls back to the default one', () async {
      final asked = <String>[];
      final source = AndroidAppIconSource(
        _Apps((name) async {
          asked.add(name);
          return name.isEmpty
              ? '/icons/default_icon.webp'
              : throw PlatformException(code: 'unavailable');
        }),
      );

      final fallback = await source.getPackageIcon('com.a');
      final defaultIcon = await source.getPackageIcon('');

      expect(fallback, isNotNull);
      expect(fallback, same(defaultIcon));
      expect(asked, ['com.a', '']);

      expect(await source.getPackageIcon('com.b'), same(defaultIcon));
      expect(asked, ['com.a', '', 'com.b']);
    });

    test('a package Android answers with the default icon has none of its '
        'own', () async {
      final source = AndroidAppIconSource(
        _Apps(
          (name) async => name == 'com.own'
              ? '/icons/com.own.webp'
              : '/icons/default_icon.webp',
        ),
      );

      expect(source.getCachedOwnPackageIcon('com.own'), isNull);
      final own = await source.getOwnPackageIcon('com.own');
      expect(own, isNotNull);
      expect(own, isNot(await source.getPackageIcon('')));
      expect(source.getCachedOwnPackageIcon('com.own')?.icon, same(own));

      expect(source.getCachedOwnPackageIcon('com.gone'), isNull);
      expect(await source.getOwnPackageIcon('com.gone'), isNull);
      expect(source.getCachedOwnPackageIcon('com.gone'), isNotNull);
      expect(source.getCachedOwnPackageIcon('com.gone')?.icon, isNull);
      expect(await source.getOwnPackageIcon(''), isNull);
    });

    test('asks for a bounded number of icons at a time', () async {
      var inFlight = 0;
      var peak = 0;
      final release = Completer<void>();
      final source = AndroidAppIconSource(
        _Apps((name) async {
          inFlight++;
          peak = max(peak, inFlight);
          await release.future;
          inFlight--;
          return '/icons/$name.png';
        }),
      );
      final icons = Future.wait([
        for (var i = 0; i < maxConcurrentIconLoads * 2; i++)
          source.getPackageIcon('com.$i'),
      ]);
      await pumpEventQueue();

      expect(inFlight, maxConcurrentIconLoads);

      release.complete();

      expect(await icons, everyElement(isNotNull));
      expect(peak, maxConcurrentIconLoads);
    });

    test('caches a failed lookup', () async {
      var asked = 0;
      final source = AndroidAppIconSource(
        _Apps((_) async {
          asked++;
          throw PlatformException(code: 'unavailable');
        }),
      );

      expect(await source.getPackageIcon('com.a'), isNull);
      expect(await source.getPackageIcon('com.a'), isNull);
      expect(await source.getPackageIcon(''), isNull);
      expect(asked, 2);
    });
  });

  group('DesktopAppIconSource', () {
    late List<(String, int, String)> calls;
    late DesktopAppIconSource source;

    setUp(() {
      calls = [];
      source = DesktopAppIconSource(
        cacheDir: Future.value('/cache/app_icons'),
        render: (path, size, cacheDir) async {
          calls.add((path, size, cacheDir));
          return switch (path) {
            '' => '/cache/app_icons/default.png',
            '/usr/bin/curl' => null,
            _ => '/cache/app_icons${path.hashCode}.png',
          };
        },
      );
    });

    test('maps a process path to the rendered file once', () async {
      final icon = await source.getPackageIcon('/Applications/A.app/a');
      await source.getPackageIcon('/Applications/A.app/a');

      expect(icon, isA<FileImage>());
      expect(calls, hasLength(1));
      final (path, size, cacheDir) = calls.single;
      expect(path, '/Applications/A.app/a');
      expect(size, greaterThanOrEqualTo(appIconExtent.ceil()));
      expect(cacheDir, '/cache/app_icons');
      expect(source.getCachedPackageIcon('/Applications/A.app/a'), same(icon));
    });

    test('a process without an icon of its own gets none as its own', () async {
      final generic = await source.getPackageIcon('');

      expect(await source.getPackageIcon('/usr/bin/curl'), same(generic));
      expect(await source.getOwnPackageIcon('/usr/bin/curl'), isNull);
      expect(source.getCachedOwnPackageIcon('/usr/bin/curl')?.icon, isNull);
      expect(
        await source.getOwnPackageIcon('/Applications/A.app/a'),
        isNot(same(generic)),
      );
    });

    test('a failing render falls back without throwing', () async {
      final failing = DesktopAppIconSource(
        cacheDir: Future.value('/cache'),
        render: (_, _, _) => Future.error(const FileSystemException('denied')),
      );

      expect(await failing.getPackageIcon('/x'), isNull);
      expect(await failing.getOwnPackageIcon('/x'), isNull);
    });
  });
}
