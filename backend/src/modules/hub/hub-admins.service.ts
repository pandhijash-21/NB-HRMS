import { randomUUID } from 'crypto';
import { prisma } from '../../config/prisma';
import { hubApiService } from './hub.service';

/**
 * Parse employee codes for Hub admins (employee_general_info.employee_code).
 * Preserves leading zeros — never coerce with Number()/parseInt ("035" must stay "035").
 * Rejects Hub admin row UUIDs and empty values.
 */
function parseEmployeeCodeList(raw: unknown): string[] {
  const toCodes = (items: unknown[]): string[] =>
    [
      ...new Set(
        items
          .map((n) => {
            if (typeof n === 'number' && Number.isFinite(n)) {
              // Numeric payloads lose leading zeros; still accept as decimal string.
              return String(Math.trunc(n));
            }
            const s = String(n ?? '').trim();
            // UUID / email / username are not employee codes
            if (!s || s.includes('@') || !/^[A-Za-z0-9_-]+$/.test(s)) return '';
            // Reject pure UUIDs
            if (/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s)) {
              return '';
            }
            return s;
          })
          .filter((s) => s.length > 0),
      ),
    ];

  if (Array.isArray(raw)) return toCodes(raw);
  if (typeof raw === 'string' && raw.trim()) {
    try {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) return toCodes(parsed);
    } catch {
      return toCodes(raw.split(/[,;\s]+/));
    }
  }
  return [];
}

function toAdminDto(row: {
  id: string;
  employeeCode: string;
  userId: string | null;
  email: string;
  fullName: string | null;
  username: string | null;
  isActive: boolean;
  grantedBy: string | null;
  updatedAt: Date;
}) {
  // Canonical identity for Hub = employee_code (never app2_hub_admins UUID / employees.id).
  return {
    id: row.employeeCode,
    employeeCode: row.employeeCode,
    employee_code: row.employeeCode,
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
    const employeeCodes = rows.map((r) => r.employeeCode);
    return {
      /** employee_general_info.employee_code — the only IDs Hub should use for admin checks */
      employeeCodes,
      employee_codes: employeeCodes,
      admins: rows.map(toAdminDto),
    };
  },

  async setAdmins(employeeCodesRaw: unknown, grantedBy?: string) {
    const employeeCodes = parseEmployeeCodeList(employeeCodesRaw);

    const employees = employeeCodes.length
      ? await prisma.employee.findMany({
          where: {
            status: 'ACTIVE',
            generalInfo: { employeeCode: { in: employeeCodes } },
          },
          include: {
            generalInfo: { select: { fullName: true, employeeCode: true } },
            addresses: {
              select: { addressType: true, personalEmail: true, instituteEmail: true },
            },
            user: { select: { id: true, username: true } },
          },
        })
      : [];

    const byCode = new Map(
      employees
        .map((emp) => {
          const code = String(emp.generalInfo?.employeeCode || '').trim();
          return code ? ([code, emp] as const) : null;
        })
        .filter((x): x is readonly [string, (typeof employees)[number]] => !!x),
    );

    const missingCodes = employeeCodes.filter((c) => !byCode.has(c));
    if (missingCodes.length) {
      throw new Error(
        `No active employee found for employee code(s): ${missingCodes.join(', ')}. ` +
          `Hub admins must use employee_code (e.g. "035"), not employees.id.`,
      );
    }

    const resolved = employeeCodes.map((code) => {
      const emp = byCode.get(code)!;
      const email = pickEmail(emp);
      const fullName =
        emp.generalInfo?.fullName || emp.user?.username || `Employee ${code}`;
      const username = emp.user?.username || null;
      return {
        employeeCode: code,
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
          .map((r) => `${r.fullName} (${r.employeeCode})`)
          .join(', ')}. Add personal/institute email on the employee profile.`,
      );
    }

    const keepCodes = new Set(resolved.map((r) => r.employeeCode));

    await prisma.$transaction(async (tx) => {
      // Deactivate removed admins
      await tx.app2HubAdmin.updateMany({
        where: { isActive: true, employeeCode: { notIn: [...keepCodes] } },
        data: { isActive: false },
      });

      for (const row of resolved) {
        const existing = await tx.app2HubAdmin.findUnique({
          where: { employeeCode: row.employeeCode },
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
              employeeCode: row.employeeCode,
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
        where: { key: 'hub_admin_employee_codes' },
        update: {
          value: JSON.stringify([...keepCodes]),
          updatedBy: grantedBy || null,
          description: 'Employee codes granted NB Hub admin access (managed from Partners)',
        },
        create: {
          key: 'hub_admin_employee_codes',
          value: JSON.stringify([...keepCodes]),
          updatedBy: grantedBy || null,
          description: 'Employee codes granted NB Hub admin access (managed from Partners)',
        },
      });

      // Drop legacy setting if present
      await tx.crmSetting.deleteMany({ where: { key: 'hub_admin_employee_ids' } });
    });

    // Best-effort push to Hub API if/when endpoint exists
    try {
      await hubApiService.syncCrmAdmins(
        resolved.map((r) => ({
          // Hub must key admins by employee_code — never by employees.id / row UUID
          id: r.employeeCode,
          employeeCode: r.employeeCode,
          employee_code: r.employeeCode,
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
