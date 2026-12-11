import { prisma } from '../../config/prisma';
import { buildPermissionsMap } from '../auth/permissions-map';
import { catalogRequiredModule, kindToCatalogKey } from '../notification-admin/catalog.types';

/**
 * Drop userIds that lack READ on the required module (when filtering is enabled).
 * Superadmin / users with empty role still pass if they hold the permission via JWT map —
 * here we resolve from DB role_permissions for accuracy at send time.
 */
export async function filterUsersByModuleRead(
  userIds: string[],
  requiredModule: string | null | undefined,
): Promise<string[]> {
  const unique = [...new Set(userIds.filter(Boolean))];
  if (!unique.length) return [];
  if (!requiredModule) return unique;

  const users = await prisma.user.findMany({
    where: { id: { in: unique }, isActive: true, deletedAt: null },
    select: {
      id: true,
      role: { select: { name: true, permissions: true } },
      companyAdminGranted: true,
    },
  });

  const allowed: string[] = [];
  for (const u of users) {
    const roleName = (u.role?.name || '').toUpperCase();
    if (
      roleName === 'SUPERADMIN' ||
      roleName === 'SUPER_ADMIN' ||
      roleName === 'SYSTEMADMIN' ||
      roleName === 'SYSTEM_ADMIN' ||
      roleName === 'SYSTEM_ADMINISTRATOR' ||
      roleName === 'ADMIN'
    ) {
      allowed.push(u.id);
      continue;
    }
    const map = buildPermissionsMap(u.role?.permissions ?? []);
    const acts = map[requiredModule] ?? [];
    if (acts.includes('READ')) allowed.push(u.id);
  }
  return allowed;
}

export async function filterRecipientsForKind(
  userIds: string[],
  kind: string,
  opts?: { skipPermissionFilter?: boolean },
): Promise<string[]> {
  if (opts?.skipPermissionFilter) {
    return [...new Set(userIds.filter(Boolean))];
  }
  const catalogKey = kindToCatalogKey(kind);
  const mod = catalogRequiredModule(catalogKey, kind);
  return filterUsersByModuleRead(userIds, mod);
}
