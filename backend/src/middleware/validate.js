import { badRequest } from '../lib/errors.js';

/** Validate req[source] against a zod schema; parsed data lands on req.valid[source]. */
export const validate = (schema, source = 'body') => (req, _res, next) => {
  const result = schema.safeParse(req[source] ?? {});
  if (!result.success) return next(badRequest('Some fields are missing or invalid', result.error.flatten()));
  req.valid = { ...(req.valid ?? {}), [source]: result.data };
  next();
};
