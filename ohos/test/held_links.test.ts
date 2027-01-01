import assert from 'node:assert/strict';
import { test } from 'node:test';

import { HeldLinks } from '../../plugins/system/ohos/src/main/ets/HeldLinks';

test('a link that opened the app waits until the app takes links', () => {
  const offered: string[] = [];
  const links = new HeldLinks((link) => offered.push(link));
  links.deliver('clash://a');

  assert.deepEqual(links.take(), ['clash://a']);
  assert.deepEqual(links.take(), []);
  links.deliver('clash://b');
  assert.deepEqual(offered, ['clash://b']);
});

test('a link nobody took when offered is there for the next taker', () => {
  const links = new HeldLinks((_, refused) => refused());
  links.take();
  links.deliver('clash://a');

  assert.deepEqual(links.take(), ['clash://a']);
});
