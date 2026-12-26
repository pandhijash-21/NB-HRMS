import { AsyncLocalStorage } from 'node:async_hooks';
import { PrismaClient } from '@prisma/client';

declare global {
  // eslint-disable-next-line no-var
  var __prisma: PrismaClient | undefined;
}

/**
 * Root/platform PrismaClient connected to process.env.DATABASE_URL.
 * Holds the platform Organization registry, Superadmin user, and legacy/primary tenant data.
 */
export const platformPrisma: PrismaClient =
  global.__prisma ??
  new PrismaClient({
    log: process.env.NODE_ENV === 'development' ? ['warn', 'error'] : ['error'],
  });

if (process.env.NODE_ENV !== 'production') global.__prisma = platformPrisma;

/**
 * Request-scoped AsyncLocalStorage holding the active tenant's PrismaClient.
 * When unset, `prisma` defaults to `platformPrisma`.
 */
export const tenantDbStorage = new AsyncLocalStorage<PrismaClient>();

export function getActivePrisma(): PrismaClient {
  return tenantDbStorage.getStore() ?? platformPrisma;
}

export function runWithTenantPrisma<T>(client: PrismaClient, fn: () => T): T {
  return tenantDbStorage.run(client, fn);
}

/** True when the current request is bound to a company-private database. */
export function isIsolatedTenantContext(): boolean {
  const store = tenantDbStorage.getStore();
  return Boolean(store && store !== platformPrisma);
}

const tenantScopeByClient = new WeakMap<PrismaClient, string>();

/** Remember which company a Prisma client belongs to, for Redis/SSE isolation. */
export function rememberPrismaTenantScope(client: PrismaClient, scope: string): void {
  const trimmed = String(scope || '').trim();
  if (!trimmed || client === platformPrisma) return;
  tenantScopeByClient.set(client, trimmed);
}

/**
 * Redis / realtime namespace for the current request.
 * NB/platform stays `platform`; isolated companies use their organization id.
 */
export function getTenantRedisScope(): string {
  const store = tenantDbStorage.getStore();
  if (!store || store === platformPrisma) return 'platform';
  return tenantScopeByClient.get(store) ?? 'unscoped-isolated';
}

/**
 * Context-aware PrismaClient Proxy.
 * Every module importing `{ prisma } from '.../config/prisma'` automatically queries
 * the active tenant's isolated PostgreSQL database when running inside a tenant context.
 */
export const prisma: PrismaClient = new Proxy(platformPrisma, {
  get(target, prop) {
    const active = tenantDbStorage.getStore() ?? target;
    const value = Reflect.get(active, prop, active);
    return typeof value === 'function' ? value.bind(active) : value;
  },
});
