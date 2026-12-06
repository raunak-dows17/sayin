import { RAWLY_TARGETS } from '@sayin/contracts';
import { createRawQl, MemoryAdapter } from 'raw_lib';
import type { Rawly } from 'raw_lib/rawly';
import { createRawly } from 'raw_lib/rawly';

const sleep = (ms: number): Promise<void> => new Promise((resolve) => setTimeout(resolve, ms));

/**
 * M0 bootstrap only. M1 replaces the memory adapter with PostgreSQL and adds
 * the real account/contact/relay handlers.
 */
export function createM0Rawly(): Rawly {
  const db = createRawQl({ adapter: new MemoryAdapter() });

  return createRawly({
    db,
    handlers: {
      [RAWLY_TARGETS.systemPing]: () => ({
        ok: true,
        service: 'sayin-server',
        now: new Date().toISOString(),
      }),
      [RAWLY_TARGETS.systemTicks]: {
        kind: 'stream',
        description: 'Streaming adapter smoke target',
        handler: async function* () {
          for (let tick = 0; tick < 3; tick++) {
            yield { tick };
            await sleep(10);
          }
        },
      },
    },
  });
}
