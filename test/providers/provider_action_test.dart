import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/host.dart';

ExternalProvider _provider(
  String name, {
  int count = 1,
  ProviderKind kind = ProviderKind.proxy,
}) => providerOf({
  'name': name,
  'type': kind.wire,
  'vehicleType': 'HTTP',
  'count': count,
  'path': '',
  'updatedAt': DateTime.utc(2026).millisecondsSinceEpoch,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CoreMocks mocks;

  useTemporaryAppPaths();

  setUpAll(() => loadAppLocalizations(const Locale('en')));

  setUp(() => mocks = coreMocks());

  ProviderContainer buildContainer() {
    final container = ProviderContainer(
      overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
    );
    addTearDown(container.dispose);
    return container;
  }

  ProxiesAction actionOf(ProviderContainer container) =>
      container.read(proxiesActionProvider.notifier);

  group('updateProvider', () {
    test(
      'stores the refreshed provider and clears the updating flag',
      () async {
        final store = await useTestHost();
        final refreshed = _provider('geo', count: 5);
        final release = Completer<void>();
        store.run.answers['resources.update_provider'] = (_) => release.future;
        when(
          () => mocks.api.provider('geo', ProviderKind.proxy),
        ).thenAnswer((_) async => refreshed);
        final container = buildContainer();
        container.read(providersProvider.notifier).value = [_provider('geo')];

        final update = actionOf(
          container,
        ).updateProvider(_provider('geo'), showLoading: true);

        expect(
          container.read(isUpdatingProvider('provider_Proxy_geo')),
          isTrue,
        );

        release.complete();
        await update;

        expect(container.read(providersProvider), [refreshed]);
        expect(
          container.read(isUpdatingProvider('provider_Proxy_geo')),
          isFalse,
        );
      },
    );

    hostWidgets('a core disconnect clears the provider updating state', (
      tester,
    ) async {
      final release = Completer<void>();
      widgetStore.run.answers['resources.update_provider'] = (_) =>
          release.future;
      when(
        () => mocks.api.provider('geo', ProviderKind.proxy),
      ).thenAnswer((_) async => _provider('geo'));
      final container = buildContainer();
      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;

      final update = actionOf(
        container,
      ).updateProvider(_provider('geo'), showLoading: true);

      expect(container.read(isUpdatingProvider('provider_Proxy_geo')), isTrue);

      container.read(coreStatusProvider.notifier).value =
          CoreStatus.disconnected;
      await tester.pump();

      expect(container.read(isUpdatingProvider('provider_Proxy_geo')), isFalse);

      release.complete();
      await update;
      await tester.pump(Duration.zero);
    });

    test('surfaces the core error without storing a provider', () async {
      final store = await useTestHost();
      store.run.answers['resources.update_provider'] = (_) =>
          throw const CoreMethodException(
            code: 'rejected',
            message: 'update failed',
          );
      final container = buildContainer();

      await expectLater(
        actionOf(container).updateProvider(_provider('geo'), showLoading: true),
        throwsA(isA<CoreMethodException>()),
      );

      expect(container.read(providersProvider), isEmpty);
      expect(container.read(isUpdatingProvider('provider_Proxy_geo')), isFalse);
      verifyNever(() => mocks.api.provider(any(), any()));
    });
  });

  test('of two providers with one name, only the one asked for is updated, '
      'loaded, read back and marked', () async {
    final store = await useTestHost();
    for (final kind in ProviderKind.values) {
      when(
        () => mocks.api.provider('both', kind),
      ).thenAnswer((_) async => _provider('both', count: 5, kind: kind));
    }
    for (final kind in ProviderKind.values) {
      final asked = _provider('both', kind: kind);
      final other = _provider(
        'both',
        kind: ProviderKind.values.firstWhere((it) => it != kind),
      );
      final container = buildContainer();
      final given = {'name': 'both', 'type': kind.wire};
      for (final (method, params, act) in [
        (
          'resources.update_provider',
          given,
          () => actionOf(container).updateProvider(asked, showLoading: true),
        ),
        (
          'resources.side_load',
          {...given, 'data': 'text'},
          () => actionOf(
            container,
          ).sideLoadExternalProvider(asked, 'text', showLoading: true),
        ),
      ]) {
        final release = Completer<void>();
        store.run.answers[method] = (_) => release.future;
        container.read(providersProvider.notifier).value = [other, asked];
        final acting = act();
        bool isMarked(ExternalProvider it) =>
            container.read(isUpdatingProvider(it.updatingKey));
        expect((isMarked(asked), isMarked(other)), (true, false));
        release.complete();
        await acting;
        expect(store.given(method).last, params);
        expect(container.read(providersProvider), [
          other,
          _provider('both', count: 5, kind: kind),
        ]);
      }
    }
  });

  group('sideLoadExternalProvider', () {
    test('stores the provider after a successful side load', () async {
      final store = await useTestHost();
      final refreshed = _provider('rules', count: 3);
      final release = Completer<void>();
      store.run.answers['resources.side_load'] = (_) => release.future;
      when(
        () => mocks.api.provider('rules', ProviderKind.proxy),
      ).thenAnswer((_) async => refreshed);
      final container = buildContainer();
      container.read(providersProvider.notifier).value = [_provider('rules')];

      final sideLoad = actionOf(container).sideLoadExternalProvider(
        _provider('rules'),
        'payload',
        showLoading: true,
      );

      expect(
        container.read(isUpdatingProvider('provider_Proxy_rules')),
        isTrue,
      );

      release.complete();
      await sideLoad;

      expect(container.read(providersProvider), [refreshed]);
      expect(
        container.read(isUpdatingProvider('provider_Proxy_rules')),
        isFalse,
      );
    });

    test('surfaces the core error and skips the refresh', () async {
      final store = await useTestHost();
      store.run.answers['resources.side_load'] = (_) =>
          throw const CoreMethodException(
            code: 'rejected',
            message: 'invalid payload',
          );
      final container = buildContainer();

      await expectLater(
        actionOf(container).sideLoadExternalProvider(_provider('rules'), 'bad'),
        throwsA(isA<CoreMethodException>()),
      );
      verifyNever(() => mocks.api.provider(any(), any()));
    });
  });
}
