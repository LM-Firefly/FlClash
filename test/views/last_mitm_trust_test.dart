import 'dart:async';
import 'dart:convert';

import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/generated/host_api.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/mitm_certificate.dart';
import 'package:fl_clash/views/dashboard/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/core_mocks.dart';
import '../helpers/host.dart';
import '../helpers/host_scaffold.dart';
import '../helpers/mitm_fakes.dart';
import '../helpers/test_app.dart';

typedef _Shown = (String decryption, String capture, String? row);

void main() {
  late ProviderContainer container;
  late FakeMitmTrustStore store;
  late Completer<MitmCertificate?> ca;

  String textOf(WidgetTester tester, Finder item, String title) => tester
      .widgetList<Text>(find.descendant(of: item, matching: find.byType(Text)))
      .map((text) => text.data!)
      .singleWhere((text) => text != title);

  _Shown shown(WidgetTester tester) {
    final l = currentAppLocalizations;
    final cards = find.byType(DashboardSwitchCard);
    return (
      textOf(tester, cards.first, l.httpsDecryption),
      textOf(tester, cards.last, l.httpCapture),
      find.byType(MitmCertificateItem).evaluate().isEmpty
          ? null
          : textOf(tester, find.byType(MitmCertificateItem), l.certificate),
    );
  }

  Future<void> put(String key, String value) =>
      host.client.send(HostApi.rememberedPut(key: key, value: value));

  Future<void> hold(MitmTrust trust) => put(
    'mitm_trust',
    json.encode({'ca': testMitmCertificate.fingerprint, 'trust': trust.name}),
  );

  Object? held() {
    final text = host.cache.of(rememberedTopic).value!['mitm_trust'];
    return text == null ? null : (json.decode(text) as Map)['trust'];
  }

  int writes() => widgetStore.channel.calls
      .where((call) => call.$1 == 'remembered.put')
      .where((call) => '${call.$2}'.contains('mitm_trust'))
      .length;

  Future<List<_Shown>> open(
    WidgetTester tester, {
    MitmTrust found = MitmTrust.ready,
    List<String> hostname = const ['a.test'],
    Stream<List<MitmModule>>? modules,
    bool hasRow = true,
  }) async {
    store = FakeMitmTrustStore(found)..look = Completer();
    ca = Completer();
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        coreHandlerProvider.overrideWithValue(coreMocks().controller),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connecting),
        mitmCaProvider.overrideWithBuild((_, _) => ca.future),
        mitmTrustStoreProvider.overrideWithValue(store),
        if (modules != null)
          mitmModulesProvider.overrideWithBuild((_, _) => modules),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.listen(patchClashConfigProvider, (_, _) {});
    container
        .read(patchClashConfigProvider.notifier)
        .update(
          (state) => state.copyWith(
            mitm: state.mitm.copyWith(
              enable: true,
              capture: true,
              hostname: hostname,
            ),
          ),
        );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: HostScaffold(
            body: ListView(
              children: [
                const DashboardSwitchCard(DashboardSwitchKind.httpsDecryption),
                const DashboardSwitchCard(DashboardSwitchKind.httpCapture),
                if (hasRow) const MitmCertificateItem(isAndroid: false),
              ],
            ),
          ),
        ),
      ),
    );
    return [shown(tester)];
  }

  Future<void> watch(WidgetTester tester, List<_Shown> frames) async {
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
      final now = shown(tester);
      if (now != frames.last) {
        frames.add(now);
      }
    }
  }

  Future<void> connect(WidgetTester tester, List<_Shown> frames) async {
    await watch(tester, frames);
    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    await watch(tester, frames);
  }

  Future<void> check(
    WidgetTester tester,
    List<_Shown> frames, {
    MitmCertificate? certificate,
  }) async {
    ca.complete(certificate ?? testMitmCertificate);
    await watch(tester, frames);
    expect(container.read(mitmTrustStateProvider).hasValue, isFalse);
    expect(caMaker.trusted, isNull, reason: 'the last result decides nothing');
    store.look!.complete();
    await watch(tester, frames);
  }

  for (final (trust, texts) in [
    (MitmTrust.ready, ('Enabled', 'Capturing', 'Trusted')),
    (
      MitmTrust.untrusted,
      (
        'Certificate not trusted',
        'Certificate not trusted',
        'Not fully trusted',
      ),
    ),
    (
      MitmTrust.notInstalled,
      ('Certificate not trusted', 'Certificate not trusted', 'Not installed'),
    ),
  ]) {
    caWidgets('no text changes from the first frame to the end of the check '
        'where the result is ${trust.name} again', (tester) async {
      await hold(trust);
      final before = writes();
      final frames = await open(tester, found: trust);
      await connect(tester, frames);
      await check(tester, frames);

      expect(frames, [texts]);
      expect(container.read(mitmTrustStateProvider).value?.trust, trust);
      expect(writes(), before);
    });
  }

  caWidgets('with no last result decryption is on, and the first one is kept', (
    tester,
  ) async {
    final frames = await open(tester, found: MitmTrust.untrusted);
    await connect(tester, frames);
    expect(frames, [('Enabled', 'Capturing', 'Not generated')]);
    expect(held(), isNull);

    await check(tester, frames);
    expect(frames.skip(1), [
      (
        'Certificate not trusted',
        'Certificate not trusted',
        'Not fully trusted',
      ),
    ]);
    expect(held(), MitmTrust.untrusted.name);
  });

  caWidgets('another result takes the place of the last one, shown and kept', (
    tester,
  ) async {
    await hold(MitmTrust.untrusted);
    final frames = await open(tester);
    await connect(tester, frames);
    await check(tester, frames);

    expect(frames, [
      (
        'Certificate not trusted',
        'Certificate not trusted',
        'Not fully trusted',
      ),
      ('Enabled', 'Capturing', 'Trusted'),
    ]);
    expect(held(), MitmTrust.ready.name);
  });

  caWidgets('a check that fails shows what it did before and keeps nothing', (
    tester,
  ) async {
    await hold(MitmTrust.untrusted);
    final before = writes();
    final frames = await open(tester);
    await connect(tester, frames);
    ca.complete(testMitmCertificate);
    await watch(tester, frames);
    store.look!.completeError(StateError('unread'));
    await watch(tester, frames);

    expect(frames.last, ('Enabled', 'Capturing', 'Status unknown'));
    expect((held(), writes()), (MitmTrust.untrusted.name, before));
  });

  caWidgets('the last result of another CA is not shown once the CA is read', (
    tester,
  ) async {
    await hold(MitmTrust.untrusted);
    final frames = await open(tester);
    await connect(tester, frames);
    ca.complete(renewedMitmCertificate);
    await watch(tester, frames);

    expect(frames.last, ('Enabled', 'Capturing', 'Not generated'));
    expect(container.read(mitmTrustStateProvider).hasValue, isFalse);
    store.look!.complete();
    await watch(tester, frames);
    expect(frames.last, ('Enabled', 'Capturing', 'Trusted'));
  });

  caWidgets('capture is not ready once the Core stops, and decryption keeps '
      'the last result', (tester) async {
    await hold(MitmTrust.untrusted);
    final frames = await open(tester, found: MitmTrust.untrusted);
    await connect(tester, frames);
    await check(tester, frames);
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;
    await watch(tester, frames);

    expect(frames.last.$1, 'Certificate not trusted');
    expect(frames.last.$2, 'Not ready');
  });

  caWidgets('a CA made again is not shown with the result of the one before', (
    tester,
  ) async {
    final frames = await open(tester);
    await connect(tester, frames);
    await check(tester, frames);
    expect(frames.last.$3, 'Trusted');

    store
      ..trust = MitmTrust.notInstalled
      ..look = Completer();
    caMaker.make = () => renewedMitmCertificate;
    await container.read(mitmCaProvider.notifier).regenerate();
    await watch(tester, frames);
    expect(frames.last, ('Enabled', 'Capturing', 'Not generated'));

    store.look!.complete();
    await watch(tester, frames);
    expect(frames.last.$3, 'Not installed');
  });

  caWidgets('no text changes while the same CA is checked again', (
    tester,
  ) async {
    final frames = await open(tester, found: MitmTrust.untrusted);
    await connect(tester, frames);
    await check(tester, frames);
    final checked = frames.last;
    final again = [checked];

    store.look = Completer();
    container.invalidate(mitmCaProvider);
    await watch(tester, again);
    expect(container.read(mitmTrustStateProvider).isLoading, isTrue);
    store.look!.complete();
    await watch(tester, again);

    expect(again, [checked]);
    expect(checked.$3, 'Not fully trusted');
    expect(store.checks, 2);
  });

  caWidgets('the last result of another CA is not shown before the Core is '
      'connected either, and nothing is asked for it', (tester) async {
    await hold(MitmTrust.untrusted);
    final frames = await open(tester, hasRow: false);
    await watch(tester, frames);
    expect(frames, [
      ('Certificate not trusted', 'Certificate not trusted', null),
    ]);
    expect(container.read(mitmCaProvider.exists), isFalse);
    expect(container.read(mitmTrustStateProvider.exists), isFalse);

    ca.complete(renewedMitmCertificate);
    await container.read(mitmCaProvider.future);
    await watch(tester, frames);
    expect(frames.last, ('Enabled', 'Capturing', null));
    expect(container.read(mitmTrustStateProvider.exists), isFalse);
  });

  for (final value in ['{', '7', '{"ca": 1}', '{"ca": null, "trust": "?"}']) {
    caWidgets('a last result that reads $value is none', (tester) async {
      await put('mitm_trust', value);
      final frames = await open(tester);
      expect(frames, [('Enabled', 'Capturing', 'Not generated')]);
    });
  }

  for (final (hasModule, text) in [
    (true, 'Capturing'),
    (false, 'No host yet'),
  ]) {
    caWidgets('capture says $text from the first frame where a module was '
        '${hasModule ? 'on' : 'not on'} last time', (tester) async {
      await put('has_module', '$hasModule');
      final modules = StreamController<List<MitmModule>>();
      addTearDown(() => unawaited(modules.close()));
      final frames = await open(
        tester,
        hostname: const [],
        modules: modules.stream,
      );
      await watch(tester, frames);
      modules.add([
        MitmModule(
          id: 1,
          name: 'off',
          enabled: false,
          lastUpdateTime: DateTime(2026),
        ),
        if (hasModule)
          MitmModule(id: 2, name: 'on', lastUpdateTime: DateTime(2026)),
      ]);
      await watch(tester, frames);

      expect({for (final frame in frames) frame.$2}, {text});
    });
  }

  caWidgets('whether a module is on is kept as the modules are read', (
    tester,
  ) async {
    final frames = await open(tester, hostname: const []);
    await watch(tester, frames);

    expect(frames.last.$2, 'No host yet');
    expect(host.cache.of(rememberedTopic).value!['has_module'], 'false');
  });
}
