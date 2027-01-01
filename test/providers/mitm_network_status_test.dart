import 'package:fl_clash/common/mitm_network.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/module_reads.dart';
import '../helpers/test_profiles.dart';

void main() {
  const overrides = ProfileOverrides(
    dns: Dns(nameserverPolicy: ServerPolicy({'a.test': '8.8.8.8'})),
    dnsOverrideKeys: {
      DnsOverrideKey.nameserver,
      DnsOverrideKey.nameserverPolicy,
    },
  );

  bool overridesUser(MitmNetworkChange change) => mitmChangeOverridesUser(
    change,
    overrides: overrides,
    vpnExclusions: null,
    hosts: const {'own.test': '127.0.0.1'},
  );

  for (final type in [ProfileType.custom, ProfileType.url]) {
    test('a server list left empty is not the user\'s, ${type.name}', () {
      const dns = Dns(enable: true, nameserver: [], fakeIpFilter: []);
      const keys = {
        DnsOverrideKey.enable,
        DnsOverrideKey.nameserver,
        DnsOverrideKey.fakeIpFilter,
      };
      final container = ProviderContainer(
        overrides: [
          profilesProvider.overrideWith(
            () => TestProfiles([
              Profile(
                id: 1,
                type: type,
                autoUpdateDuration: Duration.zero,
                overrides: const ProfileOverrides(
                  dns: dns,
                  dnsOverrideKeys: keys,
                ),
              ),
            ]),
          ),
        ],
      );
      addTearDown(container.dispose);
      container
          .read(patchClashConfigProvider.notifier)
          .update((state) => state.copyWith(dns: dns, dnsOverrideKeys: keys));

      bool replaced(MitmNetworkKey key) => mitmChangeOverridesUser(
        MitmNetworkChange(key, edit: const MitmListEdit(replace: true)),
        overrides: container.read(profileOverridesProvider(1)),
        hosts: const {},
        vpnExclusions: null,
      );
      expect(replaced(MitmNetworkKey.nameserver), isFalse);
      expect(replaced(MitmNetworkKey.fakeIpFilter), isTrue);
    });
  }

  test('Android owns its exclusions independently of desktop overrides', () {
    bool replaced(List<String>? android, {bool replace = true}) =>
        mitmChangeOverridesUser(
          MitmNetworkChange(
            MitmNetworkKey.routeExcludeAddress,
            edit: MitmListEdit(replace: replace),
          ),
          overrides: const ProfileOverrides(
            tunOverrideKeys: {TunOverrideKey.routeExcludeAddress},
          ),
          hosts: const {},
          vpnExclusions: android,
        );

    expect(replaced(null), isTrue);
    expect(replaced([]), isFalse);
    expect(replaced(['192.0.2.0/24']), isTrue);
    expect(replaced(['192.0.2.0/24'], replace: false), isFalse);
  });

  const extra = ['203.0.113.0/24'];
  for (final (name, replace, values) in const [
    ('no module', null, <String>[]),
    ('append', false, extra),
    ('replace', true, extra),
    ('clear', true, <String>[]),
  ]) {
    final network = {
      'routeExcludeAddress': {'replace': replace, 'after': values},
    };

    test(
      'a module takes the VPN exclusions over only in full: $name',
      () async {
        final container = ProviderContainer(
          overrides: [
            enabledMitmModulesProvider.overrideWith(
              (_) async => [
                if (replace != null)
                  (
                    module: MitmModule(
                      id: 1,
                      name: 'One',
                      lastUpdateTime: DateTime.utc(2026),
                    ),
                    details: moduleDetails('', moduleRead(network: network)),
                  ),
              ],
            ),
          ],
        );
        addTearDown(container.dispose);
        final takeover = await container.read(mitmTakeoverProvider.future);
        expect(
          takeover.keys[MitmNetworkKey.routeExcludeAddress],
          replace == true ? 'One' : null,
        );
      },
    );
  }

  test('a module goes over a setting the user made only in full', () {
    final changes = const MitmNetwork(
      nameserver: MitmListEdit(replace: true, before: ['9.9.9.9']),
      defaultNameserver: MitmListEdit(replace: true, before: ['1.1.1.1']),
      fakeIpFilter: MitmListEdit(after: ['*.lan']),
      nameserverPolicy: {
        'a.test': ['system://'],
        'b.test': ['system://'],
      },
      hosts: {
        'own.test': ['0.0.0.0'],
        'ad.test': ['0.0.0.0'],
      },
      routeAddress: ['10.0.0.0/8'],
      bypassDomain: MitmListEdit(after: ['captive.test']),
    ).changes;
    expect(
      {
        for (final change in changes)
          change.entry ?? change.key.path: overridesUser(change),
      },
      {
        'nameserver': true,
        'default-nameserver': false,
        'fake-ip-filter': false,
        'a.test': true,
        'b.test': false,
        'own.test': true,
        'ad.test': false,
        'route-address': false,
        'bypass-domain': false,
      },
    );
    expect(
      overridesUser(
        const MitmNetworkChange(
          MitmNetworkKey.nameserver,
          edit: MitmListEdit(after: ['9.9.9.9']),
        ),
      ),
      isFalse,
    );
  });
}
