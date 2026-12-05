import express from 'express';
import rateLimit from 'express-rate-limit';
import helmet from 'helmet';
import { optionalAuth, requireAuth } from './auth.js';
import { ChzzkService } from './chzzk-service.js';
import { loadConfig } from './config.js';
import { AppError, asyncRoute, errorHandler, notFound } from './errors.js';
import { publicSession, sessionCredentials, SessionStore } from './session-store.js';
import {
  validateChannelId,
  validateChatMessage,
  validateKeyword,
  validateNaverCredentials,
} from './validation.js';

export function createApp({ config, service, sessionStore } = {}) {
  config ||= loadConfig();
  service ||= new ChzzkService(config);
  sessionStore ||= new SessionStore({
    ttlMs: config.sessionTtlMs,
    maxSessions: config.maxSessions,
  });

  const app = express();
  app.disable('x-powered-by');
  app.set('trust proxy', config.trustProxy);
  app.use(helmet());
  app.use(express.json({ limit: '16kb', strict: true }));

  const authLimiter = rateLimit({
    windowMs: 15 * 60 * 1000,
    limit: 10,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
  });
  const sendLimiter = rateLimit({
    windowMs: 60 * 1000,
    limit: 30,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
  });

  app.get('/api/v1/health', (req, res) => {
    res.json({ status: 'ok' });
  });

  app.get(
    '/api/v1/search/channels',
    optionalAuth(sessionStore),
    asyncRoute(async (req, res) => {
      const keyword = validateKeyword(req.query.keyword);
      const credentials = req.authSession ? sessionCredentials(req.authSession) : undefined;
      res.json(await service.searchChannels(keyword, { credentials }));
    }),
  );

  app.get(
    '/api/v1/channels/:channelId/live',
    optionalAuth(sessionStore),
    asyncRoute(async (req, res) => {
      const channelId = validateChannelId(req.params.channelId);
      const credentials = req.authSession ? sessionCredentials(req.authSession) : undefined;
      const detail = await service.getLiveDetail(channelId, { credentials });
      if (!detail) throw new AppError(404, 'CHANNEL_NOT_FOUND', 'The channel was not found.');
      res.json(detail);
    }),
  );

  app.post(
    '/api/v1/auth/naver-session',
    authLimiter,
    asyncRoute(async (req, res) => {
      const credentials = validateNaverCredentials(req.body);
      const user = await service.validateCredentials(credentials);
      const { token, session } = sessionStore.create(credentials, user);
      res.status(201).json({ sessionToken: token, ...publicSession(session) });
    }),
  );

  app.get('/api/v1/auth/session', requireAuth(sessionStore), (req, res) => {
    res.json(publicSession(req.authSession));
  });

  app.delete('/api/v1/auth/session', requireAuth(sessionStore), (req, res) => {
    sessionStore.remove(req.authToken);
    res.status(204).end();
  });

  app.post(
    '/api/v1/chat/:channelId/messages',
    sendLimiter,
    requireAuth(sessionStore),
    asyncRoute(async (req, res) => {
      const channelId = validateChannelId(req.params.channelId);
      const message = validateChatMessage(req.body?.message);
      const result = await service.sendChat({
        channelId,
        message,
        credentials: sessionCredentials(req.authSession),
      });
      res.status(202).json(result);
    }),
  );

  app.use(notFound);
  app.use(errorHandler);
  return app;
}
