import { createServer } from 'node:http';
import { pino } from 'pino';
import { createRawlyWebSocketServer } from 'raw_lib/rawly/ws';

import { loadConfig } from './config/env.js';
import { createApp } from './interfaces/http/app.js';
import { createM0Rawly } from './interfaces/rawly/bootstrap.js';

const config = loadConfig();
const logger = pino({ level: config.logLevel });

const rawly = createM0Rawly();
const app = createApp({ rawly, config, logger });
const server = createServer(app);
const websocket = await createRawlyWebSocketServer({
  rawly,
  server,
  path: '/rawly/ws',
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
  process.exit(0);
}

process.on('SIGINT', () => void shutdown('SIGINT'));
process.on('SIGTERM', () => void shutdown('SIGTERM'));
