import { createRawQl } from 'raw_lib';
import { postgres } from 'raw_lib/postgres';

export type Database = {
  db: ReturnType<typeof createRawQl>;
  ping(): Promise<void>;
  close(): Promise<void>;
};

/** Creates the Postgres-backed RawQL engine used by auth and app entities. */
export async function createDatabase(connectionString: string): Promise<Database> {
  const adapter = postgres({ connectionString });
  await adapter.connect();
  return {
    db: createRawQl({ adapter }),
    async ping() {
      await adapter.connect();
    },
    async close() {
      await adapter.close();
    },
  };
}
