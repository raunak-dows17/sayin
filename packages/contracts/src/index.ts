/**
 * Shared wire contract for Sayin.
 *
 * The server never sees plaintext chat content. These types describe only the
 * envelopes and metadata that cross the wire.
 */

export const SAYIN_PROTOCOL_VERSION = 1 as const;

export const SAYIN_CHANNELS = {
  user: (userId: string) => `user:${userId}`,
} as const;

export const RAWLY_TARGETS = {
  systemPing: 'System:ping',
  systemTicks: 'System:ticks',
  userMe: 'User:me',
  userSearch: 'User:search',
  profileUpdate: 'Profile:update',
  contactList: 'Contact:list',
  contactRequest: 'Contact:request',
  contactAccept: 'Contact:accept',
  contactDecline: 'Contact:decline',
  contactRemove: 'Contact:remove',
  blockAdd: 'Block:add',
  blockRemove: 'Block:remove',
  deviceList: 'Device:list',
  devicePublic: 'Device:public',
  deviceRegister: 'Device:register',
  deviceRevoke: 'Device:revoke',
  keyBackupGet: 'KeyBackup:get',
  keyBackupPut: 'KeyBackup:put',
  relaySend: 'Relay:send',
  relayPending: 'Relay:pending',
  relayAck: 'Relay:ack',
  relayReceipt: 'Relay:receipt',
  relayReceipts: 'Relay:receipts',
  relayReceiptAck: 'Relay:receiptAck',
  relayTyping: 'Relay:typing',
  relayTypingStatus: 'Relay:typingStatus',
  presenceSet: 'Presence:set',
  presenceWatch: 'Presence:watch',
} as const;

export type RawlyTarget = (typeof RAWLY_TARGETS)[keyof typeof RAWLY_TARGETS];

export type DevicePlatform = 'ios' | 'android' | 'web' | 'macos' | 'windows' | 'linux';

/** Public device material. Private keys never leave the client. */
export type DevicePublicKeys = {
  deviceId: string;
  platform: DevicePlatform;
  name?: string;
  signingPublicKey: string;
  agreementPublicKey: string;
  keyFingerprint: string;
  createdAt: string;
};

/** Opaque encrypted backup of the device's private key material. */
export type EncryptedKeyBackup = {
  v: 1;
  kdf: 'argon2id';
  salt: string;
  memoryKiB: number;
  iterations: number;
  parallelism: number;
  nonce: string;
  ciphertext: string;
  mac: string;
  updatedAt: string;
};

/** One content-key wrap for a recipient device. */
export type WrappedContentKey = {
  userId: string;
  deviceId: string;
  ephemeralPublicKey: string;
  salt: string;
  nonce: string;
  ciphertext: string;
  mac: string;
};

/** End-to-end encrypted message envelope. */
export type MessageEnvelopeV1 = {
  v: 1;
  id: string;
  chatId: string;
  sender: {
    userId: string;
    deviceId: string;
    keyFingerprint: string;
  };
  sentAt: string;
  payload: {
    nonce: string;
    ciphertext: string;
    mac: string;
  };
  wraps: WrappedContentKey[];
  signature: string;
};

export type RelaySendInput = {
  toUserId: string;
  envelope: MessageEnvelopeV1;
};

export type RelayPendingResult = {
  envelopes: MessageEnvelopeV1[];
  cursor?: string;
};

export type RelayReceipt = {
  id: string;
  envelopeId: string;
  chatId: string;
  fromUserId: string;
  toUserId: string;
  type: 'delivered' | 'read';
  at: string;
};

export type RelayReceiptInput = {
  toUserId: string;
  envelopeId: string;
  chatId: string;
  type: 'delivered' | 'read';
  at?: string;
};

export type RelayTypingInput = {
  toUserId: string;
  typing: boolean;
};

export type ApiErrorShape = {
  error: {
    code: string;
    message: string;
    details?: unknown;
  };
};
