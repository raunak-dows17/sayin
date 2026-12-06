import type { Auth } from 'raw_lib/auth';
import { createAuth } from 'raw_lib/auth';

import type { Database } from '../infrastructure/db.js';

export function createSayinAuth(database: Database, secret: string): Auth {
  return createAuth({
    db: database.db,
    secret,
    accessTtl: '15m',
    refreshTtl: '30d',
    password: { minLength: 8 },
  });
}
