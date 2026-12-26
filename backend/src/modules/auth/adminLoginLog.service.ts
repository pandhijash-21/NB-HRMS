import { randomUUID } from 'crypto';
import { prisma } from '../../config/prisma';
import { hasCompanyAdminPrivileges, isItAdminRole, isSuperAdminRole } from './permissions-map';

export type LoginRequestMeta = {
  ip?: string | null;
  userAgent?: string | null;
};

export type MatchedEmployee = {
  employeeId: number;
  employeeCode: string | null;
  fullName: string;
  userId: string;
};

const ENSURE_SQL = [
  `CREATE TABLE IF NOT EXISTS "known_login_devices" (
    "id" TEXT NOT NULL,
    "device_id" TEXT NOT NULL,
    "hardware_device_id" TEXT,
    "user_id" TEXT NOT NULL,
    "employee_id" INTEGER,
    "platform" TEXT,
    "user_agent" TEXT,
    "last_ip" TEXT,
    "last_seen_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "known_login_devices_pkey" PRIMARY KEY ("id")
  )`,
  `CREATE UNIQUE INDEX IF NOT EXISTS "known_login_devices_device_id_user_id_key"
    ON "known_login_devices"("device_id", "user_id")`,
  `CREATE INDEX IF NOT EXISTS "known_login_devices_device_id_idx"
    ON "known_login_devices"("device_id")`,
  `CREATE INDEX IF NOT EXISTS "known_login_devices_hardware_device_id_idx"
    ON "known_login_devices"("hardware_device_id")`,
  `CREATE INDEX IF NOT EXISTS "known_login_devices_employee_id_idx"
    ON "known_login_devices"("employee_id")`,
  `CREATE TABLE IF NOT EXISTS "admin_login_logs" (
    "id" TEXT NOT NULL,
    "user_id" TEXT NOT NULL,
    "username" TEXT,
    "display_name" TEXT NOT NULL,
    "role_name" TEXT NOT NULL,
    "employee_id" INTEGER,
    "ip_address" TEXT,
    "location" TEXT,
    "device_id" TEXT,
    "hardware_device_id" TEXT,
    "platform" TEXT,
    "user_agent" TEXT,
    "matched_employee_id" INTEGER,
    "matched_employee_name" TEXT,
    "matched_employee_code" TEXT,
    "matched_employees" JSONB,
    "logged_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "admin_login_logs_pkey" PRIMARY KEY ("id")
  )`,
  `CREATE INDEX IF NOT EXISTS "admin_login_logs_logged_at_idx" ON "admin_login_logs"("logged_at")`,
  `CREATE INDEX IF NOT EXISTS "admin_login_logs_user_id_idx" ON "admin_login_logs"("user_id")`,
  `CREATE INDEX IF NOT EXISTS "admin_login_logs_device_id_idx" ON "admin_login_logs"("device_id")`,
];

let ensurePromise: Promise<void> | null = null;

export function normalizeDeviceId(value: unknown): string | null {
  const raw = String(value ?? '').trim();
  if (!raw || raw.length > 128) return null;
  if (!/^[A-Za-z0-9._:-]+$/.test(raw)) return null;
  return raw;
}

function isPrivateIp(ip: string): boolean {
  return (
    ip === '::1' ||
    ip === '127.0.0.1' ||
    ip.startsWith('10.') ||
    ip.startsWith('192.168.') ||
    ip.startsWith('127.') ||
    /^172\.(1[6-9]|2\d|3[0-1])\./.test(ip) ||
    ip.startsWith('fc') ||
    ip.startsWith('fd')
  );
}

export async function ensureAdminLoginTables(): Promise<void> {
  if (!ensurePromise) {
    ensurePromise = (async () => {
      for (const sql of ENSURE_SQL) {
        await prisma.$executeRawUnsafe(sql);
      }
    })().catch((err) => {
      ensurePromise = null;
      throw err;
    });
  }
  await ensurePromise;
}

export async function lookupIpLocation(ip: string | null | undefined): Promise<string | null> {
  const value = String(ip ?? '').trim();
  if (!value) return null;
  if (isPrivateIp(value)) return 'Local / private network';

  const ac = new AbortController();
  const timer = setTimeout(() => ac.abort(), 1800);
  try {
    const url = `http://ip-api.com/json/${encodeURIComponent(value)}?fields=status,city,regionName,country`;
    const res = await fetch(url, {
      signal: ac.signal,
      headers: { 'User-Agent': 'nb-crm-admin-login/1.0' },
    });
    if (!res.ok) return null;
    const data = (await res.json()) as {
      status?: string;
      city?: string;
      regionName?: string;
      country?: string;
    };
    if (data.status !== 'success') return null;
    const parts = [data.city, data.regionName, data.country].map((p) => String(p ?? '').trim()).filter(Boolean);
    return parts.length ? parts.join(', ') : null;
  } catch {
    return null;
  } finally {
    clearTimeout(timer);
  }
}

export async function rememberLoginDevice(input: {
  deviceId?: string | null;
  hardwareDeviceId?: string | null;
  userId: string;
  employeeId?: number | null;
  platform?: string | null;
  userAgent?: string | null;
  ip?: string | null;
}): Promise<void> {
  const deviceId = normalizeDeviceId(input.deviceId);
  if (!deviceId || !input.userId) return;
  await ensureAdminLoginTables();
  const hardwareDeviceId = normalizeDeviceId(input.hardwareDeviceId);
  await prisma.knownLoginDevice.upsert({
    where: { deviceId_userId: { deviceId, userId: input.userId } },
    create: {
      id: randomUUID(),
      deviceId,
      hardwareDeviceId,
      userId: input.userId,
      employeeId: input.employeeId ?? null,
      platform: input.platform ?? null,
      userAgent: input.userAgent ?? null,
      lastIp: input.ip ?? null,
      lastSeenAt: new Date(),
    },
    update: {
      hardwareDeviceId: hardwareDeviceId ?? undefined,
      employeeId: input.employeeId ?? undefined,
      platform: input.platform ?? undefined,
      userAgent: input.userAgent ?? undefined,
      lastIp: input.ip ?? undefined,
      lastSeenAt: new Date(),
    },
  });
}

async function findEmployeeMatches(opts: {
  deviceId: string | null;
  hardwareDeviceId: string | null;
  excludeUserId: string;
}): Promise<MatchedEmployee[]> {
  if (!opts.deviceId && !opts.hardwareDeviceId) return [];
  await ensureAdminLoginTables();

  const rows = await prisma.knownLoginDevice.findMany({
    where: {
      employeeId: { not: null },
      userId: { not: opts.excludeUserId },
      OR: [
        ...(opts.deviceId ? [{ deviceId: opts.deviceId }] : []),
        ...(opts.hardwareDeviceId ? [{ hardwareDeviceId: opts.hardwareDeviceId }] : []),
      ],
    },
    select: { employeeId: true, userId: true },
    take: 20,
  });

  const employeeIds = [...new Set(rows.map((r) => r.employeeId).filter((id): id is number => id != null))];
  if (!employeeIds.length && opts.deviceId) {
    // Also match punches that already stored this device id.
    const punches = await prisma.$queryRaw<Array<{ employee_id: number }>>`
      SELECT DISTINCT employee_id
      FROM attendance_punches
      WHERE device_info IS NOT NULL
        AND device_info->>'deviceId' = ${opts.deviceId}
      LIMIT 20
    `;
    for (const punch of punches) employeeIds.push(punch.employee_id);
  }

  if (!employeeIds.length) return [];

  const employees = await prisma.employee.findMany({
    where: { id: { in: employeeIds } },
    select: {
      id: true,
      user: { select: { id: true } },
      generalInfo: { select: { fullName: true, employeeCode: true } },
    },
  });

  return employees.map((emp) => ({
    employeeId: emp.id,
    employeeCode: emp.generalInfo?.employeeCode ?? null,
    fullName: emp.generalInfo?.fullName ?? `Employee #${emp.id}`,
    userId: emp.user?.id ?? '',
  }));
}

export function isAdminLoginAccount(
  roleName?: string | null,
  companyAdminGranted?: boolean | null,
  username?: string | null,
): boolean {
  return (
    isSuperAdminRole(roleName) ||
    isItAdminRole(roleName) ||
    isItAdminRole(username) ||
    hasCompanyAdminPrivileges(roleName, companyAdminGranted)
  );
}

export async function recordSuccessfulLogin(input: {
  userId: string;
  username?: string | null;
  displayName: string;
  roleName: string;
  employeeId?: number | null;
  companyAdminGranted?: boolean | null;
  platform?: string | null;
  deviceId?: string | null;
  hardwareDeviceId?: string | null;
  ip?: string | null;
  userAgent?: string | null;
}): Promise<void> {
  const deviceId = normalizeDeviceId(input.deviceId);
  const hardwareDeviceId = normalizeDeviceId(input.hardwareDeviceId);

  await rememberLoginDevice({
    deviceId,
    hardwareDeviceId,
    userId: input.userId,
    employeeId: input.employeeId ?? null,
    platform: input.platform ?? null,
    userAgent: input.userAgent ?? null,
    ip: input.ip ?? null,
  });

  if (!isAdminLoginAccount(input.roleName, input.companyAdminGranted, input.username)) return;

  await ensureAdminLoginTables();
  const [location, matches] = await Promise.all([
    lookupIpLocation(input.ip),
    findEmployeeMatches({
      deviceId,
      hardwareDeviceId,
      excludeUserId: input.userId,
    }),
  ]);
  const first = matches[0] ?? null;

  await prisma.adminLoginLog.create({
    data: {
      userId: input.userId,
      username: input.username ?? null,
      displayName: input.displayName,
      roleName: input.roleName,
      employeeId: input.employeeId ?? null,
      ipAddress: input.ip ?? null,
      location,
      deviceId,
      hardwareDeviceId,
      platform: input.platform ?? null,
      userAgent: input.userAgent ?? null,
      matchedEmployeeId: first?.employeeId ?? null,
      matchedEmployeeName: first?.fullName ?? null,
      matchedEmployeeCode: first?.employeeCode ?? null,
      matchedEmployees: matches.length ? matches : undefined,
    },
  });
}

export async function listAdminLoginLogs(filters: {
  search?: string;
  page?: number;
  limit?: number;
}) {
  await ensureAdminLoginTables();
  const page = Math.max(1, Number(filters.page) || 1);
  const limit = Math.min(100, Math.max(1, Number(filters.limit) || 40));
  const search = String(filters.search ?? '').trim();

  const where = search
    ? {
        OR: [
          { displayName: { contains: search, mode: 'insensitive' as const } },
          { username: { contains: search, mode: 'insensitive' as const } },
          { roleName: { contains: search, mode: 'insensitive' as const } },
          { ipAddress: { contains: search, mode: 'insensitive' as const } },
          { location: { contains: search, mode: 'insensitive' as const } },
          { deviceId: { contains: search, mode: 'insensitive' as const } },
          { matchedEmployeeName: { contains: search, mode: 'insensitive' as const } },
          { matchedEmployeeCode: { contains: search, mode: 'insensitive' as const } },
        ],
      }
    : {};

  const [total, rows] = await Promise.all([
    prisma.adminLoginLog.count({ where }),
    prisma.adminLoginLog.findMany({
      where,
      orderBy: { loggedAt: 'desc' },
      skip: (page - 1) * limit,
      take: limit,
    }),
  ]);

  return {
    logs: rows,
    pagination: { page, limit, total, pages: Math.max(1, Math.ceil(total / limit)) },
  };
}
