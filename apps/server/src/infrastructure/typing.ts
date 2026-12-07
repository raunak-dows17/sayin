import type { Redis } from 'ioredis';

export interface TypingService {
  set(userId: string, peerUserId: string, typing: boolean, ttlSeconds?: number): Promise<void>;
  isTyping(userId: string, peerUserId: string): Promise<boolean>;
}

const DEFAULT_TTL_SECONDS = 6;

/** In-process typing state for tests and single-instance development. */
export class MemoryTypingService implements TypingService {
  private readonly expires = new Map<string, number>();

  async set(
    userId: string,
    peerUserId: string,
    typing: boolean,
    ttlSeconds = DEFAULT_TTL_SECONDS,
  ): Promise<void> {
    const key = `${peerUserId}:${userId}`;
    if (!typing) {
      this.expires.delete(key);
      return;
    }
    this.expires.set(key, Date.now() + ttlSeconds * 1000);
  }

  async isTyping(userId: string, peerUserId: string): Promise<boolean> {
    const key = `${userId}:${peerUserId}`;
    const expiry = this.expires.get(key);
    if (expiry === undefined) return false;
    if (expiry <= Date.now()) {
      this.expires.delete(key);
      return false;
    }
    return true;
  }
}

/** Redis typing indicators with a short server-side TTL. */
export class RedisTypingService implements TypingService {
  constructor(private readonly redis: Redis) {}

  private key(userId: string, peerUserId: string): string {
    return `typing:${userId}:${peerUserId}`;
  }

  async set(
    userId: string,
    peerUserId: string,
    typing: boolean,
    ttlSeconds = DEFAULT_TTL_SECONDS,
  ): Promise<void> {
    const key = this.key(peerUserId, userId);
    if (!typing) {
      await this.redis.del(key);
      return;
    }
    await this.redis.setex(key, ttlSeconds, '1');
  }

  async isTyping(userId: string, peerUserId: string): Promise<boolean> {
    return (await this.redis.exists(this.key(userId, peerUserId))) === 1;
  }
}
