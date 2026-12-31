import { buffer } from '@kit.ArkTS';
import type { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { RunError } from './Host';

const NO_SUCH_FILE = 13900002;

/** Runs `work`; `absent` when what it names is not there. */
function orAbsent<T>(absent: T, work: () => T): T {
  try {
    return work();
  } catch (error) {
    if ((error as BusinessError).code === NO_SUCH_FILE) {
      return absent;
    }
    throw error as Error;
  }
}

/** Files of the sandbox the app and its extension share. */
export class AppFiles {
  read(path: string): string | null {
    return orAbsent<string | null>(null, () => fileIo.readTextSync(path));
  }

  /** The file appears whole or not at all, and is on disk when this returns. */
  write(path: string, text: string): void {
    const directory = path.substring(0, path.lastIndexOf('/'));
    if (!fileIo.accessSync(directory)) {
      fileIo.mkdirSync(directory, true);
    }
    const temporary = `${path}.tmp`;
    const file = fileIo.openSync(temporary,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
    try {
      // A full disk takes part of it without an error.
      if (fileIo.writeSync(file.fd, text) !== buffer.byteLength(text)) {
        throw new RunError('internal', `No room for ${path}`);
      }
      fileIo.fsyncSync(file.fd);
    } finally {
      fileIo.closeSync(file);
    }
    fileIo.renameSync(temporary, path);
  }

  remove(path: string): void {
    orAbsent<void>(undefined, () => fileIo.unlinkSync(path));
  }
}
