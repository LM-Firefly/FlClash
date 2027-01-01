import 'dart:convert';
import 'dart:ui';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/core/tunnel/network.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';

import '../../helpers/fake_tunnel.dart' show FakeTunnelHost;

const _network = TunnelNetwork(
  addresses: ['10.1.2.1/24', 'fd12::1/64'],
  dns: ['10.1.2.2', 'fd12::2'],
  routes: ['0.0.0.0/0', 'fd12::2/128'],
  mtu: 1400,
  hijackedDns: ['0.0.0.0'],
  congestionController: 'bbr',
);

const _options = VpnOptions(
  enable: true,
  accessControlProps: AccessControlProps(),
  allowBypass: false,
  systemProxy: true,
  bypassDomain: ['localhost'],
  tunnel: _network,
);

TunnelStanding _made(
  VpnOptions options, {
  Set<HostFeature> features = const {HostFeature.vpnHttpProxy},
}) {
  final container = ProviderContainer(
    overrides: [
      hostFeaturesProvider.overrideWithValue(features),
      coreHostingProvider.overrideWithValue(TunnelHosting(FakeTunnelHost())),
      onDemandRulesProvider.overrideWithBuild((_, _) => null),
    ],
  );
  addTearDown(container.dispose);
  return standingOf(container.read, options);
}

void main() {
  setUpAll(() => loadAppLocalizations(const Locale('en')));

  test('the extension is given what the host worked out', () {
    expect(
      json.encode(_made(_options).toJson()['network']),
      '{"addresses":["10.1.2.1/24","fd12::1/64"],"dns":["10.1.2.2","fd12::2"],'
      '"routes":["0.0.0.0/0","fd12::2/128"],"mtu":1400,'
      '"hijackedDns":["0.0.0.0"],"congestionController":"bbr",'
      '"httpProxy":{"bypass":["localhost"]}}',
    );
  });

  test('the extension is told to refuse IPv6 where the host says so', () {
    final tunnel = VpnTunnel.fromJson({
      ..._network.toJson(),
      'refuseIpv6': true,
    });
    final made = _made(_options.copyWith(tunnel: tunnel)).toJson();

    expect((made['network']! as Map)['refuseIpv6'], isTrue);
  });

  test('an address no interface can have is refused by its text', () {
    final tunnel = VpnTunnel.fromJson({
      'refused': 'address',
      'address': '10.0.0.1/24 ',
    });

    expect(tunnelRefusalOf(tunnel)?.message, contains('“10.0.0.1/24 ”'));
  });

  test('more routes than the platform takes are refused, not cut', () {
    final tunnel = VpnTunnel.fromJson({
      'refused': 'routes',
      'limit': 1024,
      'count': 1025,
    });

    expect(
      tunnelRefusalOf(tunnel)?.message,
      allOf(contains('at most 1024'), contains('need 1025')),
    );
  });

  test('a tunnel without its routes is not read as one with none', () {
    final cut = {..._network.toJson()}..remove('routes');

    expect(() => VpnTunnel.fromJson(cut), throwsA(isA<TypeError>()));
    expect(() => VpnTunnel.fromJson(const {}), throwsA(isA<TypeError>()));
    expect(
      () => VpnTunnel.fromJson(const {'refused': 'other'}),
      throwsA(isA<TypeError>()),
    );
  });

  test('a system proxy is left out where the platform has none', () {
    expect(_made(_options).httpProxyBypass, ['localhost']);
    expect(_made(_options, features: const {}).httpProxyBypass, isNull);
    final off = _options.copyWith(systemProxy: false);
    expect(_made(off).httpProxyBypass, isNull);
  });

  test('a revision follows the network and not the statistics', () {
    String revision({
      TunnelNetwork network = _network,
      List<String>? bypass,
      bool statistics = true,
      Mode mode = Mode.rule,
    }) => TunnelStanding(
      network: network,
      httpProxyBypass: bypass,
      statistics: statistics,
      onDemand: (rules: null, mode: mode),
    ).revision!;

    final base = revision();
    expect(revision(statistics: false), base);
    expect(revision(mode: Mode.global), base);
    expect(revision(network: _network.copyWith(mtu: 1500)), isNot(base));
    final refusing = _network.copyWith(refuseIpv6: true);
    expect(revision(network: refusing), isNot(base));
    expect(revision(bypass: ['localhost']), isNot(base));
  });
}
