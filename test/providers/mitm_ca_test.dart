import 'dart:async';
import 'dart:io';

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/fake_tunnel.dart';
import '../helpers/host.dart';
import '../helpers/mitm_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CoreMocks mocks;
  late ProviderContainer container;
  late int asked;
  late FakeCaMaker maker;
  Exception? refusal;

  void open(CoreHosting hosting) {
    mocks = coreMocks();
    when(() => mocks.backend.hosting).thenReturn(hosting);
    when(
      mocks.api.mitmCertificate,
    ).thenAnswer((_) async => testMitmCertificate.toJson());
    container = ProviderContainer(
      overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
    );
    addTearDown(container.dispose);
  }

  void status(CoreStatus status) =>
      container.read(coreStatusProvider.notifier).value = status;

  setUp(() async {
    final root = Directory.systemTemp.createTempSync('mitm_ca');
    addTearDown(() => root.deleteSync(recursive: true));
    await useAppPaths(root);
    final store = await useTestHost();
    asked = 0;
    refusal = null;
    maker = FakeCaMaker()
      ..make = (() => renewedMitmCertificate)
      ..serve(store.run);
    store.run.answers['run.read_ca'] = (_) {
      asked++;
      if (refusal case final refusal?) throw refusal;
      return null;
    };
    open(TunnelHosting(FakeTunnelHost()));
  });

  test('with no run up no run is asked to read the CA', () async {
    status(CoreStatus.disconnected);

    expect(await container.read(mitmCaProvider.future), testMitmCertificate);
    await container.read(mitmCaProvider.notifier).regenerate();
    await pumpEventQueue();

    expect(container.read(mitmCaProvider).value, renewedMitmCertificate);
    expect(asked, 0);
  });

  test('a run is asked to read a new CA', () async {
    status(CoreStatus.connected);
    await container.read(mitmCaProvider.future);
    await pumpEventQueue();
    asked = 0;

    await container.read(mitmCaProvider.notifier).regenerate();
    await pumpEventQueue();

    expect(asked, 1);
  });

  test('a run the app reaches later is asked then', () async {
    status(CoreStatus.disconnected);
    await container.read(mitmCaProvider.future);
    expect(asked, 0);

    status(CoreStatus.connected);
    await pumpEventQueue();

    expect(asked, 1);
  });

  test('a run reached while a CA is made is asked once it is', () async {
    status(CoreStatus.disconnected);
    await container.read(mitmCaProvider.future);
    final made = Completer<MitmCertificate>();
    maker.make = () => made.future;
    final renewed = container.read(mitmCaProvider.notifier).regenerate();

    status(CoreStatus.connected);
    await pumpEventQueue();
    expect(asked, 0);

    made.complete(renewedMitmCertificate);
    await renewed;
    await pumpEventQueue();
    expect(asked, 1);
  });

  test('a run that does not answer is behind until it does or ends', () async {
    refusal = const CoreMethodException(code: 'unavailable', message: 'gone');
    status(CoreStatus.connected);

    expect(await container.read(mitmCaProvider.future), testMitmCertificate);
    await pumpEventQueue();
    expect(container.read(mitmCaProvider).hasError, isFalse);
    expect(container.read(mitmRunStaleProvider), isTrue);

    refusal = null;
    await container.read(mitmCaProvider.notifier).regenerate();
    await pumpEventQueue();
    expect(container.read(mitmRunStaleProvider), isFalse);

    refusal = const CoreMethodException(code: 'unavailable', message: 'gone');
    await container.read(mitmCaProvider.notifier).regenerate();
    await pumpEventQueue();
    expect(container.read(mitmRunStaleProvider), isTrue);
    status(CoreStatus.disconnected);
    await pumpEventQueue();
    expect(container.read(mitmRunStaleProvider), isFalse);
  });

  test('a Core that makes its own CA is not asked', () async {
    open(const ChildProcessHosting());
    status(CoreStatus.connected);

    await container.read(mitmCaProvider.future);
    await container.read(mitmCaProvider.notifier).regenerate();
    await pumpEventQueue();

    expect(asked, 0);
  });
}
