import { createServer } from 'node:http';
import { createApp } from './app.js';
import { createChatWebSocketServer } from './chat-ws.js';
import { ChzzkService } from './chzzk-service.js';
import { loadConfig } from './config.js';
import { SessionStore } from './session-store.js';

const config = loadConfig();
const service = new ChzzkService(config);
const sessionStore = new SessionStore({
  ttlMs: config.sessionTtlMs,
  maxSessions: config.maxSessions,
});
const app = createApp({ config, service, sessionStore });
const server = createServer(app);
const chatWebSockets = createChatWebSocketServer({ server, service, sessionStore });
let shuttingDown = false;

server.listen(config.port, config.host, () => {
  console.log(`Stream viewer backend listening on http://${config.host}:${config.port}`);
});

server.on('error', (error) => {
  console.error(`HTTP listener failed: ${error.code || error.name}`);
  process.exitCode = 1;
});

async function shutdown(signal) {
  if (shuttingDown) return;
  shuttingDown = true;
  console.log(`Received ${signal}; closing connections.`);
  const forceTimer = setTimeout(() => {
    console.error('Graceful shutdown timed out.');
    process.exit(1);
  }, 10_000);
  forceTimer.unref();

  await chatWebSockets.close();
  sessionStore.dispose();
  server.closeIdleConnections?.();
  await new Promise((resolve) => server.close(resolve));
  clearTimeout(forceTimer);
}

process.on('SIGINT', () => shutdown('SIGINT'));
process.on('SIGTERM', () => shutdown('SIGTERM'));
