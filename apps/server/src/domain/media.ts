export type MediaKind = 'avatar' | 'chat';

export type MediaRecord = {
  id: string;
  ownerUserId: string;
  kind: MediaKind;
  mimeType: string;
  size: number;
  sha256: string;
  storageKey: string;
  recipientUserIds?: string[];
  createdAt: string;
};
