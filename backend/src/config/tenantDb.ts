import crypto from 'node:crypto';
import path from 'node:path';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { Client as PgClient } from 'pg';
import { PrismaClient } from '@prisma/client';
import { platformPrisma, rememberPrismaTenantScope, runWithTenantPrisma } from './prisma';

const execFileAsync = promisify(execFile);

export interface TenantOrgRecord {
  id: string;
  code: string;
  name: string;
  isActive: boolean;
  databaseName: string | null;
  databaseUrl: string | null;
}

const tenantClientCache = new Map<string, PrismaClient>();
const tenantOrgIdByUrl = new Map<string, string>();
let tenantRegistryCache: { list: TenantOrgRecord[]; at: number } | null = null;
const REGISTRY_TTL_MS = 15_000;

export function invalidateTenantRegistryCache(): void {
  tenantRegistryCache = null;
}

/**
 * Build a safe PostgreSQL database name for a tenant company.
 * Format: nb_tenant_<sanitized_code>_<4-hex>
 */
export function buildTenantDbName(companyCode: string): string {
  const slug = companyCode
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '_')
    .replace(/^_+|_+$/g, '')
    .slice(0, 32) || 'company';
  const suffix = crypto.randomBytes(2).toString('hex');
  return `nb_tenant_${slug}_${suffix}`;
}

/**
 * Replace the database name in a PostgreSQL connection URL while preserving
 * host, port, credentials, and query parameters.
 */
export function buildTenantDatabaseUrl(baseUrl: string, dbName: string): string {
  const url = new URL(baseUrl);
  url.pathname = `/${dbName}`;
  return url.toString();
}

/**
 * Get or create a cached PrismaClient for a specific tenant database URL.
 */
export function getTenantPrismaByUrl(databaseUrl: string): PrismaClient {
  const key = databaseUrl.trim();
  const existing = tenantClientCache.get(key);
  if (existing) return existing;

  const client = new PrismaClient({
    datasources: { db: { url: key } },
    log: process.env.NODE_ENV === 'development' ? ['warn', 'error'] : ['error'],
  });
  tenantClientCache.set(key, client);
  const orgId = tenantOrgIdByUrl.get(key);
  if (orgId) rememberPrismaTenantScope(client, orgId);
  return client;
}

/**
 * List all organizations registered in the platform DB that have their own isolated database.
 */
export async function listIsolatedTenantOrgs(forceRefresh = false): Promise<TenantOrgRecord[]> {
  if (!forceRefresh && tenantRegistryCache && Date.now() - tenantRegistryCache.at < REGISTRY_TTL_MS) {
    return tenantRegistryCache.list;
  }

  const rows = await platformPrisma.organization.findMany({
    where: {
      deletedAt: null,
      databaseUrl: { not: null },
    },
    select: {
      id: true,
      code: true,
      name: true,
      isActive: true,
      databaseName: true,
      databaseUrl: true,
    },
    orderBy: { createdAt: 'asc' },
  });

  tenantRegistryCache = { list: rows, at: Date.now() };
  for (const row of rows) {
    if (!row.databaseUrl) continue;
    tenantOrgIdByUrl.set(row.databaseUrl.trim(), row.id);
    rememberPrismaTenantScope(getTenantPrismaByUrl(row.databaseUrl), row.id);
  }
  return rows;
}

/** Run `fn` against NB/platform, then against every isolated company database. */
export async function runForEachTenantDb(fn: () => Promise<unknown>): Promise<void> {
  await runWithTenantPrisma(platformPrisma, fn);
  const tenants = await listIsolatedTenantOrgs();
  for (const org of tenants) {
    if (!org.databaseUrl || !org.isActive) continue;
    const client = getTenantPrismaByUrl(org.databaseUrl);
    rememberPrismaTenantScope(client, org.id);
    try {
      await runWithTenantPrisma(client, fn);
    } catch (err) {
      console.error(`[tenant] job failed for ${org.code}:`, err);
    }
  }
}

/**
 * Resolve the isolated PrismaClient for a given organization ID, code, or name.
 * Returns null if the organization uses the shared/platform database.
 */
export async function getTenantPrismaForOrg(orgIdOrName?: string | null): Promise<{
  org: TenantOrgRecord;
  client: PrismaClient;
} | null> {
  const needle = String(orgIdOrName || '').trim();
  if (!needle) return null;

  const tenants = await listIsolatedTenantOrgs();
  const lower = needle.toLowerCase();
  const match = tenants.find(
    (t) =>
      t.id === needle ||
      t.code.toLowerCase() === lower ||
      t.name.toLowerCase() === lower,
  );
  if (!match || !match.databaseUrl) return null;

  return { org: match, client: getTenantPrismaByUrl(match.databaseUrl) };
}

/** Load a platform registry row even after it has been moved to Trash. */
export async function getPlatformOrganization(id: string) {
  return platformPrisma.organization.findUnique({ where: { id } });
}

export async function disconnectTenantClient(databaseUrl: string): Promise<void> {
  const key = databaseUrl.trim();
  const existing = tenantClientCache.get(key);
  if (!existing) return;
  tenantClientCache.delete(key);
  await existing.$disconnect().catch(() => {});
}

/**
 * Probe isolated tenant databases until `probe` returns true.
 * Used by public webhooks that have no JWT tenant context.
 */
export async function findIsolatedTenantByProbe(
  probe: (client: PrismaClient) => Promise<boolean>,
): Promise<{ org: TenantOrgRecord; client: PrismaClient } | null> {
  const tenants = await listIsolatedTenantOrgs();
  for (const org of tenants) {
    if (!org.databaseUrl || !org.isActive) continue;
    const client = getTenantPrismaByUrl(org.databaseUrl);
    try {
      if (await probe(client)) return { org, client };
    } catch {
      // Tenant DB may be unreachable; keep looking.
    }
  }
  return null;
}

/**
 * Create a brand-new PostgreSQL database and apply all Prisma migrations from scratch.
 */
export async function provisionTenantDatabase(companyCode: string): Promise<{
  databaseName: string;
  databaseUrl: string;
}> {
  const baseUrl = (process.env.DATABASE_URL || '').trim();
  if (!baseUrl) {
    throw new Error('DATABASE_URL is not configured; cannot provision tenant database.');
  }

  const databaseName = buildTenantDbName(companyCode);
  if (!isIsolatedTenantDatabaseName(databaseName)) {
    throw new Error(`Invalid generated tenant database name: ${databaseName}`);
  }

  // Connect to the base PostgreSQL instance (using `postgres` maintenance DB if possible, else baseUrl)
  const adminUrl = buildTenantDatabaseUrl(baseUrl, 'postgres');
  let pg = new PgClient({ connectionString: adminUrl });
  try {
    await pg.connect();
  } catch {
    await pg.end().catch(() => {});
    pg = new PgClient({ connectionString: baseUrl });
    await pg.connect();
  }

  try {
    const existsRes = await pg.query('SELECT 1 FROM pg_database WHERE datname = $1', [databaseName]);
    if (existsRes.rowCount === 0) {
      await pg.query(`CREATE DATABASE "${databaseName}"`);
    }
  } finally {
    await pg.end().catch(() => {});
  }

  const databaseUrl = buildTenantDatabaseUrl(baseUrl, databaseName);

  // Run Prisma migrations against the brand-new empty database
  const backendRoot = path.resolve(__dirname, '..', '..');
  const prismaBin = path.join(
    backendRoot,
    'node_modules',
    '.bin',
    process.platform === 'win32' ? 'prisma.cmd' : 'prisma',
  );

  try {
    // Push the exact current Prisma schema into the brand-new empty tenant database
    // (avoids historical migration ordering issues on fresh DBs).
    await execFileAsync(prismaBin, ['db', 'push', '--skip-generate'], {
      cwd: backendRoot,
      env: { ...process.env, DATABASE_URL: databaseUrl },
      windowsHide: true,
      timeout: 120_000,
    });
  } catch (err: any) {
    // Cleanup empty database if migration fails so we never leave half-provisioned DBs
    const cleanupPg = new PgClient({ connectionString: adminUrl });
    try {
      await cleanupPg.connect();
      await cleanupPg.query(`DROP DATABASE IF EXISTS "${databaseName}"`);
    } catch {
      // ignore cleanup error
    } finally {
      await cleanupPg.end().catch(() => {});
    }
    throw new Error(`Failed to initialize schema for tenant database "${databaseName}": ${err?.stderr || err?.message || err}`);
  }

  return { databaseName, databaseUrl };
}

/** Isolated company databases are always named `nb_tenant_*`. NB stays on DATABASE_URL. */
export function isIsolatedTenantDatabaseName(databaseName: string): boolean {
  return /^nb_tenant_[a-z0-9_]{2,50}$/.test(databaseName);
}

/**
 * Drop a tenant database (used on rollback if onboarding fails after DB creation).
 * Never drops the platform / NB database.
 */
export async function dropTenantDatabase(databaseName: string): Promise<void> {
  if (!isIsolatedTenantDatabaseName(databaseName)) return;
  const baseUrl = (process.env.DATABASE_URL || '').trim();
  if (!baseUrl) return;
  const adminUrl = buildTenantDatabaseUrl(baseUrl, 'postgres');
  const pg = new PgClient({ connectionString: adminUrl });
  try {
    await pg.connect();
    await pg.query(
      `SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = $1 AND pid <> pg_backend_pid()`,
      [databaseName],
    );
    await pg.query(`DROP DATABASE IF EXISTS "${databaseName}"`);
  } catch {
    // best-effort cleanup
  } finally {
    await pg.end().catch(() => {});
  }
}
