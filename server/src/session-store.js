import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { AppError } from './errors.js';

function tokenHash(token) {
  return createHash('sha256').update(token).digest('base64url');
}

export function publicUser(user) {
  return {
    nickname: user.nickname || 'Naver user',
    profileImageUrl: user.profileImageUrl || null,
    userIdHash: user.userIdHash,
    verifiedMark: Boolean(user.verifiedMark),
  };
}

export class SessionStore {
  constructor({ ttlMs = 604_800_000, maxSessions = 1000, now = () => Date.now() } = {}) {
    this.ttlMs = ttlMs;
    this.maxSessions = maxSessions;
    this.now = now;
    this.sessions = new Map();
    this.cleanupTimer = setInterval(() => this.cleanup(), Math.min(ttlMs, 60_000));
    this.cleanupTimer.unref();
  }

  create(credentials, user) {
    this.cleanup();
    if (this.sessions.size >= this.maxSessions) {
      throw new AppError(
        503,
        'SESSION_CAPACITY_REACHED',
        'The server has reached its session capacity. Try again later.',
      );
    }

    const token = randomBytes(32).toString('base64url');
    const createdAt = this.now();
    const session = {
      id: randomUUID(),
      nidAuth: credentials.nidAuth,
      nidSession: credentials.nidSession,
      user: publicUser(user),
      createdAt,
      expiresAt: createdAt + this.ttlMs,
    };
    this.sessions.set(tokenHash(token), session);
    return { token, session };
  }

  resolve(token) {
    if (!token) return null;
    const key = tokenHash(token);
    const session = this.sessions.get(key);
    if (!session) return null;
    if (session.expiresAt <= this.now()) {
      this.sessions.delete(key);
      return null;
    }
    return session;
  }

  remove(token) {
    if (!token) return false;
    return this.sessions.delete(tokenHash(token));
  }

  cleanup() {
    const now = this.now();
    for (const [key, session] of this.sessions) {
      if (session.expiresAt <= now) this.sessions.delete(key);
    }
  }

  dispose() {
    clearInterval(this.cleanupTimer);
    this.sessions.clear();
  }
}

export function publicSession(session) {
  return {
    expiresAt: new Date(session.expiresAt).toISOString(),
    user: session.user,
  };
}

export function sessionCredentials(session) {
  return { nidAuth: session.nidAuth, nidSession: session.nidSession };
}
