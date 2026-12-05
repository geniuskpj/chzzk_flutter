export class AppError extends Error {
  constructor(status, code, message, options = {}) {
    super(message, options);
    this.name = 'AppError';
    this.status = status;
    this.code = code;
  }
}

export function asyncRoute(handler) {
  return (req, res, next) => {
    Promise.resolve(handler(req, res, next)).catch(next);
  };
}

export function notFound(req, res) {
  res.status(404).json({
    error: { code: 'NOT_FOUND', message: 'The requested endpoint does not exist.' },
  });
}

export function errorHandler(error, req, res, next) {
  if (res.headersSent) {
    next(error);
    return;
  }

  const isJsonSyntaxError = error instanceof SyntaxError && error.status === 400;
  const status = isJsonSyntaxError ? 400 : error.status || 500;
  const code = isJsonSyntaxError
    ? 'INVALID_JSON'
    : error.code || 'INTERNAL_ERROR';
  const message = isJsonSyntaxError
    ? 'The request body must be valid JSON.'
    : error instanceof AppError
      ? error.message
      : 'An unexpected server error occurred.';

  // Never log request bodies, Authorization headers, upstream responses, or errors
  // whose messages could contain credentials.
  console.error('[request failed]', {
    method: req.method,
    path: req.path,
    status,
    code,
    errorName: error.name,
  });

  res.status(status).json({ error: { code, message } });
}

export function asUpstreamError(error, fallbackCode, fallbackMessage) {
  if (error instanceof AppError) return error;
  return new AppError(502, fallbackCode, fallbackMessage, { cause: error });
}
