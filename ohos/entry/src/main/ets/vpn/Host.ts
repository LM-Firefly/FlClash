export interface Timers {
  now(): number;
  /** Runs `task` once after `millis`; the result cancels it. */
  after(millis: number, task: () => void): () => void;
}

export class RunError extends Error {
  readonly code: string;

  constructor(code: string, message: string) {
    super(message);
    this.code = code;
  }
}

export function errorOf(error: unknown): RunError {
  if (error instanceof RunError) {
    return error;
  }
  return new RunError('internal', error instanceof Error ? error.message : String(error));
}
