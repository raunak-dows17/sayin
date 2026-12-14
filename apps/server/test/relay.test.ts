import { RawlyNotificationHub, rawlyHandler } from 'raw_lib/rawly';
import { describe, expect, it } from 'vitest';

import { MemoryRelayQueue } from '../src/application/relay.js';
import { createSayinRawly } from '../src/interfaces/rawly/bootstrap.js';
import { memoryRuntime } from './helpers/runtime.js';

const PASSWORD = 'correct horse battery';
const KEY = Buffer.alloc(32, 7).toString('base64');
const ALICE_FINGERPRINT = Buffer.alloc(32, 1).toString('base64');
const BOB_FINGERPRINT = Buffer.alloc(32, 2).toString('base64');

type CallResult = { ok: boolean; data?: unknown; error?: { code?: string } };

function device(id: string, fingerprint: string) {
  return {
    deviceId: id,
    platform: 'ios' as const,
    signingPublicKey: KEY,
    agreementPublicKey: KEY,
    keyFingerprint: fingerprint,
  };
}

async function call(
  handler: (request: Request) => Promise<Response>,
  token: string,
  deviceId: string,
  target: string,
  input?: unknown,
): Promise<CallResult> {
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
              target === 'Device:register' ||
              target === 'Contact:request' ||
              target === 'Contact:accept' ||
              target === 'Relay:send' ||
              target === 'Relay:ack' ||
              target === 'Relay:receipt' ||
              target === 'Relay:receiptAck' ||
              target === 'Relay:typing'
                ? 'action'
                : 'read',
            target,
            ...(input === undefined ? {} : { input }),
          },
        ],
      }),
    }),
  );
  const body = (await response.json()) as { results: Record<string, CallResult> };
  const result = body.results[target];
  if (!result) throw new Error(`missing result for ${target}`);
  return result;
}

function envelopeFor(input: {
  id: string;
  fromUserId: string;
  fromDeviceId: string;
  fingerprint: string;
  toUserId: string;
  toDeviceId: string;
}) {
  return {
    v: 1 as const,
    id: input.id,
    chatId: 'chat-1',
    sender: {
      userId: input.fromUserId,
      deviceId: input.fromDeviceId,
      keyFingerprint: input.fingerprint,
    },
    sentAt: '2026-01-01T00:00:00.000Z',
    payload: {
      nonce: 'bm9uY2U=',
      ciphertext: 'Y2lwaGVy',
      mac: 'bWFj',
    },
    wraps: [
      {
        userId: input.toUserId,
        deviceId: input.toDeviceId,
        ephemeralPublicKey: KEY,
        salt: 'c2FsdA==',
        nonce: 'bm9uY2U=',
        ciphertext: 'd3JhcA==',
        mac: 'bWFj',
      },
    ],
    signature: 'c2ln',
  };
}

describe('relay', () => {
  it('queues ciphertext envelopes and acks them', async () => {
    const { database, auth } = memoryRuntime();
    const relay = new MemoryRelayQueue();
    const notifications = new RawlyNotificationHub();
    const rawly = createSayinRawly({ database, auth, relay, notifications });
    const handler = rawlyHandler({ rawly });

    const alice = await auth.register({
      email: 'relay-alice@example.com',
      username: 'relayalice',
      password: PASSWORD,
      device: { deviceId: 'relay-alice-device' },
    });
    const bob = await auth.register({
      email: 'relay-bob@example.com',
      username: 'relaybob',
      password: PASSWORD,
      device: { deviceId: 'relay-bob-device' },
    });
    if (!alice.ok || !bob.ok) throw new Error('registration failed');

    const aliceFingerprint = ALICE_FINGERPRINT;
    const bobFingerprint = BOB_FINGERPRINT;
    expect(
      await call(handler, alice.data.accessToken, 'relay-alice-device', 'Device:register', {
        ...device('relay-alice-device', aliceFingerprint),
      }),
    ).toMatchObject({ ok: true });
    expect(
      await call(handler, bob.data.accessToken, 'relay-bob-device', 'Device:register', {
        ...device('relay-bob-device', bobFingerprint),
      }),
    ).toMatchObject({ ok: true });

    await call(handler, alice.data.accessToken, 'relay-alice-device', 'Contact:request', {
      username: 'relaybob',
    });
    await call(handler, bob.data.accessToken, 'relay-bob-device', 'Contact:accept', {
      userId: alice.data.user.id,
    });

    const publicDevices = await call(
      handler,
      alice.data.accessToken,
      'relay-alice-device',
      'Device:public',
      { userId: bob.data.user.id },
    );
    expect(publicDevices).toMatchObject({
      ok: true,
      data: [{ deviceId: 'relay-bob-device', keyFingerprint: bobFingerprint }],
    });

    const subscription = await notifications.subscribe([`user:${bob.data.user.id}`]);
    const events = subscription.events[Symbol.asyncIterator]();

    const envelope = envelopeFor({
      id: 'envelope-1',
      fromUserId: alice.data.user.id,
      fromDeviceId: 'relay-alice-device',
      fingerprint: aliceFingerprint,
      toUserId: bob.data.user.id,
      toDeviceId: 'relay-bob-device',
    });
    expect(
      await call(handler, alice.data.accessToken, 'relay-alice-device', 'Relay:send', {
        toUserId: bob.data.user.id,
        envelope,
      }),
    ).toMatchObject({ ok: true });

    const notification = await events.next();
    expect(notification.value?.data).toMatchObject({ type: 'message' });
    await subscription.close();

    const pending = await call(handler, bob.data.accessToken, 'relay-bob-device', 'Relay:pending', {
      limit: 10,
    });
    expect(pending).toMatchObject({
      ok: true,
      data: { envelopes: [{ id: 'envelope-1' }] },
    });

    expect(
      await call(handler, bob.data.accessToken, 'relay-bob-device', 'Relay:ack', {
        envelopeIds: ['envelope-1'],
      }),
    ).toMatchObject({ ok: true, data: { removed: 1 } });

    const empty = await call(handler, bob.data.accessToken, 'relay-bob-device', 'Relay:pending');
    expect(empty).toMatchObject({ ok: true, data: { envelopes: [] } });

    expect(
      await call(handler, bob.data.accessToken, 'relay-bob-device', 'Relay:receipt', {
        toUserId: alice.data.user.id,
        envelopeId: 'envelope-1',
        chatId: 'chat-1',
        type: 'delivered',
      }),
    ).toMatchObject({ ok: true });

    const receipts = await call(
      handler,
      alice.data.accessToken,
      'relay-alice-device',
      'Relay:receipts',
    );
    const receipt = (receipts.data as { receipts: { id: string }[] }).receipts[0];
    expect(receipt).toBeDefined();
    expect(
      await call(handler, alice.data.accessToken, 'relay-alice-device', 'Relay:receiptAck', {
        receiptIds: [receipt?.id],
      }),
    ).toMatchObject({ ok: true, data: { removed: 1 } });

    await call(handler, bob.data.accessToken, 'relay-bob-device', 'Relay:typing', {
      toUserId: alice.data.user.id,
      typing: true,
    });
    expect(
      await call(handler, alice.data.accessToken, 'relay-alice-device', 'Relay:typingStatus', {
        peerUserId: bob.data.user.id,
      }),
    ).toMatchObject({ ok: true, data: { typing: true } });

    await call(handler, bob.data.accessToken, 'relay-bob-device', 'Relay:typing', {
      toUserId: alice.data.user.id,
      typing: false,
    });
    expect(
      await call(handler, alice.data.accessToken, 'relay-alice-device', 'Relay:typingStatus', {
        peerUserId: bob.data.user.id,
      }),
    ).toMatchObject({ ok: true, data: { typing: false } });
  });

  it('rejects spoofed senders and non-contacts', async () => {
    const { database, auth } = memoryRuntime();
    const rawly = createSayinRawly({ database, auth });
    const handler = rawlyHandler({ rawly });

    const alice = await auth.register({
      email: 'relay2-alice@example.com',
      username: 'relay2alice',
      password: PASSWORD,
      device: { deviceId: 'relay2-alice-device' },
    });
    const bob = await auth.register({
      email: 'relay2-bob@example.com',
      username: 'relay2bob',
      password: PASSWORD,
      device: { deviceId: 'relay2-bob-device' },
    });
    if (!alice.ok || !bob.ok) throw new Error('registration failed');

    await call(handler, alice.data.accessToken, 'relay2-alice-device', 'Device:register', {
      ...device('relay2-alice-device', ALICE_FINGERPRINT),
    });
    await call(handler, bob.data.accessToken, 'relay2-bob-device', 'Device:register', {
      ...device('relay2-bob-device', BOB_FINGERPRINT),
    });

    expect(
      await call(handler, alice.data.accessToken, 'relay2-alice-device', 'Relay:typing', {
        toUserId: bob.data.user.id,
        typing: true,
      }),
    ).toMatchObject({ ok: false, error: { code: 'FORBIDDEN' } });

    const hiddenDevices = await call(
      handler,
      alice.data.accessToken,
      'relay2-alice-device',
      'Device:public',
      { userId: bob.data.user.id },
    );
    expect(hiddenDevices).toMatchObject({ ok: false, error: { code: 'FORBIDDEN' } });

    const envelope = envelopeFor({
      id: 'envelope-2',
      fromUserId: bob.data.user.id,
      fromDeviceId: 'relay2-alice-device',
      fingerprint: ALICE_FINGERPRINT,
      toUserId: bob.data.user.id,
      toDeviceId: 'relay2-bob-device',
    });
    const spoofed = await call(
      handler,
      alice.data.accessToken,
      'relay2-alice-device',
      'Relay:send',
      { toUserId: bob.data.user.id, envelope },
    );
    expect(spoofed).toMatchObject({ ok: false, error: { code: 'FORBIDDEN' } });

    const notConnected = await call(
      handler,
      alice.data.accessToken,
      'relay2-alice-device',
      'Relay:send',
      {
        toUserId: bob.data.user.id,
        envelope: envelopeFor({
          id: 'envelope-3',
          fromUserId: alice.data.user.id,
          fromDeviceId: 'relay2-alice-device',
          fingerprint: ALICE_FINGERPRINT,
          toUserId: bob.data.user.id,
          toDeviceId: 'relay2-bob-device',
        }),
      },
    );
    expect(notConnected).toMatchObject({ ok: false, error: { code: 'FORBIDDEN' } });
  });

  it('quarantines envelopes after repeated delivery attempts', async () => {
    const queue = new MemoryRelayQueue();
    await queue.push(
      'bob',
      envelopeFor({
        id: 'envelope-dead',
        fromUserId: 'alice',
        fromDeviceId: 'alice-device',
        fingerprint: ALICE_FINGERPRINT,
        toUserId: 'bob',
        toDeviceId: 'bob-device',
      }),
    );

    for (let attempt = 0; attempt < 8; attempt++) {
      const pending = await queue.pending('bob', 10, 8);
      expect(pending.envelopes.map((item) => item.id)).toEqual(['envelope-dead']);
      expect(pending.dead).toHaveLength(0);
    }

    const quarantined = await queue.pending('bob', 10, 8);
    expect(quarantined.envelopes).toHaveLength(0);
    expect(quarantined.dead.map((item) => item.id)).toEqual(['envelope-dead']);
    expect(await queue.ack('bob', ['envelope-dead'])).toBe(1);
    expect((await queue.pending('bob', 10, 8)).dead).toHaveLength(0);
  });
});
