const DAY_MS = 24 * 60 * 60 * 1000;

function integerValue(value, fallback, { min, max }) {
  if (value === undefined || value === '') return fallback;
  const parsed = Number(value);
  if (!Number.isSafeInteger(parsed) || parsed < min || parsed > max) {
    throw new Error(`Expected an integer between ${min} and ${max}`);
  }
  return parsed;
}

function trustProxyValue(value) {
  if (value === undefined || value === '' || value === 'false') return false;
  const hops = Number(value);
  if (!Number.isInteger(hops) || hops < 1 || hops > 10) {
    throw new Error('TRUST_PROXY must be false or an integer from 1 to 10');
  }
  return hops;
}

export function loadConfig(env = process.env) {
  return {
    host: env.HOST || '0.0.0.0',
    port: integerValue(env.PORT, 8788, { min: 1, max: 65535 }),
    trustProxy: trustProxyValue(env.TRUST_PROXY),
    sessionTtlMs: integerValue(env.SESSION_TTL_MS, 7 * DAY_MS, {
      min: 60_000,
      max: 30 * DAY_MS,
    }),
    maxSessions: integerValue(env.MAX_SESSIONS, 1000, { min: 1, max: 100_000 }),
    chatConnectTimeoutMs: integerValue(env.CHAT_CONNECT_TIMEOUT_MS, 12_000, {
      min: 1000,
      max: 60_000,
    }),
  };
}
