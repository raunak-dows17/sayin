import { RAWLY_TARGETS } from '@sayin/contracts';
import { createRawQl, MemoryAdapter, RawLibError } from 'raw_lib';
import type { Auth } from 'raw_lib/auth';
import { createRawly } from 'raw_lib/rawly';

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

const sleep = (ms: number): Promise<void> => new Promise((resolve) => setTimeout(resolve, ms));

export type SayinRawlyOptions = {
  database: Database;
  auth: Auth;
};

function requireUser(context: { user?: { id: string }; session?: { id: string } }) {
  if (!context.user) {
    throw new RawLibError('UNAUTHORIZED', 'Sign in to continue');
  }
  return context.user;
}

/** Builds the application Rawly engine and handlers. */
export function createSayinRawly({ database, auth }: SayinRawlyOptions) {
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
  });
}
