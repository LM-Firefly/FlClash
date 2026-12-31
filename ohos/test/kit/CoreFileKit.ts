import * as fs from 'node:fs';

/** How many bytes the disk still takes. */
export const disk = { room: Number.POSITIVE_INFINITY };

function coded<A extends unknown[], T>(work: (...args: A) => T): (...args: A) => T {
  return (...args) => {
    try {
      return work(...args);
    } catch (error: any) {
      throw error.code === 'ENOENT' ? Object.assign(new Error(error.message), { code: 13900002 }) : error;
    }
  };
}

/** What the extension uses of the system's `fileIo`, on this machine's files. */
export const fileIo = {
  OpenMode: { WRITE_ONLY: fs.constants.O_WRONLY, CREATE: fs.constants.O_CREAT, TRUNC: fs.constants.O_TRUNC },
  accessSync: (path: string): boolean => fs.existsSync(path),
  mkdirSync: (path: string, recursive: boolean): void => void fs.mkdirSync(path, { recursive }),
  openSync: coded((path: string, mode: number) => ({ fd: fs.openSync(path, mode, 0o600) })),
  closeSync: (file: { fd: number }): void => fs.closeSync(file.fd),
  fsyncSync: (fd: number): void => fs.fsyncSync(fd),
  readTextSync: coded((path: string) => fs.readFileSync(path, 'utf8')),
  writeSync: (fd: number, text: string): number => fs.writeSync(fd, Buffer.from(text).subarray(0, disk.room)),
  renameSync: coded((from: string, to: string) => fs.renameSync(from, to)),
  unlinkSync: coded((path: string) => fs.unlinkSync(path)),
};
