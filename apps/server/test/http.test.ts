import { pino } from 'pino';
import request from 'supertest';
import { describe, expect, it } from 'vitest';

import { createApp } from '../src/interfaces/http/app.js';
import { createM0Rawly } from '../src/interfaces/rawly/bootstrap.js';
import { testConfig } from './helpers/config.js';

function app() {
  return createApp({
    rawly: createM0Rawly(),
    config: testConfig(),
    logger: pino({ level: 'silent' }),
  });
}

describe('health', () => {
  it('reports liveness without exposing internals', async () => {
    const response = await request(app()).get('/health');

    expect(response.status).toBe(200);
    expect(response.body).toMatchObject({
      status: 'ok',
      service: 'sayin-server',
      version: '0.1.0',
    });
    expect(response.body).not.toHaveProperty('databaseUrl');
  });
});

describe('raw_lib HTTP adapter', () => {
  it('executes a Rawly query through the Fetch adapter', async () => {
    const response = await request(app())
      .post('/api/rawly')
      .set('content-type', 'application/json')
      .send({
        intents: [{ kind: 'read', target: 'System:ping' }],
      });

    expect(response.status).toBe(200);
    expect(response.body.results['System:ping']).toMatchObject({
      ok: true,
      data: { ok: true, service: 'sayin-server' },
    });
  });

  it('rejects malformed Rawly bodies without leaking details', async () => {
    const response = await request(app())
      .post('/api/rawly')
      .set('content-type', 'application/json')
      .send({ intents: 'not-an-array' });

    expect(response.status).toBe(400);
    expect(response.body.error.code).toBe('VALIDATION_FAILED');
  });

  it('streams SSE events through the Fetch adapter', async () => {
    const server = app().listen(0);
    try {
      const address = server.address();
      if (!address || typeof address === 'string') throw new Error('no port');
      const intents = encodeURIComponent(
        JSON.stringify([{ kind: 'stream', target: 'System:ticks' }]),
      );
      const response = await fetch(
        `http://127.0.0.1:${address.port}/api/rawly/stream?intents=${intents}`,
      );
      expect(response.status).toBe(200);
      expect(response.headers.get('content-type')).toContain('text/event-stream');
      const text = await response.text();

      expect(text).toContain('event: subscribed');
      expect(text).toContain('"tick":0');
      expect(text).toContain('"tick":2');
      expect(text).toContain('"type":"complete"');
    } finally {
      await new Promise<void>((resolve) => server.close(() => resolve()));
    }
  });
});
