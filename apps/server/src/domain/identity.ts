export type DeviceRecord = {
  userId: string;
  deviceId: string;
  platform: 'ios' | 'android' | 'web' | 'macos' | 'windows' | 'linux';
  name?: string;
  signingPublicKey: string;
  agreementPublicKey: string;
  keyFingerprint: string;
  createdAt: string;
  updatedAt: string;
  revokedAt?: string | null;
};

export type ProfileRecord = {
  userId: string;
  displayName?: string;
  avatarMediaId?: string;
  createdAt: string;
  updatedAt: string;
};

export type KeyBackupRecord = {
  userId: string;
  deviceId: string;
  backup: Record<string, unknown>;
  updatedAt: string;
};
