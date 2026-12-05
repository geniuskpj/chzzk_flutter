import { after, before, test } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { createApp } from '../src/app.js';
import { SessionStore } from '../src/session-store.js';

let server;
let baseUrl;
let sentMessage;
const sessionStore = new SessionStore();
const user = {
  loggedIn: true,
  userIdHash: 'user-hash',
  nickname: 'Tester',
  profileImageUrl: null,
};
const service = {
  async searchChannels(keyword) {
    return {
      size: 1,
      nextOffset: 0,
      channels: [
        {
          channelId: 'channel-id',
          channelName: keyword,
          channelImageUrl: null,
          verifiedMark: false,
          followerCount: 10,
          openLive: true,
        },
      ],
    };
  },
  async getLiveDetail(channelId) {
    return { channel: { channelId }, status: 'CLOSE', isLive: false, media: [] };
  },
  async validateCredentials() {
    return user;
  },
  async sendChat({ channelId, message }) {
    sentMessage = { channelId, message };
    return { accepted: true };
  },
};

before(async () => {
  const app = createApp({
    config: { trustProxy: false },
    service,
    sessionStore,
  });
  server = createServer(app);
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  baseUrl = `http://127.0.0.1:${server.address().port}`;
});

after(async () => {
  sessionStore.dispose();
  server.closeIdleConnections?.();
  await new Promise((resolve) => server.close(resolve));
});

test('health and channel search use the public API contract', async () => {
  const health = await fetch(`${baseUrl}/api/v1/health`).then((response) => response.json());
  assert.deepEqual(health, { status: 'ok' });
  const response = await fetch(`${baseUrl}/api/v1/search/channels?keyword=Streamer`);
  assert.equal(response.status, 200);
  const result = await response.json();
  assert.equal(result.channels[0].channelName, 'Streamer');
});

test('Naver login, authenticated send, and logout form one revocable session flow', async () => {
  const loginResponse = await fetch(`${baseUrl}/api/v1/auth/naver-session`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ nidAuth: 'auth-cookie', nidSession: 'session-cookie' }),
  });
  assert.equal(loginResponse.status, 201);
  const login = await loginResponse.json();
  assert.equal(login.user.nickname, 'Tester');
  assert.equal(JSON.stringify(login).includes('auth-cookie'), false);
  assert.equal(JSON.stringify(login).includes('session-cookie'), false);

  const sendResponse = await fetch(`${baseUrl}/api/v1/chat/channel-id/messages`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${login.sessionToken}`,
    },
    body: JSON.stringify({ message: 'Hello from Android' }),
  });
  assert.equal(sendResponse.status, 202);
  assert.deepEqual(sentMessage, {
    channelId: 'channel-id',
    message: 'Hello from Android',
  });

  const logoutResponse = await fetch(`${baseUrl}/api/v1/auth/session`, {
    method: 'DELETE',
    headers: { Authorization: `Bearer ${login.sessionToken}` },
  });
  assert.equal(logoutResponse.status, 204);
  const statusResponse = await fetch(`${baseUrl}/api/v1/auth/session`, {
    headers: { Authorization: `Bearer ${login.sessionToken}` },
  });
  assert.equal(statusResponse.status, 401);
});

test('chat sending requires authentication', async () => {
  sentMessage = null;
  const response = await fetch(`${baseUrl}/api/v1/chat/channel-id/messages`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ message: 'not allowed' }),
  });
  assert.equal(response.status, 401);
  assert.equal(sentMessage, null);
});
