import { rawlyHandler } from 'raw_lib/rawly';
import { describe, expect, it } from 'vitest';

import { upsertProfile } from '../src/application/identity.js';
import { MemoryPresenceService } from '../src/infrastructure/presence.js';
import { createSayinRawly } from '../src/interfaces/rawly/bootstrap.js';
import { memoryRuntime } from './helpers/runtime.js';

const PASSWORD = 'correct horse battery';

function device(id: string) {
  return { deviceId: id };
}

async function call(
  handler: (request: Request) => Promise<Response>,
  token: string,
  deviceId: string,
  target: string,
  input?: unknown,
) {
  const response = await handler(
    new Request('http://localhost/api/rawly', {
      method: 'POST',
      headers: {
        authorization: `Bearer ${token}`,
        'x-device-id': deviceId,
        'content-type': 'application/json',
      },
      body: JSON.stringify({
        intents: [
          {
            kind:
              target.startsWith('Contact:') ||
              target.startsWith('Block:') ||
              target === 'Presence:set' ||
              target === 'Device:register'
                ? 'action'
                : 'read',
            target,
            ...(input === undefined ? {} : { input }),
          },
        ],
      }),
    }),
  );
  const body = (await response.json()) as {
    results: Record<string, { ok: boolean; data?: unknown; error?: unknown }>;
  };
  const result = body.results[target];
  if (!result) throw new Error(`missing result for ${target}`);
  return result;
}

describe('contacts and presence', () => {
  it('searches, requests, accepts, and watches presence', async () => {
    const { database, auth } = memoryRuntime();
    const presence = new MemoryPresenceService();
    const rawly = createSayinRawly({
      database,
      auth,
      presence,
      presencePollMs: 10,
    });
    const handler = rawlyHandler({ rawly });

    const alice = await auth.register({
      email: 'alice@example.com',
      username: 'alice',
      password: PASSWORD,
      device: device('alice-device'),
    });
    const bob = await auth.register({
      email: 'bob@example.com',
      username: 'bob',
      password: PASSWORD,
      device: device('bob-device'),
    });
    if (!alice.ok || !bob.ok) throw new Error('registration failed');
    await upsertProfile(database, bob.data.user.id, 'Bobby Tables');

    const search = await call(handler, alice.data.accessToken, 'alice-device', 'User:search', {
      query: 'bob',
    });
    expect(search).toMatchObject({
      ok: true,
      data: [{ id: bob.data.user.id, username: 'bob' }],
    });

    expect(
      await call(handler, alice.data.accessToken, 'alice-device', 'User:search', {
        query: 'BOBBY',
      }),
    ).toMatchObject({
      ok: true,
      data: [{ id: bob.data.user.id, displayName: 'Bobby Tables' }],
    });

    const requested = await call(
      handler,
      alice.data.accessToken,
      'alice-device',
      'Contact:request',
      { username: 'bob' },
    );
    expect(requested).toMatchObject({ ok: true, data: { status: 'pending' } });

    const incoming = await call(handler, bob.data.accessToken, 'bob-device', 'Contact:list');
    expect(incoming).toMatchObject({
      ok: true,
      data: {
        incoming: [{ id: alice.data.user.id, username: 'alice' }],
      },
    });

    const accepted = await call(handler, bob.data.accessToken, 'bob-device', 'Contact:accept', {
      userId: alice.data.user.id,
    });
    expect(accepted).toMatchObject({ ok: true });

    const contacts = await call(handler, alice.data.accessToken, 'alice-device', 'Contact:list');
    expect(contacts).toMatchObject({
      ok: true,
      data: { accepted: [{ id: bob.data.user.id, username: 'bob' }] },
    });

    expect(
      await call(handler, alice.data.accessToken, 'alice-device', 'Presence:set', {
        ttlSeconds: 30,
      }),
    ).toMatchObject({ ok: true });

    const context = await rawly.context({
      accessToken: bob.data.accessToken,
      request: { headers: new Headers({ 'x-device-id': 'bob-device' }) },
    });
    const subscription = await rawly.subscribe(
      [{ kind: 'stream', target: 'Presence:watch' }],
      context,
    );
    const iterator = subscription.events[Symbol.asyncIterator]();
    const event = await iterator.next();
    expect(event.done).toBe(false);
    expect(event.value?.data).toMatchObject({
      online: [alice.data.user.id],
    });
    await subscription.close();
  });

  it('blocks a connection and rejects a second request', async () => {
    const { database, auth } = memoryRuntime();
    const rawly = createSayinRawly({ database, auth });
    const handler = rawlyHandler({ rawly });
    const alice = await auth.register({
      email: 'alice2@example.com',
      username: 'alice2',
      password: PASSWORD,
      device: device('alice-device-2'),
    });
    const bob = await auth.register({
      email: 'bob2@example.com',
      username: 'bob2',
      password: PASSWORD,
      device: device('bob-device-2'),
    });
    if (!alice.ok || !bob.ok) throw new Error('registration failed');

    await call(handler, alice.data.accessToken, 'alice-device-2', 'Contact:request', {
      username: 'bob2',
    });
    const blocked = await call(handler, bob.data.accessToken, 'bob-device-2', 'Block:add', {
      userId: alice.data.user.id,
    });
    expect(blocked).toMatchObject({ ok: true });

    const retry = await call(handler, alice.data.accessToken, 'alice-device-2', 'Contact:request', {
      username: 'bob2',
    });
    expect(retry).toMatchObject({ ok: false, error: { code: 'FORBIDDEN' } });
  });
});
