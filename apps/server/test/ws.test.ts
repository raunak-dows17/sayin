import { createServer } from 'node:http';
import { pino } from 'pino';
import { createRawlyWebSocketClient, createRawlyWebSocketServer } from 'raw_lib/rawly/ws';
import { afterEach, describe, expect, it } from 'vitest';

import { createApp } from '../src/interfaces/http/app.js';
import { createM0Rawly } from '../src/interfaces/rawly/bootstrap.js';
import { testConfig } from './helpers/config.js';

describe('raw_lib WebSocket subpath', () => {
  let close: (() => Promise<void>) | undefined;

  afterEach(async () => {
    await close?.();
    close = undefined;
  });

  it('serves a query over the built ws export', async () => {
    const rawly = createM0Rawly();
    const app = createApp({
      rawly,
      config: testConfig(),
      logger: pino({ level: 'silent' }),
    });
    const server = createServer(app);
    const websocket = await createRawlyWebSocketServer({
      rawly,
      server,
      path: '/rawly/ws',
    });
    await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
    close = async () => {
      await websocket.close();
      await new Promise<void>((resolve) => server.close(() => resolve()));
    };

    const address = server.address();
    if (!address || typeof address === 'string') throw new Error('no port');
    const client = await createRawlyWebSocketClient({
      url: `ws://127.0.0.1:${address.port}/rawly/ws`,
    });
    try {
      const snapshot = await client.query([{ kind: 'read', target: 'System:ping' }]);
      expect(snapshot.results['System:ping']).toMatchObject({
        ok: true,
        data: { ok: true, service: 'sayin-server' },
      });
    } finally {
      await client.close();
    }
  });
});
