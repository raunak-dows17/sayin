import { RAWLY_TARGETS } from '@sayin/contracts';
import { createRawQl, MemoryAdapter, RawLibError } from 'raw_lib';
import type { Auth } from 'raw_lib/auth';
import { createRawly } from 'raw_lib/rawly';

import {
  acceptContact,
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
  parseDeviceInput,
  putKeyBackup,
  registerDevice,
} from '../../application/identity.js';
import type { Database } from '../../infrastructure/db.js';
import type { PresenceService } from '../../infrastructure/presence.js';
import { MemoryPresenceService } from '../../infrastructure/presence.js';

const sleep = (ms: number): Promise<void> => new Promise((resolve) => setTimeout(resolve, ms));

export type SayinRawlyOptions = {
  database: Database;
  auth: Auth;
  presence?: PresenceService;
  presencePollMs?: number;
};

function requireUser(context: { user?: { id: string }; session?: { id: string } }) {
  if (!context.user) {
    throw new RawLibError('UNAUTHORIZED', 'Sign in to continue');
  }
  return context.user;
}

/** Builds the application Rawly engine and handlers. */
export function createSayinRawly({
  database,
  auth,
  presence,
  presencePollMs = 3000,
}: SayinRawlyOptions) {
  const online = presence ?? new MemoryPresenceService();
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
      [RAWLY_TARGETS.keyBackupGet]: async (context) => {
        const user = requireUser(context);
        return getKeyBackup(database, user.id);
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
        await online.set(user.id, ttlSeconds);
        return { ok: true, ttlSeconds };
      },
      [RAWLY_TARGETS.presenceWatch]: {
        kind: 'stream',
        description: 'Presence for accepted contacts',
        handler: async function* (context) {
          const user = requireUser(context);
          const contacts = await listContacts(database, user.id);
          const contactIds = contacts.accepted.map((contact) => contact.id);
          let previous = '';
          while (!context.signal.aborted) {
            const ids = await online.online(contactIds);
            const signature = ids.sort().join(',');
            if (signature !== previous) {
              previous = signature;
              yield { online: ids, at: new Date().toISOString() };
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
  });
}
