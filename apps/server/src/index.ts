import { createServer } from 'node:http';
import { SAYIN_CHANNELS } from '@sayin/contracts';
import { pino } from 'pino';
import { RawlyNotificationHub } from 'raw_lib/rawly';
import { createRawlyWebSocketServer } from 'raw_lib/rawly/ws';

import { loadConfig } from './config/env.js';
import { createSayinAuth } from './infrastructure/auth.js';
import { createDatabase } from './infrastructure/db.js';
import { FileMediaStorage } from './infrastructure/media-storage.js';
import { RedisPresenceService } from './infrastructure/presence.js';
import { createRedis, RedisRelayQueue } from './infrastructure/redis.js';
import { RedisTypingService } from './infrastructure/typing.js';
import { createApp } from './interfaces/http/app.js';
import { createSayinRawly } from './interfaces/rawly/bootstrap.js';

const config = loadConfig();
const logger = pino({ level: config.logLevel });

const database = await createDatabase(config.databaseUrl);
const redis = createRedis(config.redisUrl);
await redis.connect();
await redis.ping();
const auth = createSayinAuth(database, config.authSecret);
const mediaStorage = new FileMediaStorage(config.mediaDir);
const notifications = new RawlyNotificationHub({
  authorize: (channel, context) =>
    !context || (context.user != null && channel === SAYIN_CHANNELS.user(context.user.id)),
});
const rawly = createSayinRawly({
  database,
  auth,
  presence: new RedisPresenceService(redis),
  presencePollMs: config.presencePollMs,
  relay: new RedisRelayQueue(redis),
  typing: new RedisTypingService(redis),
  notifications,
});
const app = createApp({
  rawly,
  auth,
  database,
  redis,
  config,
  logger,
  notifications,
  mediaStorage,
});
const server = createServer(app);
const websocket = await createRawlyWebSocketServer({
  rawly,
  server,
  path: '/rawly/ws',
  notifications,
  ...(config.corsOrigins.length > 0 ? { origins: config.corsOrigins } : {}),
});

await new Promise<void>((resolve, reject) => {
  server.once('error', reject);
  server.listen(config.port, () => resolve());
});

logger.info({ port: config.port, env: config.nodeEnv }, 'sayin-server listening');

let shuttingDown = false;
async function shutdown(signal: string): Promise<void> {
  if (shuttingDown) return;
  shuttingDown = true;
  logger.info({ signal }, 'shutting down');
  await websocket.close();
  await new Promise<void>((resolve) => server.close(() => resolve()));
  await redis.quit();
  await database.close();
  process.exit(0);
}

process.on('SIGINT', () => void shutdown('SIGINT'));
process.on('SIGTERM', () => void shutdown('SIGTERM'));
