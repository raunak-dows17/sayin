import { RawLibError } from 'raw_lib';
import type { MediaKind, MediaRecord } from '../domain/media.js';
import type { Database } from '../infrastructure/db.js';
import type { MediaStorage } from '../infrastructure/media-storage.js';
import { assertAcceptedContact } from './contacts.js';

const ID = /^[a-f0-9-]{36}$/;
const MIME = /^[a-z0-9][a-z0-9.+-]*\/[a-z0-9][a-z0-9.+-]*$/i;
const MAX_CHAT_BYTES = 25 * 1024 * 1024;
const MAX_AVATAR_BYTES = 5 * 1024 * 1024;
// Profile photos are the only media served with a caller-controlled image
// content type. Keep the list raster-only so an avatar can never be served as
// an executable document such as SVG.
const AVATAR_MIME_TYPES = new Set([
  'image/png',
  'image/jpeg',
  'image/jpg',
  'image/webp',
  'image/gif',
  'image/heic',
  'image/heif',
  'image/avif',
]);

export type CreateMediaInput = {
  kind: MediaKind;
  mimeType: string;
  bytes: Buffer;
  recipientUserId?: string;
};

function assertKind(value: unknown): MediaKind {
  if (value !== 'avatar' && value !== 'chat') {
    throw new RawLibError('VALIDATION_FAILED', '`kind` must be avatar or chat');
  }
  return value;
}

function assertMime(value: unknown): string {
  if (typeof value !== 'string' || value.length > 100 || !MIME.test(value)) {
    throw new RawLibError('VALIDATION_FAILED', '`mimeType` is invalid');
  }
  return value.toLowerCase();
}

/** Whether an avatar may be served inline as its declared image type. */
export function isRasterImageMime(mimeType: string): boolean {
  return AVATAR_MIME_TYPES.has(mimeType.toLowerCase());
}

export async function createMedia(
  database: Database,
  storage: MediaStorage,
  ownerUserId: string,
  input: CreateMediaInput,
): Promise<MediaRecord> {
  const kind = assertKind(input.kind);
  const mimeType = assertMime(input.mimeType);
  const bytes = input.bytes;
  if (!Buffer.isBuffer(bytes) || bytes.length === 0) {
    throw new RawLibError('VALIDATION_FAILED', 'Media file is empty');
  }

  let recipientUserIds: string[] | undefined;
  if (kind === 'avatar') {
    if (bytes.length > MAX_AVATAR_BYTES) {
      throw new RawLibError('VALIDATION_FAILED', 'Profile photo is too large');
    }
    if (!mimeType.startsWith('image/')) {
      throw new RawLibError('VALIDATION_FAILED', 'Profile photos must be images');
    }
    if (!AVATAR_MIME_TYPES.has(mimeType)) {
      throw new RawLibError('VALIDATION_FAILED', 'Profile photos must be raster images');
    }
  } else {
    if (bytes.length > MAX_CHAT_BYTES) {
      throw new RawLibError('VALIDATION_FAILED', 'Media file is too large');
    }
    if (
      !mimeType.startsWith('image/') &&
      !mimeType.startsWith('video/') &&
      !mimeType.startsWith('audio/')
    ) {
      throw new RawLibError('VALIDATION_FAILED', 'Chat media must be an image, video, or audio');
    }
    const recipientUserId = input.recipientUserId;
    if (typeof recipientUserId !== 'string' || recipientUserId.length === 0) {
      throw new RawLibError('VALIDATION_FAILED', '`recipientUserId` is required');
    }
    await assertAcceptedContact(database, ownerUserId, recipientUserId);
    recipientUserIds = [recipientUserId];
  }

  const stored = await storage.put(bytes);
  const record: MediaRecord = {
    id: stored.key,
    ownerUserId,
    kind,
    mimeType,
    size: bytes.length,
    sha256: stored.sha256,
    storageKey: stored.key,
    ...(recipientUserIds ? { recipientUserIds } : {}),
    createdAt: new Date().toISOString(),
  };
  try {
    const created = await database.db.entity<MediaRecord>('media').create({ data: record });
    if (!created.ok) throw new RawLibError(created.error.code, created.error.message);
  } catch (error) {
    await storage.delete(stored.key);
    throw error;
  }
  return record;
}

export async function getMediaRecord(
  database: Database,
  mediaId: string,
  userId: string,
): Promise<MediaRecord> {
  if (!ID.test(mediaId)) {
    throw new RawLibError('VALIDATION_FAILED', '`mediaId` is invalid');
  }
  const result = await database.db.entity<MediaRecord>('media').get({ id: mediaId });
  if (!result.ok) throw new RawLibError(result.error.code, result.error.message);
  const record = result.data;
  if (!record) throw new RawLibError('NOT_FOUND', 'Media not found');

  if (record.ownerUserId !== userId) {
    if (record.kind === 'chat') {
      if (!record.recipientUserIds?.includes(userId)) {
        throw new RawLibError('FORBIDDEN', 'Media is not shared with you');
      }
      try {
        await assertAcceptedContact(database, record.ownerUserId, userId);
      } catch {
        throw new RawLibError('FORBIDDEN', 'Media is not shared with you');
      }
    } else {
      try {
        await assertAcceptedContact(database, record.ownerUserId, userId);
      } catch {
        throw new RawLibError('FORBIDDEN', 'Media is not shared with you');
      }
    }
  }
  return record;
}

export async function readMedia(
  database: Database,
  storage: MediaStorage,
  mediaId: string,
  userId: string,
): Promise<{ record: MediaRecord; bytes: Buffer }> {
  const record = await getMediaRecord(database, mediaId, userId);
  return { record, bytes: await storage.get(record.storageKey) };
}

export async function assertOwnedAvatar(
  database: Database,
  mediaId: string,
  userId: string,
): Promise<void> {
  const record = await getMediaRecord(database, mediaId, userId);
  if (record.ownerUserId !== userId || record.kind !== 'avatar') {
    throw new RawLibError('FORBIDDEN', 'Profile photo must belong to you');
  }
}
