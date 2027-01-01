import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:test/test.dart';

import '../helpers/concord_config.dart';

PatchClashConfig _decode(Map<String, Object?> json) {
  return PatchClashConfig.fromJson(
    jsonDecode(jsonEncode(json)) as Map<String, Object?>,
  );
}

/// Left to the profile, as no setting offers it.
const _notOffered = 'fake-ip-disable-mapping';

String _coreText(String file, String pattern) => RegExp(
  pattern,
).firstMatch(File('concord/crates/$file').readAsStringSync())!.group(1)!;

void main() {
  test('DnsOverrideKey names every key of the core DNS section', () {
    expect(DnsOverrideKey.values.map((key) => key.path).toSet(), {
      for (final key in concordKeys('dns'))
        if (key != DnsOverrideKey.fallbackFilterSection && key != _notOffered)
          key,
      for (final key in concordKeys('dns.fallback-filter'))
        '${DnsOverrideKey.fallbackFilterSection}.$key',
    });
  });

  test('the model defaults are the core\'s, as the pages show them', () {
    final core = concordDefaults('dns')..remove(_notOffered);
    final own = json.decode(json.encode(defaultDns)) as Map<String, Object?>;
    Map<String, Object?> read(Map<String, Object?> dns) => {
      for (final MapEntry(:key, :value) in dns.entries)
        key: switch (value) {
          final Map<String, Object?> nested => read(nested),
          null => own[key] is Map ? const <String, Object?>{} : const [],
          _ => value,
        },
    };

    // The core leaves both unset and settles them where it uses them.
    expect(core['cache-algorithm'], '');
    expect(core['cache-max-size'], 0);
    core['cache-algorithm'] = _coreText(
      'config/src/dns.rs',
      r'enum CacheAlgorithm \{\s+#\[default\]\s+(\w+)',
    ).toLowerCase();
    core['cache-max-size'] = int.parse(
      _coreText('dns/src/resolver.rs', r'DEFAULT_CACHE_SIZE: usize = (\d+);'),
    );
    final filter = core['fallback-filter']! as Map<String, Object?>;
    core['fallback-filter'] = {...filter, 'domain': filter['domain'] ?? []};
    expect(own, read(core));
  });

  group('Dns.overrideJson', () {
    test('emits only the selected keys in model order', () {
      const dns = Dns(listen: ':53', nameserver: ['1.1.1.1']);
      final json = dns.overrideJson({
        DnsOverrideKey.nameserver,
        DnsOverrideKey.listen,
      });

      expect(json.keys.toList(), ['listen', 'nameserver']);
      expect(json['nameserver'], ['1.1.1.1']);
      expect(json['listen'], ':53');
    });

    test('nests fallback filter keys and splits policy servers', () {
      const dns = Dns(
        nameserverPolicy: ServerPolicy({
          'geosite:cn': 'a, b',
          'x.com': '1.1.1.1',
        }),
        fallbackFilter: FallbackFilter(geoipCode: 'US'),
      );
      final json = dns.overrideJson({
        DnsOverrideKey.nameserverPolicy,
        DnsOverrideKey.fallbackFilterGeoipCode,
      });

      expect(json['fallback-filter'], {'geoip-code': 'US'});
      expect(json['nameserver-policy'], {
        'geosite:cn': ['a', 'b'],
        'x.com': '1.1.1.1',
      });
    });

    test('is empty without keys', () {
      expect(const Dns().overrideJson({}), isEmpty);
    });

    test('an empty list is set only where the core takes one', () {
      const dns = Dns(nameserver: [], defaultNameserver: [], fakeIpFilter: []);
      const picked = {
        DnsOverrideKey.nameserver,
        DnsOverrideKey.defaultNameserver,
        DnsOverrideKey.fakeIpFilter,
        DnsOverrideKey.fallback,
      };
      const left = {DnsOverrideKey.fakeIpFilter, DnsOverrideKey.fallback};

      expect(dns.setKeys(picked), left);
      expect(dns.overrideJson(picked), {'fake-ip-filter': [], 'fallback': []});
      expect(
        defaultDns
            .applyOverrideYaml(
              'nameserver: []\ndefault-nameserver: []\n'
              'fake-ip-filter: []\nfallback: []',
            )
            .keys,
        left,
      );
      expect(defaultDns.setKeys(picked), picked);
    });
  });

  group('PatchClashConfig.dnsOverrideKeys', () {
    test('round-trips as key paths', () {
      const config = PatchClashConfig(
        dnsOverrideKeys: {
          DnsOverrideKey.fallbackFilterGeoip,
          DnsOverrideKey.nameserver,
        },
      );
      final json = config.toJson();

      expect(json['dns-override-keys'], [
        'fallback-filter.geoip',
        'nameserver',
      ]);
      expect(_decode(json).dnsOverrideKeys, config.dnsOverrideKeys);
    });

    test('a fresh config overrides nothing', () {
      expect(const PatchClashConfig().dnsOverrideKeys, isEmpty);
    });

    test('a saved empty key set wins over edited values', () {
      final json = const PatchClashConfig(dns: Dns(ipv6: true)).toJson();
      json['dns-override-keys'] = <String>[];

      expect(_decode(json).dnsOverrideKeys, isEmpty);
    });

    test('a key this build does not know is dropped, not the config', () {
      final json = const PatchClashConfig(mixedPort: 7899).toJson();
      json['dns-override-keys'] = ['nameserver', 'key-from-a-newer-build'];
      final config = _decode(json);

      expect(config.dnsOverrideKeys, {DnsOverrideKey.nameserver});
      expect(config.mixedPort, 7899);
    });
  });

  group('Dns.applyOverrideYaml', () {
    const dns = Dns(
      ipv6: true,
      nameserverPolicy: ServerPolicy({'geosite:cn': 'a, b'}),
      fallbackFilter: FallbackFilter(geoipCode: 'US'),
    );
    const keys = {
      DnsOverrideKey.ipv6,
      DnsOverrideKey.nameserverPolicy,
      DnsOverrideKey.fallbackFilterGeoipCode,
    };

    test('round-trips the raw document', () {
      final result = dns.applyOverrideYaml(dns.overrideYaml(keys));

      expect(result.keys, keys);
      expect(result.dns, dns);
    });

    test('names the keys the document lists and keeps other values', () {
      final result = dns.applyOverrideYaml('''
nameserver:
  - 1.1.1.1
fallback-filter:
  geoip: false
''');

      expect(result.keys, {
        DnsOverrideKey.nameserver,
        DnsOverrideKey.fallbackFilterGeoip,
      });
      expect(result.dns.nameserver, ['1.1.1.1']);
      expect(result.dns.fallbackFilter.geoip, isFalse);
      expect(result.dns.fallbackFilter.geoipCode, 'US');
      expect(result.dns.ipv6, isTrue);
    });

    test('keeps the order the document names the domains in', () {
      final turned = dns
          .applyOverrideYaml('''
nameserver-policy:
  b.example: 1.1.1.1
  geosite:cn: 8.8.8.8
  a.example: 9.9.9.9
''')
          .dns
          .nameserverPolicy;

      expect(turned.servers.keys, ['b.example', 'geosite:cn', 'a.example']);
    });

    test('an empty document clears the key set', () {
      final result = dns.applyOverrideYaml('');

      expect(result.keys, isEmpty);
      expect(result.dns, dns);
    });

    test('reads the keys the core added and their enums', () {
      final result = dns.applyOverrideYaml('''
ipv6-timeout: 300
cache-algorithm: arc
fake-ip-filter-mode: whitelist
direct-nameserver-follow-policy: true
proxy-server-nameserver-policy:
  node.example: [1.1.1.1, 8.8.8.8]
''');

      expect(result.dns.ipv6Timeout, 300);
      expect(result.dns.cacheAlgorithm, DnsCacheAlgorithm.arc);
      expect(result.dns.fakeIpFilterMode, FakeIpFilterMode.whitelist);
      expect(result.dns.directNameserverFollowPolicy, isTrue);
      expect(result.dns.proxyServerNameserverPolicy.servers, {
        'node.example': '1.1.1.1, 8.8.8.8',
      });
      expect(
        result.dns.overrideJson({DnsOverrideKey.proxyServerNameserverPolicy}),
        {
          'proxy-server-nameserver-policy': {
            'node.example': ['1.1.1.1', '8.8.8.8'],
          },
        },
      );
    });

    test('a policy server that exits by a spaced name stays one server', () {
      final policy = dns
          .applyOverrideYaml('''
nameserver-policy:
  a.example: 1.1.1.1#香港 01
  b.example: ['1.1.1.1#香港 01', 8.8.8.8]
  c.example: 1.1.1.1#香港%2001, 8.8.8.8
''')
          .dns
          .nameserverPolicy;

      expect(policy.servers, {
        'a.example': '1.1.1.1#香港%2001',
        'b.example': '1.1.1.1#香港%2001, 8.8.8.8',
        'c.example': '1.1.1.1#香港%2001, 8.8.8.8',
      });
    });

    test('rejects unknown keys and values the model cannot hold', () {
      expect(
        () => dns.applyOverrideYaml('bogus-key: 1'),
        throwsFormatException,
      );
      expect(
        () => dns.applyOverrideYaml('fake-ip-filter-mode: sometimes'),
        throwsA(anything),
      );
      expect(
        () => dns.applyOverrideYaml('fallback-filter:\n  geo: true'),
        throwsFormatException,
      );
      expect(() => dns.applyOverrideYaml('ipv6: maybe'), throwsA(anything));
      expect(() => dns.applyOverrideYaml('- ipv6'), throwsFormatException);
    });
  });

  test('a custom profile runs its own DNS, NTP and sniffing only once it turns '
      'them on', () {
    const fresh = ProfileOverrides();
    expect(fresh.customDnsEnabled, isFalse);
    expect(fresh.customNtpEnabled, isFalse);
    expect(fresh.customSnifferEnabled, isFalse);

    final picked = fresh.copyWith(
      dns: const Dns(enable: true),
      ntp: const Ntp(enable: true),
      sniffer: const Sniffer(enable: true),
    );
    expect(picked.customDnsEnabled, isFalse);
    expect(picked.customNtpEnabled, isFalse);
    expect(picked.customSnifferEnabled, isFalse);

    final on = picked.copyWith(
      dnsOverrideKeys: {DnsOverrideKey.enable},
      ntpOverrideKeys: {NtpOverrideKey.enable},
      snifferOverrideKeys: {SnifferOverrideKey.enable},
    );
    expect(on.customDnsEnabled, isTrue);
    expect(on.customNtpEnabled, isTrue);
    expect(on.customSnifferEnabled, isTrue);
  });

  group('ProxyProviderOptions', () {
    test('survives a round trip through the profile overrides', () {
      const overrides = ProfileOverrides(
        proxyProviders: {
          'sub': ProxyProviderOptions(
            healthCheck: ProviderHealthCheck(url: 'https://example.com'),
            proxyOverride: ProviderOverride(
              skipCertVerify: true,
              ipVersion: IpVersion.ipv6Prefer,
            ),
          ),
        },
      );

      final decoded = ProfileOverrides.fromJson(
        jsonDecode(jsonEncode(overrides.toJson())) as Map<String, Object?>,
      );

      expect(decoded, overrides);
    });
  });
}
