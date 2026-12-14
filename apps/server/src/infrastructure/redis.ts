import type { MessageEnvelopeV1, RelayReceipt } from '@sayin/contracts';
import { Redis } from 'ioredis';

import type { PendingRelayEnvelopes, RelayQueue } from '../application/relay.js';

export function createRedis(url: string): Redis {
  return new Redis(url, {
    lazyConnect: true,
    maxRetriesPerRequest: 2,
    enableOfflineQueue: false,
  });
}

const RELAY_TTL_SECONDS = 7 * 24 * 60 * 60;

/** Redis sorted-set queue of ciphertext envelopes for offline devices. */
export class RedisRelayQueue implements RelayQueue {
  constructor(private readonly redis: Redis) {}

  private key(userId: string): string {
    return `relay:queue:${userId}`;
  }

  private attemptsKey(userId: string): string {
    return `relay:attempts:${userId}`;
  }

  async push(userId: string, envelope: MessageEnvelopeV1): Promise<void> {
    const key = this.key(userId);
    await this.redis
      .multi()
      .hdel(this.attemptsKey(userId), envelope.id)
      .zadd(key, Date.now(), JSON.stringify(envelope))
      .expire(key, RELAY_TTL_SECONDS)
      .exec();
  }

  async pending(userId: string, limit: number, maxAttempts = 8): Promise<PendingRelayEnvelopes> {
    const members = await this.redis.zrange(this.key(userId), 0, limit - 1);
    const parsed = members.flatMap((member) => {
      try {
        return [JSON.parse(member) as MessageEnvelopeV1];
      } catch {
        return [];
      }
    });
    const envelopes: MessageEnvelopeV1[] = [];
    const dead: MessageEnvelopeV1[] = [];
    if (parsed.length === 0) return { envelopes, dead };

    const attemptsKey = this.attemptsKey(userId);
    const pipeline = this.redis.multi();
    for (const envelope of parsed) {
      pipeline.hincrby(attemptsKey, envelope.id, 1);
    }
    pipeline.expire(attemptsKey, RELAY_TTL_SECONDS);
    const results = await pipeline.exec();

    parsed.forEach((envelope, index) => {
      const raw = results?.[index]?.[1];
      const attempts = typeof raw === 'number' ? raw : Number(raw ?? 0);
      if (attempts > maxAttempts) {
        dead.push(envelope);
      } else {
        envelopes.push(envelope);
      }
    });
    return { envelopes, dead };
  }

  async ack(userId: string, envelopeIds: string[]): Promise<number> {
    const key = this.key(userId);
    const wanted = new Set(envelopeIds);
    const members = await this.redis.zrange(key, 0, -1);
    const matched = members.filter((member) => {
      try {
        return wanted.has((JSON.parse(member) as MessageEnvelopeV1).id);
      } catch {
        return false;
      }
    });
    if (matched.length === 0) return 0;
    const removed = await this.redis.zrem(key, ...matched);
    await this.redis.hdel(this.attemptsKey(userId), ...wanted);
    return removed;
  }

  private receiptKey(userId: string): string {
    return `relay:receipts:${userId}`;
  }

  async pushReceipt(userId: string, receipt: RelayReceipt): Promise<void> {
    const key = this.receiptKey(userId);
    await this.redis
      .multi()
      .zadd(key, Date.now(), JSON.stringify(receipt))
      .expire(key, RELAY_TTL_SECONDS)
      .exec();
  }

  async pendingReceipts(userId: string, limit: number): Promise<RelayReceipt[]> {
    const members = await this.redis.zrange(this.receiptKey(userId), 0, limit - 1);
    return members.flatMap((member) => {
      try {
        return [JSON.parse(member) as RelayReceipt];
      } catch {
        return [];
      }
    });
  }

  async ackReceipts(userId: string, receiptIds: string[]): Promise<number> {
    const key = this.receiptKey(userId);
    const wanted = new Set(receiptIds);
    const members = await this.redis.zrange(key, 0, -1);
    const matched = members.filter((member) => {
      try {
        return wanted.has((JSON.parse(member) as RelayReceipt).id);
      } catch {
        return false;
      }
    });
    if (matched.length === 0) return 0;
    return this.redis.zrem(key, ...matched);
  }
}
