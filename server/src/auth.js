import { AppError } from './errors.js';
import { bearerToken } from './validation.js';

function resolveRequestSession(req, sessionStore) {
  const token = bearerToken(req.headers.authorization);
  if (!token) return null;
  const session = sessionStore.resolve(token);
  if (!session) {
    throw new AppError(401, 'SESSION_EXPIRED', 'Sign in with Naver again.');
  }
  req.authToken = token;
  req.authSession = session;
  return session;
}

export function optionalAuth(sessionStore) {
  return (req, res, next) => {
    try {
      resolveRequestSession(req, sessionStore);
      next();
    } catch (error) {
      next(error);
    }
  };
}

export function requireAuth(sessionStore) {
  return (req, res, next) => {
    try {
      if (!resolveRequestSession(req, sessionStore)) {
        throw new AppError(401, 'AUTH_REQUIRED', 'Sign in with Naver to use this feature.');
      }
      next();
    } catch (error) {
      next(error);
    }
  };
}
