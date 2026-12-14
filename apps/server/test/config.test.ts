import { describe, expect, it } from 'vitest';

import { loadConfig } from '../src/config/env.js';

const production = {
  NODE_ENV: 'production',
  DATABASE_URL: 'postgres://sayin:sayin@db:5432/sayin',
  REDIS_URL: 'redis://redis:6379',
};

describe('config', () => {
  it('rejects a short production auth secret', () => {
    expect(() => loadConfig({ ...production, AUTH_SECRET: 'too-short' })).toThrow(
      'AUTH_SECRET must be at least 32 characters',
    );
  });

  it('accepts a long production auth secret', () => {
    const config = loadConfig({
      ...production,
      AUTH_SECRET: 'a'.repeat(32),
    });
    expect(config.nodeEnv).toBe('production');
  });
});
