import { WebSocketServer } from 'ws';
import { ChatBridge } from './chat-bridge.js';
import { sessionCredentials } from './session-store.js';
import { bearerToken, validateChannelId } from './validation.js';

function rejectUpgrade(socket, status, code) {
  const labels = { 400: 'Bad Request', 401: 'Unauthorized', 503: 'Service Unavailable' };
  const safeCode = String(code).replace(/[^A-Z0-9_]/g, '').slice(0, 64) || 'UPGRADE_REJECTED';
  socket.write(
    `HTTP/1.1 ${status} ${labels[status] || 'Error'}\r\n` +
      'Connection: close\r\n' +
      'Content-Type: application/json\r\n' +
      `X-Error-Code: ${safeCode}\r\n\r\n`,
  );
  socket.destroy();
}

export function createChatWebSocketServer({ server, sessionStore, service }) {
  const wss = new WebSocketServer({ noServer: true, maxPayload: 1024 });
  const bridges = new Set();

  server.on('upgrade', async (req, socket, head) => {
    try {
      const url = new URL(req.url, 'http://localhost');
      if (url.pathname !== '/ws/v1/chat') {
        socket.destroy();
        return;
      }
      const channelId = validateChannelId(url.searchParams.get('channelId'));
      const header = req.headers.authorization;
      const token = bearerToken(header);
      if (header && !token) {
        rejectUpgrade(socket, 401, 'SESSION_EXPIRED');
        return;
      }

      let credentials = null;
      if (token) {
        const session = sessionStore.resolve(token);
        if (!session) {
          rejectUpgrade(socket, 401, 'SESSION_EXPIRED');
          return;
        }
        try {
          credentials = sessionCredentials(session);
          await service.validateCredentials(credentials);
        } catch (error) {
          if (error.status === 401) {
            sessionStore.remove(token);
            rejectUpgrade(socket, 401, 'SESSION_EXPIRED');
          } else {
            // A temporary Naver/network outage must not revoke a valid app session.
            rejectUpgrade(socket, 503, 'NAVER_VALIDATION_FAILED');
          }
          return;
        }
      }

      wss.handleUpgrade(req, socket, head, (ws) => {
        wss.emit('connection', ws, req, { channelId, credentials });
      });
    } catch (error) {
      rejectUpgrade(socket, error.status || 400, error.code || 'INVALID_UPGRADE');
    }
  });

  wss.on('connection', (ws, req, { channelId, credentials }) => {
    ws.isAlive = true;
    ws.on('pong', () => {
      ws.isAlive = true;
    });
    const bridge = new ChatBridge({ channelId, credentials, socket: ws });
    bridges.add(bridge);

    ws.on('message', (data) => {
      try {
        const message = JSON.parse(data.toString());
        if (message.type === 'ping') bridge.send({ type: 'pong', time: Date.now() });
      } catch {
        // This socket is event-only apart from the optional application ping.
      }
    });
    ws.on('close', () => {
      bridges.delete(bridge);
      bridge.stop();
    });
    ws.on('error', () => {
      bridges.delete(bridge);
      bridge.stop();
    });
    bridge.start();
  });

  const heartbeat = setInterval(() => {
    for (const ws of wss.clients) {
      if (ws.isAlive === false) {
        ws.terminate();
        continue;
      }
      ws.isAlive = false;
      ws.ping();
    }
  }, 30_000);
  heartbeat.unref();

  return {
    async close() {
      clearInterval(heartbeat);
      await Promise.allSettled([...bridges].map((bridge) => bridge.stop()));
      bridges.clear();
      for (const client of wss.clients) client.terminate();
      await new Promise((resolve) => wss.close(resolve));
    },
  };
}
