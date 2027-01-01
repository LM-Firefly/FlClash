import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';

import type { PhysicalNetwork } from '../entry/src/main/ets/vpn/ExtensionHost';
import { NetworkWatch } from '../entry/src/main/ets/vpn/NetworkWatch.ets';
import { connection, device } from './kit/NetworkKit';

const { BEARER_CELLULAR, BEARER_VPN, BEARER_WIFI } = connection.NetBearType;

function put(netId: number, bearer: number, router: string): void {
  device.bearers.set(netId, bearer);
  device.properties.set(netId, {
    interfaceName: `net${netId}`,
    dnses: [{ address: '192.0.2.53' }],
    routes: [
      { isDefaultRoute: false, gateway: { address: '192.0.2.9' } },
      { isDefaultRoute: true, gateway: { address: router } },
    ],
  });
}

function tell(event: string, value?: object): void {
  device.listeners.get(event)?.(value);
}

function tellProperties(netId: number): void {
  tell('netConnectionPropertiesChange', {
    netHandle: { netId },
    connectionProperties: device.properties.get(netId),
  });
}

function started(): { network: PhysicalNetwork | null; heard: (number | null)[] } {
  const heard: (number | null)[] = [];
  const network = new NetworkWatch(() => {}).start((next) => heard.push(next?.id ?? null));
  return { network, heard };
}

beforeEach(() => {
  device.listeners.clear();
  device.registering = () => {};
  device.current = { netId: 7 };
  put(7, BEARER_WIFI, '192.0.2.1');
  put(8, BEARER_CELLULAR, '192.0.2.2');
  put(9, BEARER_VPN, '192.0.2.3');
});

test('the network there is comes back with the routers of its default routes', () => {
  assert.deepEqual(started().network, {
    id: 7, kind: 'wifi', interface: 'net7', dns: ['192.0.2.53'], gateways: ['192.0.2.1'],
  });
});

test('it listens before it reads, so no change falls between', () => {
  let listening: string[] = [];
  device.registering = () => {
    listening = [...device.listeners.keys()];
    device.current = { netId: 8 };
  };

  assert.equal(started().network?.id, 8);
  assert.deepEqual(listening.sort(), ['netConnectionPropertiesChange', 'netLost', 'netUnavailable']);
});

test('the loss of the network it began with is told once, however the system says it', () => {
  for (const event of ['netLost', 'netUnavailable']) {
    const { heard } = started();
    tell('netLost', { netId: 8 });
    assert.deepEqual(heard, []);

    tell(event, { netId: 7 });
    tell('netUnavailable');
    tell('netLost', { netId: 7 });
    assert.deepEqual(heard, [null], event);
  }
});

test('another network takes over, and the VPN is never one', () => {
  const { heard } = started();
  tellProperties(9);
  tellProperties(8);
  tell('netLost', { netId: 7 });
  tell('netLost', { netId: 8 });
  assert.deepEqual(heard, [8, null]);
});

test('a start without a network hears of the first one and of no loss before it', () => {
  device.current = { netId: 0 };
  const { network, heard } = started();
  assert.equal(network, null);
  tell('netUnavailable');
  tellProperties(7);
  assert.deepEqual(heard, [7]);
});
