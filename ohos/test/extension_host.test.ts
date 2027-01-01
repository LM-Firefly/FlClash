import assert from 'node:assert/strict';
import { test } from 'node:test';

import type { System } from '../entry/src/main/ets/vpn/ExtensionHost';
import { ExtensionHost } from '../entry/src/main/ets/vpn/ExtensionHost';
import type { TunnelNetwork } from '../entry/src/main/ets/vpn/RunStore';
import { settled } from './fakes';

const NETWORK: TunnelNetwork = { addresses: ['198.18.0.1/30'], dns: [], routes: ['0.0.0.0/0'], mtu: 1500 };

/** A system whose VPN is created when told, and what `libtunnel.so` would hear. */
class Rig implements System {
  readonly steps: string[] = [];
  readonly told: any[] = [];
  readonly host = new ExtensionHost(this);
  refusal: number | null = null;
  refusals = 0;
  selfTunnelled = false;
  created: () => void = () => {};

  attach(): boolean {
    return true;
  }

  announce(line: string): void {
    this.steps.push(line);
  }

  create(): Promise<number> {
    this.steps.push('create');
    if (this.refusals > 0) {
      this.refusals--;
      return Promise.reject({ code: this.refusal, message: 'no' });
    }
    return new Promise((resolve) => {
      this.created = () => resolve(40);
    });
  }

  async destroy(): Promise<void> {
    this.steps.push('destroy');
  }

  tunnelsItself(): boolean {
    return this.selfTunnelled;
  }

  copy(descriptor: number): number {
    this.steps.push('copy');
    return descriptor + 1;
  }

  async wifiName(): Promise<string | null> {
    return 'Home';
  }

  tell(message: string): void {
    this.told.push(JSON.parse(message));
  }

  log(): void {}

  ask(ask: object): void {
    this.host.asked(JSON.stringify(ask));
  }

  async establish(): Promise<any> {
    this.ask({ ask: 'establish', id: 3, network: NETWORK });
    await settled();
    this.created();
    await settled();
    return this.told.at(-1);
  }
}

test('the tunnel is answered with a descriptor of our own', async () => {
  const rig = new Rig();

  assert.deepEqual(await rig.establish(), { tell: 'answer', id: 3, ok: { fd: 41 } });
});

test('what the system refuses is named', async () => {
  const cases: [(rig: Rig) => void, string, number][] = [
    [(rig) => { rig.refusal = 201; rig.refusals = 1; }, 'vpn', 0],
    [(rig) => { rig.refusal = 2203002; rig.refusals = 2; }, 'vpn_busy', 1],
    [(rig) => { rig.selfTunnelled = true; }, 'not_excluded', 0],
  ];
  for (const [arrange, code, destroyed] of cases) {
    const rig = new Rig();
    arrange(rig);

    assert.equal((await rig.establish()).failed.code, code);
    assert.equal(rig.steps.filter((step) => step === 'destroy').length, destroyed, code);
    assert.ok(!rig.steps.includes('copy'), code);
  }
});

test('a VPN an earlier run left is destroyed and asked for again', async () => {
  const rig = new Rig();
  rig.refusal = 2203002;
  rig.refusals = 1;

  assert.deepEqual((await rig.establish()).ok, { fd: 41 });
  assert.deepEqual(rig.steps, ['create', 'destroy', 'create', 'copy']);
});

test('a stop while the system still creates the VPN destroys it once it is there', async () => {
  const rig = new Rig();
  rig.ask({ ask: 'establish', id: 3, network: NETWORK });
  await settled();
  rig.host.stop();
  rig.ask({ ask: 'leave', id: 4 });
  await settled();
  assert.deepEqual(rig.steps, ['create']);

  rig.created();
  await settled();

  assert.ok(!rig.steps.includes('copy'));
  assert.equal(rig.steps.at(-1), 'destroy');
  assert.ok(rig.told.some((told) => told.id === 4 && told.ok !== undefined));
});

test('after a stop the system is not asked for a VPN', async () => {
  const rig = new Rig();
  rig.host.stop();

  assert.equal((await rig.establish()).failed.code, 'ended');
  assert.deepEqual(rig.steps, []);
});

test('what the app and the system say reaches the run', () => {
  const rig = new Rig();
  for (const request of ['usage', 'standing', 'resume', 'pause', 'other']) {
    rig.host.requested(request);
  }
  rig.host.pressure(2);
  rig.host.moved(null);

  assert.deepEqual(rig.told, [
    { tell: 'takeUsage' },
    { tell: 'standingChanged' },
    { tell: 'resume', on: true },
    { tell: 'resume', on: false },
    { tell: 'pressure', level: 2 },
    { tell: 'networkChanged', network: null },
  ]);
});
