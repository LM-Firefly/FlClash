import type { TunnelNetwork } from './RunStore';
import { errorOf, RunError } from './Host';

export type NetworkKind = 'wifi' | 'cellular' | 'ethernet' | 'other';

export interface PhysicalNetwork {
  id: number;
  kind: NetworkKind;
  /** The name of its interface. */
  interface: string;
  /** The addresses of its resolvers, as the system gives them. */
  dns: string[];
  /** The routers of its default routes. */
  gateways: string[];
}

/** What the system offers the extension, which `VpnAbility` calls. */
export interface System {
  /** False when the app cannot be let see this process. */
  attach(epoch: number): boolean;
  announce(line: string): void;
  /** The system's descriptor of the interface, which stays the system's. */
  create(network: TunnelNetwork): Promise<number>;
  destroy(): Promise<void>;
  /** Whether this process's own sockets would go into the tunnel. */
  tunnelsItself(network: TunnelNetwork): boolean;
  /** A descriptor of our own of the same interface; negative when there is none. */
  copy(descriptor: number): number;
  /** Null when the system does not tell it. */
  wifiName(): Promise<string | null>;
  tell(message: string): void;
  log(message: string): void;
}

interface Ask {
  ask: string;
  id?: number;
  epoch?: number;
  network?: TunnelNetwork;
  message?: string;
}

/** The system has a VPN up already. */
const VPN_EXISTS = 2203002;
const CHANGED = '{"changed":true}';

/** The platform's side of the run, which `libtunnel.so` decides. */
export class ExtensionHost {
  private readonly system: System;
  /** The VPN is going, after which the system is not asked for one. */
  private stopped = false;
  private tunnel: Promise<number> | null = null;

  constructor(system: System) {
    this.system = system;
  }

  asked(text: string): void {
    const { ask, id = 0, epoch = 0, network, message = '' } = JSON.parse(text) as Ask;
    switch (ask) {
      case 'attach':
        this.answer(id, this.attach(epoch));
        break;
      case 'establish':
        this.answer(id, this.establish(network!));
        break;
      case 'up':
      case 'changed':
        this.system.announce(CHANGED);
        break;
      case 'wifiName':
        this.answer(id, this.system.wifiName().then((name) => ({ name })));
        break;
      case 'usageKept':
        this.system.announce('{"kept":true}');
        break;
      case 'leave':
        this.answer(id, this.takeDown());
        break;
      case 'log':
        this.system.log(message);
        break;
    }
  }

  /** What the app says over its link. */
  requested(request: string): void {
    if (request === 'usage') {
      this.tell({ tell: 'takeUsage' });
    } else if (request === 'standing') {
      this.tell({ tell: 'standingChanged' });
    } else if (request === 'resume' || request === 'pause') {
      this.tell({ tell: 'resume', on: request === 'resume' });
    }
  }

  moved(network: PhysicalNetwork | null): void {
    this.tell({ tell: 'networkChanged', network });
  }

  pressure(level: number): void {
    this.tell({ tell: 'pressure', level });
  }

  /** The system or the app is taking the tunnel down. Returns once that is on record. */
  stop(): void {
    this.stopped = true;
    this.tell({ tell: 'stop' });
  }

  private tell(message: object): void {
    this.system.tell(JSON.stringify(message));
  }

  private answer(id: number, work: Promise<object>): void {
    work.then(
      (ok) => this.tell({ tell: 'answer', id, ok }),
      (error: Error) => {
        const { code, message } = errorOf(error);
        this.tell({ tell: 'answer', id, failed: { code, message } });
      },
    );
  }

  private async attach(epoch: number): Promise<object> {
    if (!this.system.attach(epoch)) {
      throw new RunError('internal', 'The app cannot see this process');
    }
    return {};
  }

  private async establish(network: TunnelNetwork): Promise<object> {
    this.assertRunning();
    this.tunnel = this.create(network);
    const descriptor = await this.tunnel;
    this.assertRunning();
    if (this.system.tunnelsItself(network)) {
      throw new RunError('not_excluded', 'The system routes this app into its own tunnel');
    }
    const fd = this.system.copy(descriptor);
    if (fd < 0) {
      throw new RunError('core', 'The Core did not take the tunnel');
    }
    return { fd };
  }

  private async create(network: TunnelNetwork): Promise<number> {
    try {
      return await this.system.create(network);
    } catch (error) {
      if ((error as { code?: number }).code !== VPN_EXISTS) {
        throw refusal(error);
      }
    }
    // Only an app's own VPN goes away here, so this clears what an earlier run left and no other.
    await this.system.destroy().catch(() => {});
    this.assertRunning();
    try {
      return await this.system.create(network);
    } catch (error) {
      throw refusal(error);
    }
  }

  /** Waits for a VPN the system is still creating, and takes it down. */
  private async takeDown(): Promise<object> {
    this.stopped = true;
    if (this.tunnel !== null) {
      await this.tunnel.catch(() => 0);
      await this.system.destroy();
    }
    return {};
  }

  private assertRunning(): void {
    if (this.stopped) {
      throw new RunError('ended', 'The run has ended');
    }
  }
}

function refusal(error: unknown): RunError {
  const { code, message } = error as { code?: number; message?: string };
  return code === VPN_EXISTS ? new RunError('vpn_busy', 'Another VPN is running')
    : new RunError('vpn', `The system refused the VPN (${code}): ${message}`);
}
