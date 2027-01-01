import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/api/dto.dart' show JsonMap;
import 'package:fl_clash/core/controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';

void main() {
  late CoreMocks mocks;
  late CoreController controller;
  late MockCoreApi api;

  setUpAll(() {
    registerFallbackValue(<JsonMap>[]);
  });

  setUp(() {
    mocks = coreMocks();
    controller = mocks.controller;
    api = mocks.api;
  });

  group('lifecycle methods', () {});

  group('init', () {
    late Directory home;

    setUp(() async {
      home = Directory.systemTemp.createTempSync('controller_init_test');
      await useAppPaths(home);
      for (final name in [MMDB, GEOSITE]) {
        File('${home.path}/$name').writeAsStringSync('geo');
      }
    });

    tearDown(() => home.deleteSync(recursive: true));
  });

  group('lists the Core is not asked for when empty', () {
    test('validateProxies', () async {
      expect(await controller.validateProxies(const []), isEmpty);
      verifyNever(() => api.validateProxies(any()));
    });

    test('validateFilters', () async {
      expect(await controller.validateFilters(const []), isEmpty);
      verifyNever(() => api.validateFilters(any()));
    });

    test('encodeShareLinks', () async {
      expect(await controller.encodeShareLinks(const []), isEmpty);
      verifyNever(() => api.encodeLinks(any()));
    });

    test('decodeShareLinks', () async {
      expect(await controller.decodeShareLinks(const []), isEmpty);
      verifyNever(() => api.decodeLinks(any()));
    });
  });

  group('lists the Core is asked for', () {
    test('validateProxies returns the issues by index', () async {
      final proxies = [
        {'name': 'a'},
      ];
      when(
        () => api.validateProxies(proxies),
      ).thenAnswer((_) async => {0: 'missing type'});

      expect(await controller.validateProxies(proxies), {0: 'missing type'});
    });

    test('validateFilters returns the issues by index', () async {
      when(
        () => api.validateFilters(['(']),
      ).thenAnswer((_) async => {0: 'bad regex'});

      expect(await controller.validateFilters(['(']), {0: 'bad regex'});
    });

    test('encodeShareLinks returns the links', () async {
      final proxies = [
        {'name': 'a'},
      ];
      when(() => api.encodeLinks(proxies)).thenAnswer((_) async => ['ss://a']);

      expect(await controller.encodeShareLinks(proxies), ['ss://a']);
    });

    test('decodeShareLinks returns the proxies of each line', () async {
      when(() => api.decodeLinks(['ss://a'])).thenAnswer(
        (_) async => [
          [
            {'name': 'a'},
          ],
        ],
      );

      expect(await controller.decodeShareLinks(['ss://a']), [
        [
          {'name': 'a'},
        ],
      ]);
    });
  });
}
