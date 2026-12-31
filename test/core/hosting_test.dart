import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_mocks.dart';
import '../helpers/fake_tunnel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (hosting, separate) in [
    (const ChildProcessHosting(), true),
    (androidHosting, false),
    (TunnelHosting(FakeTunnelHost()), true),
  ]) {
    test('separateCoreProvider follows a ${hosting.runtimeType}', () {
      final mocks = coreMocks();
      when(() => mocks.backend.hosting).thenReturn(hosting);
      final container = ProviderContainer(
        overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
      );
      addTearDown(container.dispose);

      expect(container.read(separateCoreProvider), separate);
    });
  }
}
