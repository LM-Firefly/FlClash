import type { Timers } from '../vpn/Host';
import type { TunnelRecord } from '../vpn/RunStore';
import { RunError } from '../vpn/Host';

export type Vpn = 'disconnected' | 'connecting' | 'connected' | 'disconnecting';

/** `record` is the text of `run.json`, read after the state was. */
export interface Snapshot {
  vpn: Vpn;
  record: string | null;
}

export interface Link {
  say(line: string): boolean;
  close(): void;
}

export interface WatchHost {
  readonly timers: Timers;
  /** Null when there is no extension process. The callbacks arrive on this thread, in order. */
  connect(onLine: (line: string) => void, onClosed: () => void): Link | null;
  readRecord(): string | null;
}

const POLL_MILLIS = 200;
const WITHDRAWN_MILLIS = 2_000;

/**
 * The state of the VPN as the app can tell it. HarmonyOS reports none, so a live link is the only
 * sign of a run, and the record says which phase it is in.
 */
export class TunnelWatch {
  private readonly host: WatchHost;
  private readonly report: (snapshot: Snapshot) => void;
  private link: Link | null = null;
  private epoch: number | null = null;
  private request: string | null = null;
  private requestEnds = Number.POSITIVE_INFINITY;
  private polling = false;
  private last: Snapshot | null = null;
  private keeping: (() => void)[] = [];
  private closed = false;

  constructor(host: WatchHost, report: (snapshot: Snapshot) => void) {
    this.host = host;
    this.report = report;
  }

  replay(): void {
    this.last = null;
    this.probe();
  }

  /** The one place that looks for the extension: first whether it lives, then what it wrote. */
  probe(): void {
    if (this.closed) {
      return;
    }
    if (this.link === null) {
      this.connect();
    }
    const text = this.host.readRecord();
    const record = recordOf(text);
    if (this.link !== null || record.failure?.request === this.request || this.host.timers.now() >= this.requestEnds) {
      this.request = null;
    }
    const vpn = this.vpnOf(record);
    if (this.last === null || vpn !== this.last.vpn || text !== this.last.record) {
      this.last = { vpn, record: text };
      this.report(this.last);
    }
  }

  /** The system is asked for a run under this id; it does not say when the process is there. */
  requested(request: string): void {
    this.request = request;
    this.requestEnds = Number.POSITIVE_INFINITY;
    this.probe();
    this.poll();
  }

  refused(): void {
    this.request = null;
    this.probe();
  }

  /** The system is asked to stop. A process it was already starting may still show up. */
  withdrawn(): void {
    this.requestEnds = this.host.timers.now() + WITHDRAWN_MILLIS;
  }

  /** False when a process that is there was not told. The next to come up reads what is kept. */
  standingChanged(): boolean {
    return this.link?.say('standing') ?? true;
  }

  /** Goes on in this network although its rule pauses the run, or no longer. False when nobody was told. */
  resume(on: boolean): boolean {
    return this.link?.say(on ? 'resume' : 'pause') ?? false;
  }

  /** Settles once the extension has kept what its core had, or is gone. It answers in order. */
  takeUsage(): Promise<void> {
    const { link } = this;
    if (link === null) {
      return Promise.resolve();
    }
    if (!link.say('usage')) {
      return Promise.reject(new RunError('unsent', 'The extension was not told.'));
    }
    return new Promise((resolve) => {
      this.keeping.push(resolve);
    });
  }

  close(): void {
    this.closed = true;
    this.request = null;
    this.link?.close();
    this.unlinked();
  }

  private unlinked(): void {
    this.link = null;
    this.keeping.splice(0).forEach((done) => done());
  }

  private connect(): void {
    this.epoch = null;
    this.link = this.host.connect((line) => this.heard(line), () => {
      this.unlinked();
      this.probe();
    });
  }

  private heard(line: string): void {
    const { epoch, kept } = JSON.parse(line) as { epoch?: number; kept?: boolean };
    if (kept === true) {
      this.keeping.shift()?.();
      return;
    }
    if (epoch !== undefined) {
      this.epoch = epoch;
    }
    this.probe();
  }

  private poll(): void {
    if (this.polling) {
      return;
    }
    this.polling = true;
    this.host.timers.after(POLL_MILLIS, () => {
      this.polling = false;
      if (this.request !== null) {
        this.probe();
        this.poll();
      }
    });
  }

  /** A run on record from another epoch is one that was killed, not the one the link belongs to. */
  private vpnOf(record: Partial<TunnelRecord>): Vpn {
    if (this.link === null) {
      return this.request === null ? 'disconnected' : 'connecting';
    }
    if (this.epoch !== null && record.run?.epoch === this.epoch) {
      return 'connected';
    }
    return record.ends?.some((end) => end.epoch === this.epoch) ? 'disconnecting' : 'connecting';
  }
}

function recordOf(text: string | null): Partial<TunnelRecord> {
  if (text === null) {
    return {};
  }
  try {
    return JSON.parse(text) as TunnelRecord;
  } catch (error) {
    return {};
  }
}
