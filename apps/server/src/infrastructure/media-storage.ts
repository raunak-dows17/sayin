import { createHash, randomUUID } from 'node:crypto';
import { mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { dirname, join, resolve } from 'node:path';

export interface MediaStorage {
  put(bytes: Buffer): Promise<{ key: string; sha256: string }>;
  get(key: string): Promise<Buffer>;
  delete(key: string): Promise<void>;
}

/** Local development storage. Replace with object storage in production. */
export class FileMediaStorage implements MediaStorage {
  private readonly root: string;

  constructor(root: string) {
    this.root = resolve(root);
  }

  private pathFor(key: string): string {
    if (!/^[a-f0-9-]{36}$/.test(key)) {
      throw new Error('Invalid media storage key');
    }
    return join(this.root, key.slice(0, 2), key);
  }

  async put(bytes: Buffer): Promise<{ key: string; sha256: string }> {
    const key = randomUUID();
    const path = this.pathFor(key);
    await mkdir(dirname(path), { recursive: true });
    await writeFile(path, bytes, { mode: 0o600 });
    return { key, sha256: createHash('sha256').update(bytes).digest('hex') };
  }

  async get(key: string): Promise<Buffer> {
    return readFile(this.pathFor(key));
  }

  async delete(key: string): Promise<void> {
    await rm(this.pathFor(key), { force: true });
  }
}

/** In-memory storage for tests. */
export class MemoryMediaStorage implements MediaStorage {
  private readonly objects = new Map<string, Buffer>();

  async put(bytes: Buffer): Promise<{ key: string; sha256: string }> {
    const key = randomUUID();
    this.objects.set(key, Buffer.from(bytes));
    return { key, sha256: createHash('sha256').update(bytes).digest('hex') };
  }

  async get(key: string): Promise<Buffer> {
    const value = this.objects.get(key);
    if (!value) throw new Error('Media not found');
    return Buffer.from(value);
  }

  async delete(key: string): Promise<void> {
    this.objects.delete(key);
  }
}
