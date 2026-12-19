import { randomUUID } from 'crypto';
import { prisma } from '../../config/prisma';
import { hubApiService } from './hub.service';

const HUB_PROFILES = ['CP', 'CA', 'DSA', 'MEMBER'] as const;
export type HubAdminProfile = (typeof HUB_PROFILES)[number];
const DEFAULT_PROFILES: HubAdminProfile[] = ['CP', 'CA', 'DSA', 'MEMBER'];

export function normalizePartnerRole(raw?: string | null): HubAdminProfile | null {
  const t = String(raw || '').trim().toUpperCase();
  if (!t) return null;
  if (t === 'CP' || t === 'CP_CUSTOMER' || t === 'CHANNEL_PARTNER' || t === 'VISITOR_CP') return 'CP';
  if (t === 'CA' || t === 'CA_CUSTOMER' || t === 'VISITOR_CA') return 'CA';
  if (t === 'DSA' || t === 'DSA_CUSTOMER' || t === 'VISITOR_DSA') return 'DSA';
  if (t === 'MEMBER' || t === 'MEMBER_CUSTOMER') return 'MEMBER';
  return null;
}

export function visitorTypesForProfiles(profiles: HubAdminProfile[]): string[] {
  const types = new Set<string>();
  for (const p of profiles) {
    if (p === 'CP') {
      types.add('CP_CUSTOMER');
      types.add('CHANNEL_PARTNER');
      types.add('CP');
      types.add('VISITOR_CP');
    } else if (p === 'CA') {
      types.add('CA_CUSTOMER');
      types.add('CA');
      types.add('VISITOR_CA');
    } else if (p === 'DSA') {
      types.add('DSA_CUSTOMER');
      types.add('DSA');
      types.add('VISITOR_DSA');
    } else if (p === 'MEMBER') {
      types.add('MEMBER');
      types.add('MEMBER_CUSTOMER');
    }
  }
  return [...types];
}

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

function normalizeProfiles(raw: unknown, fallback: HubAdminProfile[] = DEFAULT_PROFILES): HubAdminProfile[] {
  const source = Array.isArray(raw) ? raw : typeof raw === 'string' && raw.trim() ? raw.split(/[,;\s]+/) : null;
  if (!source) return [...fallback];
  const cleaned = [
    ...new Set(
      source
        .map((p) => String(p || '').trim().toUpperCase())
        .filter((p): p is HubAdminProfile => (HUB_PROFILES as readonly string[]).includes(p)),
    ),
  ];
  return cleaned.length ? cleaned : [...fallback];
}

type AdminSelection = { employeeCode: string; profiles: HubAdminProfile[] };

/**
 * Accept either:
 * - { employeeCodes: string[], profiles?: string[] }  // global profiles for all
 * - { admins: [{ employeeCode, profiles? }, ...] }    // per-admin profiles
 * - raw employeeCodes array (legacy)
 */
function parseAdminSelection(
  employeeCodesRaw: unknown,
  opts?: { profiles?: unknown; admins?: unknown },
): AdminSelection[] {
  const globalProfiles = normalizeProfiles(opts?.profiles);

  if (Array.isArray(opts?.admins) && opts!.admins!.length) {
    const selections: AdminSelection[] = [];
    for (const item of opts!.admins as any[]) {
      if (item == null) continue;
      if (typeof item === 'string' || typeof item === 'number') {
        const codes = parseEmployeeCodeList([item]);
        if (codes[0]) selections.push({ employeeCode: codes[0], profiles: [...globalProfiles] });
        continue;
      }
      const codeRaw =
        item.employeeCode ?? item.employee_code ?? item.code ?? item.id ?? item.employeeId;
      const codes = parseEmployeeCodeList([codeRaw]);
      if (!codes[0]) continue;
      selections.push({
        employeeCode: codes[0],
        profiles: normalizeProfiles(item.profiles ?? item.profile, globalProfiles),
      });
    }
    // Dedupe by code (last wins)
    const byCode = new Map<string, AdminSelection>();
    for (const s of selections) byCode.set(s.employeeCode, s);
    return [...byCode.values()];
  }

  const codes = parseEmployeeCodeList(employeeCodesRaw);
  return codes.map((employeeCode) => ({ employeeCode, profiles: [...globalProfiles] }));
}

function toAdminDto(row: {
  id: string;
  employeeCode: string;
  userId: string | null;
  email: string;
  fullName: string | null;
  username: string | null;
  profiles?: string[] | null;
  isActive: boolean;
  grantedBy: string | null;
  updatedAt: Date;
}) {
  // Canonical identity for Hub = employee_code (never app2_hub_admins UUID / employees.id).
  const profiles = normalizeProfiles(row.profiles);
  return {
    id: row.employeeCode,
    employeeCode: row.employeeCode,
    employee_code: row.employeeCode,
    userId: row.userId,
    email: row.email,
    fullName: row.fullName,
    username: row.username,
    profiles,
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

  async setAdmins(
    employeeCodesRaw: unknown,
    grantedBy?: string,
    opts?: { profiles?: unknown; admins?: unknown },
  ) {
    const selections = parseAdminSelection(employeeCodesRaw, opts);
    const employeeCodes = selections.map((s) => s.employeeCode);
    const profilesByCode = new Map(selections.map((s) => [s.employeeCode, s.profiles]));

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
        profiles: profilesByCode.get(code) || [...DEFAULT_PROFILES],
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
              profiles: row.profiles,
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
              profiles: row.profiles,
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
          profiles: r.profiles,
        })),
      );
    } catch (err: any) {
      // Shared DB table is source of truth; Hub API sync is optional.
      console.warn('[hubAdminsService] Hub API admin sync skipped:', err?.message || err);
    }

    return this.list();
  },

  /**
   * Resolve an active Hub Admin (or System/Super Admin) by employeeCode, username, email, userId,
   * or numeric employeeId (for legacy callers).
   */
  async resolveHubAdminByIdentifier(identifier: string): Promise<{
    employeeCode: string;
    fullName: string | null;
    email: string;
    profiles: HubAdminProfile[];
    isSystemAdmin: boolean;
  } | null> {
    const clean = String(identifier || '').trim();
    if (!clean) return null;

    let row = await prisma.app2HubAdmin.findFirst({
      where: {
        isActive: true,
        OR: [
          { employeeCode: { equals: clean, mode: 'insensitive' } },
          { username: { equals: clean, mode: 'insensitive' } },
          { email: { equals: clean, mode: 'insensitive' } },
          { userId: clean },
        ],
      },
    });

    if (!row && /^\d+$/.test(clean)) {
      const empId = Number(clean);
      if (Number.isFinite(empId) && empId > 0) {
        const info = await prisma.employeeGeneralInfo.findUnique({
          where: { employeeId: empId },
          select: { employeeCode: true },
        });
        const code = String(info?.employeeCode || '').trim();
        if (code) {
          row = await prisma.app2HubAdmin.findFirst({
            where: { employeeCode: code, isActive: true },
          });
        }
      }
    }

    if (row) {
      return {
        employeeCode: row.employeeCode,
        fullName: row.fullName,
        email: row.email,
        profiles: normalizeProfiles(row.profiles),
        isSystemAdmin: false,
      };
    }

    // Fallback: allow CRM System/Super Admins even if not explicitly listed in app2_hub_admins
    const user = await prisma.user.findFirst({
      where: {
        isActive: true,
        deletedAt: null,
        OR: [
          { id: clean },
          { username: { equals: clean, mode: 'insensitive' } },
          { employee: { generalInfo: { employeeCode: { equals: clean, mode: 'insensitive' } } } },
        ],
      },
      select: {
        username: true,
        role: { select: { name: true } },
        employee: { select: { generalInfo: { select: { employeeCode: true, fullName: true } } } },
      },
    });
    const compactRole = String(user?.role?.name || '')
      .toUpperCase()
      .replace(/[\s_-]+/g, '');
    if (
      compactRole === 'SUPERADMIN' ||
      compactRole === 'ADMIN' ||
      compactRole === 'SYSTEMADMIN' ||
      compactRole === 'ITADMIN' ||
      compactRole === 'COMPANYADMIN'
    ) {
      return {
        employeeCode: user?.employee?.generalInfo?.employeeCode || clean,
        fullName: user?.employee?.generalInfo?.fullName || user?.username || clean,
        email: '',
        profiles: [...DEFAULT_PROFILES],
        isSystemAdmin: true,
      };
    }

    return null;
  },

  /**
   * Resolve the Hub Admin profiles (CP, CA, DSA, MEMBER) granted to an authenticated user.
   * System/Company Admins receive all profiles.
   */
  async getHubAdminProfilesForUser(authUser: any): Promise<HubAdminProfile[]> {
    if (!authUser) return [];
    let role = String(
      authUser?.roleName ||
        authUser?.role?.name ||
        (typeof authUser?.role === 'string' ? authUser.role : ''),
    ).toUpperCase();
    if (!role && authUser?.id) {
      const dbUser = await prisma.user.findUnique({
        where: { id: String(authUser.id) },
        select: { role: { select: { name: true } } },
      });
      role = String(dbUser?.role?.name || '').toUpperCase();
    }
    const compact = role.replace(/[\s_-]+/g, '');
    if (
      authUser?.companyAdminGranted === true ||
      compact === 'SUPERADMIN' ||
      compact === 'ADMIN' ||
      compact === 'SYSTEMADMIN' ||
      compact === 'ITADMIN' ||
      compact === 'COMPANYADMIN'
    ) {
      return [...DEFAULT_PROFILES];
    }

    const orClauses: any[] = [];
    if (authUser?.id) orClauses.push({ userId: String(authUser.id) });
    if (authUser?.employeeCode) orClauses.push({ employeeCode: String(authUser.employeeCode).trim() });
    if (authUser?.email) orClauses.push({ email: String(authUser.email).trim().toLowerCase() });
    if (authUser?.employeeId != null && Number.isFinite(Number(authUser.employeeId))) {
      const emp = await prisma.employeeGeneralInfo.findUnique({
        where: { employeeId: Number(authUser.employeeId) },
        select: { employeeCode: true },
      });
      if (emp?.employeeCode) orClauses.push({ employeeCode: emp.employeeCode });
    }
    if (orClauses.length === 0) return [];

    const row = await prisma.app2HubAdmin.findFirst({
      where: { isActive: true, OR: orClauses },
    });
    if (!row) return [];
    return normalizeProfiles(row.profiles);
  },

  /**
   * True if the authenticated user is a System/Company Admin OR an active
   * NB Hub Admin with the requested partnerRole profile (or any profile when omitted).
   */
  async isPartnerRoleAdmin(authUser: any, partnerRole?: string | null): Promise<boolean> {
    const profiles = await this.getHubAdminProfilesForUser(authUser);
    if (!profiles.length) return false;
    if (!partnerRole) return true;
    const normalized = normalizePartnerRole(partnerRole);
    if (!normalized) return false;
    return profiles.includes(normalized);
  },

  /**
   * True if the authenticated user is a System/Company Admin OR an active
   * NB Hub Admin with the 'CP' profile granted in app2_hub_admins.
   */
  async isCpAdmin(authUser: any): Promise<boolean> {
    return this.isPartnerRoleAdmin(authUser, 'CP');
  },
};
