import 'package:fl_clash/host/app_update.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a host that does not update itself never asks for a release', () async {
    final container = ProviderContainer(
      overrides: [hostFeaturesProvider.overrideWithValue(const {})],
    );
    addTearDown(container.dispose);

    expect(
      await container
          .read(updateActionProvider.notifier)
          .checkUpdate(user: true),
      UpdateCheckOutcome.settled,
    );
    expect(container.read(appUpdateStateProvider), isA<AppUpdateStateIdle>());
  });

  test('a policy of TAILSCALE stays valid without an exit node', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(tailscaleSettingProvider.notifier).value = const Tailscale(
      enable: true,
    );

    expect(container.read(offeredMeshOutboundsProvider()), isEmpty);
    expect(container.read(ruleBaseTargetsProvider), contains('TAILSCALE'));
  });

  test('a host without Tailscale ignores a saved switch', () {
    final container = ProviderContainer(
      overrides: [hostFeaturesProvider.overrideWithValue(const {})],
    );
    addTearDown(container.dispose);
    container.listen(tailnetEnabledProvider, (_, _) {});
    container.read(tailscaleSettingProvider.notifier).value = const Tailscale(
      enable: true,
    );

    expect(container.read(tailnetEnabledProvider), isFalse);
    expect(container.read(meshOutboundsProvider), isEmpty);
    expect(container.read(tailscaleSettingProvider).enable, isTrue);
  });
}
