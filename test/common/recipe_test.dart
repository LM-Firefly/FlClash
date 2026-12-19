import 'dart:convert';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/core_compose.dart';

Future<Map<String, dynamic>> _compose(
  Map<String, Object?> source, {
  PatchClashConfig patchConfig = const PatchClashConfig(),
  ProfileOverrides overrides = const ProfileOverrides(),
  bool appendSystemDns = false,
  String? os,
  List<Rule> addedRules = const [],
  List<String> authentication = const [],
  Map<String, String> exitTargets = const {},
  List<MitmModuleSource> mitmModules = const [],
  Tailscale tailscale = defaultTailscale,
}) => composedByCore(
  source,
  android: os == 'android',
  recipePatchOf(
    PatchInputs(
      patchConfig: patchConfig,
      overrides: overrides,
      appendSystemDns: appendSystemDns,
      os: os,
      addedRules: addedRules,
      defaultUA: 'FlClash-Test',
      authentication: authentication,
      exitTargets: exitTargets,
      mitmModules: mitmModules,
      tailscale: tailscale,
    ),
  ),
);

void main() {
  group('a recipe', () {
    test('leaves out what the Core takes by default', () {
      expect(const Recipe(source: '/profiles/1.yaml').toJson(), {
        'source': {'path': '/profiles/1.yaml'},
      });
    });

    test('names what it holds back and where each entry goes', () {
      const recipe = Recipe(
        source: '/profiles/1.yaml',
        inbounds: false,
        system: false,
        script: '/scripts/2.js',
        providers: '/providers/1',
      );

      expect(
        recipe.withPatch(const [
          PatchEntry.replace(['a/b', 'c~d'], 1),
          PatchEntry.delete([
            'tun',
            'route-address',
          ], condition: PatchCondition.equals(['tun', 'route-address'], [])),
          PatchEntry.append(
            ['tun', 'route-address'],
            ['10.0.0.0/8'],
            condition: PatchCondition.isNot(['tun', 'route-address'], null),
          ),
        ], hostEffects: false).toJson(),
        {
          'source': {
            'path': '/profiles/1.yaml',
            'inbounds': false,
            'system': false,
          },
          'script': '/scripts/2.js',
          'providers': '/providers/1',
          'host-effects': false,
          'patch': [
            {'op': 'replace', 'path': '/a~1b/c~0d', 'value': 1},
            {
              'op': 'delete',
              'path': '/tun/route-address',
              'if': {'path': '/tun/route-address', 'is': <Object?>[]},
            },
            {
              'op': 'append',
              'path': '/tun/route-address',
              'value': ['10.0.0.0/8'],
              'if': {'path': '/tun/route-address', 'is-not': null},
            },
          ],
        },
      );
    });

    test('equals one with the same entries', () {
      Recipe of(int port) =>
          const Recipe(source: '/profiles/1.yaml').withPatch([
            PatchEntry.replace(const ['port'], port),
          ], hostEffects: true);

      expect(of(7890), of(7890));
      expect(of(7890), isNot(of(7891)));
    });
  });

  composedTest(
    'the patch puts the app settings and the added rules over a profile',
    () async {
      final config = await _compose(
        {
          'dns': {
            'enable': true,
            'nameserver': ['1.1.1.1'],
          },
          'hosts': {'kept.local': '10.0.0.1'},
          'proxy-groups': [
            {
              'name': 'Original',
              'type': 'select',
              'proxies': ['DIRECT'],
            },
          ],
          'rules': ['DOMAIN,existing.example,DIRECT', 'MATCH,Original'],
        },
        patchConfig: const PatchClashConfig(
          mixedPort: 7893,
          port: 7890,
          socksPort: 7891,
          redirPort: 7892,
          tproxyPort: 7894,
          allowLan: true,
          ipv6: true,
          hosts: {'router.local': '192.168.1.1,192.168.1.2'},
        ),
        appendSystemDns: true,
        os: 'linux',
        addedRules: const [
          Rule(
            ruleAction: RuleAction.DOMAIN_SUFFIX,
            content: 'added.example',
            ruleTarget: 'MATCH',
            customExit: true,
          ),
        ],
      );

      expect(config['mixed-port'], 7893);
      expect(config['tproxy-port'], 7894);
      expect(config['allow-lan'], true);
      expect(config['global-ua'], 'FlClash-Test');
      expect(config['profile']['store-selected'], false);
      expect(config['dns']['nameserver'], ['1.1.1.1']);
      expect(config['dns']['append-system'], true);
      expect(config['hosts'], {
        'kept.local': '10.0.0.1',
        'router.local': ['192.168.1.1', '192.168.1.2'],
      });
      expect(config['rules'], [
        'DOMAIN-SUFFIX,added.example,Original',
        'DOMAIN,existing.example,DIRECT',
        'MATCH,Original',
      ]);
    },
  );

  group('custom exits', () {
    Rule exitRule(String content, String exit) => Rule(
      ruleAction: RuleAction.DOMAIN_SUFFIX,
      content: content,
      ruleTarget: exit,
      customExit: true,
    );

    Future<List<Object?>> addedRulesOf({
      List<String> groups = const [],
      Map<String, String> exitTargets = const {},
      List<Rule>? addedRules,
    }) async {
      final rules =
          (await _compose(
                {
                  'proxies': [
                    {'name': 'HK', 'type': 'direct'},
                  ],
                  'proxy-groups': [
                    for (final name in ['Proxy', ...groups])
                      {
                        'name': name,
                        'type': 'select',
                        'proxies': ['DIRECT'],
                      },
                  ],
                  'rules': ['DOMAIN,existing.example,DIRECT', 'MATCH,Proxy'],
                },
                addedRules:
                    addedRules ??
                    [
                      exitRule('a.example', 'Media'),
                      exitRule('b.example', 'AI'),
                    ],
                exitTargets: exitTargets,
              ))['rules']
              as List;
      return rules.take(rules.length - 2).toList();
    }

    composedTest('go where each is mapped', () async {
      expect(await addedRulesOf(exitTargets: {'Media': 'HK', 'AI': 'DIRECT'}), [
        'DOMAIN-SUFFIX,a.example,HK',
        'DOMAIN-SUFFIX,b.example,DIRECT',
      ]);
    });

    composedTest('go by default where the last MATCH rule goes', () async {
      expect(await addedRulesOf(exitTargets: {'AI': 'HK'}), [
        'DOMAIN-SUFFIX,a.example,Proxy',
        'DOMAIN-SUFFIX,b.example,HK',
      ]);
    });

    composedTest(
      'take a group of their name only while left on default',
      () async {
        expect(
          await addedRulesOf(
            groups: ['Media', 'AI'],
            exitTargets: {'AI': 'HK'},
          ),
          ['DOMAIN-SUFFIX,a.example,Media', 'DOMAIN-SUFFIX,b.example,HK'],
        );
      },
    );

    composedTest(
      'fall back in the same order from a target that is gone',
      () async {
        expect(
          await addedRulesOf(
            groups: ['AI'],
            exitTargets: {'Media': 'Gone', 'AI': 'Gone'},
          ),
          ['DOMAIN-SUFFIX,a.example,Proxy', 'DOMAIN-SUFFIX,b.example,AI'],
        );
      },
    );

    composedTest('keep their rule options', () async {
      expect(
        await addedRulesOf(
          addedRules: const [
            Rule(
              ruleAction: RuleAction.IP_CIDR,
              content: '10.0.0.0/8',
              ruleTarget: 'Media',
              customExit: true,
              noResolve: true,
            ),
          ],
          exitTargets: {'Media': 'HK'},
        ),
        ['IP-CIDR,10.0.0.0/8,HK,no-resolve'],
      );
    });

    composedTest('leave a rule that names its target alone', () async {
      expect(
        await addedRulesOf(
          groups: ['Media'],
          addedRules: const [
            Rule(
              ruleAction: RuleAction.DOMAIN,
              content: 'c.example',
              ruleTarget: 'Media',
            ),
          ],
          exitTargets: {'Media': 'HK'},
        ),
        ['DOMAIN,c.example,Media'],
      );
    });
  });

  group('module exits', () {
    const module = MitmModuleSource(
      name: '1',
      path: 'modules/1.sgmodule',
      policies: {'Media', 'PROXY', 'AI'},
    );

    Future<Map<String, dynamic>> composed(
      Map<String, Object?> source,
      Map<String, String> exitTargets,
    ) => _compose(
      source,
      patchConfig: const PatchClashConfig(mitm: Mitm(enable: true)),
      exitTargets: exitTargets,
      mitmModules: const [module],
    );

    Map<String, Object?> subscription(List<String> groups, String match) => {
      'proxies': [
        {'name': 'HK', 'type': 'direct'},
      ],
      'proxy-groups': [
        for (final name in groups)
          {
            'name': name,
            'type': 'select',
            'proxies': ['DIRECT'],
          },
      ],
      'rules': ['MATCH,$match'],
    };

    composedTest(
      'go to a group of their name, then where MATCH goes',
      () async {
        final config = await composed(
          subscription(['Proxy', 'Media'], 'Proxy'),
          {},
        );

        expect(config['mitm']['module-policy'], {
          'Media': 'Media',
          'PROXY': 'Proxy',
          'AI': 'Proxy',
        });
        expect(config['rules'], ['MATCH,Proxy']);
      },
    );

    composedTest(
      'go where the profile maps them, and back from a target gone',
      () async {
        final config = await composed(
          subscription(['Proxy', 'Media'], 'Proxy'),
          {'PROXY': 'HK', 'AI': 'DIRECT', 'Media': 'Gone'},
        );

        expect(config['mitm']['module-policy'], {
          'Media': 'Media',
          'PROXY': 'HK',
          'AI': 'DIRECT',
        });
      },
    );

    composedTest('in a custom profile go to its own groups', () async {
      final config = await composed(
        subscription(['Media', 'Select'], 'Select'),
        {'AI': 'Media'},
      );

      expect(config['mitm']['module-policy'], {
        'Media': 'Media',
        'PROXY': 'Select',
        'AI': 'Media',
      });
    });
  });

  // The Core re-reads these two keys out of the profile on every apply, so a
  // subscription that ships them would otherwise decide whether GEO databases
  // auto-update, even switching the updater back on after the user turned it
  // off.
  composedTest('the app setting owns the geo updater', () async {
    final config = await _compose(
      {'geo-auto-update': true, 'geo-update-interval': 6},
      patchConfig: const PatchClashConfig(
        geoAutoUpdate: false,
        geoUpdateInterval: 48,
      ),
    );

    expect(config['geo-auto-update'], false);
    expect(config['geo-update-interval'], 48);
  });

  composedTest('the app owns local authentication', () async {
    const profile = {
      'authentication': ['subscription:injected'],
      'skip-auth-prefixes': ['127.0.0.1/32'],
    };

    final enabled = await _compose(
      profile,
      authentication: const ['user:pass'],
    );
    expect(enabled['authentication'], ['user:pass']);
    expect(enabled['skip-auth-prefixes'], isEmpty);

    final disabled = await _compose(profile);
    expect(disabled['authentication'], isEmpty);
    expect(disabled['skip-auth-prefixes'], isEmpty);
  });

  group('DNS', () {
    const profileDns = {
      'enable': true,
      'direct-nameserver': ['223.5.5.5'],
      'proxy-server-nameserver': ['8.8.4.4'],
      'proxy-server-nameserver-policy': {
        'www.example.com': ['8.8.8.8'],
      },
      'nameserver': ['9.9.9.9'],
    };

    composedTest(
      'a profile with its DNS on keeps the keys the app cannot edit',
      () async {
        expect(
          (await _compose({'dns': profileDns}))['dns'],
          (await unpatchedByCore({'dns': profileDns}))['dns'],
        );
      },
    );

    composedTest(
      'a profile without its DNS on resolves with the default',
      () async {
        final fallback = (await unpatchedByCore({
          'dns': defaultDnsSection,
        }))['dns'];

        expect((await _compose({}))['dns'], fallback);
        expect(
          (await _compose({
            'dns': {...profileDns, 'enable': false},
          }))['dns'],
          fallback,
        );
      },
    );
  });

  group('interface-name mode', () {
    Future<Map<String, dynamic>> composed(PatchClashConfig config) =>
        _compose({'interface-name': 'en0'}, patchConfig: config, os: 'linux');

    // The default mode, so a subscription value must not reach the Core.
    composedTest('clear forces interface-name empty', () async {
      expect((await composed(const PatchClashConfig()))['interface-name'], '');
    });

    composedTest('follow leaves the profile value untouched', () async {
      final config = await composed(
        const PatchClashConfig(interfaceNameMode: InterfaceNameMode.follow),
      );

      expect(config['interface-name'], 'en0');
    });

    composedTest('custom writes the configured interface name', () async {
      final config = await composed(
        const PatchClashConfig(
          interfaceNameMode: InterfaceNameMode.custom,
          interfaceName: 'eth0',
        ),
      );

      expect(config['interface-name'], 'eth0');
    });
  });

  group('transparent ports', () {
    test('follow what each platform can open', () {
      expect(transparentPortsOf('linux'), (redir: true, tproxy: true));
      expect(transparentPortsOf('android'), (redir: true, tproxy: true));
      expect(transparentPortsOf('macos'), (redir: true, tproxy: false));
      expect(transparentPortsOf('windows'), (redir: false, tproxy: false));
    });

    test('a port the platform cannot open is sent as 0 and kept', () {
      const config = PatchClashConfig(redirPort: 7892, tproxyPort: 7894);
      Map<String, Object?> inbound(TransparentPorts ports) =>
          inboundConfigOf(config, authentication: [], transparent: ports);

      final all = inbound((redir: true, tproxy: true));
      expect([all['redir-port'], all['tproxy-port']], [7892, 7894]);
      final none = inbound((redir: false, tproxy: false));
      expect([none['redir-port'], none['tproxy-port']], [0, 0]);
      expect([config.redirPort, config.tproxyPort], [7892, 7894]);
    });
  });

  group('network settings', () {
    composedTest('tun leaves the stack and the rest to the profile', () async {
      final config = await _compose({
        'tun': {
          'stack': 'system',
          'mtu': 1500,
          'strict-route': true,
          'udp-timeout': 60,
          'dns-hijack': ['1.1.1.1:53'],
        },
      }, patchConfig: const PatchClashConfig(tun: Tun(mtu: 1400)));
      final tun = config['tun'] as Map<String, dynamic>;

      expect(tun['stack'], 'system');
      expect(tun['auto-route'], true);
      expect(tun['mtu'], 1500);
      expect(tun['strict-route'], true);
      expect(tun.containsKey('congestion-controller'), isFalse);
      expect(tun['udp-timeout'], 60);
      expect(tun['dns-hijack'], defaultDnsHijack);
    });

    composedTest(
      'tun detects the outbound interface over the profile',
      () async {
        final config = await _compose({
          'tun': {'auto-detect-interface': false},
        });

        expect(config['tun']['auto-detect-interface'], true);
      },
    );

    composedTest('outbound settings start at the core defaults', () async {
      final config = await _compose({'routing-mark': 1}, os: 'linux');

      expect(config['keep-alive-idle'], 15);
      expect(config['routing-mark'], 0);
    });

    composedTest('set outbound values replace the profile ones', () async {
      final config = await _compose(
        {'routing-mark': 1, 'disable-keep-alive': false},
        patchConfig: const PatchClashConfig(
          routingMark: 6666,
          disableKeepAlive: true,
        ),
        os: 'linux',
      );

      expect(config['routing-mark'], 6666);
      expect(config['disable-keep-alive'], true);
    });

    group('a desktop backup with a bound interface and a routing mark', () {
      const desktop = PatchClashConfig(
        interfaceNameMode: InterfaceNameMode.custom,
        interfaceName: 'en0',
        routingMark: 6666,
      );
      const profile = {'interface-name': 'wlan0', 'routing-mark': 1};

      composedTest('binds and marks nothing on Android', () async {
        final config = await _compose(
          profile,
          patchConfig: desktop,
          os: 'android',
        );

        expect(config['interface-name'], '');
        expect(config['routing-mark'], 0);
      });

      composedTest('keeps both on Linux', () async {
        final config = await _compose(
          profile,
          patchConfig: desktop,
          os: 'linux',
        );

        expect(config['interface-name'], 'en0');
        expect(config['routing-mark'], 6666);
      });
    });

    composedTest(
      'a private route bypass joins the profile exclusions, one or a list',
      () async {
        final patch = recipePatchOf(
          const PatchInputs(
            patchConfig: PatchClashConfig(),
            bypassPrivateRoute: true,
            appendSystemDns: false,
            defaultUA: 'FlClash-Test',
          ),
        );
        for (final excluded in const [
          ['203.0.113.0/24'],
          '203.0.113.0/24',
        ]) {
          final config = await composedByCore({
            'tun': {'route-exclude-address': excluded},
          }, patch);

          expect(config['tun']['route-exclude-address'], [
            '203.0.113.0/24',
            ...privateRouteAddress,
          ], reason: '$excluded');
        }
      },
    );

    composedTest(
      'the mitm section is the app setting, never the profile',
      () async {
        final config = await _compose(
          {
            'mitm': {
              'enable': true,
              'hostname': ['*'],
              'url-rewrite': ['^http://x _ reject'],
            },
          },
          patchConfig: const PatchClashConfig(
            mitm: Mitm(enable: true, hostname: ['a.com']),
          ),
        );
        final mitm = config['mitm'] as Map<String, dynamic>;

        expect(mitm['enable'], isTrue);
        expect(mitm['hostname'], ['a.com']);
        expect(mitm['url-rewrite'], isEmpty);
        expect(mitm['decrypt-tls'], isFalse);
        expect(mitm, isNot(contains('trusted-fingerprint')));
      },
    );

    composedTest('HTTPS is decrypted with the CA the device trusts', () async {
      final config = await _compose(
        {},
        patchConfig: const PatchClashConfig(
          mitm: Mitm(enable: true, trustedFingerprint: 'AB:CD'),
        ),
      );

      expect(config['mitm']['decrypt-tls'], isTrue);
      expect(config['mitm']['ca-fingerprint'], 'AB:CD');
    });

    composedTest(
      'modules are handed to the Core with their values, files and the text read',
      () async {
        final config = await _compose(
          {
            'rules': ['MATCH,DIRECT'],
          },
          patchConfig: const PatchClashConfig(
            mitm: Mitm(enable: true, hostname: ['-own.example.com']),
          ),
          mitmModules: const [
            MitmModuleSource(
              name: '7',
              path: 'modules/7.sgmodule',
              text: '#!name=seven',
              arguments: {'Host': '*.example.com'},
              attachments: {'own.js': 'ab12.js'},
            ),
            MitmModuleSource(
              name: '8',
              path: 'modules/8.plugin',
              text: '#!name=agreed',
            ),
            MitmModuleSource(name: '9', path: 'modules/9.sgmodule'),
          ],
        );
        final mitm = config['mitm'] as Map<String, dynamic>;

        expect(mitm['hostname'], ['-own.example.com']);
        expect(mitm['modules'], [
          {
            'name': '7',
            'text': '#!name=seven',
            'arguments': {'Host': '*.example.com'},
            'attachments': {'own.js': 'ab12.js'},
          },
          {'name': '8', 'text': '#!name=agreed'},
          {'name': '9', 'path': 'modules/9.sgmodule', 'enabled': false},
        ]);
        expect(mitm['module-language'], isA<String>());
        expect(mitm, isNot(contains('module-policy')));
        expect(config['rules'], ['MATCH,DIRECT']);
      },
    );

    composedTest(
      'the module list goes only while MITM is on, empty or not',
      () async {
        final on = await _compose(
          {},
          patchConfig: const PatchClashConfig(mitm: Mitm(enable: true)),
        );
        expect(on['mitm']['modules'], isEmpty);
        final off = await _compose({});
        expect(off['mitm'] as Map, isNot(contains('modules')));
      },
    );

    group('a module routes the TUN', () {
      const module = MitmModuleSource(
        name: '1',
        path: 'modules/1.sgmodule',
        text: '#!name=one',
        network: {
          'nameserver': {
            'replace': true,
            'before': ['9.9.9.9'],
            'after': <String>[],
          },
          'routeAddress': ['172.16.0.0/12'],
          'routeExcludeAddress': {
            'replace': false,
            'before': <String>[],
            'after': ['10.0.0.0/8'],
          },
        },
      );

      Future<Map<String, dynamic>> composed(
        Map<String, Object?> tun, [
        ProfileOverrides overrides = const ProfileOverrides(),
      ]) => _compose(
        {
          'dns': {
            'enable': true,
            'nameserver': ['1.1.1.1'],
          },
          'tun': tun,
          'rules': ['MATCH,DIRECT'],
        },
        patchConfig: const PatchClashConfig(mitm: Mitm(enable: true)),
        overrides: overrides,
        mitmModules: const [module],
      );

      composedTest('over the profile and the user', () async {
        const profileTun = {
          'route-exclude-address': ['192.168.0.0/16'],
        };
        final config = await composed(profileTun);
        expect(config['dns']['nameserver'], ['1.1.1.1']);
        expect(config['tun']['route-exclude-address'], [
          '192.168.0.0/16',
          '10.0.0.0/8',
        ]);
        expect(config['tun']['route-address'], isNull);
        expect(
          (await composed({
            'route-exclude-address': '192.168.0.0/16',
          }))['tun']['route-exclude-address'],
          ['192.168.0.0/16', '10.0.0.0/8'],
        );

        final overridden = await composed(
          profileTun,
          const ProfileOverrides(
            tun: ProfileTun(routeExcludeAddress: ['100.64.0.0/10']),
            tunOverrideKeys: {TunOverrideKey.routeExcludeAddress},
          ),
        );
        expect(overridden['tun']['route-exclude-address'], [
          '100.64.0.0/10',
          '10.0.0.0/8',
        ]);
      });

      composedTest('only where the profile routes already', () async {
        for (final routed in const [
          ['192.0.2.0/24'],
          '192.0.2.0/24',
        ]) {
          expect(
            (await composed({'route-address': routed}))['tun']['route-address'],
            ['192.0.2.0/24', '172.16.0.0/12'],
            reason: '$routed',
          );
        }
        expect(
          (await composed({'route-address': <String>[]}))['tun'],
          isNot(contains('route-address')),
        );
      });
    });

    composedTest(
      'a profile cannot turn MITM on while the app has it off',
      () async {
        final config = await _compose({
          'mitm': {
            'enable': true,
            'hostname': ['*'],
          },
        });

        expect(config['mitm']['enable'], isFalse);
        expect(config['mitm']['hostname'], isEmpty);
      },
    );
  });

  group('the tailnet setting', () {
    Future<Map<String, dynamic>> composed(Tailscale tailscale) => _compose(
      {
        'proxies': [
          {'name': 'node', 'type': 'direct'},
        ],
        'mesh': {
          'tailscale': {'enable': true, 'auth-key': 'from-the-profile'},
        },
        'rules': ['MATCH,DIRECT'],
      },
      addedRules: const [
        Rule(
          ruleAction: RuleAction.DOMAIN_SUFFIX,
          content: 'ts.net',
          ruleTarget: tailscaleOutbound,
        ),
      ],
      tailscale: tailscale,
    );

    test('Tailscale upstream only accepts static targets by category', () {
      const excluded = [
        '',
        ' ',
        'TAILSCALE',
        'DIRECT',
        'PASS',
        'PASS-RULE',
        'COMPATIBLE',
        'REJECT',
        'REJECT-DROP',
        'REJECT-NO-DROP',
        'REJECT-TINYGIF',
        'REJECT-IMG',
        'REJECT-DICT',
        'REJECT-ARRAY',
        'REJECT-200',
        'REJECT-VIDEO',
      ];
      for (final explicit in [true, false]) {
        final raw = {
          'proxies': [
            for (final name in [...excluded, 'GLOBAL', 'X'])
              {'name': name, 'type': 'ss'},
          ],
          'proxy-groups': [
            for (final name in [...excluded, if (explicit) 'GLOBAL', 'G'])
              {'name': name, 'type': 'select'},
          ],
          'proxy-providers': {
            'remote': {'type': 'file', 'path': 'x'},
          },
        };
        final targets = tailnetProxiesOf(raw);
        expect(targets.nodes, {'X': 'ss'});
        expect(targets.groups, {
          if (explicit) 'GLOBAL': 'select',
          'G': 'select',
        });
      }
    });

    composedTest(
      'dials through the picked group only while the profile has it',
      () async {
        const inputs = PatchInputs(
          patchConfig: PatchClashConfig(),
          overrides: ProfileOverrides(tailscaleDialerProxy: 'Exit'),
          appendSystemDns: false,
          defaultUA: 'FlClash-Test',
          tailscale: Tailscale(enable: true),
        );
        Future<Object?> dialerOf(List<String> groups) async =>
            (await composedByCore({
              'proxy-groups': [
                for (final name in groups)
                  {
                    'name': name,
                    'type': 'select',
                    'proxies': ['DIRECT'],
                  },
              ],
            }, recipePatchOf(inputs)))['mesh']['tailscale']['dialer-proxy'];

        expect(await dialerOf(['Exit']), 'Exit');
        expect(await dialerOf(['Other']), isNull);
        expect(
          jsonEncode(recipePatchOf(inputs).last),
          contains('"dialer-proxy":{"outbound":["Exit"]}'),
        );
      },
    );

    composedTest(
      'off leaves no mesh section and no rule that needs one',
      () async {
        final config = await composed(const Tailscale());

        expect(config.containsKey('mesh'), isFalse);
        expect(config['rules'], ['MATCH,DIRECT']);
      },
    );

    composedTest('on replaces the mesh section the profile brought', () async {
      final config = await composed(
        const Tailscale(enable: true, hostname: 'laptop', acceptRoutes: true),
      );

      expect(config['mesh'], {
        'tailscale': {
          'enable': true,
          'accept-routes': true,
          'ephemeral': false,
          'exit-node-allow-lan-access': false,
          'hostname': 'laptop',
        },
      });
      expect(config['rules'], [
        'DOMAIN-SUFFIX,ts.net,TAILSCALE',
        'MATCH,DIRECT',
      ]);
    });
  });
}
