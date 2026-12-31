type Listener = (value: any) => void;

/** The device's networks, and what registering with the system leads to. */
export const device = {
  current: { netId: 0 },
  bearers: new Map<number, number>(),
  properties: new Map<number, object>(),
  listeners: new Map<string, Listener>(),
  registering: (): void => {},
};

/** What the extension uses of the system's `connection`. */
export const connection = {
  NetBearType: { BEARER_CELLULAR: 0, BEARER_WIFI: 1, BEARER_ETHERNET: 3, BEARER_VPN: 4 },
  createNetConnection: () => ({
    on: (event: string, listener: Listener): void => void device.listeners.set(event, listener),
    register: (): void => device.registering(),
  }),
  getDefaultNetSync: () => device.current,
  getNetCapabilitiesSync: ({ netId }: { netId: number }) => ({ bearerTypes: [device.bearers.get(netId)] }),
  getConnectionPropertiesSync: ({ netId }: { netId: number }) => device.properties.get(netId),
};
