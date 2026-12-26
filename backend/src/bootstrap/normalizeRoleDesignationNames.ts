import type { PrismaClient } from '@prisma/client';
import { prisma } from '../config/prisma';
import {
  getTenantPrismaByUrl,
  listIsolatedTenantOrgs,
} from '../config/tenantDb';
import { runWithTenantPrisma } from '../config/prisma';
import { canonicalRoleKey, toTitleCaseLabel } from '../utils/displayName';

async function normalizeClient(client: PrismaClient, label: string) {
  const designations = await client.designation.findMany({
    select: { id: true, name: true, slug: true },
  });
  const usedDesignationNames = new Set(
    designations.map((d) => d.name.trim().toLowerCase()),
  );

  for (const row of designations) {
    const next = toTitleCaseLabel(row.name);
    if (!next || next === row.name) continue;
    const clash = usedDesignationNames.has(next.toLowerCase()) && next.toLowerCase() !== row.name.toLowerCase();
    if (clash) {
      console.warn(`[names] skip designation "${row.name}" → "${next}" (${label}): name already used`);
      continue;
    }
    usedDesignationNames.delete(row.name.trim().toLowerCase());
    usedDesignationNames.add(next.toLowerCase());
    await client.designation.update({
      where: { id: row.id },
      data: { name: next },
    });
  }

  const roles = await client.role.findMany({
    select: { id: true, name: true },
  });
  const usedRoleKeys = new Map(roles.map((r) => [canonicalRoleKey(r.name), r.id]));

  for (const row of roles) {
    const next = toTitleCaseLabel(row.name);
    if (!next || next === row.name) continue;
    const nextKey = canonicalRoleKey(next);
    const owner = usedRoleKeys.get(nextKey);
    if (owner && owner !== row.id) {
      console.warn(`[names] skip role "${row.name}" → "${next}" (${label}): canonical name already used`);
      continue;
    }
    usedRoleKeys.delete(canonicalRoleKey(row.name));
    usedRoleKeys.set(nextKey, row.id);
    await client.role.update({
      where: { id: row.id },
      data: { name: next },
    });
  }

  const employees = await client.employeeGeneralInfo.findMany({
    select: { employeeId: true, designation: true },
  });
  for (const row of employees) {
    const next = toTitleCaseLabel(row.designation);
    if (!next || next === row.designation) continue;
    await client.employeeGeneralInfo.update({
      where: { employeeId: row.employeeId },
      data: { designation: next },
    });
  }
}

export async function normalizeRoleAndDesignationNames() {
  await normalizeClient(prisma, 'primary');

  try {
    const tenants = await listIsolatedTenantOrgs(true);
    for (const org of tenants) {
      if (!org.databaseUrl) continue;
      const client = getTenantPrismaByUrl(org.databaseUrl);
      try {
        await runWithTenantPrisma(client, () => normalizeClient(client, org.code || org.name || org.id));
      } catch (err) {
        console.warn(`[names] tenant ${org.code || org.id} skipped:`, err);
      }
    }
  } catch (err) {
    console.warn('[names] tenant scan skipped:', err);
  }
}
