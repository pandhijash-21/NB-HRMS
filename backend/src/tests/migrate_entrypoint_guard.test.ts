/**
 * Guard: entrypoint must not treat P3009 / failed migrations as "DB ahead".
 * That skip left production without business_diary_entries after deploy.
 */
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const entrypoint = fs.readFileSync(
  path.join(__dirname, '../../docker/entrypoint.sh'),
  'utf8',
);

assert.ok(
  entrypoint.includes('20261212170000_business_diary'),
  'entrypoint must unstick business_diary migration',
);
assert.ok(
  entrypoint.includes('20261212120000_visitor_redesign_entry_only'),
  'entrypoint must unstick visitor redesign migration',
);

const continueBlocks = [...entrypoint.matchAll(/missing from the local migrations directory[\s\S]{0,200}/g)];
assert.ok(continueBlocks.length >= 1, 'rollback-ahead continue path must remain');

// The soft-continue grep must NOT include P3009 / failed migrations / P3005.
for (const block of entrypoint.split('\n')) {
  if (!block.includes('grep -qiE')) continue;
  assert.ok(
    !/P3009|P3005|failed migrations/i.test(block),
    `soft-continue must not swallow failed migrations: ${block.trim()}`,
  );
}

const apply = fs.readFileSync(
  path.join(__dirname, '../../../deploy/hostinger-apply.sh'),
  'utf8',
);
assert.ok(
  apply.includes('business_diary_entries'),
  'hostinger-apply must verify business_diary_entries exists',
);
assert.ok(
  apply.includes('client_name'),
  'hostinger-apply must verify visitor_logs.client_name exists',
);

console.log('  ✓ migrate entrypoint + apply schema gate');
