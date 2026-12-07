#!/usr/bin/env node
//
// Cross-platform entry point for the local Postgres setup. Uses PowerShell on
// Windows and bash everywhere else. Run with `pnpm db:local`.

import { spawn } from 'node:child_process';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const isWindows = process.platform === 'win32';

function run(command, args) {
  return new Promise((resolve, reject) => {
    const child = spawn(command, args, {
      stdio: 'inherit',
      env: process.env,
    });
    child.on('error', reject);
    child.on('exit', (code, signal) => {
      if (signal) {
        process.kill(process.pid, signal);
        return;
      }
      resolve(code ?? 1);
    });
  });
}

async function main() {
  if (isWindows) {
    const script = join(here, 'setup-local-db.ps1');
    const args = ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script];
    try {
      return await run('powershell.exe', args);
    } catch {
      return await run('pwsh', args);
    }
  }
  return run('bash', [join(here, 'setup-local-db.sh')]);
}

main()
  .then((code) => process.exit(code))
  .catch((error) => {
    console.error(error instanceof Error ? error.message : error);
    process.exit(1);
  });
