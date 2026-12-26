import type { Prisma, PrismaClient } from '@prisma/client';
import { prisma } from '../../config/prisma';
import { canonicalRoleKey } from '../../utils/displayName';

type RoleClient = PrismaClient | Prisma.TransactionClient;

export async function findRoleByName(
  name: string,
  client: RoleClient = prisma,
) {
  const key = canonicalRoleKey(name);
  if (!key) return null;
  const roles = await client.role.findMany({
    select: { id: true, name: true, isActive: true, isSystem: true, description: true },
  });
  return roles.find((r) => canonicalRoleKey(r.name) === key) ?? null;
}

export async function findRolesByNames(
  names: string[],
  client: RoleClient = prisma,
) {
  const keys = new Set(names.map(canonicalRoleKey).filter(Boolean));
  if (keys.size === 0) return [];
  const roles = await client.role.findMany();
  return roles.filter((r) => keys.has(canonicalRoleKey(r.name)));
}
