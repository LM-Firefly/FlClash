import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/database.dart';

import 'state_commands.dart';

void main() => testStateCommands({
  'profile-pick': (container) {
    container
        .read(profilesProvider.notifier)
        .put(airport.copyWith(selectedMap: const {'Auto': 'HK', 'A/b~': 'x'}));
    return null;
  },
  'provider-save': (container) => container
      .read(profilesActionProvider.notifier)
      .saveProxyProvider(
        mine.id,
        from: 'Airport',
        name: 'Airport',
        source: 'Airport',
        options: const ProxyProviderOptions(source: 'Airport', filter: 'HK|JP'),
      ),
  'provider-add': (container) => container
      .read(profilesActionProvider.notifier)
      .saveProxyProvider(
        mine.id,
        name: 'Air JP',
        source: 'Airport',
        options: const ProxyProviderOptions(source: 'Airport', filter: 'JP'),
      ),
  'provider-delete': (container) => container
      .read(profilesActionProvider.notifier)
      .deleteProxyProvider(mine.id, 'Local'),
  'profile-rename': (container) {
    container.read(profilesProvider.notifier).rename(airport.id, ' Home ');
    return null;
  },
  'profile-rename-taken': (container) {
    container.read(profilesProvider.notifier).rename(airport.id, 'Mine');
    return null;
  },
  'profile-rename-blank': (container) {
    container.read(profilesProvider.notifier)
      ..put(airport.copyWith(label: '', url: 'http://u:p@New.example:8/x'))
      ..put(local.copyWith(label: ''));
    return null;
  },
  'profile-options': (container) {
    container.read(profilesProvider.notifier)
      ..put(
        airport.copyWith(
          ageSecretKey: 'AGE-SECRET-KEY-1',
          autoUpdate: false,
          trustInbounds: true,
          autoUpdateDuration: const Duration(minutes: 5),
          scriptId: 9,
          currentGroupName: 'Proxy',
          unfoldSet: const {'Proxy'},
          exitTargets: const {'#1': 'HK'},
          subscriptionInfo: const SubscriptionInfo(total: 5, expire: 9),
          lastUpdateDate: null,
        ),
      )
      ..put(local.copyWith(scriptId: null));
    return null;
  },
  'profile-overrides': (container) {
    container
        .read(profilesProvider.notifier)
        .updateProfile(
          2,
          (profile) => profile.copyWith(
            overrides: profile.overrides.copyWith(
              dns: profile.overrides.dns.copyWith(enable: true, fallback: []),
              dnsOverrideKeys: const {},
              proxyProviders: const {
                'Local': ProxyProviderOptions(filter: 'JP'),
              },
              tailscaleDialerProxy: null,
            ),
          ),
        );
    return null;
  },
  'profile-create': (container) {
    final profile = airport.copyWith(id: 5, order: null, scriptId: 3);
    container.read(profilesProvider.notifier).put(profile);
    return null;
  },
  'profile-reorder': (container) {
    container.read(profilesProvider.notifier).reorder([
      local,
      airport,
      mine,
      other,
    ]);
    return null;
  },
  'profile-delete': (container) {
    container.read(profilesProvider.notifier).del(2);
    return null;
  },
});
