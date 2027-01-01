import assert from 'node:assert/strict';
import { mkdtempSync, readdirSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, beforeEach, test } from 'node:test';

import { AppFiles } from '../entry/src/main/ets/vpn/AppFiles.ets';
import { disk } from './kit/CoreFileKit';

const files = new AppFiles();
let root = '';

beforeEach(() => {
  root = mkdtempSync(join(tmpdir(), 'app_files_'));
});

afterEach(() => {
  disk.room = Number.POSITIVE_INFINITY;
  rmSync(root, { recursive: true });
});

test('a write makes its directory and replaces the whole file', () => {
  const path = `${root}/tunnel/run.json`;
  files.write(path, 'a longer text');
  files.write(path, '节点 é');

  assert.equal(files.read(path), '节点 é');
  assert.deepEqual(readdirSync(`${root}/tunnel`), ['run.json']);
});

test('a write the disk takes only part of fails and leaves the file as it was', () => {
  const path = `${root}/run.json`;
  files.write(path, '{"run":1}');
  disk.room = 5;

  assert.throws(() => files.write(path, '{"run":2}'), { code: 'internal' });
  assert.equal(files.read(path), '{"run":1}');
});

test('what is not there reads as nothing', () => {
  const path = `${root}/none`;

  assert.equal(files.read(path), null);
  files.remove(path);
});
