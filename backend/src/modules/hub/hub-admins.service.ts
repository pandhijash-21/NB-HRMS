import { randomUUID } from 'crypto';
import { prisma } from '../../config/prisma';
import { hubApiService } from './hub.service';

function parseIdList(raw: unknown): number[] {
  if (Array.isArray(raw)) {
    return [...new Set(raw.map((n) => Number(n)).filter((n) => Number.isFinite(n) && n > 0))];
  }
  if (typeof raw === 'string' && raw.trim()) {
    try {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) {
        return [...new Set(parsed.map((n) => Number(n)).filter((n) => Number.isFinite(n) && n > 0))];
      }
    } catch {
      return raw
        .split(/[,;\s]+/)
        .map((n) => Number(n))
        .filter((n) => Number.isFinite(n) && n > 0);
    }
  }
  return [];
}

function pickEmail(emp: {
  addresses?: Array<{
    addressType?: string | null;
    personalEmail?: string | null;
    instituteEmail?: string | null;
  }> | null;
  user?: { username?: string | null } | null;
}): string {
  const local = (emp.addresses || []).find((a) => a.addressType === 'LOCAL');
  const any = (emp.addresses || [])[0];
  const candidates = [
    local?.personalEmail,
    local?.instituteEmail,
    any?.personalEmail,
    any?.instituteEmail,
  ]
    .map((e) => String(e || '').trim().toLowerCase())
    .filter((e) => e.includes('@'));
  if (candidates.length) return candidates[0];
  const username = String(emp.user?.username || '').trim().toLowerCase();
  return username.includes('@') ? username : '';
}

export const hubAdminsService = {
  async list() {
    const rows = await prisma.app2HubAdmin.findMany({
      where: { isActive: true },
      orderBy: { fullName: 'asc' },
    });
    return {
      employeeIds: rows.map((r) => r.employeeId),
      admins: rows.map((r) => ({
        id: r.id,
        employeeId: r.employeeId,
        userId: r.userId,
        email: r.email,
        fullName: r.fullName,
        username: r.username,
        isActive: r.isActive,
        grantedBy: r.grantedBy,
        updatedAt: r.updatedAt,
      })),
    };
  },

  async setAdmins(employeeIdsRaw: unknown, grantedBy?: string) {
    const employeeIds = parseIdList(employeeIdsRaw);

    const employees = employeeIds.length
      ? await prisma.employee.findMany({
          where: { id: { in: employeeIds }, status: 'ACTIVE' },
          include: {
            generalInfo: { select: { fullName: true } },
            addresses: {
              select: { addressType: true, personalEmail: true, instituteEmail: true },
            },
            user: { select: { id: true, username: true } },
          },
        })
      : [];

    const resolved = employees.map((emp) => {
      const email = pickEmail(emp);
      const fullName = emp.generalInfo?.fullName || emp.user?.username || `Employee #${emp.id}`;
      const username = emp.user?.username || null;
      return {
        employeeId: emp.id,
        userId: emp.userId || emp.user?.id || null,
        email,
        fullName,
        username,
      };
    });

    const missingEmail = resolved.filter((r) => !r.email);
    if (missingEmail.length) {
      throw new Error(
        `Cannot grant Hub admin without email for: ${missingEmail
          .map((r) => r.fullName)
          .join(', ')}. Add personal/institute email on the employee profile.`,
      );
    }

    const keepIds = new Set(resolved.map((r) => r.employeeId));

    await prisma.$transaction(async (tx) => {
      // Deactivate removed admins
      await tx.app2HubAdmin.updateMany({
        where: { isActive: true, employeeId: { notIn: [...keepIds] } },
        data: { isActive: false },
      });

      for (const row of resolved) {
        const existing = await tx.app2HubAdmin.findUnique({
          where: { employeeId: row.employeeId },
        });
        if (existing) {
          await tx.app2HubAdmin.update({
            where: { id: existing.id },
            data: {
              userId: row.userId,
              email: row.email,
              fullName: row.fullName,
              username: row.username,
              isActive: true,
              grantedBy: grantedBy || null,
            },
          });
        } else {
          await tx.app2HubAdmin.create({
            data: {
              id: randomUUID(),
              employeeId: row.employeeId,
              userId: row.userId,
              email: row.email,
              fullName: row.fullName,
              username: row.username,
              isActive: true,
              grantedBy: grantedBy || null,
            },
          });
        }
      }

      // Mirror into CRM settings for Settings UI / audit
      await tx.crmSetting.upsert({
        where: { key: 'hub_admin_employee_ids' },
        update: {
          value: JSON.stringify([...keepIds]),
          updatedBy: grantedBy || null,
          description: 'Employee IDs granted NB Hub admin access (managed from Partners)',
        },
        create: {
          key: 'hub_admin_employee_ids',
          value: JSON.stringify([...keepIds]),
          updatedBy: grantedBy || null,
          description: 'Employee IDs granted NB Hub admin access (managed from Partners)',
        },
      });
    });

    // Best-effort push to Hub API if/when endpoint exists
    try {
      await hubApiService.syncCrmAdmins(
        resolved.map((r) => ({
          employeeId: r.employeeId,
          email: r.email,
          fullName: r.fullName,
          username: r.username,
          userId: r.userId,
        })),
      );
    } catch (err: any) {
      // Shared DB table is source of truth; Hub API sync is optional.
      console.warn('[hubAdminsService] Hub API admin sync skipped:', err?.message || err);
    }

    return this.list();
  },
};
