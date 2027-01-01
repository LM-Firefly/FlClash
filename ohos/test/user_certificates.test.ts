import assert from 'node:assert/strict';
import { test } from 'node:test';

import { stateOfCertificate, type UserCertificate } from '../../plugins/system/ohos/src/main/ets/UserCertificates';

const held: Record<string, UserCertificate> = {
  other: { state: true, fingerprintSha256: 'FF:00' },
  off: { state: false, fingerprintSha256: 'ab:cd' },
  on: { state: true, fingerprintSha256: 'ABCD' },
};
const failing = (code: number) => Object.assign(new Error(), { code });
const stateOf = (...uris: string[]) => stateOfCertificate('AB:CD', uris, async (uri) => {
  if (!(uri in held)) {
    throw failing(uri === 'gone' ? 17500002 : 17500001);
  }
  return held[uri];
});

test('a certificate is told by its fingerprint, however it is written', async () => {
  assert.equal(await stateOf('other', 'on'), 'trusted');
  assert.equal(await stateOf('other', 'off'), 'disabled');
});

test('one trusted copy is enough', async () => {
  assert.equal(await stateOf('off', 'on'), 'trusted');
});

test('other certificates, and ones that are gone, do not count', async () => {
  assert.equal(await stateOf(), 'absent');
  assert.equal(await stateOf('gone', 'on'), 'trusted');
  assert.equal(await stateOf('other', 'gone'), 'absent');
  await assert.rejects(stateOf('broken', 'on'), { code: 17500001 });
});
