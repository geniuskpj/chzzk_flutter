import test from 'node:test';
import assert from 'node:assert/strict';
import { publicSession, SessionStore } from '../src/session-store.js';

const user = {
  loggedIn: true,
  userIdHash: 'user-hash',
  nickname: 'Tester',
  profileImageUrl: 'https://example.com/profile.png',
};

test('sessions use opaque hashed tokens and expire', () => {
  let now = 1000;
  const store = new SessionStore({ ttlMs: 1000, now: () => now });
  try {
    const { token } = store.create({ nidAuth: 'auth', nidSession: 'session' }, user);
    assert.equal(store.resolve(token).user.nickname, 'Tester');
    for (const key of store.sessions.keys()) assert.notEqual(key, token);
    now = 2000;
    assert.equal(store.resolve(token), null);
  } finally {
    store.dispose();
  }
});

test('logout revokes a session and public DTOs contain no NID cookies', () => {
  const store = new SessionStore();
  try {
    const { token, session } = store.create({ nidAuth: 'secret-a', nidSession: 'secret-s' }, user);
    const serialized = JSON.stringify(publicSession(session));
    assert.equal(serialized.includes('secret-a'), false);
    assert.equal(serialized.includes('secret-s'), false);
    assert.equal(store.remove(token), true);
    assert.equal(store.resolve(token), null);
  } finally {
    store.dispose();
  }
});
