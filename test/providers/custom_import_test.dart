import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/models/custom_profile_import.dart';
import 'package:fl_clash/models/custom_profile_issues.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';
import 'package:yaml/yaml.dart';

import '../helpers/app_paths.dart';
import '../helpers/concord_config.dart';
import '../helpers/core_mocks.dart';
import '../helpers/host.dart';

CustomImportApp _app({
  CoreCapabilities capabilities = const CoreCapabilities.everything(),
  Map<String, String> profiles = const {},
  Map<ProviderSource, String> keyedProfiles = const {},
  Set<String> profileLabels = const {},
  Map<String, String> ruleProviders = const {},
  Set<String> ruleProviderLabels = const {},
  List<Map<String, dynamic>> proxies = const [],
  Set<String> groupNames = const {},
}) => (
  capabilities: capabilities,
  ruleBaseTargets: RuleTarget.baseTargetNames,
  providerNames: {...profiles.values, ...keyedProfiles.values},
  profileLabels: {
    ...profileLabels,
    ...profiles.values,
    ...keyedProfiles.values,
  },
  profileSources: {
    for (final MapEntry(:key, :value) in profiles.entries)
      (url: key, ageSecretKey: ''): value,
    ...keyedProfiles,
  },
  ruleProviderLabels: {...ruleProviderLabels, ...ruleProviders.values},
  ruleProviderSources: {
    for (final MapEntry(:key, :value) in ruleProviders.entries)
      (url: key, ageSecretKey: ''): value,
  },
  proxies: proxies,
  groupNames: groupNames,
);

CustomProfileImport _read(String config, [CustomImportApp? app]) =>
    readCustomProfileImport((bytes: utf8.encode(config), app: app ?? _app()));

/// Without what is null.
Object? _given(Object? value) => switch (value) {
  final Map map => {
    for (final MapEntry(:key, :value) in map.entries)
      if (value != null) key: _given(value),
  },
  final List list => [for (final item in list) _given(item)],
  _ => value,
};

TypeMatcher<CustomImportException> _issue(
  CustomImportIssue issue, {
  String? item,
}) => isA<CustomImportException>()
    .having((error) => error.issue, 'issue', issue)
    .having((error) => error.item, 'item', item ?? anything);

void main() {
  group('proxy providers', () {
    test('takes the nodes of a profile the app has for its url', () {
      final config = _read('''
proxy-providers:
  sub:
    type: http
    url: https://example.com/sub
proxy-groups:
  - {name: Proxy, type: select, use: [sub]}
''', _app(profiles: {'https://example.com/sub': 'My sub'}));

      expect(config.proxyProviders, isEmpty);
      expect(config.proxyGroups.single.use, ['sub']);
      expect(config.overrides.proxyProviders, {
        'sub': const ProxyProviderOptions(source: 'My sub'),
      });
    });

    test('adds an entry for every provider, used or not, in order', () {
      final config = _read('''
proxy-providers:
  unused: {type: http, url: https://a.example/1}
  used: {type: inline, filter: HK}
  inline: {type: inline, payload: []}
proxy-groups:
  - {name: Proxy, type: select, use: [used]}
''');

      expect(config.overrides.proxyProviders.keys, [
        'unused',
        'used',
        'inline',
      ]);
      expect(config.overrides.proxyProviders, {
        'unused': const ProxyProviderOptions(source: 'unused'),
        'used': const ProxyProviderOptions(source: 'used', filter: 'HK'),
        'inline': const ProxyProviderOptions(source: 'inline'),
      });
    });

    test('moves an entry only off a group or the reserved name', () {
      final config = _read('''
proxy-providers:
  Pick: {type: http, url: https://a.example/1}
  default: {type: http, url: https://a.example/2}
  Pick(1): {type: http, url: https://a.example/3}
proxy-groups:
  - name: Pick
    type: select
    use: [Pick, default, Pick(1), Pick(2)]
''');

      const use = ['Pick(3)', 'default(1)', 'Pick(1)', 'Pick(2)'];
      expect(config.proxyGroups.single.use, use);
      expect(config.overrides.proxyProviders, {
        'Pick(3)': const ProxyProviderOptions(source: 'Pick'),
        'default(1)': const ProxyProviderOptions(source: 'default'),
        'Pick(1)': const ProxyProviderOptions(source: 'Pick(1)'),
      });
    });

    test('counts a provider it cannot take', () {
      final config = _read('''
proxy-providers:
  other: {type: carrier-pigeon}
  local: {type: file, path: ./local.yaml}
  nowhere: {type: http}
  sub: {type: http, url: https://a.example/1}
''');

      expect(config.skipped, hasLength(3));
      expect(config.overrides.proxyProviders.keys, ['sub']);
    });

    test('gives a group that takes every provider those declared alone', () {
      for (final every in ['include-all', 'include-all-providers']) {
        final group = _read('''
proxy-providers:
  Pick: {type: http, url: https://a.example/1}
proxy-groups:
  - name: Pick
    type: select
    proxies: [DIRECT]
    $every: true
    use: [Old]
    use-position: {Pick: 0, Old: 0}
''').proxyGroups.single;

        expect(group.use, isNull, reason: every);
        expect(group.usePosition, {'Pick(1)': 0}, reason: every);
        expect(group.definition['use-position'], {'Pick(1)': 0});
      }
    });

    test('moves a taken-in position by the names the config declares', () {
      final group = _read('''
proxy-providers:
  A: {type: http, url: https://a.example/1}
proxy-groups:
  - {name: A, type: select, use: [A]}
  - name: G
    type: select
    proxies: [DIRECT]
    include-all-providers: true
    use-position: {A: 0, A(1): 1}
''').proxyGroups.last;

      expect(group.usePosition, {'A(1)': 0});
    });

    test('refuses a group using a provider it cannot take', () {
      for (final declared in [
        '{type: file, path: ./local.yaml}',
        '{type: carrier-pigeon}',
        '{type: http}',
        '{type: inline, payload: [{name: X, type: zerotier}]}',
      ]) {
        for (final app in [
          _app(),
          _app(profiles: {'https://a.example/': 'local'}),
        ]) {
          expect(
            () => _read('''
proxy-providers:
  local: $declared
proxy-groups:
  - {name: Pick, type: select, use: [local]}
''', app),
            throwsA(_issue(.provider, item: 'local')),
          );
        }
      }
    });

    test('a filtered source cannot take a newly assigned provider label', () {
      expect(
        () => _read('''
proxy-providers:
  local: {type: inline}
  local(1): {type: inline, payload: [{name: X, type: zerotier}]}
proxy-groups: [{name: Pick, type: select, use: [local(1)]}]
''', _app(profileLabels: {'local'})),
        throwsA(_issue(.provider, item: 'local(1)')),
      );
    });

    test('places a renamed provider where use-position puts it', () {
      final config = _read('''
proxy-providers:
  Proxy:
    type: http
    url: https://example.com/sub
proxy-groups:
  - name: Proxy
    type: select
    proxies: [DIRECT, REJECT]
    use: [Proxy, other]
    use-position: {Proxy: 1, other: 2}
''');

      final group = config.proxyGroups.single;
      expect(group.use, ['Proxy(1)', 'other']);
      expect(group.usePosition, {'Proxy(1)': 1});
    });

    test('moves a new provider off a label the app uses', () {
      final config = _read('''
proxy-providers:
  sub:
    type: http
    url: https://example.com/new
    health-check: {enable: true, url: https://cp.example.com, interval: 300}
    override: {additional-prefix: '[sub] '}
proxy-groups:
  - {name: Proxy, type: select, use: [sub, other]}
''', _app(profileLabels: {'sub'}));

      expect(config.proxyProviders, [
        (
          label: 'sub(1)',
          url: 'https://example.com/new',
          ageSecretKey: '',
          content: '',
        ),
      ]);
      expect(config.proxyGroups.single.use, ['sub', 'other']);
      expect(config.overrides.proxyProviders, {
        'sub': const ProxyProviderOptions(
          source: 'sub(1)',
          healthCheck: ProviderHealthCheck(
            url: 'https://cp.example.com',
            interval: 300,
          ),
          proxyOverride: ProviderOverride(additionalPrefix: '[sub] '),
        ),
      });
    });

    test('adds inline providers with their proxies', () {
      final config = _read('''
proxy-providers:
  inline:
    type: inline
    payload:
      - {name: A, type: ss, server: a.example.com}
''');

      final inline = config.proxyProviders.single;
      expect(inline.label, 'inline');
      expect(inline.url, isEmpty);
      expect(loadYaml(inline.content), {
        'proxies': [
          {'name': 'A', 'type': 'ss', 'server': 'a.example.com'},
        ],
      });
    });

    test('matches a provider without a key by its url alone', () {
      final config = _read(
        '''
proxy-providers:
  sub: {type: http, url: https://example.com/sub}
proxy-groups:
  - {name: Proxy, type: select, use: [sub]}
''',
        _app(
          keyedProfiles: {
            (url: 'https://example.com/sub', ageSecretKey: 'AGE-SECRET-KEY-1A'):
                'Keyed',
          },
        ),
      );

      expect(config.proxyProviders, isEmpty);
      expect(config.proxyGroups.single.use, ['sub']);
      expect(config.overrides.proxyProviders['sub']?.source, 'Keyed');
    });

    test('matches a provider with a key by its url and key', () {
      final config = _read(
        '''
proxy-providers:
  same:
    type: http
    url: https://example.com/sub
    age-secret-key: AGE-SECRET-KEY-1A
  other:
    type: http
    url: https://example.com/sub
    age-secret-key: AGE-SECRET-KEY-1B
proxy-groups:
  - {name: Proxy, type: select, use: [same, other]}
''',
        _app(
          profiles: {'https://example.com/sub': 'Plain'},
          keyedProfiles: {
            (url: 'https://example.com/sub', ageSecretKey: 'AGE-SECRET-KEY-1A'):
                'Keyed',
          },
        ),
      );

      expect(config.proxyProviders, [
        (
          label: 'other',
          url: 'https://example.com/sub',
          ageSecretKey: 'AGE-SECRET-KEY-1B',
          content: '',
        ),
      ]);
      expect(config.proxyGroups.single.use, ['same', 'other']);
      expect(config.overrides.proxyProviders, {
        'same': const ProxyProviderOptions(source: 'Keyed'),
        'other': const ProxyProviderOptions(source: 'other'),
      });
    });

    test('keeps providers sharing a url apart, over one profile', () {
      final config = _read('''
proxy-providers:
  a: {type: http, url: https://example.com/sub, filter: HK}
  b:
    type: http
    url: https://example.com/sub
    override: {additional-prefix: 'B '}
proxy-groups:
  - {name: Proxy, type: select, use: [a, b]}
''');

      expect(config.proxyProviders.single.label, 'a');
      expect(config.proxyGroups.single.use, ['a', 'b']);
      expect(config.overrides.proxyProviders, {
        'a': const ProxyProviderOptions(source: 'a', filter: 'HK'),
        'b': const ProxyProviderOptions(
          source: 'a',
          proxyOverride: ProviderOverride(additionalPrefix: 'B '),
        ),
      });
    });

    test('applies merge keys', () {
      final config = _read('''
p: &p
  type: http
  interval: 3600
proxy-providers:
  sub:
    <<: *p
    url: https://example.com/sub
''');

      expect(config.proxyProviders.single.url, 'https://example.com/sub');
    });
  });

  group('rule providers', () {
    test('renames every reference to a moved rule set', () {
      final config = _read(
        '''
rule-providers:
  ads: {type: http, url: https://example.com/ads.yaml, behavior: domain}
  cn: {type: http, url: https://example.com/cn.yaml, behavior: domain}
rules:
  - RULE-SET,ads,REJECT
  - AND,((RULE-SET,ads),(NETWORK,UDP)),REJECT
  - RULE-SET,cn,DIRECT
  - MATCH,DIRECT
dns:
  nameserver-policy:
    rule-set:ads,cn: https://dns.example.com/dns-query
  fake-ip-filter: ['rule-set:ads', '+.lan']
sniffer:
  skip-domain: ['rule-set:cn']
''',
        _app(
          ruleProviders: {'https://example.com/cn.yaml': 'China'},
          ruleProviderLabels: {'ads'},
        ),
      );

      expect(config.ruleProviders, [
        (
          label: 'ads(1)',
          url: 'https://example.com/ads.yaml',
          ageSecretKey: '',
          content: '',
        ),
      ]);
      expect(
        [for (final rule in config.rules) rule.rawValue],
        [
          'RULE-SET,ads(1),REJECT',
          'AND,((RULE-SET,ads(1)),(NETWORK,UDP)),REJECT',
          'RULE-SET,China,DIRECT',
          'MATCH,DIRECT',
        ],
      );
      expect(config.ruleSetNames, {'ads': 'ads(1)', 'cn': 'China'});
      expect(config.skipped, isEmpty);
      expect(config.rules[1].ruleSets, ['ads(1)']);
    });

    test('adds an inline set with its payload', () {
      final config = _read('''
rule-providers:
  local: {type: file, path: ./local.yaml, behavior: classical}
  inline: {type: inline, behavior: domain, payload: [+.example.com]}
''');

      expect(config.skipped, hasLength(1));
      expect(loadYaml(config.ruleProviders.single.content), {
        'payload': ['+.example.com'],
      });
    });

    test('refuses a rule naming a set it cannot take', () {
      expect(
        () => _read('''
rule-providers:
  ads: {type: file, path: ./ads.yaml, behavior: domain}
rules: ["RULE-SET,ads,REJECT"]
''', _app(ruleProviderLabels: {'ads'})),
        throwsA(_issue(.ruleSet, item: 'ads')),
      );
    });
  });

  group('proxies and groups', () {
    test('keeps a proxy the app holds as it is under the app name', () {
      final config = _read(
        '''
proxies:
  - {name: Hong Kong, type: ss, server: hk.example.com, port: 443}
proxy-groups:
  - {name: Proxy, type: select, proxies: [Hong Kong, DIRECT]}
rules:
  - MATCH,Proxy
''',
        _app(
          proxies: [
            {
              'name': 'HK',
              'type': 'ss',
              'server': 'hk.example.com',
              'port': 443,
            },
          ],
        ),
      );

      expect(config.proxies, isEmpty);
      expect(config.proxyGroups.single.proxies, ['HK', 'DIRECT']);
    });

    test('reads the port a share link writes as text as a number', () {
      final config = _read(
        '''
proxies:
  - {name: Hong Kong, type: ss, server: hk.example.com, port: 443}
''',
        _app(
          proxies: [
            {
              'name': 'HK',
              'type': 'ss',
              'server': 'hk.example.com',
              'port': '443',
            },
          ],
        ),
      );

      expect(config.proxies, isEmpty);
    });

    test('takes a proxy keeping an app proxy name, server and credentials '
        'as that proxy, whatever else a share link changed', () {
      final config = _read(
        '''
proxies:
  - name: HK
    type: trojan
    server: hk.example.com
    port: 443
    password: secret
    sni: hk.example.com
  - {name: SG, type: trojan, server: sg.example.com, port: 443, password: new}
proxy-groups:
  - {name: Proxy, type: select, proxies: [HK, SG]}
''',
        _app(
          proxies: [
            {
              'name': 'HK',
              'type': 'trojan',
              'server': 'hk.example.com',
              'port': '443',
              'password': 'secret',
              'udp': true,
              'skip-cert-verify': false,
            },
            {
              'name': 'SG',
              'type': 'trojan',
              'server': 'sg.example.com',
              'port': '443',
              'password': 'old',
            },
          ],
        ),
      );

      expect([for (final proxy in config.proxies) proxy['name']], ['SG-01']);
      expect(config.proxyGroups.single.proxies, ['HK', 'SG-01']);
    });

    test('counts removed dialers even on reused proxies', () {
      final config = _read(
        '''
proxies:
  - {name: Hong Kong, type: ss, server: hk.example.com, dialer-proxy: Relay}
  - {name: Relay, type: ss, server: relay.example.com, dialer-proxy: Chain}
proxy-groups:
  - {name: Chain, type: select, proxies: [DIRECT]}
''',
        _app(
          proxies: [
            {
              'name': 'HK',
              'type': 'ss',
              'server': 'hk.example.com',
              'dialer-proxy': 'Old',
            },
          ],
        ),
      );

      expect(config.proxies, [
        {'name': 'Relay', 'type': 'ss', 'server': 'relay.example.com'},
      ]);
      expect(config.skipped, hasLength(2));
    });

    test('moves a proxy and a group off the names of app proxies', () {
      final config = _read(
        '''
proxies:
  - {name: HK, type: ss, server: new.example.com, port: 443}
  - {name: SG, type: ss, server: sg.example.com, dialer-proxy: Auto}
proxy-groups:
  - {name: Auto, type: url-test, proxies: [HK]}
  - {name: Proxy, type: select, proxies: [Auto, SG]}
rules:
  - DOMAIN,example.com,Auto
ntp: {enable: true, dialer-proxy: Auto}
''',
        _app(
          proxies: [
            {'name': 'HK', 'type': 'ss', 'server': 'old.example.com'},
            {'name': 'Auto', 'type': 'ss', 'server': 'auto.example.com'},
          ],
        ),
      );

      expect(
        [for (final proxy in config.proxies) proxy['name']],
        ['HK-01', 'SG'],
      );
      expect(config.proxies.last, isNot(contains('dialer-proxy')));
      expect(config.skipped, hasLength(2));
      expect(
        [for (final group in config.proxyGroups) group.name],
        ['Auto-01', 'Proxy'],
      );
      expect(
        [for (final group in config.proxyGroups) group.proxies],
        [
          ['HK-01'],
          ['Auto-01', 'SG'],
        ],
      );
      expect(config.rules.single.ruleTarget, 'Auto-01');
      expect(config.outboundNames, containsPair('Auto', 'Auto-01'));
      expect(config.outboundNames, containsPair('HK', 'HK-01'));
    });

    test('moves a proxy, not a group, off another profile\'s groups', () {
      final config = _read('''
proxies:
  - {name: Auto, type: ss, server: new.example.com}
proxy-groups:
  - {name: Proxy, type: select, proxies: [Auto]}
rules:
  - MATCH,Proxy
''', _app(groupNames: {'Auto', 'Proxy'}));

      expect([for (final proxy in config.proxies) proxy['name']], ['Auto-01']);
      expect(config.proxyGroups.single.name, 'Proxy');
      expect(config.proxyGroups.single.proxies, ['Auto-01']);
    });

    test('moves a name the file repeats off its first holder', () {
      final config = _read('''
proxies:
  - {name: A, type: ss, server: a.example.com, dialer-proxy: G}
  - {name: A, type: ss, server: b.example.com}
proxy-groups:
  - {name: G, type: select, proxies: [A]}
  - {name: G, type: select, proxies: [DIRECT]}
rules:
  - MATCH,G
''');

      expect(
        [for (final proxy in config.proxies) proxy['name']],
        ['A', 'A-01'],
      );
      expect(
        [for (final group in config.proxyGroups) group.name],
        ['G', 'G-01'],
      );
      expect(config.proxyGroups.first.proxies, ['A']);
      expect(config.skipped, hasLength(1));
      expect(config.rules.single.ruleTarget, 'G');
    });

    test('takes a proxy the file repeats whole as its first holder', () {
      final config = _read('''
proxies:
  - {name: A, type: ss, server: a.example.com, dialer-proxy: G}
  - {name: A, type: ss, server: a.example.com, dialer-proxy: H}
proxy-groups:
  - {name: G, type: select, proxies: [A]}
  - {name: H, type: select, proxies: [A]}
''');

      expect([for (final proxy in config.proxies) proxy['name']], ['A']);
      expect(config.skipped, hasLength(2));
    });

    test('moves a proxy, not the file\'s group of its name, off another '
        'profile\'s groups', () {
      final config = _read('''
proxies:
  - {name: Auto, type: ss, server: a.example.com}
proxy-groups:
  - {name: Auto, type: select, proxies: [DIRECT]}
''', _app(groupNames: {'Auto'}));

      expect([for (final proxy in config.proxies) proxy['name']], ['Auto-01']);
      expect(config.proxyGroups.single.name, 'Auto');
    });

    test('empty credentials only reuse the same definition', () {
      const node = 'name: X, type: http, server: a.test, username: ""';
      final app = _app(proxies: [Map.of(loadYaml('{$node}') as Map).cast()]);
      expect(_read('proxies: [{$node}]', app).proxies, isEmpty);
      expect(_read('proxies: [{$node, tls: true}]', app).proxies, hasLength(1));
    });

    test('tells accounts of a type without credentials by its key', () {
      List<Object?> namesOf(String proxy, String held) => [
        for (final item in _read(
          'proxies:\n  - $proxy\n',
          _app(proxies: [Map.of(loadYaml(held) as Map).cast()]),
        ).proxies)
          item['name'],
      ];
      const held = '{name: S, type: snell, server: s.example.com, psk: old}';

      expect(
        namesOf(
          '{name: S, type: snell, server: s.example.com, psk: old, udp: true}',
          held,
        ),
        isEmpty,
      );
      expect(
        namesOf(
          '{name: S, type: snell, server: s.example.com, psk: new}',
          held,
        ),
        ['S-01'],
      );
    });

    test('reads names trimmed, with references following', () {
      final config = _read(
        '''
proxies:
  - {name: "HK ", type: ss, server: new.example.com}
proxy-groups:
  - {name: " G", type: select, proxies: ["HK "]}
rules:
  - MATCH,G
''',
        _app(
          proxies: [
            {'name': 'HK', 'type': 'ss', 'server': 'old.example.com'},
          ],
        ),
      );

      expect([for (final proxy in config.proxies) proxy['name']], ['HK-01']);
      expect(config.proxyGroups.single.name, 'G');
      expect(config.proxyGroups.single.proxies, ['HK-01']);
    });

    test('names a proxy without one after its server', () {
      final config = _read('''
proxies:
  - {type: ss, server: a.example.com}
  - {type: ss, server: b.example.com}
''');

      expect(
        [for (final proxy in config.proxies) proxy['name']],
        ['a.example.com', 'b.example.com'],
      );
    });

    test('moves a proxy off a name the Core keeps, but not a group', () {
      final config = _read('''
proxies:
  - {name: GLOBAL, type: ss, server: a.example.com}
proxy-groups:
  - {name: GLOBAL, type: select, proxies: [DIRECT]}
''');

      expect(
        [for (final proxy in config.proxies) proxy['name']],
        ['GLOBAL-01'],
      );
      expect(config.proxyGroups.single.name, 'GLOBAL');
    });

    test('keeps the keys that take in every proxy or provider', () {
      final config = _read('''
proxy-groups:
  - {name: Plain, type: select, proxies: [DIRECT], include-all: false}
  - {name: All, type: select, proxies: [DIRECT], include-all: true}
  - {name: Providers, type: select, include-all-providers: true}
''');

      final [plain, all, providers] = config.proxyGroups;
      expect(plain.definition, {
        'name': 'Plain',
        'type': 'select',
        'proxies': ['DIRECT'],
      });
      expect(all.definition, {
        'name': 'All',
        'type': 'select',
        'proxies': ['DIRECT'],
        'include-all-proxies': true,
        'include-all-providers': true,
      });
      expect(providers.definition, {
        'name': 'Providers',
        'type': 'select',
        'include-all-providers': true,
      });
    });

    test('takes a rule of every type the core reads as it is written', () {
      const contents = {
        'NETWORK': 'udp',
        'AND': '((DOMAIN,a.example),(NETWORK,udp))',
        'OR': '((DOMAIN,a.example),(NETWORK,udp))',
        'NOT': '((DOMAIN,a.example))',
        'RULE-SET': 'ads',
        'DOMAIN-REGEX': r'^a{1,2}$',
        'URL-REGEX': '"^https://a.example/x{1,2}"',
        'USER-AGENT': '"Foo, Bar*"',
      };
      final lines = [
        for (final type in concordSupportedKeys(
          'rule-types',
        ).difference({'MATCH', 'SUB-RULE'}))
          '$type,${contents[type] ?? '1'},REJECT',
        'MATCH,DIRECT',
      ];
      final config = _read(
        jsonEncode({
          'rule-providers': {
            'ads': {
              'type': 'http',
              'url': 'https://example.com/ads.yaml',
              'behavior': 'domain',
            },
          },
          'rules': lines,
        }),
      );

      expect([for (final rule in config.rules) rule.rawValue], lines);
      expect(config.skipped, isEmpty);
    });

    test('drops the SUB-RULE lines, since there are no sub-rules', () {
      final config = _read('''
rules:
  - SUB-RULE,(NETWORK,tcp),streaming
  - MATCH,DIRECT
sub-rules:
  streaming:
    - DOMAIN,video.example,DIRECT
''');

      expect(
        [for (final rule in config.rules) rule.rawValue],
        ['MATCH,DIRECT'],
      );
      expect(config.skipped, hasLength(2));
    });

    test('leaves ids for the caller to assign', () {
      final config = _read('''
proxy-groups:
  - {name: Proxy, type: select, proxies: [DIRECT]}
rules:
  - MATCH,Proxy
''');

      expect(config.proxyGroups.single.id, 0);
      expect(config.rules.single.id, 0);
    });
  });

  group('settings', () {
    test('takes the DNS fields the file writes', () {
      final config = _read('''
dns:
  enable: true
  enhanced-mode: fake-ip
  fake-ip-filter: [+.lan, 123]
  nameserver: ['1.1.1.1#Pick']
  nameserver-policy:
    +.a.org: ['8.8.8.8#My Group', 8.8.4.4]
    +.b.org: '9.9.9.9#My Group'
  fallback-filter: {geoip: false, ipcidr: [240.0.0.0/4]}
  fallback:
''');

      expect(config.skipped, isEmpty);
      final overrides = config.overrides;
      expect(overrides.dnsOverrideKeys, <DnsOverrideKey>{
        .enable,
        .enhancedMode,
        .fakeIpFilter,
        .nameserver,
        .nameserverPolicy,
        .fallbackFilterGeoip,
        .fallbackFilterIpcidr,
      });
      expect(overrides.dns.overrideJson(overrides.dnsOverrideKeys), {
        'enable': true,
        'enhanced-mode': 'fake-ip',
        'fake-ip-filter': ['+.lan', '123'],
        'nameserver': ['1.1.1.1#Pick'],
        'nameserver-policy': {
          '+.a.org': ['8.8.8.8#My%20Group', '8.8.4.4'],
          '+.b.org': '9.9.9.9#My%20Group',
        },
        'fallback-filter': {
          'geoip': false,
          'ipcidr': ['240.0.0.0/4'],
        },
      });
    });

    test('reads the DNS modes in any case, and leaves out a filter whose mode '
        'it cannot read', () {
      final read = _read('''
dns:
  enhanced-mode: Fake-IP
  fake-ip-filter: [+.lan]
  fake-ip-filter-mode: WhiteList
''');
      expect(read.skipped, isEmpty);
      expect(read.overrides.dns.enhancedMode, DnsMode.fakeIp);
      expect(read.overrides.dns.fakeIpFilterMode, FakeIpFilterMode.whitelist);
      expect(read.overrides.dns.fakeIpFilter, ['+.lan']);

      for (final fields in [
        ['fake-ip-filter: [+.lan]', 'fake-ip-filter-mode: sometimes'],
        ['fake-ip-filter-mode: sometimes', 'fake-ip-filter: [+.lan]'],
      ]) {
        final unread = _read('dns:\n  enable: true\n  ${fields.join('\n  ')}');
        expect(unread.skipped, [
          'dns.fake-ip-filter-mode',
          'dns.fake-ip-filter',
        ]);
        expect(unread.overrides.dnsOverrideKeys, {DnsOverrideKey.enable});
      }
    });

    test('a policy takes only the servers its text gives back', () {
      final config = _read('''
dns:
  nameserver-policy:
    +.a.org: 'https://a.org/q?x=1,1.1.1.1#RULES'
    +.b.org: ['https://b.org/q?x=1;', 8.8.8.8, 'tls://b.org#My, Group']
    +.c.org: []
    +.d.org: [[1.1.1.1], 1, null, 9.9.9.9]
''');

      expect(config.skipped, [
        'dns.nameserver-policy: +.a.org: https://a.org/q?x=1,1.1.1.1#RULES',
        'dns.nameserver-policy: +.b.org: https://b.org/q?x=1;',
        'dns.nameserver-policy: +.c.org',
        'dns.nameserver-policy: +.d.org: [1.1.1.1]',
        'dns.nameserver-policy: +.d.org: 1',
        'dns.nameserver-policy: +.d.org: null',
      ]);
      expect(config.overrides.dns.nameserverPolicy.servers, {
        '+.b.org': '8.8.8.8, tls://b.org#My%2C%20Group',
        '+.d.org': '9.9.9.9',
      });
    });

    test('RULES stays the rules, whatever a proxy of the name becomes', () {
      final config = _read(
        'proxies: [{name: RULES, type: ss, server: new.org, port: 1}]',
        _app(
          proxies: [
            {'name': 'RULES', 'type': 'ss', 'server': 'old.org'},
          ],
        ),
      );

      expect(config.proxies.single['name'], isNot('RULES'));
      expect(config.outboundNames['RULES'], 'RULES');
    });

    test('takes the sniffer fields the file writes', () {
      final config = _read('''
sniffer:
  enable: true
  skip-src-address: ['rule-set:lan', 10.0.0.0/8]
  sniff:
    tls: {ports: [443, 8000-9000]}
    HTTP: {override-destination: false}
    QUIC:
''');

      expect(config.skipped, isEmpty);
      final overrides = config.overrides;
      expect(overrides.sniffer.overrideJson(overrides.snifferOverrideKeys), {
        'enable': true,
        'skip-src-address': ['rule-set:lan', '10.0.0.0/8'],
        'sniff': {
          'HTTP': {'ports': <String>[], 'override-destination': false},
          'TLS': {
            'ports': ['443', '8000-9000'],
          },
          'QUIC': {'ports': <String>[]},
        },
      });
    });

    test('takes the NTP fields the file writes, but no dialer', () {
      final config = _read(
        'ntp: {enable: true, server: ntp.a.org, port: 1123, dialer-proxy: Old}',
      );

      expect(config.skipped, ['ntp.dialer-proxy']);
      final overrides = config.overrides;
      expect(overrides.ntp.overrideJson(overrides.ntpOverrideKeys), {
        'enable': true,
        'server': 'ntp.a.org',
        'port': 1123,
      });
    });

    test('a field no page holds is left out alone, by its name', () {
      final config = _read('''
dns:
  ipv6: true
  listen: nowhere
  nameserver: 1.1.1.1
  default-nameserver: []
  cache-max-size: -1
  nameserver-policy: []
  proxy-server-nameserver-policy: {a.org: '1.1.1.1,8.8.8.8'}
  fallback-filter: {ipcidr: [bad], geoip-code: CN}
  unheard-of: 1
sniffer: {sniff: {TLS: 443, SSH: {}}, sniffing: [tls], parse-pure-ip: true}
ntp: {port: 0, interval: 5}
tun: {enable: true}
mixed-port: 7000
rules: ["MATCH,DIRECT"]
''');

      expect(config.skipped, [
        'dns.listen',
        'dns.nameserver',
        'dns.cache-max-size',
        'dns.nameserver-policy',
        'dns.proxy-server-nameserver-policy: a.org: 1.1.1.1,8.8.8.8',
        'dns.fallback-filter.ipcidr',
        'dns.unheard-of',
        'sniffer.sniff.TLS',
        'sniffer.sniff.SSH',
        'sniffer.sniffing',
        'ntp.port',
        'tun',
        'mixed-port',
      ]);
      final overrides = config.overrides;
      expect(overrides.dnsOverrideKeys, <DnsOverrideKey>{
        .ipv6,
        .fallbackFilterGeoipCode,
      });
      expect(overrides.snifferOverrideKeys, {SnifferOverrideKey.parsePureIp});
      expect(overrides.ntpOverrideKeys, {NtpOverrideKey.interval});
      expect(config.rules.single.rawValue, 'MATCH,DIRECT');
    });
  });

  test('filters inline and local nodes with the same editor capabilities', () {
    final app = _app(
      capabilities: const CoreCapabilities(
        implementation: '',
        version: '',
        proxyTypes: {'vmess', 'ss', 'masque', 'mieru', 'zerotier', 'rematch'},
        transports: {'ws'},
        ruleTypes: {},
        ssPlugins: {'obfs'},
        congestionControllers: {},
      ),
    );
    final config = _read('''
proxies: &nodes
  - {name: valid, type: vmess, network: ws, dialer-proxy: Auto, extra: {x: 42}}
  - {name: text, type: ss, plugin: obfs, plugin-opts: {host: a.test}}
  - {name: m, type: masque, network: h2}
  - {name: bad, type: unknown, dialer-proxy: ignored}
  - {name: unsupported, type: http}
  - {name: bad-plugin, type: ss, plugin: restls}
  - {name: bad-network, type: vmess, network: grpc}
  - {name: bad-transport, type: mieru, transport: tls}
  - {name: z, type: zerotier, network: xyz}
  - {name: sub, type: rematch, target-sub-rule: a}
proxy-providers:
  local: {type: inline, payload: *nodes}
''', app);
    expect(config.skipped, hasLength(16));
    expect(config.proxies, [
      {
        'name': 'valid',
        'type': 'vmess',
        'network': 'ws',
        'extra': {'x': 42},
      },
      {
        'name': 'text',
        'type': 'ss',
        'plugin': 'obfs',
        'plugin-opts': {'host': 'a.test'},
      },
      {'name': 'm', 'type': 'masque', 'network': 'h2'},
    ]);
    expect(loadYaml(config.proxyProviders.single.content), {
      'proxies': config.proxies,
    });
  });

  test('uses GUI choices even when capabilities are unrestricted', () {
    final result = _read('''
proxies:
  - {name: A, type: ss, plugin: unknown}
  - {name: B, type: trojan, network: xhttp}
  - {name: C, type: masque, network: ws}
  - {name: D, type: http, dialer-proxy: null}
  - {name: E, type: hysteria, protocol: tls}
proxy-groups: [{name: Pick, type: select, proxies: [A,B,C,D,external]}]
rules: ["MATCH,A"]
''');
    expect(result.skipped, hasLength(5));
    expect(result.proxies.single, {'name': 'D', 'type': 'http'});
    expect(result.proxyGroups.single.proxies, ['A', 'B', 'C', 'D', 'external']);
    expect(result.rules.single.realTarget, 'A');
  });

  test('takes the MASQUE nodes of both modes, by the network each reads', () {
    final result = _read('''
proxies:
  - {name: A, type: masque, network: h3}
  - {name: B, type: masque, network: ''}
  - {name: C, type: masque, protocol: connect-ip, network: h1}
  - {name: D, type: masque, protocol: connect-ip, network: h3-l4proxy}
  - {name: E, type: masque, protocol: other}
rules: ["MATCH,DIRECT"]
''');
    expect(result.proxies, [
      {'name': 'A', 'type': 'masque', 'network': 'h3'},
      {'name': 'B', 'type': 'masque', 'network': ''},
      {
        'name': 'C',
        'type': 'masque',
        'protocol': 'connect-ip',
        'network': 'h1',
      },
    ]);
    expect(result.skipped, hasLength(2));
  });

  test('takes a Hysteria node that holds the faketcp no form offers', () {
    const held = CustomProxy(id: 1, definition: {'type': 'hysteria'});
    expect(held.choicesOf(ProxyField.protocol), isNot(contains('faketcp')));
    final result = _read('''
proxies:
  - {name: H, type: hysteria, protocol: faketcp}
proxy-groups: [{name: Pick, type: select, proxies: [H]}]
rules: ["MATCH,Pick"]
''');
    expect(result.skipped, isEmpty);
    expect(result.proxies.single['protocol'], 'faketcp');
  });

  test(
    'reuses identical nodes and does not confuse a projected name with a skipped reference',
    () {
      final result = _read(
        '''
proxies:
  - {name: HK, type: unsupported}
  - {name: A, type: http, server: p, dialer-proxy: DIRECT}
  - {name: B, type: http, server: p, dialer-proxy: REJECT}
proxy-groups: [{name: Pick, type: select, proxies: [A,B], default-selected: A, empty-fallback: B}]
rules: ["MATCH,B"]
''',
        _app(
          proxies: [
            {'name': 'HK', 'type': 'http', 'server': 'p'},
          ],
        ),
      );
      expect(result.skipped, hasLength(3));
      expect(result.proxies, isEmpty);
      final group = result.proxyGroups.single;
      expect(group.proxies, ['HK']);
      expect(group.defaultSelected, 'HK');
      expect(group.emptyFallback, 'HK');
      expect(result.rules.single.realTarget, 'HK');
    },
  );

  test('a generated group name avoids trimmed skipped rule targets', () {
    final result = _read(
      '''
proxies: [{name: " HK-01 ", type: zerotier}]
proxy-groups:
  - {name: HK, type: select, proxies: [DIRECT]}
  - {name: Pick, type: select, proxies: [HK, HK-01]}
rules: ["DOMAIN-REGEX,a,b,HK-01", "MATCH,HK"]
''',
      _app(
        proxies: [
          {'name': 'HK', 'type': 'http', 'server': 'old.example.com'},
        ],
      ),
    );
    expect(result.skipped, hasLength(1));
    expect(result.proxyGroups.first.name, 'HK-02');
    expect(result.proxyGroups.last.proxies, ['HK-02', 'HK-01']);
    expect(result.rules.map((rule) => rule.realTarget), ['HK-01', 'HK-02']);
  });

  test('keeps only editable group and provider settings', () {
    final result = _read('''
proxy-providers:
  local: {type: inline, filter: A, path: secret, interval: 60, override: {udp: false, extra: true}}
  unused: {type: inline, filter: B}
proxy-groups:
  - {name: Pick, type: select, use: [local], order: a, profileId: 5, memberLayout: [x], exclude-type: ss, strategy: invalid, policy-priority: skip, tolerance: bad}
  - {name: Balance, type: load-balance, strategy: round-robin, hash-key: bad, proxies: [Pick], default-selected: Pick}
''');
    expect(result.skipped, hasLength(0));
    final group = result.proxyGroups.first;
    expect([
      group.profileId,
      group.memberLayout,
      group.tolerance,
      group.policyPriority,
      group.strategy,
    ], everyElement(isNull));
    expect(group.excludeType, 'ss');
    expect(result.proxyGroups.last.defaultSelected, isNull);
    expect(result.proxyGroups.last.hashKey, isNull);
    const override = ProviderOverride(udp: false);
    expect(result.overrides.proxyProviders, {
      'local': const ProxyProviderOptions(
        source: 'local',
        filter: 'A',
        proxyOverride: override,
      ),
      'unused': const ProxyProviderOptions(source: 'unused', filter: 'B'),
    });
  });

  test('empty rule targets never acquire an unnamed proxy', () {
    final config = _read('''
proxies: [{type: http, server: p}]
proxy-groups: [{name: Pick, type: select, proxies: [""], default-selected: "", empty-fallback: ""}]
rules: ["MATCH,", "DOMAIN,a, "]
''');
    expect(config.rules.map((rule) => rule.realTarget), everyElement(isNull));
    expect(config.proxyGroups.single.proxies, ['p']);
    expect(config.proxyGroups.single.defaultSelected, '');
    expect(config.proxyGroups.single.emptyFallback, '');
  });

  test('refuses to reinterpret a payload or parameter as a missing target', () {
    for (final input in [
      'DOMAIN-REGEX,a,b,',
      'IP-CIDR,1.2.3.4/32,,no-resolve',
    ]) {
      expect(Rule.parse(input, resolve: (_) => 'anonymous').realTarget, isNull);
      expect(
        () => _read('rules: ["$input"]'),
        throwsA(_issue(.ruleType, item: input)),
      );
    }
  });

  test('rejects ambiguous rule set labels at their source', () {
    const header = 'rule-providers: {r: {type: http, url: https://r}}\n';
    final app = _app(ruleProviders: {'https://r': 'a,b'});
    for (final rule in ['RULE-SET,r,DIRECT', 'NOT,((RULE-SET,r)),DIRECT']) {
      expect(
        () => _read('${header}rules: ["$rule"]', app),
        throwsA(_issue(.ruleType)),
      );
    }
  });

  test('assigned rule target must survive field trimming', () {
    expect(
      () => _read(
        '''
proxies: [{name: B, type: http, server: p}]
proxy-groups: [{name: Pick, type: select, proxies: [B]}]
rules: ["MATCH,B"]
''',
        _app(
          proxies: [
            {'name': ' X ', 'type': 'http', 'server': 'p'},
          ],
        ),
      ),
      throwsA(_issue(.ruleType)),
    );
  });

  test('matches the original rule target before trimming it', () {
    final config = _read(
      '''
proxies: [{name: " HK ", type: http, server: new}]
proxy-groups: [{name: Pick, type: select, proxies: [" HK "]}]
rules: ["MATCH, HK "]
''',
      _app(
        proxies: [
          {'name': 'HK', 'type': 'http', 'server': 'old'},
        ],
      ),
    );
    expect(config.rules.single.realTarget, 'HK-01');
  });

  group('refuses', () {
    test('a file that is not a config', () {
      expect(() => _read('- a\n- b\n'), throwsA(_issue(.unreadable)));
      expect(() => _read('{}'), throwsA(_issue(.unreadable)));
      expect(() => _read('proxies: [\n'), throwsA(_issue(.unreadable)));
    });

    test('a rule of a type the app does not know', () {
      expect(
        () => _read('rules:\n  - UNKNOWN,a,DIRECT\n'),
        throwsA(_issue(.ruleType, item: 'UNKNOWN,a,DIRECT')),
      );
    });

    test('a rule with an option the app cannot keep, naming both', () {
      for (final (rule, option) in [
        ('SCRIPT,pick,DIRECT,requires-resolve', 'requires-resolve'),
        ('DOMAIN,a.test,DIRECT,extended-matching', 'extended-matching'),
      ]) {
        expect(
          () => _read('rules:\n  - $rule\n'),
          throwsA(
            _issue(
              .ruleOption,
              item: rule,
            ).having((error) => error.detail, 'detail', option),
          ),
        );
      }
    });

    for (final source in [
      'proxy-groups: [null, {name: bad, type: odd}]',
      'proxy-groups: [null, {name: bad, type: relay}]',
      'proxy-providers: {first: null, bad: {type: inline, health-check: []}}',
      'proxy-providers: {first: null, bad: {type: inline, override: []}}',
      'proxy-providers: {first: null, bad: {type: inline, health-check: {enable: true, interval: []}}}',
      'proxy-providers: {first: null, bad: {type: inline, override: {udp: []}}}',
    ]) {
      test('original position for $source', () {
        expect(() => _read(source), throwsA(_issue(.entry, item: '#2 bad')));
      });
    }

    test('rejects an unavailable fallback at its original position', () {
      expect(
        () => _read('''
proxy-groups: [null, {name: Pick, type: select, proxies: [DIRECT], empty-fallback: G}, {name: G, type: select, proxies: [DIRECT]}]
'''),
        throwsA(_issue(.proxy, item: '#2 Pick → G')),
      );
    });

    test('rejects a local rule target outside all groups', () {
      expect(
        () => _read(
          '''
rules: ["SUB-RULE,(NETWORK,tcp),sub", "MATCH,A"]
''',
          _app(
            proxies: [
              {'name': 'A', 'type': 'http'},
            ],
          ),
        ),
        throwsA(_issue(.ruleType, item: '#2 MATCH,A')),
      );
    });

    test('a group the app cannot hold, naming it', () {
      expect(
        () => _read('proxy-groups:\n  - {name: Odd, type: odd}\n'),
        throwsA(_issue(.entry, item: '#1 Odd')),
      );
    });
  });

  group('importing into a custom profile', () {
    const profileId = 1;
    const custom = Profile(
      id: profileId,
      label: 'Custom',
      overrides: ProfileOverrides(dnsOverrideKeys: {DnsOverrideKey.enable}),
      type: ProfileType.custom,
      autoUpdateDuration: Duration.zero,
    );
    const hongKong = CustomProxy(
      id: 5,
      definition: {'name': 'HK', 'type': 'ss', 'server': 'hk.example.com'},
    );

    late Directory home;
    late TestState store;
    late ProviderContainer container;

    setUp(() async {
      loadAppLocalizations(const Locale('en'));
      home = Directory.systemTemp.createTempSync('flclash-custom-import-');
      addTearDown(() => home.deleteSync(recursive: true));
      await useAppPaths(home);
      store = await useTestHost();
      await store.putProfiles([custom]);
      await store.putProxies([hongKong]);
      await store.putGroups(profileId, [
        const ProxyGroup(
          id: 7,
          name: 'Old',
          type: GroupType.Selector,
          proxies: ['HK'],
        ),
      ]);
      await store.putRules([
        const Rule(id: 8, ruleAction: RuleAction.MATCH, ruleTarget: 'Old'),
      ], profileId: profileId);
      await store.putDialer(profileId, 5, 'Old');
      final mocks = coreMocks();
      store.run.keepRuleSets();
      container = ProviderContainer(
        overrides: [coreHandlerProvider.overrideWithValue(mocks.controller)],
      );
      addTearDown(container.dispose);
      globalState.container = container;
      container
        ..listen(customProxiesProvider, (_, _) {})
        ..listen(clashProvidersProvider, (_, _) {})
        ..listen(proxyGroupsProvider(profileId), (_, _) {})
        ..listen(profileRulesProvider(profileId), (_, _) {})
        ..listen(proxyDialersProvider(profileId), (_, _) {});
      await pumpEventQueue();
    });

    test(
      'provider positions use final members in preview and storage',
      () async {
        for (final (members, position, use, expected) in [
          ('DIRECT,DIRECT', 1, true, null),
          ('HK,B', 1, true, null),
          ('HK,B', -1, true, 0),
          ('', -1, true, null),
          ('DIRECT,HK', 1, true, 1),
          ('DIRECT,HK', 1, false, null),
        ]) {
          final action = container.read(profilesActionProvider.notifier);
          final config = await action.readCustomImport(
            profileId,
            utf8.encode('''
proxies: [{name: B, type: ss, server: hk.example.com}]
proxy-providers:
  Pick: {type: inline, payload: []}
proxy-groups:
  - name: Pick
    type: select
    proxies: [$members]
    use: ${use ? '[Pick]' : '[]'}
    use-position: {Pick: $position}
'''),
          );
          final group = config.proxyGroups.single;
          if (use) expect(group.use!.single, 'Pick(1)');
          final positions = expected == null
              ? null
              : {group.use!.single: expected};
          expect(group.usePosition, positions);
          expect(group.definition['use-position'], positions);
          await action.importCustomProfile(profileId, config);
          await pumpEventQueue();
          final saved = (await host.client.proxyGroups(profileId)).single;
          expect(saved.usePosition, positions);
          expect(saved.definition['use-position'], positions);
        }
      },
    );

    test(
      'refuses empty and unsupported templates without replacing the profile',
      () async {
        final action = container.read(profilesActionProvider.notifier);
        container
            .read(coreCapabilitiesStateProvider.notifier)
            .value = const CoreCapabilities(
          implementation: '',
          version: '',
          proxyTypes: {'ss'},
          transports: {},
          ruleTypes: {},
          ssPlugins: {},
          congestionControllers: {},
        );
        for (final (source, skipped) in [
          ('rules: []', null),
          ('dns: {nameserver: private}', 'dns.nameserver'),
          ('proxies: [{name: private, type: http}]', 'private'),
          (
            'proxy-providers: {sub: {type: inline, payload: [{type: http}]}}',
            'proxies',
          ),
          (
            'rules: ["SUB-RULE,(NETWORK,tcp),private"]',
            'SUB-RULE,(NETWORK,tcp),private',
          ),
        ]) {
          await expectLater(
            action.readCustomImport(profileId, utf8.encode(source)),
            throwsA(
              isA<MessageException>().having(
                (e) => e.message,
                'message',
                skipped == null
                    ? currentAppLocalizations.importConfigInvalid
                    : skippedImportText([skipped]),
              ),
            ),
          );
        }
        expect((await host.client.proxyGroups(profileId)).single.name, 'Old');
        expect((await host.client.dialers(profileId)).values.single, 'Old');
        expect(
          container.read(profileProvider(profileId))?.overrides,
          custom.overrides,
        );
      },
    );

    test('a filtered inline source cannot borrow an existing file', () async {
      final local = Profile.normal(label: 'local');
      final file = await (await local.file).create(recursive: true);
      await file.writeAsString(
        'proxies: [{name: Old-US, type: http, server: old.example.com, port: 8080}]',
      );
      await container.read(profilesProvider.notifier).put(local);
      final action = container.read(profilesActionProvider.notifier);
      const source = '''
proxy-providers:
  local:
    type: inline
    payload:
      - {name: New-HK, type: zerotier, network: abc}
proxy-groups:
  - name: Pick
    type: select
    use: [local]
rules:
  - MATCH,Pick
''';
      await expectLater(
        action.readCustomImport(profileId, utf8.encode(source)),
        throwsA(
          isA<MessageException>().having(
            (e) => e.message,
            'message',
            currentAppLocalizations.invalidProxyProvider('local'),
          ),
        ),
      );
      expect((await host.client.proxyGroups(profileId)).single.name, 'Old');
      expect(
        (await host.client.profileRules(profileId)).single.realTarget,
        'Old',
      );
      expect((await host.client.dialers(profileId)).values.single, 'Old');
      expect(
        container.read(profileProvider(profileId))?.overrides,
        custom.overrides,
      );
    });

    test('a generated proxy name leaves skipped targets missing', () async {
      const old = CustomProxy(
        id: 5,
        definition: {
          'name': 'HK',
          'type': 'http',
          'server': 'old.example.com',
          'port': 8080,
        },
      );
      await host.client.tell('proxies.update', {
        'id': old.id,
        'set': {'definition': old.definition},
      });
      await pumpEventQueue();
      final action = container.read(profilesActionProvider.notifier);
      final config = await action.readCustomImport(
        profileId,
        utf8.encode('''
proxies:
  - name: HK
    type: http
    server: new.example.com
    port: 8080
  - name: HK-01
    type: zerotier
    network: abc

proxy-groups:
  - name: Pick
    type: select
    proxies: [HK, HK-01]
    default-selected: HK-01
    empty-fallback: HK-01

rules:
  - MATCH,HK-01
'''),
      );
      expect(config.skipped, hasLength(1));
      await action.importCustomProfile(profileId, config);
      await pumpEventQueue();
      final saved = (await host.client.proxyGroups(profileId)).single;
      final rules = await host.client.profileRules(profileId);
      final nodes = await host.client.customProxies();
      expect(
        {for (final node in nodes) node.name: node.server},
        {'HK': 'old.example.com', 'HK-02': 'new.example.com'},
      );
      for (final group in [config.proxyGroups.single, saved]) {
        expect(group.proxies, ['HK-02', 'HK-01']);
        expect(group.defaultSelected, 'HK-01');
        expect(group.emptyFallback, 'HK-01');
      }
      expect(rules.single.rawValue, 'MATCH,HK-01');
      container.listen(customProfileDataProvider(profileId), (_, _) {});
      await pumpEventQueue();
      final data = container.read(customProfileDataProvider(profileId))!;
      expect(
        proxyGroupIssues(saved, data),
        contains(const CustomIssue.missingProxies(['HK-01'])),
      );
      expect(data.isRuleTarget('HK-01'), isFalse);
      expect(data.isRuleTarget('HK-02'), isTrue);
    });

    test(
      'skipped references never bind to a same-named existing proxy',
      () async {
        final action = container.read(profilesActionProvider.notifier);
        for (final link in [
          'proxy-groups: [{name: G, type: select, proxies: [HK]}]',
          'proxy-groups: [{name: G, type: select, default-selected: HK}]',
          'proxy-groups: [{name: G, type: select, empty-fallback: HK}]',
          'rules: ["MATCH, HK"]',
          'rules: ["DOMAIN-REGEX,a,b,HK"]',
        ]) {
          await expectLater(
            action.readCustomImport(
              profileId,
              utf8.encode('proxies: [{name: " HK ", type: unknown}]\n$link'),
            ),
            throwsA(
              isA<MessageException>().having(
                (e) => e.message,
                'message',
                currentAppLocalizations.invalidProxy('HK'),
              ),
            ),
          );
        }
        expect((await host.client.proxyGroups(profileId)).single.name, 'Old');
        expect(
          (await host.client.profileRules(profileId)).single.realTarget,
          'Old',
        );
        expect((await host.client.dialers(profileId)).values.single, 'Old');
        expect(
          container.read(profileProvider(profileId))?.overrides,
          custom.overrides,
        );
      },
    );

    for (final (type, key) in [('tuic', 'token'), ('ssh', 'private-key')]) {
      test('persists both $type definitions when only $key differs', () async {
        final action = container.read(profilesActionProvider.notifier);
        final username = type == 'ssh' ? 'username: alice, ' : '';
        for (final value in ['first', 'second']) {
          final config = await action.readCustomImport(
            profileId,
            utf8.encode('''
proxies:
  - {name: Node, type: $type, server: a.test, port: 443, $username$key: $value}
proxy-groups:
  - {name: Pick, type: select, proxies: [Node]}
'''),
          );
          await action.importCustomProfile(profileId, config);
          await pumpEventQueue();
        }
        final proxies = await host.client.customProxies();
        expect(
          {
            for (final proxy in proxies)
              if (proxy.type == type) proxy.name: proxy.definition[key],
          },
          {'Node': 'first', 'Node-01': 'second'},
        );
        final groups = await host.client.proxyGroups(profileId);
        expect(groups.single.proxies, ['Node-01']);
      });
    }

    test(
      'Tailscale upstream stays local when replacing a custom profile',
      () async {
        final action = container.read(profilesActionProvider.notifier);
        await container
            .read(profilesProvider.notifier)
            .put(
              custom.copyWith(
                overrides: const ProfileOverrides(tailscaleDialerProxy: 'Old'),
              ),
            );
        final config = await action.readCustomImport(
          profileId,
          utf8.encode('''
proxy-groups:
  - {name: New, type: select, proxies: [DIRECT]}
mesh:
  tailscale: {enable: true, dialer-proxy: New}
'''),
        );
        await action.importCustomProfile(profileId, config);
        expect(
          container
              .read(profileProvider(profileId))!
              .overrides
              .tailscaleDialerProxy,
          'Old',
        );
        await pumpEventQueue();
      },
    );

    for (final change in ['deleted', 'saved']) {
      test('${change == 'saved' ? 'F2217' : 'F2195'} a provider $change while '
          'queued is not written back', () async {
        final release = Completer<void>();
        final asked = <Object?>[];
        final logs = <String>[];
        final previous = debugPrint;
        addTearDown(() => debugPrint = previous);
        debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
        Profile? last() => container
            .read(profilesProvider)
            .where((profile) => profile.label == 'p5')
            .firstOrNull;
        store.run.answers['resources.update'] = (params) async {
          asked.add(params['id']);
          await release.future;
          if (container.read(profileProvider(params['id'] as int)) == null) {
            throw const CoreMethodException(
              code: 'conflict',
              message: 'gone',
              details: {'kind': 'conflict', 'state': 'superseded'},
            );
          }
          return null;
        };
        final action = container.read(profilesActionProvider.notifier);
        final config = await action.readCustomImport(
          profileId,
          utf8.encode('''
proxy-providers:
${[for (var i = 1; i <= 5; i++) '  p$i: {type: http, url: https://example.com/$i}'].join('\n')}
proxy-groups:
  - {name: Proxy, type: select, use: [p1, p2, p3, p4, p5]}
'''),
        );
        final importing = action.importCustomProfile(profileId, config);
        await pumpEventQueue();
        expect(asked, hasLength(4));
        final queued = last()!;
        final file = await queued.file;
        final expected = change == 'deleted'
            ? null
            : queued.copyWith(autoUpdate: false);
        change == 'deleted'
            ? await action.deleteProfile(queued.id)
            : await action.saveContent(expected!, utf8.encode('mine'));
        release.complete();
        await importing;

        expect(asked.contains(queued.id), change == 'deleted');
        expect(last()?.copyWith(lastUpdateDate: null), expected);
        expect(
          await file.exists() ? await file.readAsString() : null,
          change == 'saved' ? 'mine' : null,
        );
        expect(logs.where((line) => line.contains('banner: ')), isEmpty);
      });
    }

    group('F2218 failures of a mixed import', () {
      late List<String> logs;
      late Completer<void> release;

      setUp(() async {
        TestWidgetsFlutterBinding.ensureInitialized();
        release = Completer<void>();
        store.run.answers['resources.update'] = (_) async {
          await release.future;
          throw const CoreMethodException(code: 'unavailable', message: '404');
        };
        logs = [];
        final previous = debugPrint;
        addTearDown(() => debugPrint = previous);
        debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      });

      const own =
          '  own: {type: inline, payload: [{name: X, type: ss, '
          'server: x.test, port: 1, cipher: none, password: p}]}';
      const remote = '  far: {type: http, url: https://example.com/far}';

      Future<void> import(List<String> providers) async {
        final action = container.read(profilesActionProvider.notifier);
        final config = await action.readCustomImport(
          profileId,
          utf8.encode('''
proxy-providers:
${providers.join('\n')}
proxy-groups:
  - {name: Proxy, type: select, use: [own, far]}
'''),
        );
        final importing = action.importCustomProfile(profileId, config);
        await pumpEventQueue();
        release.complete();
        await importing;
        await pumpEventQueue();
      }

      Iterable<String> where(String mark) =>
          logs.where((line) => line.contains(mark));

      test('names the one that failed', () async {
        await import([own, remote]);
        expect(where('banner: ').single, contains('far: '));
        expect(where(' ===> '), hasLength(1));
      });
    });

    for (final kind in ['proxy', 'rule']) {
      for (final change in ['deleted', 'edited']) {
        test('F2208 an inline $kind provider $change while others download is '
            'not created again', () async {
          final release = Completer<void>();
          var requests = 0;
          store.run.answers['resources.update'] = (_) async {
            requests++;
            await release.future;
            return null;
          };
          final action = container.read(profilesActionProvider.notifier);
          final config = await action.readCustomImport(
            profileId,
            utf8.encode('''
proxy-providers:
${[for (var i = 1; i <= 4; i++) '  p$i: {type: http, url: https://example.com/$i}'].join('\n')}
  own: {type: inline, payload: [{name: X, type: ss, server: x.test, port: 1, cipher: none, password: p}]}
rule-providers:
  set: {type: inline, behavior: domain, payload: [first.test]}
proxy-groups:
  - {name: Proxy, type: select, use: [p1, p2, p3, p4, own]}
rules:
  - RULE-SET,set,Proxy
  - MATCH,Proxy
'''),
          );
          final importing = action.importCustomProfile(profileId, config);
          bool created() =>
              container
                  .read(profilesProvider)
                  .any((profile) => profile.label == 'own') &&
              container
                  .read(clashProvidersProvider)
                  .requireValue
                  .any((provider) => provider.label == 'set');
          while (requests < 4 || !created()) {
            await pumpEventQueue();
          }
          const mine = 'mine.test';
          Future<File> file;
          Object? Function() row;
          if (kind == 'proxy') {
            Profile? own() => container
                .read(profilesProvider)
                .where((profile) => profile.label == 'own')
                .firstOrNull;
            final created = own()!;
            file = created.file;
            row = own;
            change == 'deleted'
                ? await action.deleteProfile(created.id)
                : await action.saveContent(created, utf8.encode(mine));
          } else {
            final providers = container.read(
              clashProvidersActionProvider.notifier,
            );
            ClashProvider? set() => container
                .read(clashProvidersProvider)
                .requireValue
                .where((provider) => provider.label == 'set')
                .firstOrNull;
            final created = set()!;
            file = created.path.then(File.new);
            row = set;
            change == 'deleted'
                ? container
                      .read(clashProvidersProvider.notifier)
                      .del(created.id)
                : await providers.change(
                    created,
                    previous: created,
                    content: utf8.encode(mine),
                  );
          }
          release.complete();
          await importing;

          expect(row(), change == 'deleted' ? isNull : isNotNull);
          final saved = await file;
          if (change == 'edited') {
            expect(await saved.readAsString(), mine);
          } else if (kind == 'proxy') {
            expect(await saved.exists(), isFalse);
          }
        });
      }
    }

    test('keeps every declared provider of a config that names none', () async {
      store.run.answers['resources.update'] = (_) async => null;
      final action = container.read(profilesActionProvider.notifier);
      final config = await action.readCustomImport(
        profileId,
        File('services/host/tests/custom_import.yaml').readAsBytesSync(),
      );
      await action.importCustomProfile(profileId, config);
      await pumpEventQueue();

      // The host makes its config of these, in `proxy_providers.rs`.
      final sent = store.calls.lastWhere((c) => c.$1 == 'profiles.import').$2;
      final expected = jsonDecode(
        File('services/host/tests/custom_import.json').readAsStringSync(),
      );
      final sections = sent! as Map<String, Object?>;
      final overrides = sections['overrides']! as Map;
      final ids = [
        for (final row in sections['proxies']! as List) (row as Map)['id'],
      ];
      expect({
        'overrides': {
          'proxy-providers': _given(overrides['proxy-providers']),
          'profile-proxies': [
            for (final id in overrides['profile-proxies'] as List)
              200 + ids.indexOf(id),
          ],
          for (final section in ['dns', 'sniffer', 'ntp']) ...{
            section: _given(overrides[section]),
            '$section-override-keys': overrides['$section-override-keys'],
          },
        },
        'outbound_names': {
          for (final name in ['Pick', 'One Auto', 'Two Auto'])
            name: (sections['outbound_names']! as Map)[name],
        },
        'rule_set_names': sections['rule_set_names'],
        for (final key in [
          'groups',
          'rules',
          'subscriptions',
          'rule_sets',
          'proxies',
        ])
          key: [
            for (final row in sections[key]! as List)
              (_given(row)! as Map)..remove('id'),
          ],
      }, expected);
      final kept = container.read(profileProvider(profileId))!.overrides;
      expect(kept.proxyProviders.keys, ['One', 'Two', 'Three', 'Four']);
    });

    test(
      'takes a profile the app has for a provider, and follows it',
      () async {
        final mine = Profile.normal(
          label: 'Mine',
          url: 'https://a.example/one',
        );
        await container.read(profilesProvider.notifier).put(mine);
        final action = container.read(profilesActionProvider.notifier);
        final config = await action.readCustomImport(
          profileId,
          utf8.encode('''
proxy-providers:
  One: {type: http, url: https://a.example/one}
'''),
        );
        await action.importCustomProfile(profileId, config);
        await pumpEventQueue();

        String? source() => container
            .read(profileProvider(profileId))!
            .overrides
            .proxyProviders['One']
            ?.source;
        expect(source(), 'Mine');
        expect(
          store.calls.map((c) => c.$1),
          isNot(contains('resources.update')),
        );

        await host.client.tell('profiles.update', {
          'id': mine.id,
          'set': {'label': 'Renamed'},
        });
        await pumpEventQueue();
        expect(source(), 'Renamed');
      },
    );

    test(
      'leaves the profile as it was when an inline one is refused',
      () async {
        store.run.answers['resources.make_config'] = (params) {
          final file = File('${home.path}/${params['file']}');
          if (file.readAsStringSync().contains('BAD')) {
            throw const CoreMethodException(
              code: 'rejected',
              message: 'refused',
            );
          }
          return null;
        };
        final action = container.read(profilesActionProvider.notifier);
        String node(String name) =>
            '{type: inline, payload: [{name: $name, type: ss, server: x.test, '
            'port: 1, cipher: none, password: p}]}';
        final config = await action.readCustomImport(
          profileId,
          utf8.encode('''
proxy-providers:
  good: ${node('X')}
  bad: ${node('BAD')}
  far: {type: http, url: https://a.example/far}
proxy-groups:
  - {name: Proxy, type: select, use: [good, bad, far]}
'''),
        );

        await expectLater(
          action.importCustomProfile(profileId, config),
          throwsA(
            isA<MessageException>().having(
              (e) => e.message,
              'message',
              currentAppLocalizations.failedItem('bad', 'refused'),
            ),
          ),
        );
        await pumpEventQueue();

        expect(
          container.read(profilesProvider).map((profile) => profile.label),
          ['Custom'],
        );
        expect((await host.client.proxyGroups(profileId)).single.name, 'Old');
        expect((await host.client.dialers(profileId)).values.single, 'Old');
        expect(
          container.read(profileProvider(profileId))?.overrides,
          custom.overrides,
        );
      },
    );

    test('replaces the profile and adds what it brings to the app', () async {
      final action = container.read(profilesActionProvider.notifier);
      final config = await action.readCustomImport(
        profileId,
        utf8.encode('''
proxy-providers:
  local: {type: inline, payload: [{name: L, type: ss, server: l.example.com}]}
rule-providers:
  ads: {type: http, url: https://example.com/ads.txt}
proxies:
  - {name: SG, type: ss, server: sg.example.com, dialer-proxy: HK}
proxy-groups:
  - {name: Proxy, type: select, proxies: [SG, HK], use: [local]}
rules:
  - RULE-SET,ads,REJECT
  - MATCH,Proxy
'''),
      );

      await action.importCustomProfile(profileId, config);
      await pumpEventQueue();

      final local = container
          .read(profilesProvider)
          .singleWhere((profile) => profile.label == 'local');
      expect(local.type, ProfileType.file);
      expect(local.lastUpdateDate, isNotNull);
      expect(
        await (await local.file).readAsString(),
        contains('l.example.com'),
      );
      final ads = (await host.client.ruleSets()).single;
      expect((ads.label, ads.url), ('ads', 'https://example.com/ads.txt'));
      expect(
        [
          for (final (method, params) in store.calls)
            if (method == 'resources.update') params,
        ],
        [
          {'kind': 'rule_set', 'id': ads.id},
        ],
      );
      final proxies = await host.client.customProxies();
      expect([for (final proxy in proxies) proxy.name], ['HK', 'SG']);
      final groups = await host.client.proxyGroups(profileId);
      expect([for (final group in groups) group.name], ['Proxy']);
      expect(groups.single.proxies, ['SG', 'HK']);
      expect(groups.single.use, ['local']);
      expect(
        [
          for (final rule in await host.client.profileRules(profileId))
            rule.rawValue,
        ],
        ['RULE-SET,ads,REJECT', 'MATCH,Proxy'],
      );
      expect(await host.client.dialers(profileId), isEmpty);
      expect(proxies.last.definition, isNot(contains('dialer-proxy')));
      expect(config.skipped, hasLength(1));
      final kept = container.read(profileProvider(profileId))!.overrides;
      expect(kept.proxyProviders.keys, ['local']);
      expect(kept.proxyProviders['local']?.source, 'local');
      expect(kept.profileProxies, [proxies.last.id]);
      expect(
        kept.copyWith(proxyProviders: const {}, profileProxies: const []),
        custom.overrides,
      );
    });

    test(
      'a DNS server follows the group it names, and goes without it',
      () async {
        await store.putProxies([
          const CustomProxy(id: 6, definition: {'name': 'Pick', 'type': 'ss'}),
        ]);
        await pumpEventQueue();
        final action = container.read(profilesActionProvider.notifier);
        final config = await action.readCustomImport(
          profileId,
          utf8.encode('''
proxy-groups: [{name: Pick, type: select, proxies: [DIRECT]}]
rule-providers: {ads: {type: http, url: https://a.example/ads}}
dns:
  nameserver: ['1.1.1.1#Pick', '8.8.8.8#HK', 223.5.5.5]
  nameserver-policy: {'rule-set:ads': 1.1.1.1, 'rule-set:gone': 8.8.8.8, a.org: '1.1.1.1# '}
'''),
        );
        final name = config.proxyGroups.single.name;
        expect(name, isNot('Pick'));

        expect(await action.importCustomProfile(profileId, config), [
          'dns.nameserver: 8.8.8.8#HK',
          'dns.nameserver-policy: rule-set:gone',
          'dns.nameserver-policy: a.org: 1.1.1.1#%20',
        ]);
        await pumpEventQueue();
        final dns = container.read(profileProvider(profileId))!.overrides.dns;
        expect(dns.nameserver, ['1.1.1.1#$name', '223.5.5.5']);
        expect(dns.nameserverPolicy.servers, {'rule-set:ads': '1.1.1.1'});
      },
    );

    test('settings alone leave the groups, the rules and the TUN', () async {
      await host.client.tell('profiles.update', {
        'id': profileId,
        'set': {
          'overrides/tun': const ProfileTun(mtu: 1400).toJson(),
          'overrides/tun-override-keys': ['mtu'],
        },
      });
      await pumpEventQueue();
      final action = container.read(profilesActionProvider.notifier);
      final config = await action.readCustomImport(
        profileId,
        utf8.encode('ntp: {enable: true}'),
      );
      expect(config.bringsRouting, isFalse);

      expect(await action.importCustomProfile(profileId, config), isEmpty);
      await pumpEventQueue();

      final kept = container.read(profileProvider(profileId))!.overrides;
      expect(kept.customNtpEnabled, isTrue);
      expect(kept.dnsOverrideKeys, custom.overrides.dnsOverrideKeys);
      expect(kept.tun.mtu, 1400);
      expect(kept.tunOverrideKeys, {TunOverrideKey.mtu});
      expect((await host.client.proxyGroups(profileId)).single.name, 'Old');
      expect(
        (await host.client.profileRules(profileId)).single.realTarget,
        'Old',
      );
      expect((await host.client.dialers(profileId)).values.single, 'Old');
    });

    test('keeps the policy-priority of a smart group it saves', () async {
      final action = container.read(profilesActionProvider.notifier);
      final config = await action.readCustomImport(
        profileId,
        utf8.encode('''
proxy-groups:
  - {name: Smart, type: smart, proxies: [HK], policy-priority: 'HK:1.5;US:0.8'}
rules:
  - MATCH,Smart
'''),
      );

      await action.importCustomProfile(profileId, config);
      await pumpEventQueue();

      final groups = await host.client.proxyGroups(profileId);
      expect(groups.single.definition, {
        'name': 'Smart',
        'type': 'smart',
        'proxies': ['HK'],
        'policy-priority': 'HK:1.5;US:0.8',
      });
    });

    test(
      'reuses an existing proxy but clears the old profile dialer',
      () async {
        await host.client.tell('proxies.update', {
          'id': hongKong.id,
          'set': {'definition/dialer-proxy': 'Old'},
        });
        await pumpEventQueue();
        final action = container.read(profilesActionProvider.notifier);
        final config = await action.readCustomImport(
          profileId,
          utf8.encode('''
proxies:
  - {name: Hong Kong, type: ss, server: hk.example.com, dialer-proxy: Relay}
proxy-groups:
  - {name: Relay, type: select, proxies: [DIRECT]}
  - {name: Proxy, type: select, proxies: [Hong Kong]}
'''),
        );

        await action.importCustomProfile(profileId, config);
        await pumpEventQueue();

        expect(
          [for (final proxy in await host.client.customProxies()) proxy.id],
          [hongKong.id],
        );
        expect(await host.client.dialers(profileId), isEmpty);
      },
    );

    test('reports what it cannot read in the app language', () async {
      final action = container.read(profilesActionProvider.notifier);

      await expectLater(
        action.readCustomImport(
          profileId,
          utf8.encode('rules:\n  - UNKNOWN,a,DIRECT\n'),
        ),
        throwsA(
          isA<MessageException>().having(
            (error) => error.message,
            'message',
            currentAppLocalizations.failedItem(
              'UNKNOWN,a,DIRECT',
              currentAppLocalizations.ruleTextInvalid,
            ),
          ),
        ),
      );
      await expectLater(
        action.readCustomImport(profileId, utf8.encode('- invalid\n')),
        throwsA(
          isA<MessageException>().having(
            (error) => error.message,
            'message',
            currentAppLocalizations.importConfigInvalid,
          ),
        ),
      );

      final l = loadAppLocalizations(const Locale('zh'));
      addTearDown(() => loadAppLocalizations(const Locale('en')));
      await expectLater(
        action.readCustomImport(
          profileId,
          utf8.encode('''
rule-providers:
  ads: {type: file, path: ./ads.yaml, behavior: domain}
rules: ["RULE-SET,ads,REJECT"]
'''),
        ),
        throwsA(
          isA<MessageException>().having(
            (error) => error.message,
            'message',
            l.failedItem('ads', l.cannotImport),
          ),
        ),
      );
    });
  });
}
