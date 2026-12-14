import type { MessageEnvelopeV1, RelayReceipt } from '@sayin/contracts';
import { RawLibError } from 'raw_lib';
import type { Database } from '../infrastructure/db.js';
import { assertAcceptedContact } from './contacts.js';

const MAX_ENVELOPE_BYTES = 256 * 1024;
const MAX_WRAPS = 16;
const MAX_BATCH = 100;

/** How often an envelope may be handed out before it is quarantined. */
export const MAX_DELIVERY_ATTEMPTS = 8;

export type PendingRelayEnvelopes = {
  envelopes: MessageEnvelopeV1[];
  /** Envelopes that exceeded [MAX_DELIVERY_ATTEMPTS]; clients ack and drop. */
  dead: MessageEnvelopeV1[];
};

export type RelayQueue = {
  push(userId: string, envelope: MessageEnvelopeV1): Promise<void>;
  pending(userId: string, limit: number, maxAttempts?: number): Promise<PendingRelayEnvelopes>;
  ack(userId: string, envelopeIds: string[]): Promise<number>;
  pushReceipt(userId: string, receipt: RelayReceipt): Promise<void>;
  pendingReceipts(userId: string, limit: number): Promise<RelayReceipt[]>;
  ackReceipts(userId: string, receiptIds: string[]): Promise<number>;
};

/** In-process ciphertext queue for tests and single-instance development. */
export class MemoryRelayQueue implements RelayQueue {
  private readonly queues = new Map<
    string,
    Map<string, { envelope: MessageEnvelopeV1; attempts: number }>
  >();
  private readonly receipts = new Map<string, Map<string, RelayReceipt>>();

  async push(userId: string, envelope: MessageEnvelopeV1): Promise<void> {
    let queue = this.queues.get(userId);
    if (!queue) {
      queue = new Map();
      this.queues.set(userId, queue);
    }
    queue.set(envelope.id, { envelope, attempts: 0 });
  }

  async pending(
    userId: string,
    limit: number,
    maxAttempts = MAX_DELIVERY_ATTEMPTS,
  ): Promise<PendingRelayEnvelopes> {
    const queue = this.queues.get(userId);
    const envelopes: MessageEnvelopeV1[] = [];
    const dead: MessageEnvelopeV1[] = [];
    if (!queue) return { envelopes, dead };
    for (const entry of queue.values()) {
      if (envelopes.length + dead.length >= limit) break;
      entry.attempts += 1;
      if (entry.attempts > maxAttempts) {
        dead.push(entry.envelope);
      } else {
        envelopes.push(entry.envelope);
      }
    }
    return { envelopes, dead };
  }

  async ack(userId: string, envelopeIds: string[]): Promise<number> {
    const queue = this.queues.get(userId);
    if (!queue) return 0;
    let removed = 0;
    for (const id of envelopeIds) {
      if (queue.delete(id)) removed += 1;
    }
    return removed;
  }

  async pushReceipt(userId: string, receipt: RelayReceipt): Promise<void> {
    let queue = this.receipts.get(userId);
    if (!queue) {
      queue = new Map();
      this.receipts.set(userId, queue);
    }
    queue.set(receipt.id, receipt);
  }

  async pendingReceipts(userId: string, limit: number): Promise<RelayReceipt[]> {
    return [...(this.receipts.get(userId)?.values() ?? [])].slice(0, limit);
  }

  async ackReceipts(userId: string, receiptIds: string[]): Promise<number> {
    const queue = this.receipts.get(userId);
    if (!queue) return 0;
    let removed = 0;
    for (const id of receiptIds) {
      if (queue.delete(id)) removed += 1;
    }
    return removed;
  }
}

type EnvelopeInput = {
  toUserId?: unknown;
  envelope?: unknown;
};

function stringField(value: unknown, label: string, max = 128): string {
  if (typeof value !== 'string' || value.length === 0 || value.length > max) {
    throw new RawLibError('VALIDATION_FAILED', `${label} is invalid`);
  }
  return value;
}

async function assertActiveDevice(
  database: Database,
  userId: string,
  deviceId: string | undefined,
): Promise<void> {
  if (!deviceId) {
    throw new RawLibError('FORBIDDEN', 'A device id is required');
  }
  const devices = await database.db
    .entity<{ userId: string; deviceId: string; revokedAt?: string | null }>('devices')
    .list({ where: { userId, deviceId } });
  const device = devices.ok ? devices.data[0] : undefined;
  if (!device || device.revokedAt) {
    throw new RawLibError('FORBIDDEN', 'Device is not active');
  }
}

function assertEnvelope(value: unknown): MessageEnvelopeV1 {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    throw new RawLibError('VALIDATION_FAILED', '`envelope` must be an object');
  }
  if (Buffer.byteLength(JSON.stringify(value)) > MAX_ENVELOPE_BYTES) {
    throw new RawLibError('VALIDATION_FAILED', 'Envelope is too large');
  }
  const envelope = value as Record<string, unknown>;
  const sender = envelope.sender as Record<string, unknown> | undefined;
  const payload = envelope.payload as Record<string, unknown> | undefined;
  const wraps = envelope.wraps;
  if (envelope.v !== 1) {
    throw new RawLibError('VALIDATION_FAILED', 'Unsupported envelope version');
  }
  if (!sender || !payload || !Array.isArray(wraps)) {
    throw new RawLibError('VALIDATION_FAILED', 'Envelope is incomplete');
  }
  if (wraps.length === 0 || wraps.length > MAX_WRAPS) {
    throw new RawLibError('VALIDATION_FAILED', 'Envelope wraps are invalid');
  }
  stringField(envelope.id, 'Envelope id');
  stringField(envelope.chatId, 'Chat id', 256);
  stringField(sender.userId, 'Sender user id');
  stringField(sender.deviceId, 'Sender device id');
  stringField(sender.keyFingerprint, 'Sender key fingerprint');
  stringField(payload.nonce, 'Payload nonce');
  stringField(payload.ciphertext, 'Payload ciphertext', 65536);
  stringField(payload.mac, 'Payload mac');
  stringField(envelope.signature, 'Envelope signature');
  for (const wrap of wraps) {
    if (!wrap || typeof wrap !== 'object' || Array.isArray(wrap)) {
      throw new RawLibError('VALIDATION_FAILED', 'Envelope wrap is invalid');
    }
    const record = wrap as Record<string, unknown>;
    stringField(record.userId, 'Wrap user id');
    stringField(record.deviceId, 'Wrap device id');
    stringField(record.ephemeralPublicKey, 'Wrap ephemeral key', 256);
    stringField(record.salt, 'Wrap salt');
    stringField(record.nonce, 'Wrap nonce');
    stringField(record.ciphertext, 'Wrap ciphertext', 1024);
    stringField(record.mac, 'Wrap mac');
    for (const counter of ['n', 'pn']) {
      const value = record[counter];
      if (
        value !== undefined &&
        (typeof value !== 'number' || !Number.isInteger(value) || value < 0)
      ) {
        throw new RawLibError('VALIDATION_FAILED', `Wrap ${counter} is invalid`);
      }
    }
  }
  return value as MessageEnvelopeV1;
}

/** Accepts one opaque envelope for an accepted contact. */
export async function sendRelay(
  database: Database,
  queue: RelayQueue,
  userId: string,
  deviceId: string | undefined,
  input: EnvelopeInput,
): Promise<{ queuedAt: string }> {
  if (!input || typeof input !== 'object' || Array.isArray(input)) {
    throw new RawLibError('VALIDATION_FAILED', '`input` must be an object');
  }
  const toUserId = stringField(input.toUserId, 'Recipient user id');
  if (toUserId === userId) {
    throw new RawLibError('VALIDATION_FAILED', 'You cannot message yourself');
  }
  const envelope = assertEnvelope(input.envelope);
  if (envelope.sender.userId !== userId) {
    throw new RawLibError('FORBIDDEN', 'Envelope sender does not match the session');
  }
  if (!deviceId || envelope.sender.deviceId !== deviceId) {
    throw new RawLibError('FORBIDDEN', 'Envelope device does not match the session');
  }
  await assertAcceptedContact(database, userId, toUserId);

  const senderDevices = await database.db
    .entity<{
      userId: string;
      deviceId: string;
      keyFingerprint: string;
      revokedAt?: string | null;
    }>('devices')
    .list({ where: { userId, deviceId } });
  const senderDevice = senderDevices.ok ? senderDevices.data[0] : undefined;
  if (
    !senderDevice ||
    senderDevice.revokedAt ||
    senderDevice.keyFingerprint !== envelope.sender.keyFingerprint
  ) {
    throw new RawLibError('FORBIDDEN', 'Sender device key does not match');
  }

  const recipientDevices = await database.db
    .entity<{ userId: string; deviceId: string; revokedAt?: string | null }>('devices')
    .list({ where: { userId: toUserId } });
  if (!recipientDevices.ok) {
    throw new RawLibError(recipientDevices.error.code, recipientDevices.error.message);
  }
  const active = new Set(
    recipientDevices.data.filter((device) => !device.revokedAt).map((device) => device.deviceId),
  );
  for (const wrap of envelope.wraps) {
    if (wrap.userId !== toUserId || !active.has(wrap.deviceId)) {
      throw new RawLibError('VALIDATION_FAILED', 'Envelope wrap targets an inactive device');
    }
  }

  await queue.push(toUserId, envelope);
  return { queuedAt: new Date().toISOString() };
}

export async function pendingRelay(
  queue: RelayQueue,
  userId: string,
  input: { limit?: unknown } | null,
): Promise<PendingRelayEnvelopes> {
  const rawLimit = input?.limit;
  const limit =
    typeof rawLimit === 'number' && Number.isInteger(rawLimit) && rawLimit > 0
      ? Math.min(rawLimit, MAX_BATCH)
      : 50;
  return queue.pending(userId, limit, MAX_DELIVERY_ATTEMPTS);
}

export async function ackRelay(
  queue: RelayQueue,
  userId: string,
  input: { envelopeIds?: unknown } | null,
): Promise<{ removed: number }> {
  const ids = input?.envelopeIds;
  if (!Array.isArray(ids) || ids.length === 0 || ids.length > MAX_BATCH) {
    throw new RawLibError('VALIDATION_FAILED', '`envelopeIds` must be a non-empty array');
  }
  for (const id of ids) stringField(id, 'Envelope id');
  return { removed: await queue.ack(userId, ids as string[]) };
}

function receiptType(value: unknown): 'delivered' | 'read' {
  if (value !== 'delivered' && value !== 'read') {
    throw new RawLibError('VALIDATION_FAILED', '`type` must be delivered or read');
  }
  return value;
}

/** Routes delivery/read receipts through the same contact boundary as messages. */
export async function sendRelayReceipt(
  database: Database,
  queue: RelayQueue,
  userId: string,
  deviceId: string | undefined,
  input: {
    toUserId?: unknown;
    envelopeId?: unknown;
    chatId?: unknown;
    type?: unknown;
    at?: unknown;
  } | null,
): Promise<{ queuedAt: string }> {
  if (!input || typeof input !== 'object' || Array.isArray(input)) {
    throw new RawLibError('VALIDATION_FAILED', '`input` must be an object');
  }
  const toUserId = stringField(input.toUserId, 'Recipient user id');
  if (toUserId === userId) {
    throw new RawLibError('VALIDATION_FAILED', 'You cannot receipt yourself');
  }
  const envelopeId = stringField(input.envelopeId, 'Envelope id');
  const chatId = stringField(input.chatId, 'Chat id', 256);
  const type = receiptType(input.type);
  const at =
    input.at === undefined
      ? new Date().toISOString()
      : typeof input.at === 'string' && !Number.isNaN(Date.parse(input.at))
        ? input.at
        : undefined;
  if (!at) {
    throw new RawLibError('VALIDATION_FAILED', '`at` must be an ISO timestamp');
  }
  await assertAcceptedContact(database, userId, toUserId);
  await assertActiveDevice(database, userId, deviceId);

  const receipt: RelayReceipt = {
    id: `${userId}:${envelopeId}:${type}`,
    envelopeId,
    chatId,
    fromUserId: userId,
    toUserId,
    type,
    at,
  };
  await queue.pushReceipt(toUserId, receipt);
  return { queuedAt: new Date().toISOString() };
}

export async function pendingRelayReceipts(
  queue: RelayQueue,
  userId: string,
  input: { limit?: unknown } | null,
): Promise<{ receipts: RelayReceipt[] }> {
  const rawLimit = input?.limit;
  const limit =
    typeof rawLimit === 'number' && Number.isInteger(rawLimit) && rawLimit > 0
      ? Math.min(rawLimit, MAX_BATCH)
      : 50;
  return { receipts: await queue.pendingReceipts(userId, limit) };
}

export async function ackRelayReceipts(
  queue: RelayQueue,
  userId: string,
  input: { receiptIds?: unknown } | null,
): Promise<{ removed: number }> {
  const ids = input?.receiptIds;
  if (!Array.isArray(ids) || ids.length === 0 || ids.length > MAX_BATCH) {
    throw new RawLibError('VALIDATION_FAILED', '`receiptIds` must be a non-empty array');
  }
  for (const id of ids) stringField(id, 'Receipt id', 512);
  return { removed: await queue.ackReceipts(userId, ids as string[]) };
}
