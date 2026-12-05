const env = process.env;
const isProd = env.NODE_ENV === 'production';

function required(name, devFallback) {
  const value = env[name] || (isProd ? undefined : devFallback);
  if (!value) throw new Error(`Missing required environment variable ${name}`);
  return value;
}

export const config = Object.freeze({
  env: env.NODE_ENV ?? 'development',
  isProd,
  port: Number(env.PORT ?? 4000),
  databaseUrl: required('DATABASE_URL', 'postgres://postgres:postgres@localhost:5432/swiftride'),
  databaseSsl: env.DATABASE_SSL === 'true',
  jwtSecret: required('JWT_SECRET', 'dev-only-secret-change-me'),
  accessTokenTtl: env.ACCESS_TOKEN_TTL ?? '15m',
  refreshTokenTtlDays: Number(env.REFRESH_TOKEN_TTL_DAYS ?? 30),
  corsOrigins: (env.CORS_ORIGINS ?? '*').split(',').map((s) => s.trim()).filter(Boolean),
  googleMapsKey: env.GOOGLE_MAPS_API_KEY || null,
  redisUrl: env.REDIS_URL || null,
  logLevel: env.LOG_LEVEL ?? (isProd ? 'info' : 'debug'),
});
