import { describe, expect, it } from 'vitest';

import { createSayinAuth } from '../src/infrastructure/auth.js';
import { createDatabase } from '../src/infrastructure/db.js';

const connectionString = process.env.DATABASE_URL;

describe.skipIf(!connectionString)('Postgres auth integration', () => {
  it('creates a user and logs in through the raw_lib auth service', async () => {
    if (!connectionString) return;
    const database = await createDatabase(connectionString);
    try {
      const auth = createSayinAuth(database, 'postgres-test-secret-at-least-16-bytes');
      const email = `pg-${Date.now()}@example.com`;
      const registered = await auth.register({
        email,
        username: `pg${Date.now()}`,
        password: 'correct horse battery',
      });
      expect(registered.ok).toBe(true);

      const login = await auth.login.password({
        identifier: email,
        password: 'correct horse battery',
      });
      expect(login.ok).toBe(true);
      if (login.ok) expect(login.data.user.email).toBe(email);
    } finally {
      await database.close();
    }
  });
});
