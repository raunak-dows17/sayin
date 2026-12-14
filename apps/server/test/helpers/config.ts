import type { AppConfig } from '../../src/config/env.js';

export function testConfig(overrides: Partial<AppConfig> = {}): AppConfig {
  return {
    nodeEnv: 'test',
    port: 0,
    logLevel: 'silent',
    databaseUrl: 'postgres://sayin:sayin@127.0.0.1:5432/sayin_test',
    redisUrl: 'redis://127.0.0.1:6379/15',
    authSecret: 'test-auth-secret-at-least-16-bytes-long',
    corsOrigins: [],
    relayTtlSeconds: 3600,
    mediaDir: 'data/test-media',
    presencePollMs: 15000,
    ...overrides,
  };
}
