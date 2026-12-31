import {
  EventChannel, EventSink, FlutterPlugin, FlutterPluginBinding, MethodCall, MethodCallHandler, MethodChannel,
  MethodResult, StreamHandler
} from '@ohos/flutter_ohos';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { vpnExtension } from '@kit.NetworkKit';
import native from 'libflclash.so';
import type { Link, Snapshot, WatchHost } from './TunnelWatch';
import type { Timers } from '../vpn/Host';
import { AppFiles } from '../vpn/AppFiles';
import { appTimers } from '../vpn/AppTimers';
import { KeepRunning } from './KeepRunning';
import { TunnelWatch } from './TunnelWatch';

const CHANNEL = 'com.follow.clash/tunnel';

class AliveLink implements Link {
  private readonly watch: number;

  constructor(watch: number) {
    this.watch = watch;
  }

  say(line: string): boolean {
    return native.tellAlive(this.watch, line);
  }

  close(): void {
    native.dropAlive(this.watch);
  }
}

class AliveHost implements WatchHost {
  readonly timers: Timers = appTimers;
  private readonly files: AppFiles;
  private readonly directory: string;

  constructor(files: AppFiles, directory: string) {
    this.files = files;
    this.directory = directory;
  }

  connect(onLine: (line: string) => void, onClosed: () => void): Link | null {
    let watch = 0;
    watch = native.watchAlive(`${this.directory}/alive.sock`, onLine, () => {
      native.dropAlive(watch);
      onClosed();
    });
    return watch === 0 ? null : new AliveLink(watch);
  }

  readRecord(): string | null {
    return this.files.read(`${this.directory}/run.json`);
  }
}

/** The system's side of the Dart `TunnelPlatform`: it reports what is, and decides nothing. */
export class TunnelPlugin implements FlutterPlugin, MethodCallHandler, StreamHandler {
  private readonly context: common.UIAbilityContext;
  private readonly files: AppFiles = new AppFiles();
  private readonly directory: string;
  private readonly keepRunning: KeepRunning;
  private readonly watch: TunnelWatch;
  private events: EventSink | null = null;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
    this.directory = `${context.filesDir}/tunnel`;
    this.keepRunning = new KeepRunning(context);
    this.watch = new TunnelWatch(new AliveHost(this.files, this.directory), (snapshot: Snapshot) => {
      this.keepRunning.set(snapshot.vpn === 'connected');
      this.events?.success(new Map<string, string | null>([['vpn', snapshot.vpn], ['record', snapshot.record]]));
    });
  }

  getUniqueClassName(): string {
    return 'TunnelPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    new MethodChannel(binding.getBinaryMessenger(), CHANNEL).setMethodCallHandler(this);
    new EventChannel(binding.getBinaryMessenger(), `${CHANNEL}/snapshots`).setStreamHandler(this);
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    new MethodChannel(binding.getBinaryMessenger(), CHANNEL).setMethodCallHandler(null);
    this.events = null;
    this.watch.close();
  }

  /** Runs the system started meanwhile are not announced, so the app looks when it comes back. */
  onForeground(): void {
    this.watch.probe();
    this.keepRunning.retry();
  }

  onListen(args: Object, events: EventSink): void {
    this.events = events;
    this.watch.replay();
  }

  onCancel(args: Object): void {
    this.events = null;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'sharedDirectory':
        result.success(this.context.filesDir);
        break;
      case 'start':
        this.answer(result, this.start(call.args as string));
        break;
      case 'stop':
        this.answer(result, this.stop());
        break;
      case 'standingChanged':
        this.sent(result, this.watch.standingChanged());
        break;
      case 'resume':
        this.sent(result, this.watch.resume(call.args as boolean));
        break;
      case 'takeUsage':
        this.answer(result, this.watch.takeUsage());
        break;
      default:
        result.notImplemented();
    }
  }

  private sent(result: MethodResult, isSent: boolean): void {
    if (isSent) {
      result.success(null);
    } else {
      result.error('unsent', 'The extension was not told.', null);
    }
  }

  private answer(result: MethodResult, work: Promise<void>): void {
    work.then(() => result.success(null))
      .catch((error: BusinessError) => result.error(String(error.code), error.message, null));
  }

  /** The system hands no parameters to the first start of an extension, so the id goes by a file. */
  private async start(request: string): Promise<void> {
    const next = `${this.directory}/next`;
    this.files.write(next, request);
    this.watch.requested(request);
    try {
      await vpnExtension.startVpnExtensionAbility(this.extension());
    } catch (error) {
      this.files.remove(next);
      this.watch.refused();
      throw error as Error;
    }
  }

  private async stop(): Promise<void> {
    this.watch.withdrawn();
    await vpnExtension.stopVpnExtensionAbility(this.extension());
  }

  private extension(): Record<string, string> {
    return { 'bundleName': this.context.abilityInfo.bundleName, 'abilityName': 'VpnAbility' };
  }
}
