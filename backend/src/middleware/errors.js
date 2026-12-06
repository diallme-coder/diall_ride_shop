import { HttpError } from '../lib/errors.js';

export function notFoundHandler(_req, res) {
  res.status(404).json({ error: { message: 'Route not found' } });
}

// eslint-disable-next-line no-unused-vars
export function errorHandler(err, req, res, _next) {
  let status = err.status ?? err.statusCode ?? 500;
  let message = err.message;
  let details = err.details;

  if (err.type === 'entity.parse.failed') {
    status = 400;
    message = 'Request body is not valid JSON';
  } else if (err.code === '23505') {
    status = 409;
    message = 'That already exists';
    details = { constraint: err.constraint };
  } else if (err.code === '23503') {
    status = 400;
    message = 'A referenced record does not exist';
  } else if (err.code === '23514' || err.code === '22P02') {
    status = 400;
    message = 'A value is invalid or out of range';
    details = { constraint: err.constraint };
  }

  if (status >= 500 && !(err instanceof HttpError)) {
    req.log?.error({ err }, 'unhandled error');
    message = 'Something went wrong. Please try again.';
    details = undefined;
  }
  res.status(status).json({ error: { message, ...(details ? { details } : {}) } });
}
