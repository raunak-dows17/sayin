import { defineConfig } from 'vitest/config';

export default defineConfig({
  test: {
    environment: 'node',
    globals: true,
    fileParallelism: false,
    restoreMocks: true,
    server: {
      deps: {
        external: [/node_modules/],
      },
    },
  },
});
