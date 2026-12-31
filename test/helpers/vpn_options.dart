import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';

/// Without a host, which alone resolves routes and modules.
class VpnOptionsOfSettings extends VpnOptionsState {
  @override
  VpnOptions build() {
    final vpn = ref.watch(vpnSettingProvider);
    final config = ref.watch(patchClashConfigProvider);
    return VpnOptions(
      enable: vpn.enable,
      accessControlProps: vpn.accessControlProps,
      allowBypass: vpn.allowBypass,
      systemProxy: vpn.systemProxy,
      bypassDomain: const [],
      tunnel: TunnelNetwork(
        addresses: const ['198.18.0.1/30'],
        dns: const ['198.18.0.2'],
        routes: ['0.0.0.0/0', if (vpn.ipv6) '::/0'],
        mtu: config.tun.mtu,
        hijackedDns: [vpn.dnsHijacking ? '0.0.0.0' : '198.18.0.2'],
        congestionController: config.tun.congestionController,
      ),
    );
  }
}
