import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/config/mitm_modules.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/fake_tunnel.dart';
import '../helpers/mitm_fakes.dart';

void main() {
  final harness = MitmViewHarness();

  testWidgets('a Core that needs no run tells why a module is unread', (
    tester,
  ) async {
    final module = MitmModule(
      id: 1,
      name: 'm',
      lastUpdateTime: DateTime(2026),
      accepted: true,
    );
    await harness.pumpView(
      tester,
      view: const MitmModulesView(),
      modules: [(module, () async => null)],
    );
    harness.container.read(coreStatusProvider.notifier).value =
        CoreStatus.disconnected;
    await tester.pumpAndSettle();
    final reason = find.text(currentAppLocalizations.mitmModuleFileMissing);
    expect(reason, findsNothing);

    when(
      () => harness.mocks.backend.hosting,
    ).thenReturn(TunnelHosting(FakeTunnelHost()));
    harness.container.invalidate(mitmModulesReadableProvider);
    await tester.pumpAndSettle();
    expect(reason, findsOneWidget);
  });
}
