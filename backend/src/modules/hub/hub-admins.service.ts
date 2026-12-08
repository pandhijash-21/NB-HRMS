import { randomUUID } from 'crypto';
import { prisma } from '../../config/prisma';
import { hubApiService } from './hub.service';

/**
 * Parse CRM employee IDs only (employees.id).
 * Rejects Hub admin row UUIDs / non-numeric values.
 * Leading zeros are fine: "035" → 35.
 */
function parseCrmEmployeeIdList(raw: unknown): number[] {
  const toIds = (items: unknown[]): number[] =>
    [
      ...new Set(
        items
          .map((n) => {
            if (typeof n === 'number' && Number.isFinite(n)) return Math.trunc(n);
            const s = String(n ?? '').trim();
            // UUID / email / username are not CRM employee IDs
            if (!/^\d+$/.test(s)) return NaN;
            return Number(s);
          })
          .filter((n) => Number.isFinite(n) && n > 0),
      ),
    ];

  if (Array.isArray(raw)) return toIds(raw);
  if (typeof raw === 'string' && raw.trim()) {
    try {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) return toIds(parsed);
    } catch {
      return toIds(raw.split(/[,;\s]+/));
    }
  }
  return [];
}

function toAdminDto(row: {
  id: string;
  employeeId: number;
  userId: string | null;
  email: string;
  fullName: string | null;
  username: string | null;
  isActive: boolean;
  grantedBy: string | null;
  updatedAt: Date;
}) {
  // Canonical identity for Hub = CRM employees.id (never app2_hub_admins UUID).
  return {
    id: row.employeeId,
    employeeId: row.employeeId,
    employee_id: row.employeeId,
    userId: row.userId,
    email: row.email,
    fullName: row.fullName,
    username: row.username,
    isActive: row.isActive,
    grantedBy: row.grantedBy,
    updatedAt: row.updatedAt,
    /** Internal row PK only — do not use for login / isHubAdmin */
    rowId: row.id,
  };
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
    const employeeIds = rows.map((r) => r.employeeId);
    return {
      /** CRM employees.id values — the only IDs Hub should use for admin checks */
      employeeIds,
      employee_ids: employeeIds,
      admins: rows.map(toAdminDto),
    };
  },

  async setAdmins(employeeIdsRaw: unknown, grantedBy?: string) {
    const employeeIds = parseCrmEmployeeIdList(employeeIdsRaw);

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
          // Hub must key admins by CRM employee id — never by app2_hub_admins UUID
          id: r.employeeId,
          employeeId: r.employeeId,
          employee_id: r.employeeId,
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
