import type { Redis } from 'ioredis';

export interface PresenceService {
  set(userId: string, ttlSeconds: number): Promise<void>;
  online(userIds: string[]): Promise<string[]>;
  lastSeen(userIds: string[]): Promise<Record<string, string>>;
}

const LAST_SEEN_TTL_SECONDS = 30 * 24 * 60 * 60;

/** In-process presence for tests and single-instance development. */
export class MemoryPresenceService implements PresenceService {
  private readonly expires = new Map<string, number>();
  private readonly seen = new Map<string, string>();

  async set(userId: string, ttlSeconds: number): Promise<void> {
    this.expires.set(userId, Date.now() + ttlSeconds * 1000);
    this.seen.set(userId, new Date().toISOString());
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

  async lastSeen(userIds: string[]): Promise<Record<string, string>> {
    const result: Record<string, string> = {};
    for (const id of userIds) {
      const value = this.seen.get(id);
      if (value) result[id] = value;
    }
    return result;
  }
}

/** Redis presence with server-side TTL. */
export class RedisPresenceService implements PresenceService {
  constructor(private readonly redis: Redis) {}

  async set(userId: string, ttlSeconds: number): Promise<void> {
    const now = new Date().toISOString();
    await this.redis
      .multi()
      .setex(`presence:${userId}`, ttlSeconds, '1')
      .set(`presence:seen:${userId}`, now, 'EX', LAST_SEEN_TTL_SECONDS)
      .exec();
  }

  async online(userIds: string[]): Promise<string[]> {
    if (userIds.length === 0) return [];
    const values = await this.redis.mget(userIds.map((id) => `presence:${id}`));
    return userIds.filter((_, index) => values[index] !== null);
  }

  async lastSeen(userIds: string[]): Promise<Record<string, string>> {
    if (userIds.length === 0) return {};
    const values = await this.redis.mget(userIds.map((id) => `presence:seen:${id}`));
    const result: Record<string, string> = {};
    for (let index = 0; index < userIds.length; index++) {
      const id = userIds[index];
      const value = values[index];
      if (id && value) result[id] = value;
    }
    return result;
  }
}
