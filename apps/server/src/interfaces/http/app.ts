import cors from 'cors';
import express, { type Express } from 'express';
import rateLimit from 'express-rate-limit';
import helmet from 'helmet';
import type { Logger } from 'pino';
import { pinoHttp } from 'pino-http';
import type { Rawly } from 'raw_lib/rawly';
import { rawlyHandler } from 'raw_lib/rawly';
import { createRawlySseHandler } from 'raw_lib/rawly/sse';

import type { AppConfig } from '../../config/env.js';
import { mountFetchHandler } from './fetch-adapter.js';

export type CreateAppOptions = {
  rawly: Rawly;
  config: AppConfig;
  logger: Logger;
};

export function createApp({ rawly, config, logger }: CreateAppOptions): Express {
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

  // Mount the Web-standard raw_lib handlers before any JSON body parser so the
  // adapter can stream the original request body.
  mountFetchHandler(app, '/api/rawly', rawlyHandler({ rawly, maxBodyBytes: 1024 * 1024 }));
  mountFetchHandler(app, '/api/rawly/stream', createRawlySseHandler({ rawly }));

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
