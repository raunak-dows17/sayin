import type { Redis } from 'ioredis';

export interface PresenceService {
  set(userId: string, ttlSeconds: number): Promise<void>;
  online(userIds: string[]): Promise<string[]>;
}

/** In-process presence for tests and single-instance development. */
export class MemoryPresenceService implements PresenceService {
  private readonly expires = new Map<string, number>();

  async set(userId: string, ttlSeconds: number): Promise<void> {
    this.expires.set(userId, Date.now() + ttlSeconds * 1000);
  }

  async online(userIds: string[]): Promise<string[]> {
    const now = Date.now();
    return userIds.filter((id) => {
      const expiry = this.expires.get(id);
      if (expiry === undefined) return false;
      if (expiry <= now) {
        this.expires.delete(id);
        return false;
      }
      return true;
    });
  }
}

/** Redis presence with server-side TTL. */
export class RedisPresenceService implements PresenceService {
  constructor(private readonly redis: Redis) {}

  async set(userId: string, ttlSeconds: number): Promise<void> {
    await this.redis.setex(`presence:${userId}`, ttlSeconds, '1');
  }

  async online(userIds: string[]): Promise<string[]> {
    if (userIds.length === 0) return [];
    const values = await this.redis.mget(userIds.map((id) => `presence:${id}`));
    return userIds.filter((_, index) => values[index] !== null);
  }
}
