import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import { describe, expect, it } from 'vitest';

import { acceptContact, requestContact } from '../src/application/contacts.js';
import { upsertProfile } from '../src/application/identity.js';
import { createMedia, readMedia } from '../src/application/media.js';
import { FileMediaStorage, MemoryMediaStorage } from '../src/infrastructure/media-storage.js';
import { memoryRuntime } from './helpers/runtime.js';

const PASSWORD = 'correct horse battery';

async function users() {
  const { database, auth } = memoryRuntime();
  const alice = await auth.register({
    email: 'media-alice@example.com',
    username: 'mediaalice',
    password: PASSWORD,
    device: { deviceId: 'media-alice-device' },
  });
  const bob = await auth.register({
    email: 'media-bob@example.com',
    username: 'mediabob',
    password: PASSWORD,
    device: { deviceId: 'media-bob-device' },
  });
  const eve = await auth.register({
    email: 'media-eve@example.com',
    username: 'mediaeve',
    password: PASSWORD,
    device: { deviceId: 'media-eve-device' },
  });
  if (!alice.ok || !bob.ok || !eve.ok) throw new Error('registration failed');
  await requestContact(database, alice.data.user.id, { username: 'mediabob' });
  await acceptContact(database, bob.data.user.id, alice.data.user.id);
  return {
    database,
    alice: alice.data.user.id,
    bob: bob.data.user.id,
    eve: eve.data.user.id,
  };
}

describe('file media storage', () => {
  it('writes, reads, and deletes opaque blobs', async () => {
    const directory = await mkdtemp(join(tmpdir(), 'sayin-media-'));
    try {
      const storage = new FileMediaStorage(directory);
      const stored = await storage.put(Buffer.from('opaque'));
      expect(await storage.get(stored.key)).toEqual(Buffer.from('opaque'));
      await storage.delete(stored.key);
      await expect(storage.get(stored.key)).rejects.toThrow();
    } finally {
      await rm(directory, { recursive: true, force: true });
    }
  });
});

describe('media access', () => {
  it('lets a recipient read encrypted chat media but not an outsider', async () => {
    const { database, alice, bob, eve } = await users();
    const storage = new MemoryMediaStorage();
    const record = await createMedia(database, storage, alice, {
      kind: 'chat',
      mimeType: 'image/jpeg',
      bytes: Buffer.from('encrypted-image-bytes'),
      recipientUserId: bob,
    });

    const read = await readMedia(database, storage, record.id, bob);
    expect(read.bytes.toString()).toBe('encrypted-image-bytes');
    await expect(readMedia(database, storage, record.id, eve)).rejects.toMatchObject({
      code: 'FORBIDDEN',
    });
  });

  it('shares profile photos only with accepted contacts', async () => {
    const { database, alice, bob, eve } = await users();
    const storage = new MemoryMediaStorage();
    const record = await createMedia(database, storage, alice, {
      kind: 'avatar',
      mimeType: 'image/png',
      bytes: Buffer.from('avatar'),
    });

    expect((await readMedia(database, storage, record.id, alice)).bytes.toString()).toBe('avatar');
    expect((await readMedia(database, storage, record.id, bob)).bytes.toString()).toBe('avatar');
    await expect(readMedia(database, storage, record.id, eve)).rejects.toMatchObject({
      code: 'FORBIDDEN',
    });
  });

  it('keeps existing profile fields when only one field is updated', async () => {
    const { database, alice } = await users();
    const storage = new MemoryMediaStorage();
    const avatar = await createMedia(database, storage, alice, {
      kind: 'avatar',
      mimeType: 'image/png',
      bytes: Buffer.from('avatar'),
    });

    const named = await upsertProfile(database, alice, 'Alice', avatar.id);
    expect(named).toMatchObject({ displayName: 'Alice', avatarMediaId: avatar.id });

    const renamed = await upsertProfile(database, alice, 'Alice B.');
    expect(renamed).toMatchObject({ displayName: 'Alice B.', avatarMediaId: avatar.id });

    const photoOnly = await upsertProfile(database, alice, undefined, avatar.id);
    expect(photoOnly).toMatchObject({ displayName: 'Alice B.', avatarMediaId: avatar.id });
  });

  it('rejects media for a user who is not an accepted contact', async () => {
    const { database, alice, eve } = await users();
    const storage = new MemoryMediaStorage();
    await expect(
      createMedia(database, storage, alice, {
        kind: 'chat',
        mimeType: 'video/mp4',
        bytes: Buffer.from('video'),
        recipientUserId: eve,
      }),
    ).rejects.toMatchObject({ code: 'FORBIDDEN' });
  });

  it('only accepts raster MIME types for profile photos', async () => {
    const { database, alice } = await users();
    const storage = new MemoryMediaStorage();
    await expect(
      createMedia(database, storage, alice, {
        kind: 'avatar',
        mimeType: 'image/svg+xml',
        bytes: Buffer.from('<svg/>'),
      }),
    ).rejects.toMatchObject({ code: 'VALIDATION_FAILED' });

    const avatar = await createMedia(database, storage, alice, {
      kind: 'avatar',
      mimeType: 'image/png',
      bytes: Buffer.from('avatar'),
    });
    expect(avatar.mimeType).toBe('image/png');
  });
});
