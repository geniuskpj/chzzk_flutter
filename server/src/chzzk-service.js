import { ChzzkClient } from 'chzzk';
import { AppError, asUpstreamError } from './errors.js';

export function mapChannel(channel, fallbackId) {
  if (!channel && !fallbackId) return null;
  return {
    channelId: channel?.channelId || fallbackId,
    channelName: channel?.channelName || 'Unknown channel',
    channelImageUrl: channel?.channelImageUrl || null,
    verifiedMark: Boolean(channel?.verifiedMark),
    followerCount: channel?.followerCount || 0,
    openLive: Boolean(channel?.openLive),
  };
}

function mapEncodingTrack(track) {
  return {
    id: track.encodingTrackId,
    width: track.videoWidth || null,
    height: track.videoHeight || null,
    videoBitRate: track.videoBitRate || null,
    videoFrameRate: track.videoFrameRate || null,
    audioBitRate: track.audioBitRate || null,
    audioOnly: Boolean(track.audioOnly),
  };
}

function mapMedia(media) {
  if (!media?.path || !media?.mediaId) return null;
  try {
    const url = new URL(media.path);
    if (url.protocol !== 'https:') return null;
  } catch {
    return null;
  }
  return {
    mediaId: media.mediaId,
    protocol: media.protocol || 'HLS',
    url: media.path,
    tracks: (media.encodingTrack || []).map(mapEncodingTrack),
  };
}

function preferredMedia(media) {
  return (
    media.find((item) => item.mediaId.toUpperCase() === 'LLHLS') ||
    media.find((item) => item.mediaId.toUpperCase() === 'HLS') ||
    media.find((item) => item.url.toLowerCase().includes('.m3u8')) ||
    null
  );
}

export function mapLiveDetail(detail, channelId) {
  if (!detail) return null;
  const media = (detail.livePlayback?.media || []).map(mapMedia).filter(Boolean);
  const preferred = preferredMedia(media);
  return {
    channel: mapChannel(detail.channel, channelId),
    status: detail.status || 'CLOSE',
    isLive: detail.status === 'OPEN' && preferred !== null,
    liveTitle: detail.liveTitle || '',
    liveImageUrl: detail.liveImageUrl || null,
    concurrentUserCount: detail.concurrentUserCount || 0,
    accumulateCount: detail.accumulateCount || 0,
    liveCategoryValue: detail.liveCategoryValue || null,
    adult: Boolean(detail.adult),
    chatChannelId: detail.chatChannelId || null,
    chatActive: detail.chatActive !== false,
    chatAvailableGroup: detail.chatAvailableGroup || 'ALL',
    chatAvailableCondition: detail.chatAvailableCondition || 'NONE',
    minFollowerMinute: detail.minFollowerMinute || 0,
    preferredMediaId: preferred?.mediaId || null,
    media,
  };
}

function createClient(credentials) {
  return new ChzzkClient(credentials ? { ...credentials } : {});
}

async function waitForConnection(chat, timeoutMs) {
  let timer;
  let settled = false;
  try {
    await new Promise((resolve, reject) => {
      const finish = (error) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        if (error) reject(error);
        else resolve();
      };
      timer = setTimeout(() => {
        finish(new AppError(504, 'CHAT_CONNECT_TIMEOUT', 'CHZZK chat did not connect in time.'));
      }, timeoutMs);
      chat.on('connect', () => finish());
      chat.on('disconnect', () => {
        finish(new AppError(502, 'CHAT_DISCONNECTED', 'CHZZK chat disconnected while connecting.'));
      });
      Promise.resolve(chat.connect()).catch((error) => {
        finish(asUpstreamError(error, 'CHAT_CONNECT_FAILED', 'Could not connect to CHZZK chat.'));
      });
    });
  } finally {
    clearTimeout(timer);
  }
}

export class ChzzkService {
  constructor({ chatConnectTimeoutMs = 12_000 } = {}) {
    this.chatConnectTimeoutMs = chatConnectTimeoutMs;
  }

  async searchChannels(keyword, { credentials } = {}) {
    try {
      const result = await createClient(credentials).search.channels(keyword, {
        size: 20,
        offset: 0,
      });
      return {
        size: result?.size || 0,
        nextOffset: result?.nextOffset || 0,
        channels: (result?.channels || []).map((channel) => mapChannel(channel)).filter(Boolean),
      };
    } catch (error) {
      throw asUpstreamError(error, 'SEARCH_FAILED', 'Could not search CHZZK channels.');
    }
  }

  async getLiveDetail(channelId, { credentials } = {}) {
    try {
      const detail = await createClient(credentials).live.detail(channelId);
      return mapLiveDetail(detail, channelId);
    } catch (error) {
      throw asUpstreamError(error, 'LIVE_DETAIL_FAILED', 'Could not load CHZZK live details.');
    }
  }

  async validateCredentials(credentials) {
    let user;
    try {
      user = await createClient(credentials).user();
    } catch (error) {
      throw asUpstreamError(
        error,
        'NAVER_VALIDATION_FAILED',
        'Could not validate the Naver session.',
      );
    }
    if (!user?.userIdHash || user.loggedIn === false) {
      throw new AppError(
        401,
        'NAVER_AUTH_INVALID',
        'The Naver session is invalid or expired. Sign in again.',
      );
    }
    return user;
  }

  async sendChat({ channelId, message, credentials }) {
    const client = createClient(credentials);
    const chat = client.chat({ channelId, pollInterval: 0 });
    let abandonConnection = false;
    // The library cannot abort an in-progress connect. If our timeout wins,
    // close the socket later if it eventually reaches the connected state.
    chat.on('connect', () => {
      if (abandonConnection && chat.connected) chat.disconnect().catch(() => {});
    });
    try {
      await waitForConnection(chat, this.chatConnectTimeoutMs);
      chat.sendChat(message);
      return { accepted: true };
    } catch (error) {
      abandonConnection = true;
      if (/not logged in|unauthorized|\b401\b/i.test(error.message || '')) {
        throw new AppError(401, 'SESSION_EXPIRED', 'The Naver session expired. Sign in again.');
      }
      throw asUpstreamError(error, 'CHAT_SEND_FAILED', 'Could not send the chat message.');
    } finally {
      if (chat.connected) {
        await chat.disconnect().catch(() => {});
      }
    }
  }
}
