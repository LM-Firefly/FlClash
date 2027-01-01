interface Native {
  /** Starts the run of this process, once. `onAsk` hears what `libtunnel.so` asks, in order. */
  tunnelStart(input: string, onAsk: (ask: string) => void): boolean;
  /** For a stop, returns once the end of the run is on record. */
  tunnelTell(message: string): void;
  /** A descriptor of our own of the same interface; negative when there is none. */
  copyDescriptor(descriptor: number): number;
  tunnelsItself(addresses: Array<string>, routes: Array<string>): boolean;

  serveAlive(path: string, greeting: string, onLine: (line: string) => void): boolean;
  sayAlive(line: string): void;
  /** 0 when no process listens there. `onClosed` comes last. */
  watchAlive(path: string, onLine: (line: string) => void, onClosed: () => void): number;
  /** False when the line did not go out. */
  tellAlive(watch: number, line: string): boolean;
  dropAlive(watch: number): void;
}

declare const native: Native;
export default native;
