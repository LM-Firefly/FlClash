import type { Timers } from '../entry/src/main/ets/vpn/Host';

/** Lets every promise already able to settle do so. */
export const settled = (): Promise<void> => new Promise((resolve) => setImmediate(resolve));

export class FakeTimers implements Timers {
  time = 1_000_000;
  private tasks: { at: number; task: () => void }[] = [];

  now(): number {
    return this.time;
  }

  after(millis: number, task: () => void): () => void {
    const entry = { at: this.time + millis, task };
    this.tasks.push(entry);
    return () => {
      this.tasks = this.tasks.filter((each) => each !== entry);
    };
  }

  async pass(millis: number): Promise<void> {
    const until = this.time + millis;
    for (;;) {
      await settled();
      const due = this.tasks.filter((each) => each.at <= until).sort((a, b) => a.at - b.at)[0];
      if (due === undefined) {
        break;
      }
      this.tasks = this.tasks.filter((each) => each !== due);
      this.time = due.at;
      due.task();
    }
    this.time = until;
  }
}

export const REQUEST = '0123456789abcdef0123456789abcdef';
