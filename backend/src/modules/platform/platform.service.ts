import bcrypt from 'bcryptjs';
import { Prisma } from '@prisma/client';
import { prisma, platformPrisma, runWithTenantPrisma } from '../../config/prisma';
import {
  provisionTenantDatabase,
  dropTenantDatabase,
  disconnectTenantClient,
  getTenantPrismaByUrl,
  getPlatformOrganization,
  listIsolatedTenantOrgs,
  invalidateTenantRegistryCache,
} from '../../config/tenantDb';
import { redis, connectRedis } from '../../config/redis';
import { encryptPasswordForAdmin, decryptPasswordForAdmin } from '../../utils/passwordCrypto';
import { clearLoginLock, loadLocksByUserIds } from '../auth/loginLock.service';
import {
  invalidateUserRoleCache,
  isSuperAdminRole,
  isSystemAdminRole,
} from '../auth/permissions-map';

export type OnboardCompanyInput = {
  name: string;
  code: string;
  contactPerson?: string;
  email?: string;
  mobileNo?: string;
  address?: string;
  enabledModules?: string[];
  adminUsername: string;
  adminPassword: string;
};

export type UpdateCompanyInput = {
  name?: string;
  code?: string;
  contactPerson?: string;
  email?: string;
  mobileNo?: string;
  address?: string;
  enabledModules?: string[];
  isActive?: boolean;
};

export function parseModules(raw?: string | null): string[] {
  if (raw === null || raw === undefined || raw === '') return ['HRMS', 'CRM', 'ERP'];
  try {
    const parsed = JSON.parse(raw);
    if (Array.isArray(parsed)) return parsed.map((s) => String(s).trim().toUpperCase()).filter(Boolean);
  } catch {
    // Comma-separated fallback
    const parts = (raw ?? '').split(',').map((s) => s.trim().toUpperCase()).filter(Boolean);
    return parts;
  }
  return [];
}

const TENANT_ADMIN_ROLE_NAMES = ['ADMIN', 'SYSTEM_ADMIN', 'SYSTEM_ADMINISTRATOR'] as const;

/** Native System Admin login plus Super Admin-granted admins for this tenant. */
async function loadTenantAdminActors(org: { name: string; code: string }) {
  return prisma.user.findMany({
    where: {
      deletedAt: null,
      AND: [
        {
          OR: [
            { subOrganization: { equals: org.name, mode: 'insensitive' } },
            { subOrganization: { equals: org.code, mode: 'insensitive' } },
          ],
        },
        {
          OR: [
            { role: { name: { in: [...TENANT_ADMIN_ROLE_NAMES] } } },
            { companyAdminGranted: true },
          ],
        },
      ],
    },
    select: { id: true, employeeId: true },
  });
}

export const platformService = {
  /** Aggregated SaaS platform overview metrics */
  async getStats() {
    let dbStatus = 'HEALTHY';
    try {
      await prisma.$queryRaw`SELECT 1`;
    } catch {
      dbStatus = 'DOWN';
    }

    let redisStatus = 'CONNECTED';
    try {
      await connectRedis();
      await redis.ping();
    } catch {
      redisStatus = 'DEGRADED';
    }

    const [totalCompanies, activeCompanies, totalSystemAdmins, totalUsers, trashedCompanies, trashedAdmins] = await Promise.all([
      prisma.organization.count({ where: { deletedAt: null } }),
      prisma.organization.count({ where: { isActive: true, deletedAt: null } }),
      prisma.user.count({
        where: {
          OR: [
            { role: { name: { in: ['SYSTEM_ADMIN', 'SYSTEM_ADMINISTRATOR', 'ADMIN'] } } },
            { companyAdminGranted: true },
          ],
          isActive: true,
          deletedAt: null,
        },
      }),
      prisma.user.count({ where: { isActive: true, deletedAt: null } }),
      prisma.organization.count({ where: { deletedAt: { not: null } } }),
      prisma.user.count({ where: { deletedAt: { not: null } } }),
    ]);

    return {
      totalCompanies,
      activeCompanies,
      totalSystemAdmins,
      totalUsers,
      totalTrash: trashedCompanies + trashedAdmins,
      uptimeSeconds: Math.floor(process.uptime()),
      dbStatus,
      redisStatus,
      platformVersion: '2.5.0-enterprise',
    };
  },

  /** List all client companies (Tenants) */
  async listCompanies() {
    const orgs = await platformPrisma.organization.findMany({
      where: { deletedAt: null },
      orderBy: [{ createdAt: 'desc' }],
    });

    const results = await Promise.all(
      orgs.map(async (org) => {
        const db = org.databaseUrl ? getTenantPrismaByUrl(org.databaseUrl) : platformPrisma;
        const [userCount, adminUser] = await Promise.all([
          db.user.count({
            where: { subOrganization: org.name, deletedAt: null },
          }).catch(() => 0),
          db.user.findFirst({
            where: {
              subOrganization: org.name,
              deletedAt: null,
              OR: [
                { role: { name: { in: ['SYSTEM_ADMIN', 'SYSTEM_ADMINISTRATOR', 'ADMIN'] } } },
                { companyAdminGranted: true },
              ],
            },
            select: {
              id: true,
              username: true,
              isActive: true,
              lastLoginAt: true,
            },
            orderBy: { createdAt: 'asc' },
          }).catch(() => null),
        ]);

        return {
          id: org.id,
          name: org.name,
          code: org.code,
          contactPerson: org.contactPerson,
          email: org.email,
          mobileNo: org.mobileNo,
          address: [org.address1, org.city, org.state].filter(Boolean).join(', ') || null,
          isActive: org.isActive,
          enabledModules: parseModules(org.tagLine),
          databaseName: org.databaseName ?? null,
          isIsolatedDb: Boolean(org.databaseUrl),
          userCount,
          primaryAdmin: adminUser,
          createdAt: org.createdAt.toISOString(),
          updatedAt: org.updatedAt.toISOString(),
        };
      }),
    );

    return results;
  },

  /** Onboard a brand new client company and provision their root System Admin account */
  async onboardCompany(input: OnboardCompanyInput) {
    const trimmedName = input.name.trim();
    const cleanCode = input.code.trim().toUpperCase().replace(/\s+/g, '_');
    const cleanUsername = input.adminUsername.trim().toLowerCase();

    if (!trimmedName) throw new Error('Company name is required');
    if (!cleanCode) throw new Error('Company code is required');
    if (!cleanUsername) throw new Error('Admin username is required');
    if (!input.adminPassword || input.adminPassword.length < 6) {
      throw new Error('Admin password must be at least 6 characters');
    }

    // Check uniqueness in platform registry
    const existingOrg = await platformPrisma.organization.findFirst({
      where: {
        OR: [{ name: { equals: trimmedName, mode: 'insensitive' } }, { code: cleanCode }],
      },
    });
    if (existingOrg) {
      throw new Error(`A company with name "${trimmedName}" or code "${cleanCode}" already exists.`);
    }

    if (cleanUsername === 'superadmin') {
      throw new Error('Username "superadmin" is reserved.');
    }

    const modules = input.enabledModules && input.enabledModules.length > 0
      ? input.enabledModules
      : ['HRMS', 'CRM', 'ERP'];

    // Provision a brand-new, completely isolated PostgreSQL database for this company
    const { databaseName, databaseUrl } = await provisionTenantDatabase(cleanCode);
    let orgId: string | null = null;

    try {
      const org = await platformPrisma.organization.create({
        data: {
          name: trimmedName,
          code: cleanCode,
          contactPerson: input.contactPerson?.trim() || null,
          email: input.email?.trim() || null,
          mobileNo: input.mobileNo?.trim() || null,
          address1: input.address?.trim() || null,
          tagLine: JSON.stringify(modules),
          databaseName,
          databaseUrl,
          isActive: true,
        },
      });
      orgId = org.id;

      const tenantPrisma = getTenantPrismaByUrl(databaseUrl);
      const passwordHash = await bcrypt.hash(input.adminPassword, 12);
      const adminPasswordEnc = encryptPasswordForAdmin(input.adminPassword);

      const user = await runWithTenantPrisma(tenantPrisma, async () => {
        // Seed system modules, roles (ADMIN, EMPLOYEE), etc. from scratch in the new DB
        const { ensureErpModulePermissions } = await import('../../bootstrap/erpModules');
        await ensureErpModulePermissions({ skipPlatformUsers: true });

        // Mirror the Organization record (with the same ID) inside the tenant's own DB
        await tenantPrisma.organization.create({
          data: {
            id: org.id,
            name: org.name,
            code: org.code,
            contactPerson: org.contactPerson,
            email: org.email,
            mobileNo: org.mobileNo,
            address1: org.address1,
            tagLine: org.tagLine,
            databaseName,
            isActive: true,
          },
        });

        const tenantRoles = await tenantPrisma.role.findMany({ where: { isActive: true } });
        const sysAdminRole = tenantRoles.find((r) => {
          const key = String(r.name ?? '').toUpperCase().replace(/[\s_-]+/g, '');
          return key === 'ADMIN' || key === 'SYSTEMADMIN' || key === 'SYSTEMADMINISTRATOR';
        });
        if (!sysAdminRole) {
          throw new Error('Admin role could not be initialized in the new tenant database.');
        }

        const createdUser = await tenantPrisma.user.create({
          data: {
            username: cleanUsername,
            roleId: sysAdminRole.id,
            subOrganization: org.name,
            passwordHash,
            adminPasswordEnc,
            isActive: true,
            isFirstLogin: false,
          },
          select: {
            id: true,
            username: true,
            subOrganization: true,
            role: { select: { id: true, name: true } },
            createdAt: true,
          },
        });

        const { orgAdminPermissionService } = await import('./org-admin-permission.service');
        await orgAdminPermissionService.seedForOrganization(org.id, modules, createdUser.id);

        return createdUser;
      });

      invalidateTenantRegistryCache();

      return {
        company: {
          id: org.id,
          name: org.name,
          code: org.code,
          contactPerson: org.contactPerson,
          email: org.email,
          mobileNo: org.mobileNo,
          enabledModules: modules,
          databaseName,
          isActive: org.isActive,
        },
        admin: {
          id: user.id,
          username: user.username,
          role: user.role.name,
        },
      };
    } catch (err) {
      if (orgId) {
        await platformPrisma.organization.delete({ where: { id: orgId } }).catch(() => {});
      }
      await dropTenantDatabase(databaseName).catch(() => {});
      invalidateTenantRegistryCache();
      throw err;
    }
  },

  /** Update company details, status (suspend/activate), or module entitlements */
  async updateCompany(id: string, input: UpdateCompanyInput) {
    const existing = await platformPrisma.organization.findUnique({ where: { id } });
    if (!existing) throw new Error('Company not found');

    const updateData: Record<string, unknown> = {};
    if (input.name !== undefined) updateData.name = input.name.trim();
    if (input.code !== undefined) {
      updateData.code = input.code.trim().toUpperCase().replace(/\s+/g, '_');
    }
    if (input.contactPerson !== undefined) updateData.contactPerson = input.contactPerson.trim() || null;
    if (input.email !== undefined) updateData.email = input.email.trim() || null;
    if (input.mobileNo !== undefined) updateData.mobileNo = input.mobileNo.trim() || null;
    if (input.address !== undefined) updateData.address1 = input.address.trim() || null;
    if (input.isActive !== undefined) updateData.isActive = Boolean(input.isActive);
    if (input.enabledModules !== undefined) {
      updateData.tagLine = JSON.stringify(input.enabledModules);
    }

    const updated = await platformPrisma.organization.update({
      where: { id },
      data: updateData,
    });
    invalidateTenantRegistryCache();

    try {
      const { invalidateLicenseCache } = require('../../middleware/tenantLicense');
      invalidateLicenseCache(existing.name);
      if (input.name) invalidateLicenseCache(input.name);
    } catch {}

    const targetClient = existing.databaseUrl
      ? getTenantPrismaByUrl(existing.databaseUrl)
      : platformPrisma;

    await runWithTenantPrisma(targetClient, async () => {
      if (existing.databaseUrl) {
        await targetClient.organization.update({
          where: { id },
          data: updateData,
        }).catch(() => {});
      }

      // If company name was updated, synchronize users' subOrganization
      if (input.name && input.name.trim() !== existing.name) {
        await targetClient.user.updateMany({
          where: { subOrganization: existing.name },
          data: { subOrganization: input.name.trim() },
        });
      }

      if (input.enabledModules !== undefined) {
        const { orgAdminPermissionService } = await import('./org-admin-permission.service');
        const modules = parseModules(updated.tagLine);
        await orgAdminPermissionService.trimUnlicensed(id, modules);
        // Ensure newly licensed suites get seeded rows (create-only)
        await orgAdminPermissionService.seedForOrganization(id, modules);
      }
    });

    return {
      id: updated.id,
      name: updated.name,
      code: updated.code,
      contactPerson: updated.contactPerson,
      email: updated.email,
      mobileNo: updated.mobileNo,
      isActive: updated.isActive,
      enabledModules: parseModules(updated.tagLine),
      updatedAt: updated.updatedAt.toISOString(),
    };
  },

  /** List all client company System Admins across tenants */
  async listSystemAdmins() {
    const admins = await prisma.user.findMany({
      where: {
        OR: [
          { role: { name: { in: ['SYSTEM_ADMIN', 'SYSTEM_ADMINISTRATOR', 'ADMIN'] } } },
          { companyAdminGranted: true },
        ],
        deletedAt: null,
      },
      select: {
        id: true,
        username: true,
        subOrganization: true,
        isActive: true,
        isFirstLogin: true,
        lastLoginAt: true,
        createdAt: true,
        adminPasswordEnc: true,
        companyAdminGranted: true,
        role: { select: { id: true, name: true } },
        employee: {
          select: {
            id: true,
            generalInfo: { select: { fullName: true, designation: true, employeeCode: true } },
          },
        },
      },
      orderBy: [{ createdAt: 'desc' }],
    });

    const userIds = admins.map((a) => a.id);
    const lockMap = await loadLocksByUserIds(userIds);

    return admins.map((admin) => {
      const locks = lockMap[admin.id];
      const plainPassword = decryptPasswordForAdmin(admin.adminPasswordEnc);

      return {
        id: admin.id,
        username: admin.username,
        companyName: admin.subOrganization || 'Unassigned',
        role: admin.role.name,
        designation: admin.employee?.generalInfo?.designation ?? null,
        fullName: admin.employee?.generalInfo?.fullName ?? admin.username,
        companyAdminGranted: admin.companyAdminGranted === true,
        isNativeAdmin: isSystemAdminRole(admin.role.name),
        isActive: admin.isActive,
        isFirstLogin: admin.isFirstLogin,
        lastLoginAt: admin.lastLoginAt?.toISOString() ?? null,
        createdAt: admin.createdAt.toISOString(),
        plainPassword,
        loginBlocked: locks?.loginBlocked ?? false,
        loginTemporarilyLocked: locks?.loginTemporarilyLocked ?? false,
        loginLockedUntil: locks?.loginLockedUntil ?? null,
        loginFailCount: locks?.loginFailCount ?? 0,
      };
    });
  },

  async listCompanyPeople(organizationId: string, search?: string) {
    const org = await prisma.organization.findFirst({
      where: { id: organizationId, deletedAt: null },
    });
    if (!org) throw new Error('Company not found');

    const admins = await loadTenantAdminActors(org);
    const adminIds = [...new Set(admins.map((a) => a.id))];
    const adminEmployeeIds = admins
      .map((a) => a.employeeId)
      .filter((id): id is number => typeof id === 'number' && id > 0);

    if (adminIds.length === 0) return [];

    const q = search?.trim() ?? '';
    const createdByAdmins: Prisma.EmployeeWhereInput = {
      OR: [
        { createdBy: { in: adminIds } },
        { user: { createdBy: { in: adminIds } } },
        { user: { id: { in: adminIds } } },
        ...(adminEmployeeIds.length > 0 ? [{ id: { in: adminEmployeeIds } }] : []),
      ],
    };

    const searchMatch: Prisma.EmployeeWhereInput | null =
      q.length >= 2
        ? {
            OR: [
              { generalInfo: { fullName: { contains: q, mode: 'insensitive' } } },
              { generalInfo: { employeeCode: { contains: q, mode: 'insensitive' } } },
              { generalInfo: { designation: { contains: q, mode: 'insensitive' } } },
              { user: { username: { contains: q, mode: 'insensitive' } } },
            ],
          }
        : null;

    const where: Prisma.EmployeeWhereInput = searchMatch
      ? { AND: [createdByAdmins, searchMatch] }
      : createdByAdmins;

    const peopleInclude = {
      generalInfo: {
        select: {
          fullName: true,
          designation: true,
          employeeCode: true,
          organization: true,
        },
      },
      user: {
        select: {
          id: true,
          username: true,
          isActive: true,
          deletedAt: true,
          companyAdminGranted: true,
          subOrganization: true,
          role: { select: { name: true } },
        },
      },
    } satisfies Prisma.EmployeeInclude;

    const employees = await prisma.employee.findMany({
      where,
      include: peopleInclude,
      orderBy: { id: 'asc' },
      take: 300,
    });

    return employees.map((emp) => {
      const user = emp.user && !emp.user.deletedAt ? emp.user : null;
      const roleName = user?.role?.name ?? null;
      const isNativeAdmin = isSystemAdminRole(roleName);
      const granted = user?.companyAdminGranted === true;
      const isSuper = isSuperAdminRole(roleName) || isSuperAdminRole(user?.username);
      return {
        employeeId: emp.id,
        userId: user?.id ?? null,
        fullName: emp.generalInfo?.fullName ?? `Employee #${emp.id}`,
        employeeCode: emp.generalInfo?.employeeCode ?? null,
        designation: emp.generalInfo?.designation ?? null,
        username: user?.username ?? null,
        roleName,
        isActive: user?.isActive ?? false,
        hasLoginAccount: Boolean(user),
        isNativeAdmin,
        companyAdminGranted: granted,
        hasCompanyAdminPrivileges: !isSuper && (isNativeAdmin || granted),
        isSuperAdmin: isSuper,
        canGrant: Boolean(user) && !isSuper && !isNativeAdmin && !granted,
        canRevoke: Boolean(user) && !isSuper && !isNativeAdmin && granted,
      };
    });
  },

  async grantCompanyAdmin(organizationId: string, employeeId: number, grantedBy: string) {
    const org = await prisma.organization.findFirst({
      where: { id: organizationId, deletedAt: null },
    });
    if (!org) throw new Error('Company not found');

    const emp = await prisma.employee.findUnique({
      where: { id: employeeId },
      include: {
        generalInfo: true,
        user: { include: { role: true } },
      },
    });
    if (!emp) throw new Error('Employee not found');

    if (!emp.user || emp.user.deletedAt) {
      throw new Error('This person has no login account. Create a user first, then grant admin.');
    }
    if (isSuperAdminRole(emp.user.role?.name) || isSuperAdminRole(emp.user.username)) {
      throw new Error('Cannot change Superadmin privileges from this screen.');
    }
    if (isSystemAdminRole(emp.user.role?.name)) {
      throw new Error('This account is already the company System Admin.');
    }

    await prisma.user.update({
      where: { id: emp.user.id },
      data: {
        companyAdminGranted: true,
        subOrganization: org.name,
        updatedBy: grantedBy,
      },
    });
    invalidateUserRoleCache(emp.user.id);

    return this.listCompanyPeople(organizationId);
  },

  async revokeCompanyAdmin(organizationId: string, employeeId: number, revokedBy: string) {
    const org = await prisma.organization.findFirst({
      where: { id: organizationId, deletedAt: null },
    });
    if (!org) throw new Error('Company not found');

    const emp = await prisma.employee.findUnique({
      where: { id: employeeId },
      include: { user: { include: { role: true } } },
    });
    if (!emp?.user) throw new Error('Employee login account not found');
    if (isSuperAdminRole(emp.user.role?.name) || isSuperAdminRole(emp.user.username)) {
      throw new Error('Cannot change Superadmin privileges from this screen.');
    }
    if (isSystemAdminRole(emp.user.role?.name)) {
      throw new Error('Cannot revoke the built-in System Admin account. Designation stays with that login.');
    }

    await prisma.user.update({
      where: { id: emp.user.id },
      data: {
        companyAdminGranted: false,
        updatedBy: revokedBy,
      },
    });
    invalidateUserRoleCache(emp.user.id);

    return this.listCompanyPeople(organizationId);
  },

  /** Reset a client company system admin's password */
  async resetAdminPassword(userId: string, newPassword: string) {
    if (!newPassword || newPassword.length < 6) {
      throw new Error('Password must be at least 6 characters');
    }

    const user = await prisma.user.findUnique({
      where: { id: userId },
      include: { role: true },
    });
    if (!user) throw new Error('User not found');

    if (isSuperAdminRole(user.role.name)) {
      throw new Error('Cannot reset Superadmin platform password via tenant console.');
    }

    const passwordHash = await bcrypt.hash(newPassword, 12);
    const adminPasswordEnc = encryptPasswordForAdmin(newPassword);

    await prisma.user.update({
      where: { id: userId },
      data: {
        passwordHash,
        adminPasswordEnc,
        isFirstLogin: false,
      },
    });

    await clearLoginLock({ userId, aliases: [user.username ?? ''] });

    return { success: true, message: `Password for "${user.username}" reset successfully.` };
  },

  /** Unlock a locked client company system admin account */
  async unlockAdminAccount(userId: string) {
    const user = await prisma.user.findUnique({ where: { id: userId } });
    if (!user) throw new Error('User not found');

    await clearLoginLock({ userId, aliases: [user.username ?? ''] });

    return { success: true, message: `Account "${user.username}" unlocked successfully.` };
  },

  /** Move a client company to Trash (30-day soft delete) */
  async trashCompany(id: string, superadminPassword?: string, superadminUserId?: string) {
    await verifySuperAdminPassword(superadminUserId, superadminPassword);

    const org = await platformPrisma.organization.findUnique({ where: { id } });
    if (!org) throw new Error('Company not found');
    if (org.deletedAt) throw new Error('Company is already in Trash');

    const trashedAt = new Date();
    await platformPrisma.organization.update({
      where: { id },
      data: {
        deletedAt: trashedAt,
        isActive: false,
      },
    });

    const tenantDb = org.databaseUrl ? getTenantPrismaByUrl(org.databaseUrl) : platformPrisma;
    await runWithTenantPrisma(tenantDb, async () => {
      await tenantDb.organization.updateMany({
        where: { id },
        data: { deletedAt: trashedAt, isActive: false },
      }).catch(() => {});
      await tenantDb.user.updateMany({
        where: { role: { name: { not: 'SUPERADMIN' } } },
        data: { deletedAt: trashedAt, isActive: false },
      });
    });

    invalidateTenantRegistryCache();
    return { success: true, message: `Company "${org.name}" moved to Trash for 30 days.` };
  },

  /** Restore a client company from Trash */
  async restoreCompany(id: string) {
    const org = await platformPrisma.organization.findUnique({ where: { id } });
    if (!org) throw new Error('Company not found');
    if (!org.deletedAt) throw new Error('Company is not in Trash');

    await platformPrisma.organization.update({
      where: { id },
      data: {
        deletedAt: null,
        isActive: true,
      },
    });

    const tenantDb = org.databaseUrl ? getTenantPrismaByUrl(org.databaseUrl) : platformPrisma;
    await runWithTenantPrisma(tenantDb, async () => {
      await tenantDb.organization.updateMany({
        where: { id },
        data: { deletedAt: null, isActive: true },
      }).catch(() => {});
      await tenantDb.user.updateMany({
        where: { deletedAt: { not: null }, role: { name: { not: 'SUPERADMIN' } } },
        data: { deletedAt: null, isActive: true },
      });
    });

    invalidateTenantRegistryCache();
    return { success: true, message: `Company "${org.name}" restored successfully.` };
  },

  /** Permanently purge a client company and its records */
  async purgeCompany(id: string, superadminPassword?: string, superadminUserId?: string) {
    await verifySuperAdminPassword(superadminUserId, superadminPassword);

    const org = await getPlatformOrganization(id);
    if (!org) throw new Error('Company not found');
    if (!org.deletedAt) {
      throw new Error('Move the company to Trash before permanently deleting it.');
    }

    await permanentlyDeleteCompany(org);

    return { success: true, message: `Company "${org.name}" permanently deleted.` };
  },

  /** Move a System Admin to Trash (30-day soft delete) */
  async trashAdmin(id: string, superadminPassword?: string, superadminUserId?: string) {
    await verifySuperAdminPassword(superadminUserId, superadminPassword);

    const user = await prisma.user.findUnique({
      where: { id },
      include: { role: true },
    });
    if (!user) throw new Error('User not found');
    if (isSuperAdminRole(user.role.name)) {
      throw new Error('Cannot delete or trash root Superadmin account.');
    }
    if (user.deletedAt) throw new Error('User is already in Trash');

    await prisma.user.update({
      where: { id },
      data: {
        deletedAt: new Date(),
        isActive: false,
      },
    });

    // Invalidate sessions in Redis
    try {
      await connectRedis();
      await redis.del(`session:${id}`);
    } catch {
      // Redis unavailable
    }

    return { success: true, message: `System admin "${user.username}" moved to Trash for 30 days.` };
  },

  /** Restore a System Admin from Trash */
  async restoreAdmin(id: string) {
    const user = await prisma.user.findUnique({ where: { id } });
    if (!user) throw new Error('User not found');
    if (!user.deletedAt) throw new Error('User is not in Trash');

    await prisma.user.update({
      where: { id },
      data: {
        deletedAt: null,
        isActive: true,
      },
    });

    return { success: true, message: `System admin "${user.username}" restored successfully.` };
  },

  /** Permanently purge a System Admin */
  async purgeAdmin(id: string, superadminPassword?: string, superadminUserId?: string) {
    await verifySuperAdminPassword(superadminUserId, superadminPassword);

    const user = await prisma.user.findUnique({
      where: { id },
      include: { role: true },
    });
    if (!user) throw new Error('User not found');
    if (isSuperAdminRole(user.role.name)) {
      throw new Error('Cannot purge root Superadmin account.');
    }

    await safelyDeleteUserIds([id]);

    return { success: true, message: `System admin "${user.username}" permanently deleted.` };
  },

  /** Automatically purge items in Trash older than 30 days */
  async autoPurgeExpiredTrash() {
    const thirtyDaysAgo = new Date(Date.now() - 30 * 24 * 60 * 60 * 1000);

    // 1. Expired users on the platform DB
    const expiredUsers = await platformPrisma.user.findMany({
      where: {
        deletedAt: { lte: thirtyDaysAgo },
        role: { name: { not: 'SUPERADMIN' } },
      },
      select: { id: true },
    });
    if (expiredUsers.length > 0) {
      await runWithTenantPrisma(platformPrisma, async () => {
        await safelyDeleteUserIds(expiredUsers.map((u) => u.id));
      });
    }

    // 2. Expired organizations
    const expiredOrgs = await platformPrisma.organization.findMany({
      where: { deletedAt: { lte: thirtyDaysAgo } },
    });
    for (const org of expiredOrgs) {
      await permanentlyDeleteCompany(org);
    }
  },

  /** Retrieve all items currently in Trash with countdown calculation */
  async getTrash() {
    await this.autoPurgeExpiredTrash();

    const [trashedOrgs, trashedUsers] = await Promise.all([
      platformPrisma.organization.findMany({
        where: { deletedAt: { not: null } },
        orderBy: [{ deletedAt: 'desc' }],
      }),
      platformPrisma.user.findMany({
        where: {
          deletedAt: { not: null },
          role: { name: { not: 'SUPERADMIN' } },
        },
        include: { role: true },
        orderBy: [{ deletedAt: 'desc' }],
      }),
    ]);

    const calculateDays = (deletedAt: Date) => {
      const expiresAt = new Date(deletedAt.getTime() + 30 * 24 * 60 * 60 * 1000);
      const remainingMs = expiresAt.getTime() - Date.now();
      const daysRemaining = Math.max(0, Math.ceil(remainingMs / (24 * 60 * 60 * 1000)));
      return { expiresAt: expiresAt.toISOString(), daysRemaining };
    };

    const companies = trashedOrgs.map((org) => {
      const { expiresAt, daysRemaining } = calculateDays(org.deletedAt!);
      return {
        id: org.id,
        name: org.name,
        code: org.code,
        contactPerson: org.contactPerson,
        email: org.email,
        type: 'COMPANY' as const,
        deletedAt: org.deletedAt!.toISOString(),
        expiresAt,
        daysRemaining,
      };
    });

    const admins = trashedUsers.map((user) => {
      const { expiresAt, daysRemaining } = calculateDays(user.deletedAt!);
      return {
        id: user.id,
        username: user.username,
        companyName: user.subOrganization || 'Unassigned',
        role: user.role.name,
        type: 'ADMIN' as const,
        deletedAt: user.deletedAt!.toISOString(),
        expiresAt,
        daysRemaining,
      };
    });

    return {
      companies,
      admins,
      totalCount: companies.length + admins.length,
    };
  },

  /** Empty all trash immediately */
  async emptyTrash(superadminPassword?: string, superadminUserId?: string) {
    await verifySuperAdminPassword(superadminUserId, superadminPassword);

    const trashedOrgs = await platformPrisma.organization.findMany({
      where: { deletedAt: { not: null } },
    });
    for (const org of trashedOrgs) {
      await permanentlyDeleteCompany(org);
    }

    const trashedUsers = await platformPrisma.user.findMany({
      where: {
        deletedAt: { not: null },
        role: { name: { not: 'SUPERADMIN' } },
      },
      select: { id: true },
    });
    if (trashedUsers.length > 0) {
      await runWithTenantPrisma(platformPrisma, async () => {
        await safelyDeleteUserIds(trashedUsers.map((u) => u.id));
      });
    }

    return { success: true, message: 'Trash bin emptied successfully.' };
  },

  /** Permanently purge ALL non-superadmin client and tenant data (Fresh Clean Database Reset) */
  async purgeAllData(superadminPassword?: string, superadminUserId?: string) {
    await verifySuperAdminPassword(superadminUserId, superadminPassword);

    // 1. Find all non-superadmin users
    const nonSuperadminUsers = await prisma.user.findMany({
      where: {
        role: { name: { not: 'SUPERADMIN' } },
        username: { not: 'superadmin' },
      },
      select: { id: true },
    });
    if (nonSuperadminUsers.length > 0) {
      await safelyDeleteUserIds(nonSuperadminUsers.map((u) => u.id));
    }

    // 2. Find all organizations
    const allOrgs = await prisma.organization.findMany({
      select: { id: true, name: true },
    });
    for (const org of allOrgs) {
      await safelyDeleteOrg(org.id, org.name);
    }

    // 3. Clear any remaining non-superadmin employee records
    const remainingEmployees = await prisma.employee.findMany({
      where: {
        id: { not: 1 },
      },
      select: { id: true },
    });
    if (remainingEmployees.length) {
      const empIds = remainingEmployees.map((e) => e.id);
      await prisma.employeeGeneralInfo.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.employeePersonalInfo.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.employeeAddress.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.employeeOtherInfo.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.familyMember.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.academicQualification.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.employeeExperience.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.employeeSalaryInfo.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.employeeBankInfo.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.employeeAttendanceSettings.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.employeeAssignment.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.employeeSalaryRecord.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.positionAssignment.deleteMany({ where: { holderEmployeeId: { in: empIds } } });
      await prisma.locationHistory.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.trip.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.trackingEvent.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.leaveBalance.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.leaveAuditLog.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.leaveApplication.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.monthlyLWPRecord.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.absenceRecord.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.attendancePunch.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.reimbursementClaim.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.employeeLetterDocument.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.changeRequest.deleteMany({ where: { employeeId: { in: empIds } } });
      await prisma.employee.deleteMany({ where: { id: { in: empIds } } });
    }

    return { success: true, message: 'All tenant and client data purged successfully. Fresh clean database active.' };
  },

  /**
   * List all admin and associated company accounts for Superadmin inspection & auth bypass.
   * Excludes the superadmin master account itself.
   */
  async listAllAccounts(options?: {
    companyName?: string;
    roleType?: 'ALL' | 'ADMIN' | 'STAFF';
    search?: string;
    limit?: number;
    offset?: number;
  }) {
    const { companyName, roleType = 'ALL', search, limit = 100, offset = 0 } = options ?? {};

    const where: Prisma.UserWhereInput = {
      deletedAt: null,
    };

    // Exclude superadmin accounts from account listing
    where.NOT = {
      OR: [
        { username: { equals: 'superadmin', mode: 'insensitive' } },
        { role: { name: { in: ['SUPERADMIN', 'SUPER_ADMIN'] } } },
      ],
    };

    if (companyName && companyName !== 'ALL') {
      where.subOrganization = companyName;
    }

    if (roleType === 'ADMIN') {
      where.OR = [
        { role: { name: { in: ['SYSTEM_ADMIN', 'SYSTEM_ADMINISTRATOR', 'ADMIN'] } } },
        { companyAdminGranted: true },
      ];
    } else if (roleType === 'STAFF') {
      where.AND = [
        { role: { name: { notIn: ['SYSTEM_ADMIN', 'SYSTEM_ADMINISTRATOR', 'ADMIN'] } } },
        { companyAdminGranted: false },
      ];
    }

    if (search && search.trim().length > 0) {
      const q = search.trim();
      where.AND = [
        ...(Array.isArray(where.AND) ? where.AND : where.AND ? [where.AND] : []),
        {
          OR: [
            { username: { contains: q, mode: 'insensitive' } },
            { subOrganization: { contains: q, mode: 'insensitive' } },
            {
              employee: {
                OR: [
                  { generalInfo: { fullName: { contains: q, mode: 'insensitive' } } },
                  { generalInfo: { employeeCode: { contains: q, mode: 'insensitive' } } },
                  { generalInfo: { designation: { contains: q, mode: 'insensitive' } } },
                ],
              },
            },
          ],
        },
      ];
    }

    const [total, users] = await Promise.all([
      prisma.user.count({ where }),
      prisma.user.findMany({
        where,
        select: {
          id: true,
          username: true,
          subOrganization: true,
          isActive: true,
          companyAdminGranted: true,
          lastLoginAt: true,
          createdAt: true,
          role: { select: { id: true, name: true } },
          employee: {
            select: {
              id: true,
              generalInfo: {
                select: {
                  fullName: true,
                  designation: true,
                  employeeCode: true,
                },
              },
            },
          },
        },
        orderBy: [{ subOrganization: 'asc' }, { createdAt: 'desc' }],
        take: limit,
        skip: offset,
      }),
    ]);

    return {
      total,
      accounts: users.map((u) => {
        const isSystemAdmin =
          ['SYSTEM_ADMIN', 'SYSTEM_ADMINISTRATOR', 'ADMIN'].includes(u.role?.name?.toUpperCase() ?? '') ||
          u.companyAdminGranted;

        return {
          id: u.id,
          username: u.username,
          companyName: u.subOrganization || 'Unassigned',
          roleName: u.role?.name || (isSystemAdmin ? 'SYSTEM_ADMIN' : 'STAFF'),
          isSystemAdmin,
          isActive: u.isActive,
          lastLoginAt: u.lastLoginAt ? u.lastLoginAt.toISOString() : null,
          createdAt: u.createdAt.toISOString(),
          employeeId: u.employee?.id ?? null,
          fullName: u.employee?.generalInfo?.fullName ?? u.username,
          designation: u.employee?.generalInfo?.designation ?? (isSystemAdmin ? 'System Administrator' : 'Staff'),
          employeeCode: u.employee?.generalInfo?.employeeCode ?? null,
        };
      }),
    };
  },
};

/** Superadmin Password Verification Helper */
export async function verifySuperAdminPassword(superAdminUserId?: string, passwordAttempt?: string) {
  if (!passwordAttempt || !passwordAttempt.trim()) {
    throw new Error('Superadmin password confirmation is required for this action.');
  }
  let superadmin: { passwordHash: string } | null = null;
  if (superAdminUserId) {
    superadmin = await platformPrisma.user.findUnique({
      where: { id: superAdminUserId },
      select: { passwordHash: true },
    });
  }
  if (!superadmin) {
    superadmin = await platformPrisma.user.findFirst({
      where: {
        OR: [
          { username: 'superadmin' },
          { role: { name: { in: ['SUPERADMIN', 'Superadmin'] } } },
        ],
      },
      select: { passwordHash: true },
    });
  }
  if (!superadmin || !superadmin.passwordHash) {
    throw new Error('Superadmin verification failed.');
  }
  const valid = await bcrypt.compare(passwordAttempt.trim(), superadmin.passwordHash);
  if (!valid) {
    throw new Error('Incorrect Superadmin password. Action rejected.');
  }
}

/** Safe Cascade Deletion Helper for Users */
export async function safelyDeleteUserIds(userIds: string[]) {
  if (!userIds.length) return;

  // 1. Delete associated employee records & unbind approvers
  const employees = await prisma.employee.findMany({
    where: { userId: { in: userIds } },
    select: { id: true },
  });

  if (employees.length) {
    const empIds = employees.map((e) => e.id);

    const apps = await prisma.leaveApplication.findMany({
      where: { employeeId: { in: empIds } },
      select: { id: true },
    });
    if (apps.length) {
      await prisma.leaveApprovalStep.deleteMany({
        where: { applicationId: { in: apps.map((a) => a.id) } },
      });
    }
    await prisma.leaveApplication.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.leaveBalance.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.leaveAuditLog.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.monthlyLWPRecord.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.absenceRecord.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.attendancePunch.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.employeeAttendanceSettings.deleteMany({ where: { employeeId: { in: empIds } } });

    const salaryRecords = await prisma.employeeSalaryRecord.findMany({
      where: { employeeId: { in: empIds } },
      select: { id: true },
    });
    if (salaryRecords.length) {
      await prisma.employeeSalaryColumnValue.deleteMany({
        where: { salaryRecordId: { in: salaryRecords.map((r) => r.id) } },
      });
    }
    await prisma.employeeSalaryRecord.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.employeeSalaryInfo.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.employeeBankInfo.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.employeeLetterDocument.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.reimbursementClaim.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.changeRequest.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.auditLog.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.locationHistory.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.trip.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.trackingEvent.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.positionAssignment.deleteMany({ where: { holderEmployeeId: { in: empIds } } });
    await prisma.employeeAssignment.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.departmentApprover.deleteMany({ where: { hodEmployeeId: { in: empIds } } });
    await prisma.instituteApprover.deleteMany({ where: { hoiEmployeeId: { in: empIds } } });
    await prisma.globalApprover.updateMany({ where: { vcEmployeeId: { in: empIds } }, data: { vcEmployeeId: null } });
    await prisma.globalApprover.updateMany({ where: { registrarEmployeeId: { in: empIds } }, data: { registrarEmployeeId: null } });
    await prisma.orgTreeContact.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.crmFollowUp.updateMany({ where: { assignedToId: { in: empIds } }, data: { assignedToId: null } });
    await prisma.familyMember.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.academicQualification.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.employeeExperience.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.employeeAddress.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.employeePersonalInfo.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.employeeOtherInfo.deleteMany({ where: { employeeId: { in: empIds } } });
    await prisma.employeeGeneralInfo.deleteMany({ where: { employeeId: { in: empIds } } });

    // Break User ↔ Employee link before deleting employee rows
    await prisma.user.updateMany({
      where: { employeeId: { in: empIds } },
      data: { employeeId: null },
    });

    await prisma.employee.deleteMany({ where: { id: { in: empIds } } });
  }

  await prisma.employeeGeneralInfo.updateMany({
    where: { firstApproverUserId: { in: userIds } },
    data: { firstApproverUserId: null },
  });
  await prisma.employeeGeneralInfo.updateMany({
    where: { secondApproverUserId: { in: userIds } },
    data: { secondApproverUserId: null },
  });
  await prisma.employeeGeneralInfo.updateMany({
    where: { thirdApproverUserId: { in: userIds } },
    data: { thirdApproverUserId: null },
  });

  // 2. OrgTrees & Contacts created by user
  const trees = await prisma.orgTree.findMany({
    where: { createdById: { in: userIds } },
    select: { id: true },
  });
  if (trees.length) {
    const treeIds = trees.map((t) => t.id);
    await prisma.orgTreeContact.deleteMany({ where: { treeId: { in: treeIds } } });
    await prisma.orgTree.deleteMany({ where: { id: { in: treeIds } } });
  }

  // 3. WorkTasks & TaskEvents
  await prisma.workTaskEvent.deleteMany({ where: { actorUserId: { in: userIds } } });
  const tasks = await prisma.workTask.findMany({
    where: {
      OR: [
        { assignerUserId: { in: userIds } },
        { assigneeUserId: { in: userIds } },
        { extraApproverUserId: { in: userIds } },
      ],
    },
    select: { id: true },
  });
  if (tasks.length) {
    const taskIds = tasks.map((t) => t.id);
    await prisma.workTaskSubtask.deleteMany({ where: { taskId: { in: taskIds } } });
    await prisma.workTaskEvent.deleteMany({ where: { taskId: { in: taskIds } } });
    await prisma.workTask.deleteMany({ where: { id: { in: taskIds } } });
  }

  // 4. Chat & Meetings
  await prisma.chatReaction.deleteMany({ where: { userId: { in: userIds } } });
  await prisma.chatMessage.deleteMany({ where: { senderId: { in: userIds } } });
  await prisma.chatChannelMember.deleteMany({ where: { userId: { in: userIds } } });
  await prisma.chatChannel.deleteMany({ where: { createdById: { in: userIds } } });
  await prisma.meetingParticipant.deleteMany({ where: { userId: { in: userIds } } });
  await prisma.meetingChatMessage.deleteMany({
    where: {
      OR: [
        { senderUserId: { in: userIds } },
        { recipientUserId: { in: userIds } },
      ],
    },
  });
  await prisma.meeting.deleteMany({ where: { hostUserId: { in: userIds } } });

  // 5. Audit logs
  await prisma.auditLog.deleteMany({ where: { changedBy: { in: userIds } } });

  // Unlink position slots bound to these users
  await prisma.positionSlot.updateMany({
    where: { userId: { in: userIds } },
    data: { userId: null },
  });

  // Finally delete users (excluding SUPERADMIN)
  await prisma.user.deleteMany({
    where: {
      id: { in: userIds },
      role: { name: { not: 'SUPERADMIN' } },
    },
  });
}

/** Permanently remove a trashed company, including its isolated database. */
export async function permanentlyDeleteCompany(org: {
  id: string;
  name: string;
  databaseUrl?: string | null;
  databaseName?: string | null;
}) {
  if (org.databaseUrl && org.databaseName) {
    await disconnectTenantClient(org.databaseUrl);
    await dropTenantDatabase(org.databaseName);
  } else {
    await runWithTenantPrisma(platformPrisma, async () => {
      await safelyDeleteOrg(org.id, org.name);
    });
    return;
  }

  await platformPrisma.organization.delete({ where: { id: org.id } }).catch(() => {});
  invalidateTenantRegistryCache();
}

/** Safe Cascade Deletion Helper for Organizations */
export async function safelyDeleteOrg(orgId: string, orgName: string) {
  // Find users in this organization
  const users = await prisma.user.findMany({
    where: {
      subOrganization: orgName,
      role: { name: { not: 'SUPERADMIN' } },
    },
    select: { id: true },
  });
  if (users.length) {
    await safelyDeleteUserIds(users.map((u) => u.id));
  }
  // Unlink ERP projects and Institutes
  await prisma.erpProject.updateMany({
    where: { organizationId: orgId },
    data: { organizationId: null },
  });
  await prisma.institute.updateMany({
    where: { parentOrganizationId: orgId },
    data: { parentOrganizationId: null },
  });
  await prisma.organization.delete({ where: { id: orgId } });
}
