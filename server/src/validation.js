import { AppError } from './errors.js';

export function validateChannelId(value) {
  if (typeof value !== 'string' || !/^[A-Za-z0-9_-]{4,64}$/.test(value)) {
    throw new AppError(400, 'INVALID_CHANNEL_ID', 'A valid channel ID is required.');
  }
  return value;
}

export function validateKeyword(value) {
  if (typeof value !== 'string') {
    throw new AppError(400, 'INVALID_KEYWORD', 'A search keyword is required.');
  }
  const keyword = value.trim();
  if (keyword.length < 1 || keyword.length > 100) {
    throw new AppError(400, 'INVALID_KEYWORD', 'The keyword must contain 1 to 100 characters.');
  }
  return keyword;
}

export function validateChatMessage(value) {
  if (typeof value !== 'string') {
    throw new AppError(400, 'INVALID_MESSAGE', 'A chat message is required.');
  }
  const message = value.trim();
  const length = Array.from(message).length;
  if (length < 1 || length > 100 || /[\u0000\r\n]/.test(message)) {
    throw new AppError(
      400,
      'INVALID_MESSAGE',
      'The message must contain 1 to 100 characters on a single line.',
    );
  }
  return message;
}

function validateCookie(name, value) {
  if (
    typeof value !== 'string' ||
    value.length < 1 ||
    value.length > 4096 ||
    /[\u0000-\u0020\u007f;]/.test(value)
  ) {
    throw new AppError(400, 'INVALID_NAVER_CREDENTIALS', `${name} is missing or invalid.`);
  }
  return value;
}

export function validateNaverCredentials(body) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    throw new AppError(400, 'INVALID_NAVER_CREDENTIALS', 'Naver credentials are required.');
  }
  return {
    nidAuth: validateCookie('NID_AUT', body.nidAuth),
    nidSession: validateCookie('NID_SES', body.nidSession),
  };
}

export function bearerToken(header) {
  if (header === undefined) return null;
  if (typeof header !== 'string') return null;
  const match = /^Bearer ([A-Za-z0-9_-]{40,128})$/.exec(header);
  return match?.[1] || null;
}
