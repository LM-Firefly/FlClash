import 'package:fl_clash/providers/config.dart';
import 'package:riverpod/misc.dart' show ProviderListenable;
import 'package:riverpod/riverpod.dart';

/// Holds the settings while an action awaits, as the app's managers do.
void keepSettings(ProviderContainer container) {
  for (final provider in <ProviderListenable<Object?>>[
    appSettingProvider,
    vpnSettingProvider,
    currentProfileIdProvider,
    davSettingProvider,
    patchClashConfigProvider,
    onDemandSettingProvider,
    tailscaleSettingProvider,
  ]) {
    container.listen(provider, (_, _) {});
  }
}
