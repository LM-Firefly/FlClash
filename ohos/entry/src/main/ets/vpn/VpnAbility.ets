import { VpnExtensionAbility, vpnExtension, connection } from '@kit.NetworkKit';
import { AbilityConstant, EnvironmentCallback, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { process } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import native from 'libflclash.so';
import { ExtensionHost } from './ExtensionHost';
import type { PhysicalNetwork, System } from './ExtensionHost';
import { NetworkWatch } from './NetworkWatch';
import type { TunnelNetwork } from './RunStore';

const IPV4 = 1;
const IPV6 = 2;

function addressOf(cidr: string): connection.LinkAddress {
  const slash = cidr.lastIndexOf('/');
  const address = cidr.substring(0, slash);
  return {
    address: { address: address, family: address.includes(':') ? IPV6 : IPV4 },
    prefixLength: Number(cidr.substring(slash + 1))
  };
}

function routeOf(cidr: string): connection.RouteInfo {
  const destination = addressOf(cidr);
  const family = destination.address.family;
  return {
    interface: 'vpn-tun',
    destination: destination,
    // The kernel refuses an IPv6 route by way of `::`.
    gateway: { address: family === IPV6 ? '' : '0.0.0.0', family: family },
    hasGateway: false,
    isDefaultRoute: destination.prefixLength === 0
  };
}

function configOf(network: TunnelNetwork, bundleName: string): vpnExtension.VpnConfig {
  return {
    addresses: network.addresses.map((cidr: string) => addressOf(cidr)),
    routes: network.routes.map((cidr: string) => routeOf(cidr)),
    dnsAddresses: network.dns,
    mtu: network.mtu,
    isIPv4Accepted: true,
    isIPv6Accepted: network.addresses.some((cidr: string) => cidr.includes(':')),
    isBlocking: false,
    // By uid, so it covers this process and the app's.
    blockedApplications: [bundleName]
  };
}

/** What `libtunnel.so` starts from. */
interface StartInput {
  shared: string;
  network: PhysicalNetwork | null;
}

class VpnSystem implements System {
  private readonly shared: string;
  private readonly bundleName: string;
  private readonly connection: vpnExtension.VpnConnection;
  private readonly network: NetworkWatch = new NetworkWatch((message: string) => this.log(message));
  private readonly onRequest: (request: string) => void;

  constructor(context: vpnExtension.VpnExtensionContext, onRequest: (request: string) => void) {
    this.shared = context.filesDir;
    this.bundleName = context.extensionAbilityInfo.bundleName;
    this.connection = vpnExtension.createVpnConnection(context);
    this.onRequest = onRequest;
  }

  /** The network is read before the tunnel is up, after which the system's resolver is the tunnel's. */
  start(onAsk: (ask: string) => void, onNetwork: (network: PhysicalNetwork | null) => void): boolean {
    const input: StartInput = { shared: this.shared, network: this.network.start(onNetwork) };
    return native.tunnelStart(JSON.stringify(input), onAsk);
  }

  attach(epoch: number): boolean {
    return native.serveAlive(`${this.shared}/tunnel/alive.sock`, `{"epoch":${epoch}}`, this.onRequest);
  }

  announce(line: string): void {
    native.sayAlive(line);
  }

  create(network: TunnelNetwork): Promise<number> {
    return this.connection.create(configOf(network, this.bundleName));
  }

  destroy(): Promise<void> {
    return this.connection.destroy();
  }

  tunnelsItself(network: TunnelNetwork): boolean {
    return native.tunnelsItself(network.addresses, network.routes);
  }

  copy(descriptor: number): number {
    return native.copyDescriptor(descriptor);
  }

  wifiName(): Promise<string | null> {
    return this.network.wifiName();
  }

  tell(message: string): void {
    native.tunnelTell(message);
  }

  log(message: string): void {
    hilog.warn(0, 'FlClash', '%{public}s', message);
  }
}

export default class VpnAbility extends VpnExtensionAbility {
  private host: ExtensionHost | null = null;

  onCreate(want: Want): void {
    const system = new VpnSystem(this.context, (request: string) => this.host?.requested(request));
    const host = new ExtensionHost(system);
    this.host = host;
    if (!system.start((ask: string) => host.asked(ask), (network: PhysicalNetwork | null) => host.moved(network))) {
      system.log('The tunnel did not start');
      // Nothing else would end this process, and the app times out on its own.
      new process.ProcessManager().exit(0);
    }
    const memory: EnvironmentCallback = {
      onConfigurationUpdated: () => {},
      onMemoryLevel: (level: AbilityConstant.MemoryLevel) => {
        // The later ones tell where the app stands, not what memory the device has.
        if (level <= AbilityConstant.MemoryLevel.MEMORY_LEVEL_CRITICAL) {
          host.pressure(level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_CRITICAL ? 2 : 1);
        }
      }
    };
    try {
      this.context.getApplicationContext().on('environment', memory);
    } catch (error) {
      hilog.warn(0, 'FlClash', 'Watching memory: %{public}s', (error as BusinessError).message);
    }
  }

  onDestroy(): void {
    this.host?.stop();
  }
}
