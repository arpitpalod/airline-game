import assert from 'node:assert/strict';
import { makeTitle, normaliseMessages, validConversationId } from './lib/history.js';

assert.equal(makeTitle('  A  long\nchat  '), 'A long chat');
assert.equal(makeTitle(''), 'New chat');
assert.equal(makeTitle('x'.repeat(100)).length, 80);
assert.equal(validConversationId('c1b5bcb1-5a6d-4f6f-ae88-cd4e2e20d5f2'), true);
assert.equal(validConversationId('not-a-uuid'), false);
const normal = normaliseMessages([{ role: 'user', content: 'hello' }]);
assert.equal(normal.length, 1);
assert.equal(validConversationId(normal[0].id), true);
assert.throws(() => normaliseMessages([{ role: 'system', content: 'no' }]), /invalid/i);
assert.throws(() => normaliseMessages([{ role: 'user', content: 'x'.repeat(50001) }]), /invalid/i);
console.log('studio history validation: all passed');
