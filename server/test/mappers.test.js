import test from 'node:test';
import assert from 'node:assert/strict';
import { ChatDeduper, mapChatEvent } from '../src/chat-mapper.js';
import { mapLiveDetail } from '../src/chzzk-service.js';

test('live mapping selects LL-HLS by media ID and never by array position', () => {
  const detail = mapLiveDetail(
    {
      status: 'OPEN',
      liveTitle: 'Live title',
      channel: { channelId: 'channel-id', channelName: 'Streamer' },
      livePlayback: {
        media: [
          { mediaId: 'HLS', protocol: 'HLS', path: 'https://cdn.example.com/hls.m3u8' },
          {
            mediaId: 'LLHLS',
            protocol: 'HLS',
            path: 'https://cdn.example.com/llhls.m3u8',
            encodingTrack: [
              {
                encodingTrackId: '1080p',
                videoWidth: 1920,
                videoHeight: 1080,
                videoFrameRate: '60',
              },
            ],
          },
        ],
      },
    },
    'channel-id',
  );
  assert.equal(detail.isLive, true);
  assert.equal(detail.preferredMediaId, 'LLHLS');
  assert.equal(detail.media[1].tracks[0].height, 1080);
});

test('offline details and non-HTTPS media cannot produce a playable live state', () => {
  const detail = mapLiveDetail(
    {
      status: 'OPEN',
      channel: { channelId: 'channel-id' },
      livePlayback: { media: [{ mediaId: 'HLS', path: 'http://unsafe.example.com/live.m3u8' }] },
    },
    'channel-id',
  );
  assert.equal(detail.isLive, false);
  assert.equal(detail.media.length, 0);
});

test('chat mapping whitelists fields and drops extraToken', () => {
  const message = mapChatEvent('chat', {
    time: 1234,
    message: 'Hello',
    hidden: false,
    profile: { userIdHash: 'hash', nickname: 'Viewer', verifiedMark: false },
    extras: { extraToken: 'must-not-leak', streamingChannelId: 'chat-id' },
  });
  assert.equal(message.nickname, 'Viewer');
  assert.equal(message.message, 'Hello');
  assert.equal(JSON.stringify(message).includes('must-not-leak'), false);
  assert.equal('extras' in message, false);
});

test('chat deduper is bounded and rejects repeated recent events', () => {
  const deduper = new ChatDeduper({ maxEntries: 2 });
  assert.equal(deduper.accept('one'), true);
  assert.equal(deduper.accept('one'), false);
  deduper.accept('two');
  deduper.accept('three');
  assert.equal(deduper.entries.size, 2);
  assert.equal(deduper.accept('two'), true);
});
