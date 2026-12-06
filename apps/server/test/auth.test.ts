import { pino } from 'pino';
import request from 'supertest';
import { describe, expect, it } from 'vitest';

import { createApp } from '../src/interfaces/http/app.js';
import { testConfig } from './helpers/config.js';
import { memoryRuntime } from './helpers/runtime.js';

const PASSWORD = 'correct horse battery';
const KEY = Buffer.alloc(32, 7).toString('base64');

const backup = {
  v: 1,
  kdf: 'argon2id',
  salt: 'c2FsdA==',
  memoryKiB: 65536,
  iterations: 3,
  parallelism: 4,
  nonce: 'bm9uY2U=',
  ciphertext: 'Y2lwaGVy',
  mac: 'bWFj',
  updatedAt: '2026-12-06T00:00:00.000Z',
};

const device = {
  deviceId: 'device-ada-0001',
  platform: 'ios',
  name: 'Ada iPhone',
  signingPublicKey: KEY,
  agreementPublicKey: KEY,
  keyFingerprint: KEY,
  keyBackup: backup,
};

function runtime() {
  const { database, auth, rawly } = memoryRuntime();
  const app = createApp({
    rawly,
    auth,
    database,
    config: testConfig(),
    logger: pino({ level: 'silent' }),
  });
  return { app, database, auth };
}

describe('auth routes', () => {
  it('registers, stores identity, and exposes /me', async () => {
    const { app } = runtime();
    const registered = await request(app)
      .post('/api/auth/register')
      .set('x-device-id', device.deviceId)
      .send({
        email: 'ada@example.com',
        username: 'ada',
        password: PASSWORD,
        displayName: 'Ada',
        device,
        keyBackup: backup,
      });

    expect(registered.status).toBe(201);
    expect(registered.body.accessToken).toEqual(expect.any(String));
    expect(registered.body.user).toMatchObject({
      email: 'ada@example.com',
      username: 'ada',
    });
    expect(registered.body.user).not.toHaveProperty('passwordHash');

    const me = await request(app)
      .get('/api/auth/me')
      .set('x-device-id', device.deviceId)
      .set('authorization', `Bearer ${registered.body.accessToken}`);
    expect(me.status).toBe(200);
    expect(me.body.user.email).toBe('ada@example.com');

    const rawly = await request(app)
      .post('/api/rawly')
      .set('x-device-id', device.deviceId)
      .set('authorization', `Bearer ${registered.body.accessToken}`)
      .send({ intents: [{ kind: 'read', target: 'User:me' }] });
    expect(rawly.status).toBe(200);
    expect(rawly.body.results['User:me']).toMatchObject({
      ok: true,
      data: {
        hasKeyBackup: true,
        devices: [{ deviceId: device.deviceId }],
      },
    });

    const key = await request(app)
      .post('/api/rawly')
      .set('x-device-id', device.deviceId)
      .set('authorization', `Bearer ${registered.body.accessToken}`)
      .send({ intents: [{ kind: 'read', target: 'KeyBackup:get' }] });
    expect(key.body.results['KeyBackup:get']).toMatchObject({
      ok: true,
      data: { backup: { ciphertext: backup.ciphertext } },
    });
  });

  it('logs in with email or username', async () => {
    const { app } = runtime();
    await request(app).post('/api/auth/register').send({
      email: 'ada@example.com',
      username: 'ada',
      password: PASSWORD,
      device,
      keyBackup: backup,
    });

    for (const identifier of ['ada@example.com', 'ada']) {
      const login = await request(app)
        .post('/api/auth/login')
        .send({ identifier, password: PASSWORD });
      expect(login.status).toBe(200);
      expect(login.body.accessToken).toEqual(expect.any(String));
    }

    const invalid = await request(app)
      .post('/api/auth/login')
      .send({ identifier: 'ada', password: 'wrong-password' });
    expect(invalid.status).toBe(401);
  });

  it('rejects duplicate identities and missing passwords', async () => {
    const { app } = runtime();
    const body = {
      email: 'ada@example.com',
      username: 'ada',
      password: PASSWORD,
      device,
      keyBackup: backup,
    };
    expect((await request(app).post('/api/auth/register').send(body)).status).toBe(201);
    expect((await request(app).post('/api/auth/register').send(body)).status).toBe(409);

    const missing = await request(app).post('/api/auth/register').send({
      email: 'grace@example.com',
      username: 'grace',
      password: 'short',
    });
    expect(missing.status).toBe(400);
  });

  it('refreshes and revokes sessions', async () => {
    const { app } = runtime();
    const registered = await request(app).post('/api/auth/register').send({
      email: 'ada@example.com',
      username: 'ada',
      password: PASSWORD,
      device,
      keyBackup: backup,
    });

    const refreshed = await request(app)
      .post('/api/auth/refresh')
      .send({ refreshToken: registered.body.refreshToken });
    expect(refreshed.status).toBe(200);
    expect(refreshed.body.refreshToken).not.toBe(registered.body.refreshToken);

    const logout = await request(app)
      .post('/api/auth/logout')
      .send({ refreshToken: refreshed.body.refreshToken });
    expect(logout.status).toBe(200);
    expect(logout.body.revoked).toBe(true);

    const reuse = await request(app)
      .post('/api/auth/refresh')
      .send({ refreshToken: refreshed.body.refreshToken });
    expect(reuse.status).toBe(401);
  });

  it('reports readiness without leaking connection details', async () => {
    const { app } = runtime();
    const ready = await request(app).get('/ready');
    expect(ready.status).toBe(200);
    expect(ready.body.checks).toEqual({
      database: 'ok',
      redis: 'skipped',
    });
  });
});
