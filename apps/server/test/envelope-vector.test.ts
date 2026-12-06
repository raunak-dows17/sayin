import {
  createDecipheriv,
  createPrivateKey,
  createPublicKey,
  diffieHellman,
  hkdfSync,
  verify,
} from 'node:crypto';
import { readFileSync } from 'node:fs';

import { describe, expect, it } from 'vitest';

const X25519_PKCS8_PREFIX = Buffer.from('302e020100300506032b656e04220420', 'hex');
const X25519_SPKI_PREFIX = Buffer.from('302a300506032b656e032100', 'hex');
const ED25519_SPKI_PREFIX = Buffer.from('302a300506032b6570032100', 'hex');

type Json = Record<string, unknown>;

function stable(value: unknown): string {
  if (Array.isArray(value)) {
    return `[${value.map(stable).join(',')}]`;
  }
  if (value && typeof value === 'object') {
    const record = value as Json;
    return `{${Object.keys(record)
      .sort()
      .map((key) => `${JSON.stringify(key)}:${stable(record[key])}`)
      .join(',')}}`;
  }
  return JSON.stringify(value);
}

function unsignedEnvelope(envelope: Json): Json {
  return {
    v: envelope.v,
    id: envelope.id,
    chatId: envelope.chatId,
    sender: envelope.sender,
    sentAt: envelope.sentAt,
    payload: envelope.payload,
    wraps: envelope.wraps,
  };
}

function decrypt(ciphertext: string, nonce: string, mac: string, key: Buffer, aad: string): Buffer {
  const decipher = createDecipheriv('aes-256-gcm', key, Buffer.from(nonce, 'base64'));
  decipher.setAAD(Buffer.from(aad));
  decipher.setAuthTag(Buffer.from(mac, 'base64'));
  return Buffer.concat([decipher.update(Buffer.from(ciphertext, 'base64')), decipher.final()]);
}

describe('envelope known-answer vector', () => {
  it('verifies and opens the Dart-generated envelope', () => {
    const fixture = JSON.parse(
      readFileSync(
        new URL('../../../packages/contracts/test-vectors/envelope-v1.json', import.meta.url),
        'utf8',
      ),
    ) as Json;
    const envelope = fixture.envelope as Json;
    const sender = fixture.sender as Json;
    const recipient = fixture.recipient as Json;
    const wrap = (envelope.wraps as Json[])[0];
    if (!wrap) throw new Error('vector has no wrap');

    const signingKey = createPublicKey({
      key: Buffer.concat([
        ED25519_SPKI_PREFIX,
        Buffer.from(sender.signingPublicKey as string, 'base64'),
      ]),
      format: 'der',
      type: 'spki',
    });
    const signed = Buffer.from(`sayin-signature-v1|${stable(unsignedEnvelope(envelope))}`);
    expect(
      verify(null, signed, signingKey, Buffer.from(envelope.signature as string, 'base64')),
    ).toBe(true);

    const recipientKey = createPrivateKey({
      key: Buffer.concat([
        X25519_PKCS8_PREFIX,
        Buffer.from(recipient.agreementPrivateKey as string, 'base64'),
      ]),
      format: 'der',
      type: 'pkcs8',
    });
    const ephemeralKey = createPublicKey({
      key: Buffer.concat([
        X25519_SPKI_PREFIX,
        Buffer.from(wrap.ephemeralPublicKey as string, 'base64'),
      ]),
      format: 'der',
      type: 'spki',
    });
    const shared = diffieHellman({
      privateKey: recipientKey,
      publicKey: ephemeralKey,
    });
    const wrapKey = Buffer.from(
      hkdfSync(
        'sha256',
        shared,
        Buffer.from(wrap.salt as string, 'base64'),
        Buffer.from('sayin-wrap-v1'),
        32,
      ),
    );
    const contentKey = decrypt(
      wrap.ciphertext as string,
      wrap.nonce as string,
      wrap.mac as string,
      wrapKey,
      `sayin-wrap-v1|${wrap.userId}|${wrap.deviceId}|${wrap.ephemeralPublicKey}`,
    );
    const payload = envelope.payload as Json;
    const clear = decrypt(
      payload.ciphertext as string,
      payload.nonce as string,
      payload.mac as string,
      contentKey,
      `sayin-payload-v1|${envelope.chatId}|${(envelope.sender as Json).userId}|${envelope.id}|${envelope.sentAt}`,
    );
    expect(JSON.parse(clear.toString('utf8'))).toEqual({
      type: 'text',
      body: fixture.plaintext,
    });
  });
});
