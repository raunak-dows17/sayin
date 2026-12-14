import { RAWLY_TARGETS, SAYIN_CHANNELS } from '@sayin/contracts';
import { createRawQl, MemoryAdapter, RawLibError } from 'raw_lib';
import type { Auth } from 'raw_lib/auth';
import { createRawly, type RawlyNotificationHub } from 'raw_lib/rawly';

import {
  acceptContact,
  assertAcceptedContact,
  listContacts,
  removeContact,
  requestContact,
  searchUsers,
  setBlocked,
} from '../../application/contacts.js';
import {
  assertDeviceId,
  getKeyBackup,
  getProfile,
  listDevices,
  listPublicDevices,
  parseDeviceInput,
  putKeyBackup,
  registerDevice,
  upsertProfile,
} from '../../application/identity.js';
import { assertOwnedAvatar } from '../../application/media.js';
import type { RelayQueue } from '../../application/relay.js';
import {
  ackRelay,
  ackRelayReceipts,
  MemoryRelayQueue,
  pendingRelay,
  pendingRelayReceipts,
  sendRelay,
  sendRelayReceipt,
} from '../../application/relay.js';
import type { Database } from '../../infrastructure/db.js';
import type { PresenceService } from '../../infrastructure/presence.js';
import { MemoryPresenceService } from '../../infrastructure/presence.js';
import type { TypingService } from '../../infrastructure/typing.js';
import { MemoryTypingService } from '../../infrastructure/typing.js';

const sleep = (ms: number): Promise<void> => new Promise((resolve) => setTimeout(resolve, ms));

export type SayinRawlyOptions = {
  database: Database;
  auth: Auth;
  presence?: PresenceService;
  presencePollMs?: number;
  relay?: RelayQueue;
  typing?: TypingService;
  notifications?: RawlyNotificationHub;
};

function requireUser(context: { user?: { id: string }; session?: { id: string } }) {
  if (!context.user) {
    throw new RawLibError('UNAUTHORIZED', 'Sign in to continue');
  }
  return context.user;
}

async function notify(
  notifications: RawlyNotificationHub | undefined,
  userId: string,
  type: string,
  data?: Record<string, unknown>,
): Promise<void> {
  if (!notifications) return;
  try {
    await notifications.publish({
      channel: SAYIN_CHANNELS.user(userId),
      type,
      ...(data ? { data } : {}),
    });
  } catch {
    // Notifications are an optimization; the queue remains the source of truth.
  }
}

function requestDeviceId(context: {
  request?: { headers?: Headers | Record<string, string | string[] | undefined> };
}): string | undefined {
  const headers = context.request?.headers;
  if (!headers) return undefined;
  if (typeof Headers !== 'undefined' && headers instanceof Headers) {
    return headers.get('x-device-id') ?? undefined;
  }
  const value = (headers as Record<string, string | string[] | undefined>)['x-device-id'];
  return Array.isArray(value) ? value[0] : value;
}

/** Builds the application Rawly engine and handlers. */
export function createSayinRawly({
  database,
  auth,
  presence,
  // Presence changes are pushed to contacts as notifications. The stream still
  // polls so a contact who goes offline is noticed without a per-session
  // expiry event, but at a much lower rate than the old 3s timer.
  presencePollMs = 15000,
  relay,
  typing,
  notifications,
}: SayinRawlyOptions) {
  const online = presence ?? new MemoryPresenceService();
  const queue = relay ?? new MemoryRelayQueue();
  const typingState = typing ?? new MemoryTypingService();
  return createRawly({
    db: database.db,
    auth,
    handlers: {
      [RAWLY_TARGETS.systemPing]: () => ({
        ok: true,
        service: 'sayin-server',
        now: new Date().toISOString(),
      }),
      [RAWLY_TARGETS.systemTicks]: {
        kind: 'stream',
        description: 'Streaming adapter smoke target',
        handler: async function* () {
          for (let tick = 0; tick < 3; tick++) {
            yield { tick };
            await sleep(10);
          }
        },
      },
      [RAWLY_TARGETS.userMe]: async (context) => {
        const user = requireUser(context);
        const [profile, devices, backup] = await Promise.all([
          getProfile(database, user.id),
          listDevices(database, user.id),
          getKeyBackup(database, user.id),
        ]);
        return {
          user,
          profile,
          devices,
          hasKeyBackup: backup !== null,
        };
      },
      [RAWLY_TARGETS.deviceRegister]: async (context, input) => {
        const user = requireUser(context);
        const device = parseDeviceInput(input);
        const saved = await registerDevice(database, user.id, device);

        if (context.session?.id) {
          const sessions = await auth.sessions.list({ userId: user.id });
          if (sessions.ok) {
            for (const session of sessions.data) {
              if (!session.revokedAt && session.id !== context.session.id) {
                await auth.sessions.revoke({ sessionId: session.id });
              }
            }
          }
        }
        return saved;
      },
      [RAWLY_TARGETS.deviceList]: async (context) => {
        const user = requireUser(context);
        return listDevices(database, user.id);
      },
      [RAWLY_TARGETS.devicePublic]: async (context, input) => {
        const user = requireUser(context);
        const targetId = (input as { userId?: unknown } | null)?.userId;
        if (typeof targetId !== 'string' || targetId.length === 0) {
          throw new RawLibError('VALIDATION_FAILED', '`userId` is required');
        }
        await assertAcceptedContact(database, user.id, targetId);
        return listPublicDevices(database, targetId);
      },
      [RAWLY_TARGETS.relaySend]: async (context, input) => {
        const user = requireUser(context);
        const result = await sendRelay(database, queue, user.id, requestDeviceId(context), input);
        const toUserId = (input as { toUserId?: unknown } | null)?.toUserId;
        if (typeof toUserId === 'string') {
          await notify(notifications, toUserId, 'message');
        }
        return result;
      },
      [RAWLY_TARGETS.relayPending]: async (context, input) => {
        const user = requireUser(context);
        return pendingRelay(queue, user.id, input as { limit?: unknown } | null);
      },
      [RAWLY_TARGETS.relayAck]: async (context, input) => {
        const user = requireUser(context);
        return ackRelay(queue, user.id, input as { envelopeIds?: unknown } | null);
      },
      [RAWLY_TARGETS.relayReceipt]: async (context, input) => {
        const user = requireUser(context);
        const result = await sendRelayReceipt(
          database,
          queue,
          user.id,
          requestDeviceId(context),
          input as {
            toUserId?: unknown;
            envelopeId?: unknown;
            chatId?: unknown;
            type?: unknown;
            at?: unknown;
          } | null,
        );
        const toUserId = (input as { toUserId?: unknown } | null)?.toUserId;
        if (typeof toUserId === 'string') {
          await notify(notifications, toUserId, 'receipt');
        }
        return result;
      },
      [RAWLY_TARGETS.relayReceipts]: async (context, input) => {
        const user = requireUser(context);
        return pendingRelayReceipts(queue, user.id, input as { limit?: unknown } | null);
      },
      [RAWLY_TARGETS.relayReceiptAck]: async (context, input) => {
        const user = requireUser(context);
        return ackRelayReceipts(queue, user.id, input as { receiptIds?: unknown } | null);
      },
      [RAWLY_TARGETS.relayTyping]: async (context, input) => {
        const user = requireUser(context);
        const record = input as { toUserId?: unknown; typing?: unknown } | null;
        const toUserId = record?.toUserId;
        if (typeof toUserId !== 'string' || typeof record?.typing !== 'boolean') {
          throw new RawLibError('VALIDATION_FAILED', '`toUserId` and `typing` are required');
        }
        await assertAcceptedContact(database, user.id, toUserId);
        await typingState.set(user.id, toUserId, record.typing);
        await notify(notifications, toUserId, 'typing', {
          fromUserId: user.id,
          typing: record.typing,
        });
        return { ok: true };
      },
      [RAWLY_TARGETS.relayTypingStatus]: async (context, input) => {
        const user = requireUser(context);
        const peerUserId = (input as { peerUserId?: unknown } | null)?.peerUserId;
        if (typeof peerUserId !== 'string' || peerUserId.length === 0) {
          throw new RawLibError('VALIDATION_FAILED', '`peerUserId` is required');
        }
        await assertAcceptedContact(database, user.id, peerUserId);
        return { typing: await typingState.isTyping(user.id, peerUserId) };
      },
      [RAWLY_TARGETS.keyBackupGet]: async (context) => {
        const user = requireUser(context);
        return getKeyBackup(database, user.id);
      },
      [RAWLY_TARGETS.profileUpdate]: async (context, input) => {
        const user = requireUser(context);
        const record = input as { displayName?: unknown; avatarMediaId?: unknown } | null;
        if (!record || typeof record !== 'object') {
          throw new RawLibError('VALIDATION_FAILED', '`input` must be an object');
        }
        const displayName =
          typeof record.displayName === 'string' ? record.displayName.slice(0, 80) : undefined;
        const avatarMediaId =
          typeof record.avatarMediaId === 'string' && record.avatarMediaId.length > 0
            ? record.avatarMediaId
            : undefined;
        if (avatarMediaId) {
          await assertOwnedAvatar(database, avatarMediaId, user.id);
        }
        return upsertProfile(database, user.id, displayName, avatarMediaId);
      },
      [RAWLY_TARGETS.userSearch]: async (context, input) => {
        const user = requireUser(context);
        if (!input || typeof input !== 'object' || Array.isArray(input)) {
          throw new RawLibError('VALIDATION_FAILED', '`input` must be an object');
        }
        const query = (input as Record<string, unknown>).query;
        if (typeof query !== 'string') {
          throw new RawLibError('VALIDATION_FAILED', '`query` is required');
        }
        return searchUsers(database, user.id, query);
      },
      [RAWLY_TARGETS.contactList]: async (context) => {
        const user = requireUser(context);
        return listContacts(database, user.id);
      },
      [RAWLY_TARGETS.contactRequest]: async (context, input) => {
        const user = requireUser(context);
        if (!input || typeof input !== 'object' || Array.isArray(input)) {
          throw new RawLibError('VALIDATION_FAILED', '`input` must be an object');
        }
        return requestContact(
          database,
          user.id,
          input as {
            userId?: string;
            username?: string;
            email?: string;
          },
        );
      },
      [RAWLY_TARGETS.contactAccept]: async (context, input) => {
        const user = requireUser(context);
        const targetId = (input as { userId?: unknown } | null)?.userId;
        if (typeof targetId !== 'string') {
          throw new RawLibError('VALIDATION_FAILED', '`userId` is required');
        }
        await acceptContact(database, user.id, targetId);
        return { ok: true };
      },
      [RAWLY_TARGETS.contactDecline]: async (context, input) => {
        const user = requireUser(context);
        const targetId = (input as { userId?: unknown } | null)?.userId;
        if (typeof targetId !== 'string') {
          throw new RawLibError('VALIDATION_FAILED', '`userId` is required');
        }
        await removeContact(database, user.id, targetId);
        return { ok: true };
      },
      [RAWLY_TARGETS.contactRemove]: async (context, input) => {
        const user = requireUser(context);
        const targetId = (input as { userId?: unknown } | null)?.userId;
        if (typeof targetId !== 'string') {
          throw new RawLibError('VALIDATION_FAILED', '`userId` is required');
        }
        await removeContact(database, user.id, targetId);
        return { ok: true };
      },
      [RAWLY_TARGETS.blockAdd]: async (context, input) => {
        const user = requireUser(context);
        const targetId = (input as { userId?: unknown } | null)?.userId;
        if (typeof targetId !== 'string') {
          throw new RawLibError('VALIDATION_FAILED', '`userId` is required');
        }
        await setBlocked(database, user.id, targetId, true);
        return { ok: true };
      },
      [RAWLY_TARGETS.blockRemove]: async (context, input) => {
        const user = requireUser(context);
        const targetId = (input as { userId?: unknown } | null)?.userId;
        if (typeof targetId !== 'string') {
          throw new RawLibError('VALIDATION_FAILED', '`userId` is required');
        }
        await setBlocked(database, user.id, targetId, false);
        return { ok: true };
      },
      [RAWLY_TARGETS.presenceSet]: async (context, input) => {
        const user = requireUser(context);
        const ttl = (input as { ttlSeconds?: unknown } | null)?.ttlSeconds;
        const ttlSeconds = typeof ttl === 'number' && ttl > 0 && ttl <= 300 ? ttl : 45;
        // Heartbeats repeat every 30s, so only announce a transition from
        // offline to online instead of notifying contacts on every beat.
        const wasOnline = (await online.online([user.id])).length > 0;
        await online.set(user.id, ttlSeconds);
        if (!wasOnline) {
          const at = new Date().toISOString();
          const contacts = await listContacts(database, user.id);
          await Promise.all(
            contacts.accepted.map((contact) =>
              notify(notifications, contact.id, 'presence', {
                userId: user.id,
                online: true,
                lastSeen: at,
              }),
            ),
          );
        }
        return { ok: true, ttlSeconds };
      },
      [RAWLY_TARGETS.presenceWatch]: {
        kind: 'stream',
        description: 'Presence for accepted contacts',
        handler: async function* (context) {
          const user = requireUser(context);
          const contacts = await listContacts(database, user.id);
          const contactIds = contacts.accepted.map((contact) => contact.id);
          let previous: string | null = null;
          while (!context.signal.aborted) {
            const ids = await online.online(contactIds);
            const signature = ids.sort().join(',');
            if (signature !== previous) {
              previous = signature;
              const seen = await online.lastSeen(contactIds);
              yield {
                online: ids,
                lastSeen: seen,
                at: new Date().toISOString(),
              };
            }
            await sleep(presencePollMs);
          }
        },
      },
      [RAWLY_TARGETS.keyBackupPut]: async (context, input) => {
        const user = requireUser(context);
        if (!input || typeof input !== 'object' || Array.isArray(input)) {
          throw new RawLibError('VALIDATION_FAILED', '`input` must be an object');
        }
        const record = input as Record<string, unknown>;
        const deviceId = assertDeviceId(record.deviceId);
        const backup = record.backup;
        if (!backup || typeof backup !== 'object' || Array.isArray(backup)) {
          throw new RawLibError('VALIDATION_FAILED', '`backup` must be an object');
        }
        const saved = await putKeyBackup(
          database,
          user.id,
          deviceId,
          backup as Record<string, unknown>,
        );
        return { ok: true, updatedAt: saved.updatedAt };
      },
    },
  });
}

/** M0 compatibility for tests that only need the system targets. */
export function createM0Rawly() {
  return createSayinRawly({
    database: {
      db: createRawQl({ adapter: new MemoryAdapter() }),
      async ping() {},
      async close() {},
    },
    auth: {
      // The M0 test suite never calls auth-backed targets.
      sessions: {
        list: async () => ({ ok: true, data: [] }),
        revoke: async () => {
          throw new Error('not configured');
        },
      },
    } as unknown as Auth,
    presence: new MemoryPresenceService(),
    relay: new MemoryRelayQueue(),
    typing: new MemoryTypingService(),
  });
}
