import cors from 'cors';
import express, { type Express } from 'express';
import rateLimit from 'express-rate-limit';
import helmet from 'helmet';
import type { Redis } from 'ioredis';
import type { Logger } from 'pino';
import { pinoHttp } from 'pino-http';
import type { Auth } from 'raw_lib/auth';
import type { Rawly, RawlyNotificationHub } from 'raw_lib/rawly';
import { rawlyHandler } from 'raw_lib/rawly';
import { createRawlySseHandler } from 'raw_lib/rawly/sse';
import type { AppConfig } from '../../config/env.js';
import type { Database } from '../../infrastructure/db.js';
import type { MediaStorage } from '../../infrastructure/media-storage.js';
import { createAuthRouter } from './auth.routes.js';
import { mountFetchHandler } from './fetch-adapter.js';
import { createMediaRouter } from './media.routes.js';

export type CreateAppOptions = {
  rawly: Rawly;
  config: AppConfig;
  logger: Logger;
  auth?: Auth;
  database?: Database;
  redis?: Redis;
  notifications?: RawlyNotificationHub;
  mediaStorage?: MediaStorage;
};

export function createApp({
  rawly,
  config,
  logger,
  auth,
  database,
  redis,
  notifications,
  mediaStorage,
}: CreateAppOptions): Express {
  const app = express();

  app.disable('x-powered-by');
  app.set('trust proxy', false);
  app.use(
    pinoHttp({
      logger,
      redact: {
        paths: ['req.headers.authorization', 'req.headers.cookie', 'res.headers["set-cookie"]'],
        censor: '[redacted]',
      },
    }),
  );
  app.use(
    helmet({
      contentSecurityPolicy: false,
      crossOriginResourcePolicy: { policy: 'same-site' },
    }),
  );
  if (config.corsOrigins.length > 0) {
    app.use(
      cors({
        origin: config.corsOrigins,
        credentials: true,
        maxAge: 600,
      }),
    );
  }
  if (config.nodeEnv !== 'test') {
    app.use(
      rateLimit({
        windowMs: 60_000,
        limit: 300,
        standardHeaders: 'draft-7',
        legacyHeaders: false,
      }),
    );
  }

  app.get('/health', (_req, res) => {
    res.status(200).json({
      status: 'ok',
      service: 'sayin-server',
      version: '0.1.0',
      uptimeSeconds: Math.round(process.uptime()),
    });
  });

  app.get('/ready', async (_req, res) => {
    const checks: Record<string, string> = {};
    try {
      if (database) {
        await database.ping();
        checks.database = 'ok';
      } else {
        checks.database = 'skipped';
      }
    } catch {
      checks.database = 'failed';
    }
    try {
      if (redis) {
        await redis.ping();
        checks.redis = 'ok';
      } else {
        checks.redis = 'skipped';
      }
    } catch {
      checks.redis = 'failed';
    }
    const ok = Object.values(checks).every((value) => value !== 'failed');
    res.status(ok ? 200 : 503).json({ status: ok ? 'ok' : 'degraded', checks });
  });

  if (auth && database) {
    app.use('/api/auth', express.json({ limit: '64kb' }), createAuthRouter({ auth, database }));
  }
  if (auth && database && mediaStorage) {
    app.use('/api/media', createMediaRouter({ auth, database, storage: mediaStorage }));
  }

  // Mount the Web-standard raw_lib handlers before any JSON body parser so the
  // adapter can stream the original request body.
  mountFetchHandler(app, '/api/rawly', rawlyHandler({ rawly, maxBodyBytes: 1024 * 1024 }));
  mountFetchHandler(
    app,
    '/api/rawly/stream',
    createRawlySseHandler({
      rawly,
      ...(notifications ? { notifications } : {}),
    }),
  );

  app.use((_req, res) => {
    res.status(404).json({
      error: { code: 'NOT_FOUND', message: 'Route not found' },
    });
  });

  app.use(
    (error: unknown, req: express.Request, res: express.Response, _next: express.NextFunction) => {
      req.log?.error({ err: error }, 'Unhandled request error');
      if (res.headersSent) {
        res.destroy();
        return;
      }
      res.status(500).json({
        error: { code: 'INTERNAL_ERROR', message: 'Internal error' },
      });
    },
  );

  return app;
}
