import { prisma } from '../../config/prisma';
import type { CreateRoleInput, UpdateRoleInput } from './types';
import { isSuperAdminRole } from '../auth/permissions-map';
import { canonicalRoleKey, isReservedAdminRoleName, toTitleCaseLabel } from '../../utils/displayName';
import { findRoleByName } from './roleLookup';
import { invalidateRolePermissionCache } from '../auth/permissions-map';

function pickDesignationLabel(
  designations: Array<{ name: string; isAlias: boolean }>,
): string | null {
  const job = designations.find((d) => !d.isAlias);
  return job?.name ?? designations[0]?.name ?? null;
}

const CORE_ROLE_KEYS = ['SUPERADMIN', 'SYSTEMADMIN', 'ADMIN', 'EMPLOYEE'];

async function purgeUnusedDeactivatedRoles() {
  const inactive = await prisma.role.findMany({
    where: { isActive: false, isSystem: false },
    select: { id: true, name: true },
  });
  for (const role of inactive) {
    if (CORE_ROLE_KEYS.includes(canonicalRoleKey(role.name))) continue;
    const [users, designations, slots] = await Promise.all([
      prisma.user.count({ where: { roleId: role.id } }),
      prisma.designation.count({ where: { linkedRoleId: role.id } }),
      prisma.positionSlot.count({ where: { linkedRoleId: role.id } }),
    ]);
    if (users || designations || slots) continue;
    await prisma.rolePermission.deleteMany({ where: { roleId: role.id } });
    await prisma.role.delete({ where: { id: role.id } }).catch(() => null);
    invalidateRolePermissionCache(role.id);
  }
}

const roleInclude = {
  _count: { select: { users: { where: { isActive: true } } } },
  permissions: { select: { moduleKey: true, canRead: true, canWrite: true, canApprove: true } },
  designations: {
    where: { isActive: true },
    select: { id: true, name: true, isAlias: true },
    orderBy: [{ isAlias: 'asc' as const }, { name: 'asc' as const }],
  },
};

export const roleService = {
  async list(
    opts?: { positionsOnly?: boolean; designationsOnly?: boolean },
    requesterRole?: string | null,
  ) {
    await purgeUnusedDeactivatedRoles();
    const isSuperAdmin = isSuperAdminRole(requesterRole);
    const where: {
      isActive?: boolean;
      id?: { in: string[] };
      name?: { notIn?: string[] };
      OR?: Array<Record<string, unknown>>;
    } = { isActive: true };

    if (!isSuperAdmin) {
      where.name = {
        notIn: [
          'SUPERADMIN',
          'Superadmin',
          'superadmin',
          'SYSTEM_ADMIN',
          'SYSTEMADMIN',
          'SYSTEM_ADMINISTRATOR',
          'System Administrator',
          'System Admin',
        ],
      };
    }

    if (opts?.positionsOnly) {
      const positionRoles = await prisma.designation.findMany({
        where: { isAlias: true, isActive: true, linkedRoleId: { not: null } },
        select: { linkedRoleId: true },
      });
      const roleIds = [...new Set(positionRoles.map((p) => p.linkedRoleId!).filter(Boolean))];
      if (roleIds.length === 0) return [];
      where.id = { in: roleIds };
    } else if (opts?.designationsOnly === true) {
      // Roles explicitly tied to a designation, plus single core organization admin role
      where.OR = [
        { designations: { some: { isActive: true } } },
        { name: { in: ['ADMIN', 'Admin', 'EMPLOYEE', 'Employee'] } },
      ];
    }

    const roles = (await prisma.role.findMany({
      where,
      include: roleInclude,
      orderBy: [{ isSystem: 'desc' }, { name: 'asc' }],
    })).filter((r) => isSuperAdmin || !isSuperAdminRole(r.name));

    return roles.map((r) => ({
      id:          r.id,
      name:        r.name,
      description: r.description,
      isSystem:    r.isSystem,
      isActive:    r.isActive,
      createdAt:   r.createdAt,
      userCount:   r._count.users,
      positionName: pickDesignationLabel(r.designations),
      permissionSummary: r.permissions.map((p) => p.moduleKey),
    }));
  },

  async getById(id: string) {
    const role = await prisma.role.findUnique({
      where: { id },
      include: {
        permissions: true,
        _count: { select: { users: { where: { isActive: true } } } },
        designations: {
          where: { isActive: true },
          select: { id: true, name: true, isAlias: true },
          orderBy: [{ isAlias: 'asc' }, { name: 'asc' }],
        },
      },
    });
    if (!role) return null;

    const permissionsMap: Record<string, object> = {};
    for (const p of role.permissions) {
      permissionsMap[p.moduleKey] = {
        canRead:    p.canRead,
        canWrite:   p.canWrite,
        canApprove: p.canApprove,
        canDelete:  p.canDelete,
        canExport:  p.canExport,
        employeeViewScope: p.employeeViewScope,
      };
    }

    return {
      id:          role.id,
      name:        role.name,
      description: role.description,
      isSystem:    role.isSystem,
      isActive:    role.isActive,
      createdAt:   role.createdAt,
      userCount:   role._count.users,
      positionName: pickDesignationLabel(role.designations),
      permissions: permissionsMap,
    };
  },

  async create(input: CreateRoleInput, creatorId: string) {
    const name = toTitleCaseLabel(input.name);
    if (!name) {
      return { error: 'Role name is required', status: 400 } as const;
    }

    if (isReservedAdminRoleName(name)) {
      return {
        error: 'Role name is reserved for core system administrators',
        status: 400,
      } as const;
    }

    await purgeUnusedDeactivatedRoles();
    const clash = await findRoleByName(name);
    if (clash) return { error: 'Role name already exists', status: 409 } as const;

    const newRole = await prisma.role.create({
      data: {
        name,
        description: input.description?.trim() || null,
        isSystem: false,
        createdBy: creatorId,
      },
    });

    // Populate module permissions: either cloned or defaults for all system modules
    if (input.cloneRoleId) {
      const sourcePerms = await prisma.rolePermission.findMany({
        where: { roleId: input.cloneRoleId },
      });
      if (sourcePerms.length > 0) {
        await prisma.rolePermission.createMany({
          data: sourcePerms.map((p) => ({
            roleId: newRole.id,
            moduleKey: p.moduleKey,
            canRead: p.canRead,
            canWrite: p.canWrite,
            canApprove: p.canApprove,
            canDelete: p.canDelete,
            canExport: p.canExport,
            employeeViewScope: p.employeeViewScope,
            updatedBy: creatorId,
          })),
        });
      }
    } else {
      const modules = await prisma.systemModule.findMany({
        where: { isActive: true },
        select: { key: true },
      });
      if (modules.length > 0) {
        await prisma.rolePermission.createMany({
          data: modules.map((m) => ({
            roleId: newRole.id,
            moduleKey: m.key,
            canRead: false,
            canWrite: false,
            canApprove: false,
            canDelete: false,
            canExport: false,
            employeeViewScope: 'NONE',
            updatedBy: creatorId,
          })),
        });
      }
    }

    return newRole;
  },

  async update(id: string, input: UpdateRoleInput, updaterId: string) {
    const role = await prisma.role.findUnique({ where: { id } });
    if (!role) return { error: 'Role not found', status: 404 } as const;

    const nextName = input.name ? toTitleCaseLabel(input.name) : undefined;
    if (nextName && nextName !== role.name) {
      if (role.isSystem || ['SUPERADMIN', 'SYSTEMADMIN', 'ADMIN', 'EMPLOYEE'].includes(canonicalRoleKey(role.name))) {
        return { error: 'Cannot rename a core system role', status: 400 } as const;
      }
      const userCount = await prisma.user.count({ where: { roleId: id, isActive: true } });
      if (userCount > 0) {
        return {
          error: `Cannot rename role: ${userCount} active user(s) assigned`,
          status: 409,
        } as const;
      }
      const clash = await findRoleByName(nextName);
      if (clash && clash.id !== id) return { error: 'Role name already exists', status: 409 } as const;
    }

    return prisma.role.update({
      where: { id },
      data: {
        ...(nextName ? { name: nextName } : {}),
        ...(input.description !== undefined ? { description: input.description } : {}),
        updatedBy: updaterId,
      },
    });
  },

  async softDelete(id: string, _requesterId: string) {
    const role = await prisma.role.findUnique({
      where: { id },
      include: { designations: { take: 1 } },
    });
    if (!role) return { error: 'Role not found', status: 404 } as const;

    if (role.isSystem || CORE_ROLE_KEYS.includes(canonicalRoleKey(role.name))) {
      return { error: 'Cannot delete a core system role', status: 400 } as const;
    }

    if (role.designations.length > 0) {
      return {
        error: 'This role is linked to a designation. Delete the designation first.',
        status: 400,
      } as const;
    }

    const userCount = await prisma.user.count({ where: { roleId: id } });
    if (userCount > 0) {
      return {
        error: `Cannot delete role: ${userCount} user(s) assigned`,
        status: 409,
      } as const;
    }

    const slotCount = await prisma.positionSlot.count({ where: { linkedRoleId: id } });
    if (slotCount > 0) {
      return {
        error: `Cannot delete role: ${slotCount} position account(s) still use it`,
        status: 409,
      } as const;
    }

    await prisma.$transaction([
      prisma.rolePermission.deleteMany({ where: { roleId: id } }),
      prisma.role.delete({ where: { id } }),
    ]);
    invalidateRolePermissionCache(id);

    return { message: 'Role deleted' };
  },
};
