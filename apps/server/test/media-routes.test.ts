import { pino } from 'pino';
import request from 'supertest';
import { describe, expect, it } from 'vitest';

import { acceptContact, requestContact } from '../src/application/contacts.js';
import type { MediaRecord } from '../src/domain/media.js';
import { MemoryMediaStorage } from '../src/infrastructure/media-storage.js';
import { createApp } from '../src/interfaces/http/app.js';
import { testConfig } from './helpers/config.js';
import { memoryRuntime } from './helpers/runtime.js';

const PASSWORD = 'correct horse battery';
async function setup() {
  const { database, auth, rawly } = memoryRuntime();
  const storage = new MemoryMediaStorage();
  const app = createApp({
    rawly,
    auth,
    database,
    config: testConfig(),
    logger: pino({ level: 'silent' }),
    mediaStorage: storage,
  });
  const alice = await auth.register({
    email: 'route-alice@example.com',
    username: 'routealice',
    password: PASSWORD,
    device: { deviceId: 'route-alice-device' },
  });
  const bob = await auth.register({
    email: 'route-bob@example.com',
    username: 'routebob',
    password: PASSWORD,
    device: { deviceId: 'route-bob-device' },
  });
  if (!alice.ok || !bob.ok) throw new Error('registration failed');
  await requestContact(database, alice.data.user.id, { username: 'routebob' });
  await acceptContact(database, bob.data.user.id, alice.data.user.id);
  return { app, database, storage, alice: alice.data, bob: bob.data };
}

describe('media routes', () => {
  it('uploads encrypted chat media and serves it to the recipient', async () => {
    const { app, alice, bob } = await setup();
    const uploaded = await request(app)
      .post('/api/media')
      .set('authorization', `Bearer ${alice.accessToken}`)
      .set('x-device-id', 'route-alice-device')
      .field('kind', 'chat')
      .field('mimeType', 'image/jpeg')
      .field('recipientUserId', bob.user.id)
      .attach('file', Buffer.from('ciphertext'), {
        filename: 'media.bin',
        contentType: 'application/octet-stream',
      });
    expect(uploaded.status).toBe(201);
    expect(uploaded.body).toMatchObject({
      kind: 'chat',
      mimeType: 'image/jpeg',
      size: 10,
    });

    const downloaded = await request(app)
      .get(`/api/media/${uploaded.body.id}`)
      .set('authorization', `Bearer ${bob.accessToken}`)
      .set('x-device-id', 'route-bob-device');
    expect(downloaded.status).toBe(200);
    expect(downloaded.headers['content-type']).toBe('application/octet-stream');
    expect(downloaded.headers['x-content-type-options']).toBe('nosniff');
    expect(downloaded.headers['content-security-policy']).toContain("default-src 'none'");
    expect(downloaded.headers['content-disposition']).toBe('attachment');
    expect(downloaded.body.toString()).toBe('ciphertext');
  });

  it('requires auth and rejects chat media to a stranger', async () => {
    const { app, alice } = await setup();
    const anonymous = await request(app)
      .post('/api/media')
      .field('kind', 'avatar')
      .field('mimeType', 'image/png')
      .attach('file', Buffer.from('avatar'), {
        filename: 'avatar.png',
        contentType: 'image/png',
      });
    expect(anonymous.status).toBe(401);

    const stranger = await request(app)
      .post('/api/media')
      .set('authorization', `Bearer ${alice.accessToken}`)
      .set('x-device-id', 'route-alice-device')
      .field('kind', 'chat')
      .field('mimeType', 'image/png')
      .field('recipientUserId', 'not-a-contact')
      .attach('file', Buffer.from('x'), {
        filename: 'x.bin',
        contentType: 'application/octet-stream',
      });
    expect(stranger.status).toBe(403);
  });

  it('rejects a non-raster avatar upload', async () => {
    const { app, alice } = await setup();
    const uploaded = await request(app)
      .post('/api/media')
      .set('authorization', `Bearer ${alice.accessToken}`)
      .set('x-device-id', 'route-alice-device')
      .field('kind', 'avatar')
      .field('mimeType', 'image/svg+xml')
      .attach('file', Buffer.from('<svg xmlns="http://www.w3.org/2000/svg"/>'), {
        filename: 'avatar.svg',
        contentType: 'image/svg+xml',
      });
    expect(uploaded.status).toBe(400);
    expect(uploaded.body.error.code).toBe('VALIDATION_FAILED');
  });

  it('serves a raster avatar inline with hardening headers', async () => {
    const { app, alice } = await setup();
    const uploaded = await request(app)
      .post('/api/media')
      .set('authorization', `Bearer ${alice.accessToken}`)
      .set('x-device-id', 'route-alice-device')
      .field('kind', 'avatar')
      .field('mimeType', 'image/png')
      .attach('file', Buffer.from('avatar'), {
        filename: 'avatar.png',
        contentType: 'image/png',
      });
    expect(uploaded.status).toBe(201);

    const downloaded = await request(app)
      .get(`/api/media/${uploaded.body.id}`)
      .set('authorization', `Bearer ${alice.accessToken}`)
      .set('x-device-id', 'route-alice-device');
    expect(downloaded.status).toBe(200);
    expect(downloaded.headers['content-type']).toBe('image/png');
    expect(downloaded.headers['x-content-type-options']).toBe('nosniff');
    expect(downloaded.headers['content-security-policy']).toContain("default-src 'none'");
    expect(downloaded.headers['content-disposition']).toBe('inline');
  });

  it('downgrades a legacy avatar stored as SVG to an opaque download', async () => {
    const { app, database, storage, alice } = await setup();
    const stored = await storage.put(Buffer.from('<svg/>'));
    const legacy: MediaRecord = {
      id: stored.key,
      ownerUserId: alice.user.id,
      kind: 'avatar',
      mimeType: 'image/svg+xml',
      size: 6,
      sha256: stored.sha256,
      storageKey: stored.key,
      createdAt: new Date().toISOString(),
    };
    const created = await database.db.entity<MediaRecord>('media').create({ data: legacy });
    expect(created.ok).toBe(true);

    const downloaded = await request(app)
      .get(`/api/media/${stored.key}`)
      .set('authorization', `Bearer ${alice.accessToken}`)
      .set('x-device-id', 'route-alice-device');
    expect(downloaded.status).toBe(200);
    expect(downloaded.headers['content-type']).toBe('application/octet-stream');
    expect(downloaded.headers['content-disposition']).toBe('attachment');
    expect(downloaded.headers['x-content-type-options']).toBe('nosniff');
  });
});
