import test from 'node:test';
import assert from 'node:assert/strict';
import {
  bearerToken,
  validateChannelId,
  validateChatMessage,
  validateKeyword,
  validateNaverCredentials,
} from '../src/validation.js';

test('channel IDs and keywords are validated and normalized', () => {
  assert.equal(validateChannelId('aBcd_1234'), 'aBcd_1234');
  assert.equal(validateKeyword('  네이버  '), '네이버');
  assert.throws(() => validateChannelId('../secret'), /valid channel ID/);
  assert.throws(() => validateKeyword('   '), /1 to 100/);
});

test('chat messages count Unicode code points and reject multiline input', () => {
  assert.equal(validateChatMessage('  hello  '), 'hello');
  assert.equal(validateChatMessage('😀'.repeat(100)).length, 200);
  assert.throws(() => validateChatMessage('😀'.repeat(101)), /1 to 100/);
  assert.throws(() => validateChatMessage('first\nsecond'), /single line/);
});

test('Naver credentials reject header and cookie injection characters', () => {
  const credentials = validateNaverCredentials({ nidAuth: 'abc123', nidSession: 'xyz789' });
  assert.deepEqual(credentials, { nidAuth: 'abc123', nidSession: 'xyz789' });
  assert.throws(
    () => validateNaverCredentials({ nidAuth: 'abc\r\nInjected: yes', nidSession: 'xyz' }),
    /NID_AUT/,
  );
  assert.throws(
    () => validateNaverCredentials({ nidAuth: 'abc; other=value', nidSession: 'xyz' }),
    /NID_AUT/,
  );
});

test('bearer tokens accept only the opaque-token alphabet', () => {
  const token = 'a'.repeat(43);
  assert.equal(bearerToken(`Bearer ${token}`), token);
  assert.equal(bearerToken(`Bearer ${token}.extra`), null);
  assert.equal(bearerToken('Basic abc'), null);
  assert.equal(bearerToken(undefined), null);
});
