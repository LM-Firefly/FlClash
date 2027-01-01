import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:test/test.dart';

T roundTrip<T>(
  Object? Function() toJson,
  T Function(Map<String, Object?> json) fromJson,
) {
  final encoded = jsonEncode(toJson());
  final decoded = jsonDecode(encoded) as Map<String, Object?>;
  return fromJson(decoded);
}

void main() {
  group('GeoResource JSON', () {
    test('exposes mihomo raw config keys', () {
      expect(GeoResource.MMDB.configKey, 'mmdb');
      expect(GeoResource.ASN.configKey, 'asn');
      expect(GeoResource.GEOSITE.configKey, 'geosite');
    });

    test('parses canonical GeoResource keys from config JSON', () {
      final config = PatchClashConfig.fromJson({
        'geox-url': {
          'mmdb': 'https://example.com/mmdb',
          'asn': 'https://example.com/asn.mmdb',
          'geosite': 'https://example.com/geosite.dat',
        },
      });

      expect(config.geoXUrl, {
        GeoResource.MMDB: 'https://example.com/mmdb',
        GeoResource.ASN: 'https://example.com/asn.mmdb',
        GeoResource.GEOSITE: 'https://example.com/geosite.dat',
      });
    });

    test('parses hyphenated GeoResource keys from config JSON', () {
      final config = PatchClashConfig.fromJson({
        'geox-url': {'geo-site': 'https://example.com/legacy-geosite.dat'},
      });

      expect(config.geoXUrl, {
        GeoResource.GEOSITE: 'https://example.com/legacy-geosite.dat',
      });
    });

    test('drops the GeoIP.dat urls saved configs still hold', () {
      final config = PatchClashConfig.fromJson({
        'geox-url': {
          'geoip': 'https://example.com/geoip.dat',
          'geo-ip': 'https://example.com/legacy-geoip.dat',
          'mmdb': 'https://example.com/mmdb',
        },
      });

      expect(config.geoXUrl, {GeoResource.MMDB: 'https://example.com/mmdb'});
    });

    test('GeoXUrl defaults use GeoResource keys', () {
      expect(defaultGeoXUrl.keys, GeoResource.values);
    });

    test('PatchClashConfig serializes geoXUrl map with lowercase keys', () {
      final json = const PatchClashConfig(
        geoXUrl: {GeoResource.GEOSITE: 'https://example.com/geosite.dat'},
      ).toJson();

      expect(json['geox-url'], {'geosite': 'https://example.com/geosite.dat'});
    });

    test('converts geoXUrl map to raw config map', () {
      const geoXUrl = {
        GeoResource.MMDB: 'https://example.com/mmdb',
        GeoResource.GEOSITE: 'https://example.com/geosite.dat',
      };

      expect(geoXUrl.raw, {
        'mmdb': 'https://example.com/mmdb',
        'geosite': 'https://example.com/geosite.dat',
      });
    });

    test('PatchClashConfig parses geoXUrl map with GeoResource keys', () {
      final config = PatchClashConfig.fromJson({
        'geox-url': {'mmdb': 'https://example.com/mmdb'},
      });

      expect(config.geoXUrl, {GeoResource.MMDB: 'https://example.com/mmdb'});
    });
  });

  group('AppSettingProps JSON round-trip', () {
    test('default values survive round-trip', () {
      const props = AppSettingProps();
      final restored = roundTrip(
        () => props.toJson(),
        AppSettingProps.fromJson,
      );
      expect(restored.onlyStatisticsProxy, false);
      expect(restored.autoLaunch, false);
      expect(restored.silentLaunch, false);
      expect(restored.autoRun, false);
      expect(restored.openLogs, false);
      expect(restored.closeConnections, true);
      expect(restored.tabAnimation, TabAnimation.fade);
      expect(restored.autoCheckUpdate, true);
      expect(restored.sidebarExpanded, true);
      expect(restored.minimizeOnExit, true);
      expect(restored.userAgents, defaultUserAgents);
      expect(restored.filters, defaultFilters);
    });

    test('the usage of today is a card of its own, added only by hand', () {
      expect(
        defaultDashboardWidgets,
        isNot(contains(DashboardWidget.usageToday)),
      );
      final restored = AppSettingProps.fromJson({
        'dashboardWidgets': ['currentOutbound', 'usageToday'],
      });
      expect(restored.dashboardWidgets, [
        DashboardWidget.currentOutbound,
        DashboardWidget.usageToday,
      ]);
      expect(restored.toJson()['dashboardWidgets'], [
        'currentOutbound',
        'usageToday',
      ]);
    });

    test('the cells of the wide grid are always four different cards a cell '
        'can hold', () {
      expect(
        AppSettingProps.fromJson({}).dashboardSlots,
        defaultDashboardSlots,
      );
      final restored = AppSettingProps.fromJson({
        'dashboardSlots': [
          'usageToday',
          'usageToday',
          'proxyGroups',
          'nonsense',
          'memoryInfo',
        ],
      });
      expect(restored.dashboardSlots, [
        DashboardWidget.usageToday,
        DashboardWidget.memoryInfo,
        DashboardWidget.intranetIp,
        DashboardWidget.profiles,
      ]);
      expect(
        roundTrip(restored.toJson, AppSettingProps.fromJson).dashboardSlots,
        restored.dashboardSlots,
      );
    });

    test(
      'the desktop memory card defaults to breakdown and remembers trend',
      () {
        expect(AppSettingProps.fromJson({}).memoryTrend, isFalse);
        final saved = roundTrip(
          const AppSettingProps(memoryTrend: true).toJson,
          AppSettingProps.fromJson,
        );
        expect(saved.memoryTrend, isTrue);
      },
    );

    test('the status card keeps its style and its exit address choice', () {
      final defaults = AppSettingProps.fromJson({});
      expect(defaults.statusCardStyle, StatusCardStyle.bloom);
      expect(defaults.statusCardExitAddress, isTrue);
      final restored = roundTrip(
        const AppSettingProps(
          statusCardStyle: StatusCardStyle.classic,
          statusCardExitAddress: false,
        ).toJson,
        AppSettingProps.fromJson,
      );
      expect(restored.statusCardStyle, StatusCardStyle.classic);
      expect(restored.statusCardExitAddress, isFalse);
    });

    test('the requests page keeps what was picked on it, and an older config '
        'opens it as before', () {
      expect(
        AppSettingProps.fromJson({}).requestsView,
        const RequestsViewProps(),
      );
      const view = RequestsViewProps(
        segment: RequestsSegment.dns,
        filters: {
          RequestsSegment.connections: RecordFilterProps(
            status: 'active',
            order: ConnectionOrder.speed,
            conditions: [
              ConditionProps(
                field: 'host',
                value: 'ads',
                excludes: true,
                match: ConditionMatch.equals,
              ),
            ],
            facets: [FacetProps(kind: RecordFacetKind.app, value: 'curl')],
          ),
        },
      );
      final restored = roundTrip(
        const AppSettingProps(requestsView: view).toJson,
        AppSettingProps.fromJson,
      );
      expect(restored.requestsView, view);
    });

    test('every dashboard widget survives round-trip', () {
      const props = AppSettingProps(dashboardWidgets: DashboardWidget.values);
      final restored = roundTrip(props.toJson, AppSettingProps.fromJson);
      expect(restored.dashboardWidgets, DashboardWidget.values);
    });

    test('custom values survive round-trip', () {
      const props = AppSettingProps(
        locale: 'zh_CN',
        onlyStatisticsProxy: true,
        autoLaunch: true,
        closeConnections: false,
        userAgents: ['CustomUA/1.0'],
        filters: [Filter(label: 'Asia', regex: 'hk`jp')],
      );
      final restored = roundTrip(
        () => props.toJson(),
        AppSettingProps.fromJson,
      );
      expect(restored.locale, 'zh_CN');
      expect(restored.onlyStatisticsProxy, true);
      expect(restored.autoLaunch, true);
      expect(restored.closeConnections, false);
      expect(restored.userAgents, ['CustomUA/1.0']);
      expect(restored.filters, [const Filter(label: 'Asia', regex: 'hk`jp')]);
    });
  });

  group('VpnProps JSON round-trip', () {
    test('default values', () {
      const props = VpnProps();
      expect(props.enable, true);
      expect(props.systemProxy, true);
      expect(props.ipv6, false);
      expect(props.allowBypass, true);
      expect(props.dnsHijacking, false);
      expect(props.accessControlProps.enable, false);
    });

    test('round-trip with custom values', () {
      const accessControl = AccessControlProps(
        enable: true,
        mode: AccessControlMode.acceptSelected,
      );
      const props = VpnProps(
        enable: false,
        systemProxy: false,
        ipv6: true,
        accessControlProps: accessControl,
      );
      final restored = roundTrip(() => props.toJson(), VpnProps.fromJson);
      expect(restored.enable, false);
      expect(restored.systemProxy, false);
      expect(restored.ipv6, true);
    });
  });

  group('NetworkProps JSON round-trip', () {
    test('default values', () {
      const props = NetworkProps();
      expect(props.systemProxy, true);
      expect(props.bypassDomain, defaultBypassDomain);
      expect(props.bypassPrivateRoute, true);
      expect(props.appendSystemDns, false);
    });

    test(
      'the default bypass covers 172.16.0.0/12 and no public 172 address',
      () {
        bool bypassed(String host) => defaultBypassDomain.any(
          (pattern) => RegExp(
            '^${RegExp.escape(pattern).replaceAll(r'\*', '.*')}\$',
          ).hasMatch(host),
        );

        for (var octet = 0; octet < 256; octet++) {
          expect(
            bypassed('172.$octet.1.1'),
            octet >= 16 && octet < 32,
            reason: '172.$octet.1.1',
          );
        }
      },
    );

    test('round-trip with custom values', () {
      const props = NetworkProps(
        systemProxy: false,
        bypassDomain: ['example.com'],
        bypassPrivateRoute: true,
      );
      final restored = roundTrip(() => props.toJson(), NetworkProps.fromJson);
      expect(restored.systemProxy, false);
      expect(restored.bypassDomain, ['example.com']);
      expect(restored.bypassPrivateRoute, true);
    });
  });

  group('Mitm', () {
    test('speaks the keys of the Core MITM config', () {
      const props = Mitm(
        enable: true,
        hostname: ['*.example.com'],
        skipServerCertVerify: true,
        autoQuicBlock: false,
        h2: true,
        decryptUntrusted: true,
        trustedFingerprint: 'AB:CD',
        capture: true,
        captureEntries: 5000,
      );

      final json = jsonDecode(jsonEncode(props)) as Map<String, Object?>;

      expect(json, {
        'enable': true,
        'hostname': ['*.example.com'],
        'skip-server-cert-verify': true,
        'auto-quic-block': false,
        'h2': true,
        'decrypt-untrusted': true,
        'trusted-fingerprint': 'AB:CD',
        'capture': true,
        'capture-entries': 5000,
      });
      expect(Mitm.fromJson(json), props);
    });

    test('a clash config saved before MITM existed reads it as off', () {
      final config = PatchClashConfig.fromJson({'mixed-port': 7890});

      expect(config.mitm, defaultMitm);
      expect(config.mitm.enable, isFalse);
      expect(config.mitm.autoQuicBlock, isTrue);
    });
  });

  group('Tailscale inbound ports', () {
    const ports = TailscaleInbound(tcp: [22, 3389], udp: [3389]);

    test('are saved with the settings', () {
      const saved = Tailscale(inbound: ports);
      expect(
        Tailscale.fromJson(
          jsonDecode(jsonEncode(saved)) as Map<String, Object?>,
        ),
        saved,
      );
    });

    test('are empty in settings saved before them', () {
      final read = Tailscale.fromJson(const {'enable': true});
      expect(read.inbound, const TailscaleInbound(tcp: [], udp: []));
    });
  });

  group('PatchClashConfig JSON round-trip', () {
    test('defaults match Clash patch defaults', () {
      const config = PatchClashConfig();

      expect(config.mixedPort, defaultMixedPort);
      expect(config.allowLan, false);
      expect(config.mode, Mode.rule);
      expect(config.externalController, ExternalControllerStatus.close);
      expect(config.interfaceNameMode, InterfaceNameMode.clear);
      expect(config.interfaceName, '');
      expect(config.geoAutoUpdate, isTrue);
      expect(config.geoUpdateInterval, 24);
    });

    test(
      'missing geo auto-update uses the default and saved false stays off',
      () {
        expect(PatchClashConfig.fromJson({}).geoAutoUpdate, isTrue);
        final saved = PatchClashConfig.fromJson({'geo-auto-update': false});
        expect(saved.geoAutoUpdate, isFalse);
        expect(
          roundTrip(saved.toJson, PatchClashConfig.fromJson).geoAutoUpdate,
          isFalse,
        );
      },
    );

    test('custom values survive round-trip', () {
      const config = PatchClashConfig(
        mixedPort: 7890,
        allowLan: true,
        mode: Mode.rule,
        logLevel: LogLevel.debug,
        externalController: ExternalControllerStatus.open,
        interfaceNameMode: InterfaceNameMode.custom,
        interfaceName: 'eth0',
      );

      final restored = roundTrip(
        () => config.toJson(),
        PatchClashConfig.fromJson,
      );

      expect(restored.mixedPort, 7890);
      expect(restored.allowLan, true);
      expect(restored.mode, Mode.rule);
      expect(restored.logLevel, LogLevel.debug);
      expect(restored.externalController, ExternalControllerStatus.open);
      expect(restored.interfaceNameMode, InterfaceNameMode.custom);
      expect(restored.interfaceName, 'eth0');
    });

    test('the controller secret survives round-trip and defaults to none', () {
      expect(const PatchClashConfig().secret, isEmpty);

      final restored = roundTrip(
        () => const PatchClashConfig(secret: 'abc').toJson(),
        PatchClashConfig.fromJson,
      );

      expect(restored.secret, 'abc');
    });

    test('unknown interface-name-mode falls back to clear', () {
      final restored = PatchClashConfig.fromJson({
        'interface-name-mode': 'unknown',
      });

      expect(restored.interfaceNameMode, InterfaceNameMode.clear);
    });

    test('find process defaults to strict and a saved off reads as strict', () {
      expect(const PatchClashConfig().findProcessMode, FindProcessMode.strict);
      for (final saved in ['off', 'strict']) {
        final restored = PatchClashConfig.fromJson({
          'find-process-mode': saved,
        });
        expect(restored.findProcessMode, FindProcessMode.strict, reason: saved);
      }
      final always = PatchClashConfig.fromJson({'find-process-mode': 'always'});
      expect(always.findProcessMode, FindProcessMode.always);
    });
  });

  group('PatchClashConfig mixed port', () {
    test('a stored 0 or a part of a port reads as the default', () {
      for (final stored in <Object>[0, 0.5, -1, 70000, '7890']) {
        expect(
          PatchClashConfig.fromJson({'mixed-port': stored}).mixedPort,
          defaultMixedPort,
          reason: '$stored',
        );
      }
    });

    test('a usable port and the other ports at 0 are kept', () {
      final config = PatchClashConfig.fromJson({
        'mixed-port': 7899,
        'port': 0,
        'socks-port': 0,
      });

      expect(config.mixedPort, 7899);
      expect(config.port, 0);
      expect(config.socksPort, 0);
    });
  });

  group('ProxiesStyleProps JSON round-trip', () {
    test('default values', () {
      const props = ProxiesStyleProps();
      expect(props.type, ProxiesType.list);
      expect(props.sortType, ProxiesSortType.none);
      expect(props.layout, ProxiesLayout.standard);
    });

    test('round-trip with custom values', () {
      const props = ProxiesStyleProps(
        type: ProxiesType.tab,
        sortType: ProxiesSortType.delay,
      );
      final restored = roundTrip(
        () => props.toJson(),
        ProxiesStyleProps.fromJson,
      );
      expect(restored.type, ProxiesType.tab);
      expect(restored.sortType, ProxiesSortType.delay);
    });

    test('round-trips every icon style under its own name', () {
      for (final style in ProxiesIconStyle.values) {
        final restored = roundTrip(
          () => ProxiesStyleProps(iconStyle: style).toJson(),
          ProxiesStyleProps.fromJson,
        );
        expect(restored.iconStyle, style);
      }
    });

    test('round-trips every card size under its own name', () {
      for (final cardType in ProxyCardType.values) {
        final restored = roundTrip(
          () => ProxiesStyleProps(cardType: cardType).toJson(),
          ProxiesStyleProps.fromJson,
        );
        expect(restored.cardType, cardType);
      }
    });

    test('round-trip keeps the timed-out node filter', () {
      final restored = roundTrip(
        () => const ProxiesStyleProps(hideTimeoutProxies: true).toJson(),
        ProxiesStyleProps.fromJson,
      );
      expect(restored.hideTimeoutProxies, true);
    });
  });

  group('ThemeProps JSON round-trip', () {
    test('default values', () {
      const props = ThemeProps();
      expect(props.primaryColor, null);
      expect(props.primaryColors, defaultPrimaryColors);
      expect(props.themeMode, ThemeMode.system);
      expect(props.pureBlack, false);
      expect(props.textScale.scale, 1.0);
    });

    test('round-trip with custom values', () {
      const props = ThemeProps(
        primaryColor: 0xFF123456,
        themeMode: ThemeMode.light,
        pureBlack: true,
        textScale: TextScale(enable: true, scale: 1.5),
      );
      final restored = roundTrip(() => props.toJson(), ThemeProps.fromJson);
      expect(restored.primaryColor, 0xFF123456);
      expect(restored.themeMode, ThemeMode.light);
      expect(restored.pureBlack, true);
      expect(restored.textScale.scale, 1.5);
    });
  });

  group('AccessControlProps', () {
    test('currentList returns acceptList in acceptSelected mode', () {
      const props = AccessControlProps(
        enable: true,
        mode: AccessControlMode.acceptSelected,
        acceptList: ['app1', 'app2'],
        rejectList: ['app3'],
      );
      expect(props.currentList, ['app1', 'app2']);
    });

    test('currentList returns rejectList in rejectSelected mode', () {
      const props = AccessControlProps(
        enable: true,
        mode: AccessControlMode.rejectSelected,
        acceptList: ['app1'],
        rejectList: ['app3', 'app4'],
      );
      expect(props.currentList, ['app3', 'app4']);
    });
  });

  group('the default hotkeys', () {
    test('the default hotkeys are valid and distinct', () {
      final defaults = defaultHotKeyActions;

      expect(
        defaults.map((action) => action.action),
        Platform.isWindows
            ? isEmpty
            : [
                HotAction.view,
                HotAction.start,
                HotAction.mode,
                HotAction.proxy,
                HotAction.delayTest,
              ],
      );
      for (final action in defaults) {
        expect(
          isValidHotKey(action.modifiers, action.key),
          isTrue,
          reason: action.action.name,
        );
      }
      expect(
        defaults.map((action) => action.key).toSet(),
        hasLength(defaults.length),
      );
    });
  });

  group('ProxyGroup definition', () {
    const group = ProxyGroup(
      profileId: 7,
      id: 99,
      name: 'Auto',
      type: GroupType.URLTest,
      proxies: ['A'],
      use: [],
      url: 'https://cp.cloudflare.com/generate_204',
      interval: 300,
      timeout: 5000,
      lazy: false,
      filter: '',
      tolerance: 50,
      strategy: LoadBalanceStrategy.roundRobin,
    );

    test('emits only what the core reads', () {
      final definition = group.definition;

      expect(definition['name'], 'Auto');
      expect(definition['type'], 'url-test');
      expect(definition['proxies'], ['A']);
      expect(definition['interval'], 300);
      expect(definition['timeout'], 5000);
      expect(definition['lazy'], false);
      expect(definition.containsKey('profileId'), isFalse);
      expect(definition.containsKey('id'), isFalse);
      expect(definition.containsKey('order'), isFalse);
      expect(definition.containsKey('use'), isFalse);
      expect(definition.containsKey('filter'), isFalse);
      expect(definition.containsKey('max-failed-times'), isFalse);
    });

    test('scopes tolerance and strategy to the types that read them', () {
      expect(group.definition['tolerance'], 50);
      expect(group.definition.containsKey('strategy'), isFalse);

      final balanced = group.copyWith(type: GroupType.LoadBalance).definition;

      expect(balanced['strategy'], 'round-robin');
      expect(balanced.containsKey('tolerance'), isFalse);
    });

    test('emits policy-priority only on a smart group and reads it back', () {
      final weighted = group.copyWith(policyPriority: 'HK:1.5;US:0.8');
      final smart = weighted.copyWith(type: GroupType.Smart);

      expect(weighted.definition.containsKey('policy-priority'), isFalse);
      expect(
        smart.definition,
        containsPair('policy-priority', 'HK:1.5;US:0.8'),
      );
      expect(smart.withDefinitionYaml(smart.definitionYaml), smart);
    });

    test('emits the options mihomo reads for one type only on that type', () {
      final options = group.copyWith(
        defaultSelected: 'A',
        hashKey: 'in-user',
        emptyFallback: 'DIRECT',
      );

      expect(options.definition['empty-fallback'], 'DIRECT');
      expect(options.definition.containsKey('default-selected'), isFalse);
      expect(options.definition.containsKey('hash-key'), isFalse);
      expect(
        options.copyWith(type: GroupType.Selector).definition,
        containsPair('default-selected', 'A'),
      );
      final sticky = options.copyWith(
        type: GroupType.LoadBalance,
        strategy: LoadBalanceStrategy.stickySessions,
      );
      expect(sticky.definition, containsPair('hash-key', 'in-user'));
      expect(
        sticky
            .copyWith(strategy: LoadBalanceStrategy.roundRobin)
            .definition
            .containsKey('hash-key'),
        isFalse,
      );
    });

    test('reads its YAML back and keeps what the YAML does not carry', () {
      final edited = group.withDefinitionYaml(
        group.definitionYaml.replaceFirst('interval: 300', 'interval: 600'),
      );

      expect(edited.id, 99);
      expect(edited.profileId, 7);
      expect(edited.definition, {...group.definition, 'interval': 600});
    });

    test('keeps the options its YAML leaves out and drops a removed line', () {
      final added = group.copyWith(expectedStatus: '', emptyFallback: '');
      final yaml = added.definitionYaml;

      expect(
        added.withDefinitionYaml(
          yaml.replaceFirst('interval: 300', 'interval: 600'),
        ),
        added.copyWith(interval: 600),
      );
      expect(
        added.withDefinitionYaml(yaml.replaceFirst('interval: 300\n', '')),
        added.copyWith(interval: null),
      );
    });

    test('reads a bare number where the group holds text', () {
      final edited = group.withDefinitionYaml(
        'name: 2024\ntype: select\nproxies: [1, A]\nexpected-status: 200\n',
      );

      expect(edited.name, '2024');
      expect(edited.proxies, ['1', 'A']);
      expect(edited.expectedStatus, '200');
    });

    test('emits use-position only for providers placed before a proxy', () {
      final mixed = group.copyWith(
        proxies: ['A', 'B'],
        use: ['p1', 'p2', 'p3'],
        usePosition: {'p1': 1, 'p2': 2, 'p3': -1, 'gone': 0},
      );

      expect(mixed.definition['use-position'], {'p1': 1, 'p3': 0});
      expect(
        group.copyWith(usePosition: {'gone': 0}).definition,
        isNot(contains('use-position')),
      );
    });

    test('reads use-position from its YAML as the core would place it', () {
      final edited = group.withDefinitionYaml(
        'name: Auto\ntype: select\nproxies: [A, B]\nuse: [p1, p2, p3]\n'
        'use-position: {p1: 1, p2: x, p3: 2, gone: 0}\n',
      );
      final mixed = group.copyWith(
        proxies: ['A', 'B'],
        use: ['p1'],
        usePosition: {'p1': 1},
      );
      final stale = group.copyWith(use: ['p1'], usePosition: {'p1': 5});

      expect(edited.usePosition, {'p1': 1});
      expect(
        mixed
            .withDefinitionYaml(
              'name: Auto\ntype: select\nproxies: [A, B]\nuse: [p1]\n',
            )
            .usePosition,
        isNull,
      );
      expect(
        stale
            .withDefinitionYaml(
              'name: Auto\ntype: select\nproxies: [A, B, C, D, E, F]\n'
              'use: [p1]\n',
            )
            .usePosition,
        isNull,
      );
    });

    test('reads include-all as both include-all keys', () {
      for (final (key, keys) in [
        ('include-all', ['include-all-proxies', 'include-all-providers']),
        ('include-all-proxies', ['include-all-proxies']),
        ('include-all-providers', ['include-all-providers']),
      ]) {
        final edited = group.withDefinitionYaml(
          '${group.definitionYaml}$key: true\n',
        );
        expect(edited.definition, {
          ...group.definition,
          for (final key in keys) key: true,
        }, reason: key);
        expect(
          edited.withDefinitionYaml(group.definitionYaml).definition,
          group.definition,
          reason: key,
        );
      }
    });

    test('rejects YAML that is not a named and typed mapping', () {
      for (final content in ['- Auto', 'name: Auto', 'type: select', '{']) {
        expect(
          () => group.withDefinitionYaml(content),
          throwsFormatException,
          reason: content,
        );
      }
    });
  });
}
