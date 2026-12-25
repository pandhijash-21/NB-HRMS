import assert from 'node:assert/strict';
import { prisma, platformPrisma, getActivePrisma, runWithTenantPrisma } from '../config/prisma';
import {
  buildTenantDbName,
  buildTenantDatabaseUrl,
  isIsolatedTenantDatabaseName,
} from '../config/tenantDb';

async function main() {
  console.log('--- Running tenant database isolation tests ---');

  // 1. Safe DB name generation
  const dbName = buildTenantDbName('Acme Infra Pvt. Ltd!');
  assert.match(dbName, /^nb_tenant_acme_infra_pvt_ltd_[a-f0-9]{4}$/);
  console.log('  ✓ buildTenantDbName generates safe PostgreSQL identifier:', dbName);
  assert.equal(isIsolatedTenantDatabaseName(dbName), true);
  assert.equal(isIsolatedTenantDatabaseName('nb_hrms'), false);
  assert.equal(isIsolatedTenantDatabaseName('nb_tenant_'), false);
  console.log('  ✓ Isolated tenant DB names cannot match the NB/platform database');

  // 2. Database URL rewriting
  const tenantUrl = buildTenantDatabaseUrl(
    'postgresql://postgres:secret@db.example.com:5432/nb_hrms?sslmode=require',
    dbName,
  );
  assert.equal(
    tenantUrl,
    `postgresql://postgres:secret@db.example.com:5432/${dbName}?sslmode=require`,
  );
  console.log('  ✓ buildTenantDatabaseUrl preserves host/creds/query and swaps DB name');

  // 3. AsyncLocalStorage Prisma Proxy routing
  assert.equal(getActivePrisma(), platformPrisma);

  const fakeTenantA = { __tag: 'TENANT_A' } as any;
  const fakeTenantB = { __tag: 'TENANT_B' } as any;

  const [resA, resB] = await Promise.all([
    runWithTenantPrisma(fakeTenantA, async () => {
      await new Promise((r) => setTimeout(r, 15));
      assert.equal(getActivePrisma(), fakeTenantA);
      return (prisma as any).__tag;
    }),
    runWithTenantPrisma(fakeTenantB, async () => {
      await new Promise((r) => setTimeout(r, 5));
      assert.equal(getActivePrisma(), fakeTenantB);
      return (prisma as any).__tag;
    }),
  ]);

  assert.equal(resA, 'TENANT_A');
  assert.equal(resB, 'TENANT_B');
  assert.equal(getActivePrisma(), platformPrisma);
  console.log('  ✓ Concurrent AsyncLocalStorage tenant contexts route Prisma Proxy independently');

  console.log('All tenant database isolation tests passed.');
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
