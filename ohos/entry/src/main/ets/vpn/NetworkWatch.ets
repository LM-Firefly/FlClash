import { wifiManager } from '@kit.ConnectivityKit';
import { connection } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import type { NetworkKind, PhysicalNetwork } from './ExtensionHost';

function kindOf(bearer: connection.NetBearType | null): NetworkKind {
  switch (bearer) {
    case connection.NetBearType.BEARER_WIFI:
      return 'wifi';
    case connection.NetBearType.BEARER_CELLULAR:
      return 'cellular';
    case connection.NetBearType.BEARER_ETHERNET:
      return 'ethernet';
    default:
      return 'other';
  }
}

/** The network under the VPN. The default network may be the tunnel itself, whose DNS is the core. */
export class NetworkWatch {
  private readonly log: (message: string) => void;
  private readonly connection: connection.NetConnection = connection.createNetConnection();

  constructor(log: (message: string) => void) {
    this.log = log;
  }

  private current(): PhysicalNetwork | null {
    try {
      const network = connection.getDefaultNetSync();
      const bearer = this.bearerOf(network);
      return network.netId === 0 || bearer === connection.NetBearType.BEARER_VPN ? null
        : this.describe(network, bearer, connection.getConnectionPropertiesSync(network));
    } catch (error) {
      this.log(`Reading the default network: ${(error as BusinessError).message}`);
      return null;
    }
  }

  /** Gives the network there is and reports each one after it. */
  start(changed: (network: PhysicalNetwork | null) => void): PhysicalNetwork | null {
    let selected = 0;
    const lost = (): void => {
      if (selected !== 0) {
        selected = 0;
        changed(null);
      }
    };
    this.connection.on('netConnectionPropertiesChange', (info: connection.NetConnectionPropertyInfo) => {
      const bearer = this.bearerOf(info.netHandle);
      if (bearer !== connection.NetBearType.BEARER_VPN) {
        selected = info.netHandle.netId;
        changed(this.describe(info.netHandle, bearer, info.connectionProperties));
      }
    });
    this.connection.on('netLost', (network: connection.NetHandle) => {
      if (network.netId === selected) {
        lost();
      }
    });
    // Registering takes effect later, and says so when the network read below is gone by then.
    this.connection.on('netUnavailable', lost);
    this.connection.register((error: BusinessError) => {
      if (error) {
        this.log(`Watching the network: ${error.message}`);
      }
    });
    const network = this.current();
    selected = network?.id ?? 0;
    return network;
  }

  async wifiName(): Promise<string | null> {
    const linked = await wifiManager.getLinkedInfo();
    return linked.ssid === '' ? null : linked.ssid;
  }

  private bearerOf(network: connection.NetHandle): connection.NetBearType | null {
    try {
      const bearers = connection.getNetCapabilitiesSync(network).bearerTypes;
      return bearers.includes(connection.NetBearType.BEARER_VPN) ? connection.NetBearType.BEARER_VPN
        : bearers[0] ?? null;
    } catch (error) {
      // Gone already; its loss is reported on its own.
      return null;
    }
  }

  private describe(network: connection.NetHandle, bearer: connection.NetBearType | null,
    properties: connection.ConnectionProperties): PhysicalNetwork {
    return {
      id: network.netId,
      kind: kindOf(bearer),
      interface: properties.interfaceName,
      dns: properties.dnses.map((server: connection.NetAddress) => server.address),
      gateways: properties.routes.filter((route: connection.RouteInfo) => route.isDefaultRoute)
        .map((route: connection.RouteInfo) => route.gateway.address)
    };
  }
}
