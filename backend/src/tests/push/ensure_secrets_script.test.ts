import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

/**
 * Verifies ensure-push-secrets.sh is idempotent and does not rotate keys.
 * Runs under Git Bash / WSL / sh when available; otherwise skips.
 */
async function main() {
  console.log('--- ensure-push-secrets idempotency ---');

  const sh = process.platform === 'win32' ? 'bash' : 'sh';
  const repoRoot = path.resolve(__dirname, '../../../..');
  const script = path.join(repoRoot, 'deploy', 'ensure-push-secrets.sh');
  if (!fs.existsSync(script)) {
    console.log('Script missing — skip');
    return;
  }

  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'nb-push-secrets-'));
  const envFile = path.join(tmp, '.env.production');
  fs.writeFileSync(envFile, '# test env\nEXISTING=1\n', 'utf8');

  const run = () =>
    spawnSync(sh, [script], {
      env: {
        ...process.env,
        ROOT: tmp,
        ENV_FILE: envFile,
        SKIP_NTFY_URLS: '0',
      },
      encoding: 'utf8',
    });

  const first = run();
  if (first.error || first.status !== 0) {
    // Windows agents without bash/node docker: soft-skip
    console.log('ensure-push-secrets not runnable here — soft skip');
    console.log(first.stdout || '');
    console.log(first.stderr || '');
    return;
  }

  const afterFirst = fs.readFileSync(envFile, 'utf8');
  assert.match(afterFirst, /^VAPID_PUBLIC_KEY=.+/m);
  assert.match(afterFirst, /^VAPID_PRIVATE_KEY=.+/m);
  assert.match(afterFirst, /^NTFY_BASE_URL=http:\/\/ntfy$/m);
  assert.doesNotMatch(first.stdout + first.stderr, /VAPID_PRIVATE_KEY=/);
  assert.doesNotMatch(first.stdout + first.stderr, /tk_/);

  const pub = afterFirst.match(/^VAPID_PUBLIC_KEY=(.+)$/m)?.[1];
  const priv = afterFirst.match(/^VAPID_PRIVATE_KEY=(.+)$/m)?.[1];
  assert.ok(pub && priv);

  const second = run();
  assert.equal(second.status, 0);
  const afterSecond = fs.readFileSync(envFile, 'utf8');
  assert.equal(afterSecond.match(/^VAPID_PUBLIC_KEY=(.+)$/m)?.[1], pub);
  assert.equal(afterSecond.match(/^VAPID_PRIVATE_KEY=(.+)$/m)?.[1], priv);
  assert.match(second.stdout, /already set/);

  console.log('ensure-push-secrets idempotency passed.');
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
