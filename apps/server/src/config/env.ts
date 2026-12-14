export type AppConfig = {
  nodeEnv: 'development' | 'test' | 'production';
  port: number;
  logLevel: string;
  databaseUrl: string;
  redisUrl: string;
  authSecret: string;
  corsOrigins: string[];
  relayTtlSeconds: number;
  mediaDir: string;
  presencePollMs: number;
};

function required(env: NodeJS.ProcessEnv, name: string): string {
  const value = env[name]?.trim();
  if (!value) throw new Error(`Missing required environment variable ${name}`);
  return value;
}

function integer(env: NodeJS.ProcessEnv, name: string, fallback: number): number {
  const raw = env[name]?.trim();
  if (!raw) return fallback;
  const value = Number(raw);
  if (!Number.isInteger(value) || value < 0) {
    throw new Error(`${name} must be a non-negative integer`);
  }
  return value;
}

export function loadConfig(env: NodeJS.ProcessEnv = process.env): AppConfig {
  const nodeEnv = (env.NODE_ENV?.trim() || 'development') as AppConfig['nodeEnv'];
  if (!['development', 'test', 'production'].includes(nodeEnv)) {
    throw new Error('NODE_ENV must be development, test, or production');
  }

  const origins = (env.CORS_ORIGINS ?? '')
    .split(',')
    .map((origin) => origin.trim())
    .filter(Boolean);

  const databaseUrl =
    env.DATABASE_URL?.trim() ||
    (nodeEnv === 'production'
      ? required(env, 'DATABASE_URL')
      : 'postgres://sayin:sayin@127.0.0.1:5432/sayin');
  const redisUrl =
    env.REDIS_URL?.trim() ||
    (nodeEnv === 'production' ? required(env, 'REDIS_URL') : 'redis://127.0.0.1:6379');

  const authSecret =
    env.AUTH_SECRET?.trim() ||
    (nodeEnv === 'production'
      ? required(env, 'AUTH_SECRET')
      : 'sayin-development-auth-secret-change-me');
  if (nodeEnv === 'production' && authSecret.length < 32) {
    throw new Error('AUTH_SECRET must be at least 32 characters in production');
  }

  return {
    nodeEnv,
    port: integer(env, 'PORT', 3000),
    logLevel: env.LOG_LEVEL?.trim() || 'info',
    databaseUrl,
    redisUrl,
    authSecret,
    corsOrigins: origins,
    relayTtlSeconds: integer(env, 'RELAY_TTL_SECONDS', 7 * 24 * 60 * 60),
    mediaDir: env.MEDIA_DIR?.trim() || 'data/media',
    presencePollMs: Math.max(1000, integer(env, 'PRESENCE_POLL_MS', 15000)),
  };
}
