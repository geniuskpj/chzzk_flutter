import WebSocket from 'ws';
import { ChzzkClient } from 'chzzk';
import { ChatDeduper, mapChatEvent } from './chat-mapper.js';

const CHAT_EVENT_TYPES = ['chat', 'donation', 'subscription', 'systemMessage'];

export class ChatBridge {
  constructor({ channelId, credentials, socket, pollInterval = 30_000 }) {
    this.channelId = channelId;
    this.credentials = credentials;
    this.socket = socket;
    this.pollInterval = pollInterval;
    this.chat = null;
    this.generation = 0;
    this.reconnectAttempts = 0;
    this.reconnectTimer = null;
    this.stopped = false;
    this.deduper = new ChatDeduper();
  }

  async start() {
    await this.connect();
  }

  async connect() {
    if (this.stopped) return;
    const generation = ++this.generation;
    this.sendStatus('connecting');
    const client = new ChzzkClient(this.credentials ? { ...this.credentials } : {});
    const chat = client.chat({ channelId: this.channelId, pollInterval: this.pollInterval });
    this.chat = chat;
    const isCurrent = () => !this.stopped && generation === this.generation;

    chat.on('connect', () => {
      if (!isCurrent()) {
        if (chat.connected) chat.disconnect().catch(() => {});
        return;
      }
      this.reconnectAttempts = 0;
      this.sendStatus('connected');
      try {
        chat.requestRecentChat(50);
      } catch {
        // The next upstream reconnect will request recent messages again.
      }
    });
    chat.on('reconnect', () => {
      if (!isCurrent()) return;
      this.reconnectAttempts = 0;
      this.sendStatus('connected');
    });
    chat.on('disconnect', () => {
      if (isCurrent()) this.scheduleReconnect();
    });
    chat.on('notice', (event) => {
      if (!isCurrent()) return;
      this.send({ type: 'notice', notice: event ? mapChatEvent('notice', event) : null });
    });

    for (const type of CHAT_EVENT_TYPES) {
      chat.on(type, (event) => {
        if (!isCurrent()) return;
        const message = mapChatEvent(type, event);
        if (message && this.deduper.accept(message.id)) {
          this.send({ type: 'message', message });
        }
      });
    }

    try {
      await chat.connect();
    } catch {
      if (isCurrent()) this.scheduleReconnect();
    }
  }

  scheduleReconnect() {
    if (this.stopped || this.reconnectTimer) return;
    this.sendStatus('reconnecting');
    this.reconnectAttempts += 1;
    const delay = Math.min(15_000, 1000 * 2 ** (this.reconnectAttempts - 1));
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = null;
      this.connect();
    }, delay);
  }

  sendStatus(status) {
    this.send({
      type: 'status',
      status,
      channelId: this.channelId,
      canSend: Boolean(this.credentials),
    });
  }

  send(payload) {
    if (this.socket.readyState !== WebSocket.OPEN) return;
    this.socket.send(JSON.stringify(payload));
  }

  async stop() {
    if (this.stopped) return;
    this.stopped = true;
    this.generation += 1;
    clearTimeout(this.reconnectTimer);
    this.reconnectTimer = null;
    const chat = this.chat;
    this.chat = null;
    if (chat?.connected) await chat.disconnect().catch(() => {});
    this.deduper.clear();
  }
}
