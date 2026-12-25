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
