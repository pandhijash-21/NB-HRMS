import { prisma } from '../../config/prisma';
import { redis, connectRedis } from '../../config/redis';
import type {
  UpdatePermissionsInput,
  PatchPermissionInput,
  PatchUserPermissionInput,
  CreateModuleInput,
  UpdateModuleInput,
} from './types';
import {
  invalidateRolePermissionCache,
  invalidateUserPermissionCache,
  isSuperAdminRole,
  isSystemAdminRole,
  permissionsForRole,
  permissionsForUser,
} from '../auth/permissions-map';
import { buildCatalogTree, MODULES } from '../auth/permission-catalog';
import { sseService } from '../events/sse.service';
import { emitPermissionsUpdated } from '../collaboration/socket';
import { orgAdminPermissionService } from '../platform/org-admin-permission.service';

export type PermissionRequester = {
  id: string;
  roleName?: string | null;
  role?: string | null;
  permissions?: Record<string, string[]>;
  organizationId?: string | null;
  subOrganization?: string | null;
};

/** Clear permission cache and notify connected clients (does not sign users out). */
export async function notifyRolePermissionsUpdated(roleId: string, moduleKey?: string) {
  invalidateRolePermissionCache(roleId);
  try {
    sseService.broadcast('permissions_updated', {
      roleId,
      moduleKey: moduleKey ?? null,
      at: Date.now(),
    });
  } catch {
    // SSE broadcast skipped if error
  }
  try {
    emitPermissionsUpdated({ roleId, moduleKey: moduleKey ?? null });
  } catch {
    // Socket broadcast skipped if error
  }
}

export async function notifyUserPermissionsUpdated(userId: string, moduleKey?: string) {
  invalidateUserPermissionCache(userId);
  try {
    sseService.toUser(userId, 'permissions_updated', {
      userId,
      moduleKey: moduleKey ?? null,
      at: Date.now(),
    });
    sseService.broadcast('permissions_updated', {
      userId,
      moduleKey: moduleKey ?? null,
      at: Date.now(),
    });
  } catch {
    // SSE broadcast skipped if error
  }
  try {
    emitPermissionsUpdated({ userId, moduleKey: moduleKey ?? null });
  } catch {
    // Socket broadcast skipped if error
  }
}

/** Force logout for every user on a role — use for role reassignment, not matrix edits. */
export async function invalidateRoleSessions(roleId: string, moduleKey?: string) {
  await notifyRolePermissionsUpdated(roleId, moduleKey);
  try {
    await connectRedis();
    const userIds = await redis.sMembers(`role_users:${roleId}`);
    if (userIds.length > 0) {
      await Promise.all(userIds.map((uid) => redis.del(`session:${uid}`)));
      await redis.del(`role_users:${roleId}`);
    }
  } catch {
    // Redis unavailable — sessions will expire naturally
  }
}

function normalizePermissionFlags(
  flags: {
    canRead: boolean;
    canWrite: boolean;
    canApprove: boolean;
    canDelete: boolean;
    canExport: boolean;
    canAssign: boolean;
    canConfig: boolean;
  },
  explicitCanRead?: boolean,
) {
  if (explicitCanRead === false) {
    flags.canRead = false;
    flags.canWrite = false;
    flags.canApprove = false;
    flags.canDelete = false;
    flags.canExport = false;
    flags.canAssign = false;
    flags.canConfig = false;
    return flags;
  }
  const hasElevated =
    flags.canWrite ||
    flags.canApprove ||
    flags.canDelete ||
    flags.canExport ||
    flags.canAssign ||
    flags.canConfig;
  if (hasElevated) flags.canRead = true;
  if (!flags.canRead) {
    flags.canWrite = false;
    flags.canApprove = false;
    flags.canDelete = false;
    flags.canExport = false;
    flags.canAssign = false;
    flags.canConfig = false;
  }
  return flags;
}

export function inferCategory(
  key: string,
  explicitCategory?: string | null,
): 'HRMS' | 'CRM' | 'ERP' | 'COLLABORATION' {
  if (explicitCategory) {
    const up = explicitCategory.trim().toUpperCase();
    if (up === 'HRMS' || up === 'CRM' || up === 'ERP' || up === 'COLLABORATION') return up;
  }
  const k = key.trim().toUpperCase();
  if (
    k.startsWith('COLLAB_') ||
    k.startsWith('CHAT_') ||
    k.startsWith('MEETINGS_') ||
    k.startsWith('TASKS_') ||
    k.startsWith('SUPPORT_') ||
    ['CHAT', 'MEETINGS', 'TASKS', 'ORG_TREE', 'SUPPORT', 'COLLABORATION'].includes(k)
  ) {
    return 'COLLABORATION';
  }
  if (
    k.startsWith('ERP_') ||
    k.startsWith('PROJECTS_') ||
    k.startsWith('WORK_ORDERS_') ||
    k.startsWith('DPR_') ||
    k.startsWith('STORE_') ||
    k.startsWith('TENDERS_') ||
    k.startsWith('PURCHASE_') ||
    [
      'PROJECTS',
      'WORK_ORDERS',
      'BOQ',
      'STORE',
      'DPR',
      'TENDERS',
      'TENDER_APPLICATIONS',
      'CONTRACTORS',
      'PURCHASE',
      'ERP_CONFIGURATIONS',
    ].includes(k)
  ) {
    return 'ERP';
  }
  if (
    k.startsWith('CRM_') ||
    k.startsWith('FIN_CRM_') ||
    [
      'CRM',
      'CRM_PRE_SALES',
      'CRM_SALES',
      'CRM_VISITOR_DESK',
      'CRM_PARTNERS',
      'SALES',
      'CRM_POST_SALES',
      'CRM_HEADERS',
      'CRM_BIN',
      'CRM_SETTINGS',
      'CRM_DASHBOARD',
    ].includes(k)
  ) {
    return 'CRM';
  }
  return 'HRMS';
}

/** Copy parent role flags onto feature children that have no row yet (seamless migration). */
async function backfillFeaturePermissionsFromParents(roleId: string) {
  const modules = await prisma.systemModule.findMany({
    where: { isActive: true },
    select: { key: true, parentKey: true, isFeature: true },
  });
  const existing = await prisma.rolePermission.findMany({ where: { roleId } });
  const byKey = new Map(existing.map((p) => [p.moduleKey, p]));
  const creates: Array<{
    roleId: string;
    moduleKey: string;
    canRead: boolean;
    canWrite: boolean;
    canApprove: boolean;
    canDelete: boolean;
    canExport: boolean;
    canAssign: boolean;
    canConfig: boolean;
  }> = [];

  for (const mod of modules) {
    if (!mod.parentKey || byKey.has(mod.key)) continue;
    const parent = byKey.get(mod.parentKey);
    if (!parent) continue;
    creates.push({
      roleId,
      moduleKey: mod.key,
      canRead: parent.canRead,
      canWrite: parent.canWrite,
      canApprove: parent.canApprove,
      canDelete: parent.canDelete,
      canExport: parent.canExport,
      canAssign: parent.canAssign ?? false,
      canConfig: parent.canConfig ?? false,
    });
  }

  if (creates.length === 0) return;
  await prisma.rolePermission.createMany({ data: creates, skipDuplicates: true });
  invalidateRolePermissionCache(roleId);
}

export const permissionService = {
  async getForRole(roleId: string, requester?: PermissionRequester) {
    const role = await prisma.role.findUnique({ where: { id: roleId } });
    if (!role) return { error: 'Role not found', status: 404 } as const;

    await backfillFeaturePermissionsFromParents(roleId);

    // Return all modules with current flags (defaults to all false if no row exists)
    const modules = await prisma.systemModule.findMany({
      where:   { isActive: true },
      orderBy: { key: 'asc' },
    });

    const existing = await prisma.rolePermission.findMany({ where: { roleId } });
    const permMap = new Map(existing.map((p) => [p.moduleKey, p]));

    let rows = modules.map((mod: any) => {
      const p = permMap.get(mod.key);
      return {
        moduleKey:  mod.key,
        moduleName: mod.name,
        category:   inferCategory(mod.key, mod.category),
        parentKey:  mod.parentKey ?? null,
        isFeature:  mod.isFeature ?? false,
        sortOrder:  mod.sortOrder ?? 0,
        canRead:    p?.canRead    ?? false,
        canWrite:   p?.canWrite   ?? false,
        canApprove: p?.canApprove ?? false,
        canDelete:  p?.canDelete  ?? false,
        canExport:  p?.canExport  ?? false,
        canAssign:  p?.canAssign  ?? false,
        canConfig:  p?.canConfig  ?? false,
        employeeViewScope: p?.employeeViewScope ?? 'NONE',
      };
    });

    // Tenant ADMIN only sees modules they themselves hold (READ+)
    const roleName = requester?.roleName ?? requester?.role;
    if (
      requester &&
      isSystemAdminRole(roleName) &&
      !isSuperAdminRole(roleName)
    ) {
      const held = requester.permissions ?? {};
      rows = rows.filter((r) => (held[r.moduleKey] ?? []).includes('READ'));
    }

    return rows;
  },

  async replaceForRole(
    roleId: string,
    input: UpdatePermissionsInput,
    updaterId: string,
    requester?: PermissionRequester,
  ) {
    const role = await prisma.role.findUnique({ where: { id: roleId } });
    if (!role) return { error: 'Role not found', status: 404 } as const;

    // Validate all module keys exist
    const validKeys = new Set(
      (await prisma.systemModule.findMany({ select: { key: true } })).map((m) => m.key)
    );
    for (const { moduleKey } of input.permissions) {
      if (!validKeys.has(moduleKey)) {
        return { error: `Unknown module key: ${moduleKey}`, status: 400 } as const;
      }
    }

    const normalizedPermissions = input.permissions.map((p) => {
      const norm = normalizePermissionFlags(
        {
          canRead: p.canRead,
          canWrite: p.canWrite,
          canApprove: p.canApprove,
          canDelete: p.canDelete,
          canExport: p.canExport,
          canAssign: p.canAssign ?? false,
          canConfig: p.canConfig ?? false,
        },
        p.canRead,
      );
      return {
        ...p,
        ...norm,
      };
    });

    const roleName = requester?.roleName ?? requester?.role;
    if (
      requester &&
      isSystemAdminRole(roleName) &&
      !isSuperAdminRole(roleName)
    ) {
      const held = requester.permissions ?? {};
      for (const p of normalizedPermissions) {
        const denied = orgAdminPermissionService.assertGrantAllowed(held, p.moduleKey, p);
        if (denied) return denied;
      }
    }

    await prisma.$transaction([
      prisma.rolePermission.deleteMany({ where: { roleId } }),
      prisma.rolePermission.createMany({
        data: normalizedPermissions.map((p) => ({
          roleId,
          moduleKey:  p.moduleKey,
          canRead:    p.canRead,
          canWrite:   p.canWrite,
          canApprove: p.canApprove,
          canDelete:  p.canDelete,
          canExport:  p.canExport,
          canAssign:  p.canAssign,
          canConfig:  p.canConfig,
          employeeViewScope: p.employeeViewScope ?? 'NONE',
          updatedBy:  updaterId,
        })),
      }),
    ]);

    await notifyRolePermissionsUpdated(roleId);

    return permissionService.getForRole(roleId, requester);
  },

  async patchModulePermission(
    roleId: string,
    moduleKey: string,
    input: PatchPermissionInput,
    updaterId: string,
    requester?: PermissionRequester,
  ) {
    const role = await prisma.role.findUnique({ where: { id: roleId } });
    if (!role) return { error: 'Role not found', status: 404 } as const;

    const mod = await prisma.systemModule.findUnique({ where: { key: moduleKey } });
    if (!mod) return { error: `Module ${moduleKey} not found`, status: 404 } as const;

    const existing = await prisma.rolePermission.findUnique({
      where: { roleId_moduleKey: { roleId, moduleKey } },
    });
    const merged = normalizePermissionFlags(
      {
        canRead: input.canRead ?? existing?.canRead ?? false,
        canWrite: input.canWrite ?? existing?.canWrite ?? false,
        canApprove: input.canApprove ?? existing?.canApprove ?? false,
        canDelete: input.canDelete ?? existing?.canDelete ?? false,
        canExport: input.canExport ?? existing?.canExport ?? false,
        canAssign: input.canAssign ?? existing?.canAssign ?? false,
        canConfig: input.canConfig ?? existing?.canConfig ?? false,
      },
      input.canRead,
    );

    const roleName = requester?.roleName ?? requester?.role;
    if (
      requester &&
      isSystemAdminRole(roleName) &&
      !isSuperAdminRole(roleName)
    ) {
      const held = requester.permissions ?? {};
      const denied = orgAdminPermissionService.assertGrantAllowed(held, moduleKey, merged);
      if (denied) return denied;
    }

    await prisma.rolePermission.upsert({
      where:  { roleId_moduleKey: { roleId, moduleKey } },
      update: {
        ...merged,
        ...(input.employeeViewScope !== undefined
          ? { employeeViewScope: input.employeeViewScope }
          : {}),
        updatedBy: updaterId,
      },
      create: {
        roleId,
        moduleKey,
        ...merged,
        employeeViewScope: input.employeeViewScope ?? 'NONE',
        updatedBy:  updaterId,
      },
    });

    await notifyRolePermissionsUpdated(roleId, moduleKey);

    return permissionService.getForRole(roleId, requester);
  },

  async getCatalog() {
    try {
      const rows = await prisma.systemModule.findMany({
        where: { isActive: true },
        orderBy: [{ category: 'asc' }, { sortOrder: 'asc' }, { name: 'asc' }],
      });
      const descByKey = new Map(
        MODULES.filter((m) => m.description).map((m) => [m.key, m.description!]),
      );
      const catalog = rows.map((r) => ({
        key: r.key,
        name: r.name,
        description: r.description ?? descByKey.get(r.key) ?? undefined,
        category: inferCategory(r.key, r.category) as
          | 'HRMS'
          | 'CRM'
          | 'ERP'
          | 'COLLABORATION'
          | 'SYSTEM',
        parentKey: r.parentKey,
        isFeature: r.isFeature,
        sortOrder: r.sortOrder ?? 0,
      }));
      return buildCatalogTree(catalog);
    } catch {
      return buildCatalogTree(MODULES);
    }
  },

  async getForUser(userId: string, requester?: PermissionRequester) {
    const user = await prisma.user.findFirst({
      where: { id: userId, deletedAt: null },
      include: { role: true },
    });
    if (!user) return { error: 'User not found', status: 404 } as const;

    const roleLive = await permissionsForRole(user.roleId);
    const effectiveLive = await permissionsForUser(userId, user.roleId);
    const overrides = await prisma.userPermission.findMany({ where: { userId } });

    const roleName = requester?.roleName ?? requester?.role;
    if (
      requester &&
      isSystemAdminRole(roleName) &&
      !isSuperAdminRole(roleName)
    ) {
      // Tenant admins may only inspect users; matrix content is still returned.
    }

    return {
      userId,
      roleId: user.roleId,
      roleName: user.role?.name ?? null,
      rolePermissions: roleLive?.permissions ?? {},
      overrides: overrides.map((o) => ({
        moduleKey: o.moduleKey,
        readEffect: o.readEffect,
        writeEffect: o.writeEffect,
        approveEffect: o.approveEffect,
        deleteEffect: o.deleteEffect,
        exportEffect: o.exportEffect,
        assignEffect: o.assignEffect,
        configEffect: o.configEffect,
        employeeViewScope: o.employeeViewScope,
      })),
      effective: effectiveLive?.permissions ?? roleLive?.permissions ?? {},
      employeeViewScope: effectiveLive?.employeeViewScope ?? roleLive?.employeeViewScope ?? 'NONE',
      roleScope: effectiveLive?.roleScope ?? roleLive?.employeeViewScope ?? 'NONE',
    };
  },

  async patchUserModulePermission(
    userId: string,
    moduleKey: string,
    input: PatchUserPermissionInput,
    updaterId: string,
    requester?: PermissionRequester,
  ) {
    const user = await prisma.user.findFirst({
      where: { id: userId, deletedAt: null },
    });
    if (!user) return { error: 'User not found', status: 404 } as const;

    const mod = await prisma.systemModule.findUnique({ where: { key: moduleKey } });
    if (!mod || !mod.isActive) {
      return { error: `Module ${moduleKey} not found`, status: 404 } as const;
    }

    const roleName = requester?.roleName ?? requester?.role;
    if (
      requester &&
      isSystemAdminRole(roleName) &&
      !isSuperAdminRole(roleName)
    ) {
      const held = requester.permissions ?? {};
      const desiredFlags = {
        canRead: input.readEffect === 'ALLOW',
        canWrite: input.writeEffect === 'ALLOW',
        canApprove: input.approveEffect === 'ALLOW',
        canDelete: input.deleteEffect === 'ALLOW',
        canExport: input.exportEffect === 'ALLOW',
        canAssign: input.assignEffect === 'ALLOW',
        canConfig: input.configEffect === 'ALLOW',
      };
      const denied = orgAdminPermissionService.assertGrantAllowed(held, moduleKey, desiredFlags);
      if (denied) return denied;
    }

    const existing = await prisma.userPermission.findUnique({
      where: { userId_moduleKey: { userId, moduleKey } },
    });

    const data = {
      readEffect: input.readEffect ?? existing?.readEffect ?? 'INHERIT',
      writeEffect: input.writeEffect ?? existing?.writeEffect ?? 'INHERIT',
      approveEffect: input.approveEffect ?? existing?.approveEffect ?? 'INHERIT',
      deleteEffect: input.deleteEffect ?? existing?.deleteEffect ?? 'INHERIT',
      exportEffect: input.exportEffect ?? existing?.exportEffect ?? 'INHERIT',
      assignEffect: input.assignEffect ?? existing?.assignEffect ?? 'INHERIT',
      configEffect: input.configEffect ?? existing?.configEffect ?? 'INHERIT',
      employeeViewScope:
        input.employeeViewScope !== undefined
          ? input.employeeViewScope
          : (existing?.employeeViewScope ?? null),
      updatedBy: updaterId,
    };

    const allInherit =
      data.readEffect === 'INHERIT' &&
      data.writeEffect === 'INHERIT' &&
      data.approveEffect === 'INHERIT' &&
      data.deleteEffect === 'INHERIT' &&
      data.exportEffect === 'INHERIT' &&
      data.assignEffect === 'INHERIT' &&
      data.configEffect === 'INHERIT' &&
      data.employeeViewScope == null;

    if (allInherit) {
      if (existing) {
        await prisma.userPermission.delete({
          where: { userId_moduleKey: { userId, moduleKey } },
        });
      }
    } else {
      await prisma.userPermission.upsert({
        where: { userId_moduleKey: { userId, moduleKey } },
        update: data,
        create: { userId, moduleKey, ...data },
      });
    }

    await notifyUserPermissionsUpdated(userId, moduleKey);
    return permissionService.getForUser(userId, requester);
  },

  async resetUserPermissions(userId: string, requester?: PermissionRequester) {
    const user = await prisma.user.findFirst({
      where: { id: userId, deletedAt: null },
    });
    if (!user) return { error: 'User not found', status: 404 } as const;

    await prisma.userPermission.deleteMany({ where: { userId } });
    await notifyUserPermissionsUpdated(userId);
    return permissionService.getForUser(userId, requester);
  },

  async listModules() {
    const modules = await prisma.systemModule.findMany({
      where: { isActive: true },
      select: {
        key: true,
        name: true,
        description: true,
        category: true,
        parentKey: true,
        isFeature: true,
        sortOrder: true,
        isActive: true,
      },
      orderBy: [{ category: 'asc' }, { sortOrder: 'asc' }, { name: 'asc' }],
    });
    return modules.map((m) => ({
      key: m.key,
      name: m.name,
      description: m.description,
      category: inferCategory(m.key, m.category),
      parentKey: m.parentKey ?? null,
      isFeature: m.isFeature ?? false,
      sortOrder: m.sortOrder ?? 0,
      isActive: m.isActive,
    }));
  },

  async createModule(input: CreateModuleInput, creatorId: string) {
    const key = input.key.trim().toUpperCase().replace(/\s+/g, '_');
    const existing = await prisma.systemModule.findUnique({ where: { key } });
    if (existing) {
      return { error: `Module with key ${key} already exists`, status: 409 } as const;
    }

    const mod = await prisma.systemModule.create({
      data: {
        key,
        name: input.name.trim(),
        description: input.description?.trim() || null,
        category: input.category ?? 'HRMS',
        sortOrder: input.sortOrder ?? 0,
        isActive: true,
      },
    });

    // Automatically grant full permissions on new module to SUPERADMIN only
    const adminRoles = await prisma.role.findMany({
      where: { name: { in: ['SUPERADMIN'] } },
    });
    for (const r of adminRoles) {
      await prisma.rolePermission.upsert({
        where: { roleId_moduleKey: { roleId: r.id, moduleKey: key } },
        update: {
          canRead: true,
          canWrite: true,
          canApprove: true,
          canDelete: true,
          canExport: true,
          canAssign: true,
          canConfig: true,
          updatedBy: creatorId,
        },
        create: {
          roleId: r.id,
          moduleKey: key,
          canRead: true,
          canWrite: true,
          canApprove: true,
          canDelete: true,
          canExport: true,
          canAssign: true,
          canConfig: true,
          updatedBy: creatorId,
        },
      });
      await notifyRolePermissionsUpdated(r.id, key);
    }

    return mod;
  },

  async updateModule(key: string, input: UpdateModuleInput, _updaterId: string) {
    const mod = await prisma.systemModule.findUnique({ where: { key } });
    if (!mod) return { error: `Module ${key} not found`, status: 404 } as const;

    const updated = await prisma.systemModule.update({
      where: { key },
      data: {
        ...(input.name ? { name: input.name.trim() } : {}),
        ...(input.description !== undefined ? { description: input.description?.trim() || null } : {}),
        ...(input.category ? { category: input.category } : {}),
        ...(input.sortOrder !== undefined ? { sortOrder: input.sortOrder } : {}),
        ...(input.isActive !== undefined ? { isActive: input.isActive } : {}),
      },
    });

    return updated;
  },

  async deleteModule(key: string, _requesterId: string) {
    const mod = await prisma.systemModule.findUnique({ where: { key } });
    if (!mod) return { error: `Module ${key} not found`, status: 404 } as const;

    await prisma.$transaction([
      prisma.rolePermission.deleteMany({ where: { moduleKey: key } }),
      prisma.userPermission.deleteMany({ where: { moduleKey: key } }),
      prisma.organizationAdminPermission.deleteMany({ where: { moduleKey: key } }),
      prisma.systemModule.delete({ where: { key } }),
    ]);

    return { message: `Module ${key} deleted` };
  },
};
