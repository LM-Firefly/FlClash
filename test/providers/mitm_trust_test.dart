import 'dart:async';

import 'package:fl_clash/common/mitm_trust.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/core_mocks.dart';
import '../helpers/mitm_fakes.dart';

class _HostStore implements HostMitmTrustStore {
  var trust = MitmTrust.notInstalled;
  final looks = <Completer<void>>[];

  @override
  Future<MitmTrustCheck> check() async {
    final found = trust;
    final look = Completer<void>();
    looks.add(look);
    await look.future;
    return MitmTrustCheck.byHost(found);
  }

  @override
  Future<MitmInstallOutcome?> install() async {
    trust = MitmTrust.ready;
    return MitmInstallOutcome.installed;
  }

  @override
  Future<MitmRemoveOutcome?> remove() async => MitmRemoveOutcome.removed;

  @override
  Future<bool> regenerate() async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a look that began before an install is not the last', () async {
    final store = _HostStore();
    final mocks = coreMocks();
    when(
      mocks.api.mitmCertificate,
    ).thenAnswer((_) async => testMitmCertificate.toJson());
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        mitmTrustStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    container.listen(mitmTrustStateProvider, (_, _) {});
    await pumpEventQueue();
    expect(store.looks, hasLength(1));

    final installed = container.read(mitmTrustStateProvider.notifier).install();
    await pumpEventQueue();
    store.looks.first.complete();
    await pumpEventQueue();
    expect(store.looks, hasLength(2));
    store.looks.last.complete();

    expect(await installed, MitmInstallOutcome.installed);
    expect(
      container.read(mitmTrustStateProvider).value?.trust,
      MitmTrust.ready,
    );
    expect(
      container.read(patchClashConfigProvider).mitm.trustedFingerprint,
      isNull,
      reason: 'the host records it',
    );
  });

  test('a CA that could not be read is read once a Core connects', () async {
    final store = _HostStore()..trust = MitmTrust.ready;
    final mocks = coreMocks();
    when(mocks.api.mitmCertificate).thenThrow(StateError('no Core'));
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        mitmTrustStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    final status = container.read(coreStatusProvider.notifier);
    status.value = CoreStatus.connecting;
    container.listen(mitmTrustStateProvider, (_, _) {});
    await pumpEventQueue();
    expect(container.read(mitmTrustStateProvider).hasError, isTrue);

    when(
      mocks.api.mitmCertificate,
    ).thenAnswer((_) async => testMitmCertificate.toJson());
    status.value = CoreStatus.connected;
    await pumpEventQueue();
    store.looks.single.complete();
    await pumpEventQueue();

    expect(container.read(mitmCaProvider).value, testMitmCertificate);
    expect(
      container.read(mitmTrustStateProvider).asData?.value.trust,
      MitmTrust.ready,
    );
  });
}
