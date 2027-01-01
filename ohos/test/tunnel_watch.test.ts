import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

import type { Link, Snapshot, WatchHost } from '../entry/src/main/ets/tunnel/TunnelWatch';
import { TunnelWatch } from '../entry/src/main/ets/tunnel/TunnelWatch';
import { FakeTimers, REQUEST } from './fakes';

const run = (epoch: number) => ({ epoch, request: REQUEST, token: 't', startedAt: 1, network: 'r' });
const end = (epoch: number) => ({ epoch, reason: 'stopped', code: null });

/** An extension process that is there or not, and what it wrote. */
class Rig implements WatchHost {
  readonly timers = new FakeTimers();
  readonly seen: string[] = [];
  readonly said: string[] = [];
  record: object | null = null;
  alive: number | null = null;
  connects = 0;
  hears = true;
  readonly watch = new TunnelWatch(this, (snapshot: Snapshot) => this.seen.push(snapshot.vpn));
  private onLine: ((line: string) => void) | null = null;
  private onClosed: (() => void) | null = null;

  connect(onLine: (line: string) => void, onClosed: () => void): Link | null {
    this.connects++;
    if (this.alive === null) {
      return null;
    }
    this.onLine = onLine;
    this.onClosed = onClosed;
    queueMicrotask(() => onLine(JSON.stringify({ epoch: this.alive })));
    return { say: (line) => this.said.push(line) > 0 && this.hears, close: () => this.said.push('closed') };
  }

  readRecord(): string | null {
    return this.record === null ? null : JSON.stringify(this.record);
  }

  hear(line: string): void {
    this.onLine?.(line);
  }

  write(record: object): void {
    this.record = record;
    this.onLine?.('{"changed":true}');
  }

  exit(): void {
    this.alive = null;
    this.onLine = null;
    this.onClosed?.();
  }
}

test('the record is read as the extension writes it', async () => {
  const sample = new URL('../../services/host/tests/wire/tunnel_run.json', import.meta.url);
  const record = JSON.parse(readFileSync(sample, 'utf8')) as object;
  for (const [alive, seen] of [[3, 'connected'], [1, 'disconnecting']] as const) {
    const rig = new Rig();
    rig.alive = alive;
    rig.record = record;
    rig.watch.replay();
    await rig.timers.pass(0);
    assert.equal(rig.seen.at(-1), seen);
  }

  const rig = new Rig();
  rig.watch.replay();
  rig.watch.requested(REQUEST);
  rig.record = record;
  rig.watch.probe();
  assert.equal(rig.seen.at(-1), 'disconnected', 'the start asked for has failed');
});

test('with no process and no request it is down, whatever the record says', () => {
  const rig = new Rig();
  rig.record = { run: run(1), ends: [], failure: null };
  rig.watch.replay();

  assert.deepEqual(rig.seen, ['disconnected']);
});

test('a run already up is reported as soon as its process says which it is', async () => {
  const rig = new Rig();
  rig.alive = 1;
  rig.record = { run: run(1), ends: [], failure: null };
  rig.watch.replay();
  await rig.timers.pass(0);

  assert.deepEqual(rig.seen, ['connecting', 'connected']);
});

test('a start is seen through to its end', async () => {
  const rig = new Rig();
  rig.watch.replay();
  rig.watch.requested(REQUEST);
  await rig.timers.pass(1_000);
  assert.deepEqual(rig.seen, ['disconnected', 'connecting']);

  rig.alive = 5;
  await rig.timers.pass(200);
  rig.write({ run: run(5), ends: [], failure: null });
  rig.write({ run: null, ends: [end(5)], failure: null });
  rig.exit();
  await rig.timers.pass(5_000);

  assert.deepEqual(rig.seen, ['disconnected', 'connecting', 'connected', 'disconnecting', 'disconnected']);
});

test('the run a killed process left on record is not the new process\'s', async () => {
  const rig = new Rig();
  rig.record = { run: run(1), ends: [], failure: null };
  rig.alive = 2;
  rig.watch.replay();
  await rig.timers.pass(0);

  assert.deepEqual(rig.seen, ['connecting']);
});

test('a failure written by a process it never met ends the request at once', async () => {
  const rig = new Rig();
  rig.watch.replay();
  rig.watch.requested(REQUEST);
  rig.record = { run: null, ends: [], failure: { request: REQUEST, code: 'x', message: 'y' } };
  await rig.timers.pass(200);

  assert.equal(rig.seen.at(-1), 'disconnected');
  const connects = rig.connects;
  await rig.timers.pass(5_000);
  assert.equal(rig.connects, connects);
});

test('the failure of an earlier request does not end this one', async () => {
  const rig = new Rig();
  rig.record = { run: null, ends: [], failure: { request: 'other', code: 'x', message: 'y' } };
  rig.watch.replay();
  rig.watch.requested(REQUEST);
  await rig.timers.pass(5_000);

  assert.equal(rig.seen.at(-1), 'connecting');
});

test('a process that shows up after the request was withdrawn is still waited for', async () => {
  const rig = new Rig();
  rig.watch.replay();
  rig.watch.requested(REQUEST);
  rig.watch.withdrawn();
  await rig.timers.pass(1_000);
  assert.equal(rig.seen.at(-1), 'connecting');
  rig.alive = 5;
  await rig.timers.pass(5_000);
  assert.equal(rig.seen.at(-1), 'connecting');
  rig.exit();

  assert.equal(rig.seen.at(-1), 'disconnected');
});

test('a withdrawn request no process answers is over soon', async () => {
  const rig = new Rig();
  rig.watch.replay();
  rig.watch.requested(REQUEST);
  rig.watch.withdrawn();
  await rig.timers.pass(2_400);

  assert.equal(rig.seen.at(-1), 'disconnected');
});

test('nothing is reported twice', async () => {
  const rig = new Rig();
  rig.watch.replay();
  rig.watch.probe();
  rig.watch.probe();

  assert.deepEqual(rig.seen, ['disconnected']);
});

test('a change that did not go out is told as one', async () => {
  const rig = new Rig();
  rig.watch.replay();
  assert.equal(rig.watch.standingChanged(), true, 'nobody is there to be told');

  rig.alive = 1;
  rig.watch.probe();
  rig.hears = false;
  assert.equal(rig.watch.standingChanged(), false);
  rig.hears = true;
  assert.equal(rig.watch.standingChanged(), true);
  assert.deepEqual(rig.said, ['standing', 'standing']);
});

test('a pause or a resume that did not go out is told as one', () => {
  const rig = new Rig();
  rig.watch.replay();
  assert.equal(rig.watch.resume(true), false, 'nobody is there to do it');

  rig.alive = 1;
  rig.watch.probe();
  rig.hears = false;
  assert.equal(rig.watch.resume(false), false);
  rig.hears = true;
  assert.equal(rig.watch.resume(true), true);
  assert.deepEqual(rig.said, ['pause', 'resume']);
});

test('usage is taken once the extension says so, in the order asked', async () => {
  const rig = new Rig();
  rig.alive = 1;
  rig.watch.replay();
  await rig.timers.pass(0);
  const done: number[] = [];
  const asked = [1, 2, 3].map((n) => rig.watch.takeUsage().then(() => done.push(n)));
  await rig.timers.pass(0);
  assert.deepEqual([rig.said, done], [['usage', 'usage', 'usage'], []]);

  rig.hear('{"kept":true}');
  await rig.timers.pass(0);
  assert.deepEqual(done, [1]);
  rig.exit();
  await Promise.all(asked);

  assert.deepEqual(done, [1, 2, 3]);
  await rig.watch.takeUsage();
});

test('usage that could not be asked for fails at once and takes no later answer', async () => {
  const rig = new Rig();
  rig.alive = 1;
  rig.watch.replay();
  await rig.timers.pass(0);
  rig.hears = false;
  const unsent = assert.rejects(rig.watch.takeUsage(), { code: 'unsent' });
  rig.hears = true;
  let taken = false;
  const usage = rig.watch.takeUsage().then(() => (taken = true));
  rig.hear('{"kept":true}');
  await rig.timers.pass(0);
  assert.equal(taken, true);
  rig.exit();
  await Promise.all([unsent, usage]);
});

test('once closed it reports nothing, looks for nothing and keeps nobody waiting', async () => {
  const rig = new Rig();
  rig.alive = 1;
  rig.watch.replay();
  rig.watch.requested(REQUEST);
  await rig.timers.pass(0);
  const { connects } = rig;
  const { length } = rig.seen;
  const usage = rig.watch.takeUsage();
  rig.watch.close();
  await usage;
  rig.exit();
  await rig.timers.pass(5_000);

  assert.equal(rig.said.at(-1), 'closed');
  assert.deepEqual([rig.connects, rig.seen.length], [connects, length]);
});
