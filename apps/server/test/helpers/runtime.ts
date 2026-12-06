import { createRawQl, MemoryAdapter } from 'raw_lib';

import { createSayinAuth } from '../../src/infrastructure/auth.js';
import type { Database } from '../../src/infrastructure/db.js';
import { createSayinRawly } from '../../src/interfaces/rawly/bootstrap.js';

export function memoryRuntime() {
  const db = createRawQl({ adapter: new MemoryAdapter() });
  const database: Database = {
    db,
    async ping() {},
    async close() {},
  };
  const auth = createSayinAuth(database, 'test-auth-secret-at-least-16-bytes-long');
  const rawly = createSayinRawly({ database, auth });
  return { database, auth, rawly };
}
