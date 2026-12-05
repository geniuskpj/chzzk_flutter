import { createHash } from 'node:crypto';

function eventId(kind, event, profile) {
  return createHash('sha256')
    .update(
      JSON.stringify([
        kind,
        event.time || 0,
        profile?.userIdHash || '',
        event.message || '',
        event.extras?.payAmount || 0,
        event.extras?.description || '',
      ]),
    )
    .digest('base64url')
    .slice(0, 24);
}

function baseEvent(kind, event) {
  const profile = event.profile;
  return {
    id: eventId(kind, event, profile),
    kind,
    nickname: profile?.nickname || (kind === 'donation' ? 'Anonymous' : 'CHZZK'),
    profileImageUrl: profile?.profileImageUrl || null,
    userRoleCode: profile?.userRoleCode || null,
    verifiedMark: Boolean(profile?.verifiedMark),
    message: event.hidden ? '[Hidden message]' : event.message || '',
    hidden: Boolean(event.hidden),
    time: event.time || Date.now(),
    isRecent: Boolean(event.isRecent),
    memberCount: event.memberCount || null,
  };
}

// Only explicitly whitelisted fields cross the backend boundary. In particular,
// raw extras are never forwarded because chat extras can contain extraToken.
export function mapChatEvent(kind, event) {
  if (!['chat', 'donation', 'subscription', 'systemMessage', 'notice'].includes(kind)) {
    return null;
  }
  const mapped = baseEvent(kind, event);
  if (kind === 'donation') {
    mapped.payAmount = event.extras?.payAmount || 0;
    mapped.donationType = event.extras?.donationType || null;
  }
  if (kind === 'subscription') {
    mapped.month = event.extras?.month || 0;
    mapped.tierName = event.extras?.tierName || null;
  }
  if (kind === 'systemMessage') {
    mapped.message = event.extras?.description || event.message || 'System message';
  }
  return mapped;
}

export class ChatDeduper {
  constructor({ maxEntries = 500 } = {}) {
    this.maxEntries = maxEntries;
    this.entries = new Map();
  }

  accept(id) {
    if (!id || this.entries.has(id)) return false;
    this.entries.set(id, true);
    if (this.entries.size > this.maxEntries) {
      const oldest = this.entries.keys().next().value;
      this.entries.delete(oldest);
    }
    return true;
  }

  clear() {
    this.entries.clear();
  }
}
