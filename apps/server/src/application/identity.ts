import type { DevicePublicKeys } from '@sayin/contracts';
import { RawLibError } from 'raw_lib';

import type { DeviceRecord, KeyBackupRecord, ProfileRecord } from '../domain/identity.js';
import type { Database } from '../infrastructure/db.js';

const DEVICE_ID = /^[A-Za-z0-9._:-]{8,128}$/;

export function assertDeviceId(value: unknown): string {
  if (typeof value !== 'string' || !DEVICE_ID.test(value)) {
    throw new RawLibError('VALIDATION_FAILED', '`deviceId` is invalid');
  }
  return value;
}
const PUBLIC_KEY_BYTES = 32;
const MAX_BACKUP_BYTES = 256 * 1024;

export type DeviceInput = {
  deviceId: string;
  platform: DeviceRecord['platform'];
  name?: string;
  signingPublicKey: string;
  agreementPublicKey: string;
  keyFingerprint: string;
  keyBackup?: Record<string, unknown>;
};

function assertPublicKey(value: unknown, label: string): string {
  if (typeof value !== 'string' || value.length === 0) {
    throw new RawLibError('VALIDATION_FAILED', `${label} is required`);
  }
  let bytes: Buffer;
  try {
    bytes = Buffer.from(value, 'base64');
  } catch {
    throw new RawLibError('VALIDATION_FAILED', `${label} must be base64`);
  }
  if (bytes.length !== PUBLIC_KEY_BYTES) {
    throw new RawLibError('VALIDATION_FAILED', `${label} must be 32 bytes`);
  }
  return value;
}

function assertBackup(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    throw new RawLibError('VALIDATION_FAILED', '`keyBackup` must be an object');
  }
  const backup = value as Record<string, unknown>;
  if (backup.v !== 1 || backup.kdf !== 'argon2id') {
    throw new RawLibError('VALIDATION_FAILED', 'Unsupported key backup format');
  }
  for (const field of ['salt', 'nonce', 'ciphertext', 'mac']) {
    if (typeof backup[field] !== 'string' || (backup[field] as string).length === 0) {
      throw new RawLibError('VALIDATION_FAILED', `Key backup is missing ${field}`);
    }
  }
  if (Buffer.byteLength(JSON.stringify(backup)) > MAX_BACKUP_BYTES) {
    throw new RawLibError('VALIDATION_FAILED', 'Key backup is too large');
  }
  return backup;
}

export function parseDeviceInput(value: unknown): DeviceInput {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    throw new RawLibError('VALIDATION_FAILED', '`device` must be an object');
  }
  const input = value as Record<string, unknown>;
  const deviceId = assertDeviceId(input.deviceId);
  const platform = input.platform;
  if (
    platform !== 'ios' &&
    platform !== 'android' &&
    platform !== 'web' &&
    platform !== 'macos' &&
    platform !== 'windows' &&
    platform !== 'linux'
  ) {
    throw new RawLibError('VALIDATION_FAILED', '`device.platform` is invalid');
  }
  return {
    deviceId,
    platform,
    ...(typeof input.name === 'string' ? { name: input.name.slice(0, 80) } : {}),
    signingPublicKey: assertPublicKey(input.signingPublicKey, 'Signing public key'),
    agreementPublicKey: assertPublicKey(input.agreementPublicKey, 'Agreement public key'),
    keyFingerprint: assertPublicKey(input.keyFingerprint, 'Key fingerprint'),
    ...(input.keyBackup !== undefined ? { keyBackup: assertBackup(input.keyBackup) } : {}),
  };
}

export async function registerDevice(
  database: Database,
  userId: string,
  input: DeviceInput,
): Promise<DeviceRecord> {
  const devices = database.db.entity<DeviceRecord>('devices');
  const existing = await devices.list({ where: { userId }, page: { limit: 1 } });
  if (!existing.ok) throw new RawLibError(existing.error.code, existing.error.message);

  const now = new Date().toISOString();
  const record: DeviceRecord = {
    userId,
    deviceId: input.deviceId,
    platform: input.platform,
    ...(input.name ? { name: input.name } : {}),
    signingPublicKey: input.signingPublicKey,
    agreementPublicKey: input.agreementPublicKey,
    keyFingerprint: input.keyFingerprint,
    createdAt: existing.data[0]?.createdAt ?? now,
    updatedAt: now,
    revokedAt: null,
  };

  if (existing.data[0]) {
    const updated = await devices.update({ where: { userId }, data: record });
    if (!updated.ok) throw new RawLibError(updated.error.code, updated.error.message);
  } else {
    const created = await devices.create({ data: record });
    if (!created.ok) throw new RawLibError(created.error.code, created.error.message);
  }

  if (input.keyBackup) {
    await putKeyBackup(database, userId, input.deviceId, input.keyBackup);
  }
  return record;
}

export async function putKeyBackup(
  database: Database,
  userId: string,
  deviceId: string,
  backup: Record<string, unknown>,
): Promise<KeyBackupRecord> {
  const valid = assertBackup(backup);
  const backups = database.db.entity<KeyBackupRecord>('key_backups');
  const existing = await backups.list({ where: { userId }, page: { limit: 1 } });
  if (!existing.ok) throw new RawLibError(existing.error.code, existing.error.message);

  const record: KeyBackupRecord = {
    userId,
    deviceId,
    backup: valid,
    updatedAt: new Date().toISOString(),
  };
  if (existing.data[0]) {
    const updated = await backups.update({ where: { userId }, data: record });
    if (!updated.ok) throw new RawLibError(updated.error.code, updated.error.message);
  } else {
    const created = await backups.create({ data: record });
    if (!created.ok) throw new RawLibError(created.error.code, created.error.message);
  }
  return record;
}

export async function getKeyBackup(
  database: Database,
  userId: string,
): Promise<KeyBackupRecord | null> {
  const result = await database.db
    .entity<KeyBackupRecord>('key_backups')
    .get({ where: { userId } });
  if (!result.ok) throw new RawLibError(result.error.code, result.error.message);
  return result.data;
}

export async function listDevices(database: Database, userId: string): Promise<DeviceRecord[]> {
  const result = await database.db.entity<DeviceRecord>('devices').list({ where: { userId } });
  if (!result.ok) throw new RawLibError(result.error.code, result.error.message);
  return result.data;
}

/** Returns active public device material without backups or secrets. */
export async function listPublicDevices(
  database: Database,
  userId: string,
): Promise<DevicePublicKeys[]> {
  const devices = await listDevices(database, userId);
  return devices
    .filter((device) => !device.revokedAt)
    .map((device) => ({
      deviceId: device.deviceId,
      platform: device.platform,
      ...(device.name ? { name: device.name } : {}),
      signingPublicKey: device.signingPublicKey,
      agreementPublicKey: device.agreementPublicKey,
      keyFingerprint: device.keyFingerprint,
      createdAt: device.createdAt,
    }));
}

export async function upsertProfile(
  database: Database,
  userId: string,
  displayName?: string,
  avatarMediaId?: string,
): Promise<ProfileRecord> {
  const profiles = database.db.entity<ProfileRecord>('profiles');
  const existing = await profiles.list({ where: { userId }, page: { limit: 1 } });
  if (!existing.ok) throw new RawLibError(existing.error.code, existing.error.message);

  const now = new Date().toISOString();
  const previous = existing.data[0];
  const nextDisplayName = displayName?.trim() ? displayName.slice(0, 80) : previous?.displayName;
  const nextAvatarMediaId = avatarMediaId ?? previous?.avatarMediaId;
  const record: ProfileRecord = {
    userId,
    ...(nextDisplayName ? { displayName: nextDisplayName } : {}),
    ...(nextAvatarMediaId ? { avatarMediaId: nextAvatarMediaId } : {}),
    createdAt: previous?.createdAt ?? now,
    updatedAt: now,
  };
  if (existing.data[0]) {
    const updated = await profiles.update({ where: { userId }, data: record });
    if (!updated.ok) throw new RawLibError(updated.error.code, updated.error.message);
  } else {
    const created = await profiles.create({ data: record });
    if (!created.ok) throw new RawLibError(created.error.code, created.error.message);
  }
  return record;
}

export async function getProfile(
  database: Database,
  userId: string,
): Promise<ProfileRecord | null> {
  const result = await database.db.entity<ProfileRecord>('profiles').get({ where: { userId } });
  if (!result.ok) throw new RawLibError(result.error.code, result.error.message);
  return result.data;
}
