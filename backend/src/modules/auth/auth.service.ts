import bcrypt from 'bcryptjs';
import crypto from 'crypto';
import jwt from 'jsonwebtoken';
import { prisma, platformPrisma, runWithTenantPrisma } from '../../config/prisma';
import {
  listIsolatedTenantOrgs,
  getTenantPrismaByUrl,
  getTenantPrismaForOrg,
  type TenantOrgRecord,
} from '../../config/tenantDb';
import { redis, connectRedis } from '../../config/redis';
import { env } from '../../config/env';
import { isSmtpConfigured, sendOtpEmail, sendPasswordResetEmail } from '../../utils/mailer';
import { encryptPasswordForAdmin } from '../../utils/passwordCrypto';
import { passwordFromBirthDate } from '../../utils/dobPassword';
import type {
  LoginInput,
  ChangePasswordInput,
  ForgotPasswordRequestInput,
  ForgotPasswordVerifyInput,
  ForgotPasswordResetInput,
} from './auth.types';
import { passwordMeetsPolicy, passwordPolicyIssue } from '../../utils/passwordPolicy';
import {
  assertNotLocked,
  clearLoginLock,
  recordLoginFailure,
  isExemptIdentifier,
  isLoginLockExempt,
} from './loginLock.service';
import { otpService } from './otp.service';
import {
  buildPermissionsMap,
  effectiveCompanyAdminRoleName,
  isSuperAdminRole,
  isSystemAdminRole,
  permissionsForUser,
  resolveSystemAdminPermissions,
} from './permissions-map';
import { parseModules } from '../platform/platform.service';
import { familyService } from '../personal-education/family.service';
import { sseService } from '../events/sse.service';
import { emitSessionDisplaced } from '../collaboration/socket';
import { recordSuccessfulLogin, type LoginRequestMeta } from './adminLoginLog.service';

const SESSION_TTL = 8 * 60 * 60; // 8 hours in seconds

async function resolveEnabledModules(subOrg?: string | null, isSuperAdmin = false): Promise<string[]> {
  if (isSuperAdmin) return ['HRMS', 'CRM', 'ERP'];
  if (!subOrg) return ['HRMS', 'CRM', 'ERP'];
  try {
    const org = await prisma.organization.findFirst({
      where: {
        OR: [
          { name: { equals: subOrg, mode: 'insensitive' } },
          { code: { equals: subOrg, mode: 'insensitive' } },
        ],
        deletedAt: null,
      },
      select: { tagLine: true, isActive: true },
    });
    if (!org || !org.isActive) return parseModules(org?.tagLine);
    return parseModules(org.tagLine);
  } catch {
    return ['HRMS', 'CRM', 'ERP'];
  }
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

async function storeSession(
  userId: string,
  roleId: string,
  token: string,
  ttl: number = SESSION_TTL,
  isNewLogin: boolean = false,
) {
  await connectRedis();
  if (isNewLogin) {
    // A fresh login terminates ALL previous sessions immediately — NO grace period!
    await redis.del(`prev_session:${userId}`);
  }
  // Overwrite any previous session — strictly only one active login per user (all roles).
  await redis.set(`session:${userId}`, token, { EX: ttl });
  if (roleId) {
    await redis.sAdd(`role_users:${roleId}`, userId);
    await redis.expire(`role_users:${roleId}`, ttl);
  }
}

async function deleteSession(userId: string, roleId?: string) {
  try {
    await connectRedis();
    await redis.del(`session:${userId}`);
    await redis.del(`prev_session:${userId}`);
    if (roleId) await redis.sRem(`role_users:${roleId}`, userId);
  } catch (err) {
    console.warn('Redis session delete skipped:', err);
  }
}

async function revokePushEndpointsQuiet(userId: string) {
  try {
    const { pushEndpointsService } = require('../push/pushEndpoints.service') as typeof import('../push/pushEndpoints.service');
    await pushEndpointsService.revokeAllForUser(userId);
  } catch (err) {
    console.warn('Push endpoint revoke skipped:', err);
  }
}

async function hasOpenTrip(employeeId: number): Promise<boolean> {
  const trip = await prisma.trip.findFirst({
    where: { employeeId, endTime: null },
    select: { id: true },
  });
  return trip != null;
}

/**
 * True only when Redis holds a JWT that still verifies.
 * Expired/zombie tokens are deleted so an open trip cannot permanently
 * block re-login after the client was kicked locally.
 */
async function hasLiveSession(userId: string): Promise<boolean> {
  try {
    await connectRedis();
    const token = await redis.get(`session:${userId}`);
    if (typeof token !== 'string' || token.length === 0) return false;
    try {
      jwt.verify(token, env.JWT_SECRET);
      return true;
    } catch {
      await redis.del(`session:${userId}`);
      return false;
    }
  } catch (err) {
    console.warn('Redis session lookup skipped:', err);
    return false;
  }
}

/**
 * Clear Redis exclusive session for this token.
 * Safe to call after a local kick even when an open trip would block /logout.
 * Only deletes if Redis still holds this exact token (won't wipe a newer login).
 */
async function releaseSessionForToken(token: string | undefined | null) {
  if (!token?.trim()) return;
  try {
    let userId = '';
    let roleId: string | undefined;
    try {
      const decoded = jwt.verify(token, env.JWT_SECRET) as jwt.JwtPayload;
      userId = String(decoded.sub ?? '');
      roleId = decoded.roleId ? String(decoded.roleId) : undefined;
    } catch {
      const decoded = jwt.decode(token) as jwt.JwtPayload | null;
      userId = String(decoded?.sub ?? '');
      roleId = decoded?.roleId ? String(decoded.roleId) : undefined;
    }
    if (!userId) return;
    await connectRedis();
    const current = await redis.get(`session:${userId}`);
    if (current === token) {
      await deleteSession(userId, roleId);
    }
  } catch (err) {
    console.warn('releaseSessionForToken skipped:', err);
  }
}

async function isEmployeeCurrentlyPunchedIn(employeeId: number): Promise<boolean> {
  const istNow = new Date(Date.now() + 330 * 60 * 1000);
  const y = istNow.getUTCFullYear();
  const m = istNow.getUTCMonth();
  const d = istNow.getUTCDate();
  const startOfDay = new Date(Date.UTC(y, m, d, -5, -30, 0, 0));
  const endOfDay = new Date(Date.UTC(y, m, d, 18, 29, 59, 999));

  const punches = await prisma.attendancePunch.findMany({
    where: {
      employeeId,
      punchAt: { gte: startOfDay, lte: endOfDay },
    },
    orderBy: { punchAt: 'asc' },
    select: { punchAt: true, source: true },
  });

  if (punches.length === 0) return false;

  const mobilePunches = punches.filter((p) => String(p.source) === 'MOBILE_APP');
  if (mobilePunches.length > 0) {
    return mobilePunches.length % 2 === 1;
  }
  return punches.length % 2 === 1;
}

// ---------------------------------------------------------------------------
// Service
// ---------------------------------------------------------------------------

export const authService = {
  async login(input: LoginInput, meta?: LoginRequestMeta) {
    const identifier = String(input.identifier).trim();
    const isNumericEmployeeId = /^\d+$/.test(identifier);

    const userInclude = {
      role: {
        include: { permissions: true },
      },
      employee: {
        include: { generalInfo: true },
      },
    } as const;

    const resolveUserInActiveDb = async () => {
      let found = null;

      // Check by employeeCode (case-insensitive)
      const byCode = await prisma.employeeGeneralInfo.findFirst({
        where: { employeeCode: { equals: identifier, mode: 'insensitive' } },
        select: { employeeId: true },
      });
      if (byCode?.employeeId != null) {
        found = await prisma.user.findUnique({
          where: { employeeId: byCode.employeeId },
          include: userInclude,
        });
      }

      // Check by username (position accounts)
      if (!found) {
        found = await prisma.user.findFirst({
          where: { username: { equals: identifier, mode: 'insensitive' } },
          include: userInclude,
        });
      }

      // Direct fallback for root administrator identifiers ('admin', 'superadmin')
      if (!found && (identifier.toLowerCase() === 'admin' || identifier.toLowerCase() === 'superadmin')) {
        found = await prisma.user.findFirst({
          where: {
            OR: [
              { employeeId: 1 },
              { role: { name: { in: ['SUPERADMIN', 'SYSTEM_ADMIN', 'ADMIN', 'SYSTEM_ADMINISTRATOR'] } } },
            ],
          },
          include: userInclude,
        });
      }

      // If numeric, check by Employee.id (internal DB PK)
      if (!found && isNumericEmployeeId) {
        found = await prisma.user.findUnique({
          where: { employeeId: Number(identifier) },
          include: userInclude,
        });
      }

      // Check by institutional or personal email
      if (!found && identifier.includes('@')) {
        const byEmail = await prisma.employeeAddress.findFirst({
          where: {
            OR: [
              { instituteEmail: { equals: identifier, mode: 'insensitive' } },
              { personalEmail: { equals: identifier, mode: 'insensitive' } },
            ],
          },
          select: { employeeId: true },
        });
        if (byEmail?.employeeId != null) {
          found = await prisma.user.findUnique({
            where: { employeeId: byEmail.employeeId },
            include: userInclude,
          });
        }
      }

      if (found?.deletedAt) return null;
      return found;
    };

    type LoginHit = {
      user: NonNullable<Awaited<ReturnType<typeof resolveUserInActiveDb>>>;
      tenant: TenantOrgRecord | null;
      client: typeof platformPrisma;
    };

    const hits: LoginHit[] = [];
    const platformUser = await runWithTenantPrisma(platformPrisma, resolveUserInActiveDb);
    if (platformUser) {
      hits.push({ user: platformUser, tenant: null, client: platformPrisma });
    }

    if (input.portal !== 'superadmin') {
      const tenants = await listIsolatedTenantOrgs().catch(() => [] as TenantOrgRecord[]);
      for (const tenant of tenants) {
        if (!tenant.databaseUrl) continue;
        const tClient = getTenantPrismaByUrl(tenant.databaseUrl);
        const foundInTenant = await runWithTenantPrisma(tClient, resolveUserInActiveDb).catch(() => null);
        if (foundInTenant) {
          hits.push({ user: foundInTenant, tenant, client: tClient });
        }
      }
    }

    const passwordHits: LoginHit[] = [];
    for (const hit of hits) {
      const hash = hit.user.passwordHash;
      if (hash && (await bcrypt.compare(input.password, hash))) {
        passwordHits.push(hit);
      }
    }

    if (passwordHits.length > 1) {
      return {
        error:
          'This employee ID or username exists in more than one company. Sign in with a unique username or contact your administrator.',
        status: 409,
      } as const;
    }

    const chosen = passwordHits[0] ?? hits[0] ?? null;
    if (chosen?.tenant && !chosen.tenant.isActive) {
      return {
        error: `Organization "${chosen.tenant.name}" is currently suspended. Please contact platform support.`,
        status: 403,
      } as const;
    }

    let matchedTenant: TenantOrgRecord | null = chosen?.tenant ?? null;
    let activeClient = chosen?.client ?? platformPrisma;
    let user = chosen?.user ?? null;

    return runWithTenantPrisma(activeClient, async () => {

    const isExempt =
      isLoginLockExempt({
        identifier,
        username: user?.username,
        roleName: user?.role?.name,
      }) ||
      (user != null && user.companyAdminGranted === true);

    if (!user) {
      if (isExempt) {
        return {
          error:
            'Account does not exist. Check your employee ID or username, or contact Admin/HR.',
          status: 404,
        } as const;
      }
      // Keep rate-limit for unknown IDs, but tell the client clearly when no account exists.
      const fail = await recordLoginFailure({ identifier });
      if (fail.status === 401) {
        return {
          error:
            'Account does not exist. Check your employee ID or username, or contact Admin/HR.',
          status: 404,
        } as const;
      }
      return { error: fail.error, status: fail.status } as const;
    }

    // Portal isolation check
    const isUserSuperAdmin = isSuperAdminRole(user.role?.name) || isSuperAdminRole(user.username);
    if (input.portal === 'superadmin') {
      if (!isUserSuperAdmin) {
        return {
          error: 'Access Denied: Only platform Superadmin accounts can log in via this portal. Please use the standard login portal at /login.',
          status: 403,
        } as const;
      }
    } else {
      if (isUserSuperAdmin) {
        return {
          error: 'Account does not exist. Check your employee ID or username, or contact Admin/HR.',
          status: 404,
        } as const;
      }
    }

    const aliases = [
      identifier,
      user.username ?? '',
      user.employee?.generalInfo?.employeeCode ?? '',
      user.employeeId != null ? String(user.employeeId) : '',
    ].filter(Boolean);

    if (!isExempt) {
      const locked = await assertNotLocked({
        userId: user.id,
        identifier,
        roleName: user.role?.name,
        username: user.username,
      });
      if (locked) return { error: locked.error, status: locked.status } as const;
    } else {
      // Proactively clear any stale lock if previously locked
      await clearLoginLock({ userId: user.id, aliases });
    }

    if (!user.isActive) return { error: 'Account disabled', status: 403 } as const;

    // 2. Verify password
    const valid = user.passwordHash
      ? await bcrypt.compare(input.password, user.passwordHash)
      : false;
    if (!valid) {
      if (isExempt) {
        return { error: 'Invalid username or password', status: 401 } as const;
      }
      const fail = await recordLoginFailure({
        userId: user.id,
        identifier,
        aliases,
        roleName: user.role?.name,
        username: user.username,
      });
      return { error: fail.error, status: fail.status } as const;
    }

    await clearLoginLock({ userId: user.id, aliases });

    // 2.5 Platform access control (Allow App / Allow Browser)
    const clientPlatform = input.platform ?? 'browser';
    const isSuperAdminAccount = isSuperAdminRole(user.role?.name) || isSuperAdminRole(user.username);
    if (!isSuperAdminAccount) {
      if (user.allowBrowser === false && user.allowApp === false) {
        return {
          error: 'Login is disabled for your account (both Mobile App and Browser access are disabled). Please contact your Administrator.',
          status: 403,
        } as const;
      }
      if (clientPlatform === 'browser' && user.allowBrowser === false) {
        return {
          error: 'You are logging in from a web browser, which is not allowed for your account. Please use the official Mobile App.',
          status: 403,
        } as const;
      }
      if (clientPlatform === 'browser' && user.allowBrowserAfterPunchIn === false && user.employeeId != null) {
        const isPunchedIn = await isEmployeeCurrentlyPunchedIn(user.employeeId);
        if (isPunchedIn) {
          return {
            error: 'You are currently punched in on duty. Signing in from a web browser is not permitted during your working hours until you punch out. Please use the official Mobile App.',
            status: 403,
          } as const;
        }
      }
      if (clientPlatform === 'app' && user.allowApp === false) {
        return {
          error: 'You are logging in from the mobile application, which is not allowed for your account. Please use a web browser.',
          status: 403,
        } as const;
      }
    }

    // Allow re-login while a trip is open (session overwrite). Blocking here
    // left users stuck after accidental kick with an orphan Redis session.
    const onTrip =
      user.employeeId != null && (await hasOpenTrip(user.employeeId));

    // 3. Build permissions map
    const dbRoleName = user.role?.name ?? (isSuperAdminRole(user.username) ? 'SUPERADMIN' : 'STAFF');
    const companyAdminGranted = user.companyAdminGranted === true;
    const effectiveRoleName = effectiveCompanyAdminRoleName(dbRoleName, companyAdminGranted);
    const userSubOrg = (user as { subOrganization?: string | null }).subOrganization;
    let permissions = buildPermissionsMap(user.role?.permissions ?? []);
    let employeeViewScope: 'NONE' | 'SELF' | 'INSTITUTE' | 'UNIVERSITY' = 'NONE';
    let organizationId: string | null = null;

    if (isSystemAdminRole(effectiveRoleName) && !isSuperAdminRole(effectiveRoleName)) {
      const orgLive = await resolveSystemAdminPermissions(userSubOrg);
      permissions = orgLive?.permissions ?? {};
      employeeViewScope = orgLive?.employeeViewScope ?? 'NONE';
      organizationId = orgLive?.organizationId ?? null;
    } else {
      const roleId = user.roleId ?? user.role?.id ?? '';
      if (roleId) {
        const live = await permissionsForUser(user.id, roleId);
        permissions = live?.permissions ?? buildPermissionsMap(user.role?.permissions ?? []);
        employeeViewScope = live?.employeeViewScope ?? 'NONE';
      } else {
        permissions = buildPermissionsMap(user.role?.permissions ?? []);
      }
      if (isSuperAdminRole(effectiveRoleName)) {
        if (employeeViewScope === 'NONE' || employeeViewScope === 'SELF') {
          employeeViewScope = 'UNIVERSITY';
        }
      }
    }

    const scopeSubOrg =
      userSubOrg ??
      (employeeViewScope === 'INSTITUTE'
        ? user.employee?.generalInfo?.subOrganization ?? null
        : null);

    const enabledModules = await resolveEnabledModules(scopeSubOrg, isUserSuperAdmin);

    const rememberMe = Boolean(input.rememberMe);
    const sessionTtl = rememberMe ? 30 * 24 * 60 * 60 : SESSION_TTL; // 30 days for Remember Me vs 8 hours default
    const jwtExpiresIn = rememberMe ? '30d' : '8h';

    // 4. Sign JWT
    const token = jwt.sign(
      {
        sub:         user.id,
        employeeId:  user.employeeId ?? null,
        roleId:      user.roleId ?? user.role?.id ?? '',
        roleName:    effectiveRoleName,
        companyAdminGranted,
        subOrganization: scopeSubOrg,
        organizationId,
        tenantOrgId: matchedTenant?.id ?? null,
        employeeViewScope,
        permissions,
        enabledModules,
        rememberMe,
      },
      env.JWT_SECRET,
      { expiresIn: jwtExpiresIn }
    );

    // 5. Record exclusive session in Redis (replaces and invalidates any previous device immediately).
    try {
      await storeSession(user.id, user.roleId, token, sessionTtl, true);
      // Previous devices lose OS push until the new session re-registers endpoints.
      await revokePushEndpointsQuiet(user.id);
      // Proactively notify previous active device over SSE and Socket.io if connected
      try {
        const displacePayload = {
          reason: 'Session displaced by another sign-in. Please log in again.',
        };
        sseService.toUser(user.id, 'session:displaced', displacePayload);
        emitSessionDisplaced(user.id, displacePayload.reason);
      } catch (_) {}
    } catch (err) {
      console.error('Failed to store login session in Redis:', err);
      return {
        error: 'Unable to create a secure session. Please try again shortly.',
        status: 503,
      } as const;
    }

    // 6. Update lastLoginAt
    await prisma.user.update({
      where: { id: user.id },
      data: { lastLoginAt: new Date() },
    });

    const displayName = user.employeeId
      ? (user.employee?.generalInfo?.fullName ?? `Employee #${user.employeeId}`)
      : (user.username ?? 'Position Account');
    try {
      await recordSuccessfulLogin({
        userId: user.id,
        username: user.username ?? null,
        displayName,
        roleName: effectiveRoleName,
        employeeId: user.employeeId ?? null,
        companyAdminGranted,
        platform: clientPlatform,
        deviceId: input.deviceId ?? null,
        hardwareDeviceId: input.hardwareDeviceId ?? null,
        ip: meta?.ip ?? null,
        userAgent: meta?.userAgent ?? null,
      });
    } catch (err) {
      console.error('[admin-login-log] failed to record login', err);
    }

    // First login OR a password that no longer meets policy → force a change
    // before email OTP. Clients already gate on `isFirstLogin`. Superadmin is exempt.
    const isSuperAdminUser =
      user.role?.name?.toUpperCase() === 'SUPERADMIN' ||
      user.role?.name?.toUpperCase() === 'SUPER_ADMIN' ||
      user.username?.toLowerCase() === 'superadmin';

    const mustChangePassword =
      !isSuperAdminUser && (user.isFirstLogin || !passwordMeetsPolicy(input.password));

    const emailStatus = mustChangePassword
      ? { needsEmailVerification: false, emails: [] as Awaited<ReturnType<typeof otpService.getEmailVerificationStatus>>['emails'] }
      : await otpService.getEmailVerificationStatus(user.id, user.employeeId ?? null);

    const needsEmergencyContact =
      !mustChangePassword &&
      user.employeeId != null &&
      !(await familyService.hasEmergencyContact(user.employeeId));

    return {
      token,
      isFirstLogin: mustChangePassword,
      needsEmailVerification: emailStatus.needsEmailVerification,
      needsEmergencyContact,
      pendingEmails: emailStatus.emails.filter((e) => !e.verified),
      permissions,
      exclusiveSession: true,
      user: {
        id:         user.id,
        employeeId: user.employeeId ?? null,
        employeeCode: user.employee?.generalInfo?.employeeCode ?? null,
        name:
          user.employeeId
            ? (user.employee?.generalInfo?.fullName ?? `Employee #${user.employeeId}`)
            : (user.username ?? 'Position Account'),
        role:       effectiveRoleName,
        jobRole:    dbRoleName,
        companyAdminGranted,
        softwareTourSeen: user.softwareTourSeenAt != null,
        photoUrl:   user.employee?.photoUrl ?? null,
        username:   user.username ?? null,
        subOrganization: scopeSubOrg,
        employeeViewScope,
        permissions,
        enabledModules,
        onTrip,
      },
    };
    });
  },

  async logout(userId: string, roleId: string) {
    const user = await prisma.user.findUnique({
      where: { id: userId },
      select: { employeeId: true },
    });
    if (user?.employeeId != null && (await hasOpenTrip(user.employeeId))) {
      return {
        error: 'You cannot sign out while you are on a trip. Finish the trip first.',
        status: 403,
      } as const;
    }
    await deleteSession(userId, roleId);
    await revokePushEndpointsQuiet(userId);
    return { message: 'Logged out' } as const;
  },

  /** Always clears Redis for this token when it matches — used after client kick. */
  async releaseSession(token: string | undefined | null) {
    await releaseSessionForToken(token);
    return { message: 'Session released' } as const;
  },

  /**
   * Seamless token renewal: accepts an active or expired JWT as long as its signature
   * is valid AND Redis `session:<userId>` (or 60s `prev_session:<userId>`) still holds it.
   * Displaced or explicitly logged-out sessions are rejected with 401.
   */
  async refreshSession(token: string | undefined | null): Promise<
    | { token: string; expiresIn: string }
    | { error: string; status: number }
  > {
    if (!token?.trim()) {
      return { error: 'Missing token', status: 401 };
    }
    let decoded: jwt.JwtPayload;
    try {
      decoded = jwt.verify(token.trim(), env.JWT_SECRET, { ignoreExpiration: true }) as jwt.JwtPayload;
    } catch {
      return { error: 'Invalid token', status: 401 };
    }
    const userId = String(decoded.sub ?? '');
    if (!userId || decoded.isImpersonation) {
      return { error: 'Session cannot be renewed', status: 401 };
    }

    try {
      await connectRedis();
      const current = await redis.get(`session:${userId}`);
      const prev = await redis.get(`prev_session:${userId}`).catch(() => null);
      if (!current) {
        return { error: 'Session expired. Please log in again.', status: 401 };
      }
      if (current !== token.trim()) {
        if (prev === token.trim()) {
          return { token: current, expiresIn: decoded.rememberMe ? '30d' : '8h' };
        }
        return { error: 'Session displaced by another sign-in. Please log in again.', status: 401 };
      }

      const tenantHint = (decoded.tenantOrgId as string | undefined) || (decoded.subOrganization as string | undefined) || null;
      const isSuperToken = isSuperAdminRole(String(decoded.roleName ?? ''));
      const tenantMatch = !isSuperToken && tenantHint
        ? await getTenantPrismaForOrg(tenantHint).catch(() => null)
        : null;
      if (!isSuperToken && decoded.tenantOrgId && !tenantMatch) {
        return { error: 'Your organization is unavailable. Please contact platform support.', status: 403 };
      }
      const activeClient = tenantMatch?.client ?? platformPrisma;

      return await runWithTenantPrisma(activeClient, async () => {
        const user = await prisma.user.findUnique({
          where: { id: userId },
          include: {
            role: true,
            employee: { include: { generalInfo: true } },
          },
        });
        if (!user || !user.isActive || user.deletedAt) {
          await deleteSession(userId, user?.roleId);
          return { error: 'Account inactive. Please log in again.', status: 401 };
        }

        const permState = await permissionsForUser(user.id, user.roleId);
        const isRememberMe = Boolean(decoded.rememberMe);
        const expiresIn = isRememberMe ? '30d' : '8h';
        const newToken = jwt.sign(
          {
            sub: user.id,
            username: user.username,
            roleId: user.roleId,
            roleName: user.role.name,
            companyAdminGranted: Boolean(user.companyAdminGranted),
            employeeId: user.employeeId,
            organizationId: decoded.organizationId ?? null,
            tenantOrgId: tenantMatch?.org.id ?? decoded.tenantOrgId ?? null,
            subOrganization: user.subOrganization ?? user.employee?.generalInfo?.subOrganization ?? null,
            employeeViewScope: permState?.employeeViewScope ?? decoded.employeeViewScope ?? 'NONE',
            permissions: permState?.permissions ?? decoded.permissions ?? {},
            rememberMe: isRememberMe,
          },
          env.JWT_SECRET,
          { expiresIn },
        );

        await redis.set(`prev_session:${userId}`, token.trim(), { EX: 60 });
        await redis.set(`session:${userId}`, newToken, { EX: 30 * 24 * 60 * 60 });
        return { token: newToken, expiresIn };
      });
    } catch (err) {
      console.error('refreshSession failed:', err);
      return { error: 'Session service temporarily unavailable', status: 503 };
    }
  },

  /**
   * Superadmin Impersonation: Bypass auth to log in as any admin or associated account
   * without requiring credentials. Stores token under `impersonate:${targetUserId}:${superadminId}`
   * without displacing or interrupting the target user's regular session.
   */
  async impersonate(superadminId: string, targetUserId: string) {
    await connectRedis();

    // 1. Verify superadmin caller in platform DB
    const superadmin = await platformPrisma.user.findUnique({
      where: { id: superadminId },
      include: { role: true },
    });
    if (!superadmin || !isSuperAdminRole(superadmin.role?.name ?? superadmin.username)) {
      return { error: 'Unauthorized: Only Superadmin can initiate impersonation.', status: 403 } as const;
    }

    // 2. Fetch target user (check platform DB first, then isolated tenant DBs)
    const fetchTarget = () =>
      prisma.user.findFirst({
        where: { id: targetUserId, deletedAt: null },
        include: {
          role: {
            include: { permissions: true },
          },
          employee: {
            include: { generalInfo: true },
          },
        },
      });

    let matchedTenant: TenantOrgRecord | null = null;
    let targetClient = platformPrisma;
    let targetUser = await runWithTenantPrisma(platformPrisma, fetchTarget);

    if (!targetUser) {
      const tenants = await listIsolatedTenantOrgs().catch(() => [] as TenantOrgRecord[]);
      for (const tenant of tenants) {
        if (!tenant.databaseUrl) continue;
        const tClient = getTenantPrismaByUrl(tenant.databaseUrl);
        const found = await runWithTenantPrisma(tClient, fetchTarget).catch(() => null);
        if (found) {
          targetUser = found;
          matchedTenant = tenant;
          targetClient = tClient;
          break;
        }
      }
    }

    if (!targetUser) {
      return { error: 'Target account not found or has been deleted.', status: 404 } as const;
    }

    return runWithTenantPrisma(targetClient, async () => {

    const isTargetSuperAdmin =
      targetUser.role?.name?.toUpperCase() === 'SUPERADMIN' ||
      targetUser.role?.name?.toUpperCase() === 'SUPER_ADMIN' ||
      targetUser.username?.toLowerCase() === 'superadmin';

    const dbRoleName = targetUser.role?.name ?? (isTargetSuperAdmin ? 'SUPERADMIN' : 'STAFF');
    const companyAdminGranted = targetUser.companyAdminGranted === true;
    const effectiveRoleName = effectiveCompanyAdminRoleName(dbRoleName, companyAdminGranted);
    const userSubOrg = (targetUser as { subOrganization?: string | null }).subOrganization;
    let permissions = buildPermissionsMap(targetUser.role?.permissions ?? []);
    let employeeViewScope: 'NONE' | 'SELF' | 'INSTITUTE' | 'UNIVERSITY' = 'NONE';
    let organizationId: string | null = null;

    if (isSystemAdminRole(effectiveRoleName) && !isSuperAdminRole(effectiveRoleName)) {
      const orgLive = await resolveSystemAdminPermissions(userSubOrg);
      permissions = orgLive?.permissions ?? {};
      employeeViewScope = orgLive?.employeeViewScope ?? 'NONE';
      organizationId = orgLive?.organizationId ?? null;
    } else {
      const roleId = targetUser.roleId ?? targetUser.role?.id ?? '';
      if (roleId) {
        const live = await permissionsForUser(targetUser.id, roleId);
        permissions = live?.permissions ?? buildPermissionsMap(targetUser.role?.permissions ?? []);
        employeeViewScope = live?.employeeViewScope ?? 'NONE';
      } else {
        permissions = buildPermissionsMap(targetUser.role?.permissions ?? []);
      }
      if (isSuperAdminRole(effectiveRoleName)) {
        if (employeeViewScope === 'NONE' || employeeViewScope === 'SELF') {
          employeeViewScope = 'UNIVERSITY';
        }
      }
    }

    const scopeSubOrg =
      userSubOrg ??
      (employeeViewScope === 'INSTITUTE'
        ? targetUser.employee?.generalInfo?.subOrganization ?? null
        : null);

    const enabledModules = await resolveEnabledModules(scopeSubOrg, isTargetSuperAdmin);

    // 3. Sign impersonation JWT
    const token = jwt.sign(
      {
        sub: targetUser.id,
        employeeId: targetUser.employeeId ?? null,
        roleId: targetUser.roleId ?? targetUser.role?.id ?? '',
        roleName: effectiveRoleName,
        companyAdminGranted,
        subOrganization: scopeSubOrg,
        organizationId,
        tenantOrgId: matchedTenant?.id ?? null,
        employeeViewScope,
        permissions,
        enabledModules,
        isImpersonation: true,
        impersonatedBy: superadminId,
      },
      env.JWT_SECRET,
      { expiresIn: '8h' }
    );

    // 4. Store in Redis under impersonation key (does NOT displace target user's regular session)
    const impersonateKey = `impersonate:${targetUser.id}:${superadminId}`;
    await redis.set(impersonateKey, token, { EX: SESSION_TTL });

    return {
      token,
      isFirstLogin: false,
      needsEmailVerification: false,
      needsEmergencyContact: false,
      pendingEmails: [],
      permissions,
      exclusiveSession: true,
      isImpersonation: true,
      impersonatedBy: superadminId,
      user: {
        id: targetUser.id,
        employeeId: targetUser.employeeId ?? null,
        employeeCode: targetUser.employee?.generalInfo?.employeeCode ?? null,
        name:
          targetUser.employeeId
            ? (targetUser.employee?.generalInfo?.fullName ?? `Employee #${targetUser.employeeId}`)
            : (targetUser.username ?? 'Account'),
        role: effectiveRoleName,
        jobRole: dbRoleName,
        companyAdminGranted,
        softwareTourSeen: true,
        photoUrl: targetUser.employee?.photoUrl ?? null,
        username: targetUser.username ?? null,
        subOrganization: scopeSubOrg,
        employeeViewScope,
        permissions,
        enabledModules,
        onTrip: false,
        isImpersonation: true,
        impersonatedBy: superadminId,
      },
    };
    });
  },

  /** Revert and invalidate active impersonation session */
  async revertImpersonation(superadminId: string, targetUserId: string) {
    await connectRedis();
    const impersonateKey = `impersonate:${targetUserId}:${superadminId}`;
    await redis.del(impersonateKey);
    return { success: true };
  },

  async changePassword(userId: string, input: ChangePasswordInput) {
    const user = await prisma.user.findUnique({ where: { id: userId } });
    if (!user) return { error: 'User not found', status: 404 } as const;

    const valid = await bcrypt.compare(input.currentPassword, user.passwordHash);
    if (!valid) return { error: 'Current password is incorrect', status: 400 } as const;

    const currentMeetsPolicy = passwordMeetsPolicy(input.currentPassword);
    if (!user.isFirstLogin && currentMeetsPolicy) {
      return {
        error: 'Password can only be changed on first login or when it no longer meets security rules. Contact an administrator to reset your password.',
        status: 403,
      } as const;
    }

    if (input.newPassword === input.currentPassword) {
      return { error: 'New password must be different from your current password', status: 400 } as const;
    }

    const newHash = await bcrypt.hash(input.newPassword, 12);

    await prisma.user.update({
      where: { id: userId },
      data: {
        passwordHash:      newHash,
        adminPasswordEnc:  encryptPasswordForAdmin(input.newPassword),
        isFirstLogin:      false,
        passwordChangedAt: new Date(),
      },
    });

    // Force re-login with new password
    await deleteSession(userId, user.roleId);

    return { message: 'Password changed. Please log in again.' };
  },

  async verifyUserPassword(userId: string, password: string) {
    const user = await prisma.user.findUnique({
      where: { id: userId },
      select: { id: true, passwordHash: true },
    });
    if (!user) return { error: 'User not found', status: 404 } as const;

    const valid = await bcrypt.compare(password, user.passwordHash);
    if (!valid) {
      return { error: 'Incorrect password', status: 400 } as const;
    }

    return { valid: true };
  },

  async resetPassword(
    targetUserId: string,
    requester: { id: string; role?: string; roleName?: string } | string,
  ) {
    const requesterRole = typeof requester === 'object' ? (requester.roleName ?? requester.role) : undefined;
    const requesterId = typeof requester === 'object' ? requester.id : requester;
    const isRequesterSuperAdmin = isSuperAdminRole(requesterRole);

    const user = await prisma.user.findUnique({
      where: { id: targetUserId },
      include: {
        role: { select: { name: true } },
        employee: { include: { personalInfo: true } },
      },
    });
    if (!user) return { error: 'User not found', status: 404 } as const;

    if (!isRequesterSuperAdmin && (isSuperAdminRole(user.role?.name) || user.username?.toLowerCase() === 'superadmin')) {
      return { error: 'Forbidden: Cannot reset password for a Superadmin account', status: 403 } as const;
    }

    // Default password = DOB as DDMMYYYY, fallback to 01011990
    let defaultPassword = '01011990';
    const dob = user.employee?.personalInfo?.birthDate;
    if (dob) {
      defaultPassword = passwordFromBirthDate(dob);
    }

    const newHash = await bcrypt.hash(defaultPassword, 12);

    await prisma.user.update({
      where: { id: targetUserId },
      data: {
        passwordHash: newHash,
        adminPasswordEnc: encryptPasswordForAdmin(defaultPassword),
        isFirstLogin: true,
        updatedBy:    requesterId,
      },
    });

    // Invalidate any active session for this user
    await deleteSession(targetUserId, user.roleId);
    await clearLoginLock({
      userId: targetUserId,
      aliases: [user.username ?? '', user.employeeId != null ? String(user.employeeId) : ''].filter(Boolean),
    });

    // Fire-and-forget email notification
    const toEmail: string =
      (user.employee as any)?.generalInfo?.instituteEmail ??
      (user.employee as any)?.addresses?.[0]?.personalEmail ??
      '';
    if (toEmail && user.employeeId) {
      sendPasswordResetEmail(toEmail, user.employeeId, defaultPassword).catch(console.error);
    }

    const loginId = user.username ?? (user.employee as any)?.generalInfo?.employeeCode ?? null;

    return {
      message: `Password reset successfully`,
      loginId,
      password: defaultPassword,
      isDefaultPassword: !dob && !user.username,
    };
  },

  async adminSetPassword(
    targetUserId: string,
    requester: { id: string; role?: string; roleName?: string } | string,
    newPassword: string,
  ) {
    const requesterRole = typeof requester === 'object' ? (requester.roleName ?? requester.role) : undefined;
    const requesterId = typeof requester === 'object' ? requester.id : requester;
    const isRequesterSuperAdmin = isSuperAdminRole(requesterRole);

    const user = await prisma.user.findUnique({
      where: { id: targetUserId },
      include: {
        role: { select: { name: true } },
        employee: { include: { generalInfo: true } },
      },
    });
    if (!user) return { error: 'User not found', status: 404 } as const;

    if (!isRequesterSuperAdmin && (isSuperAdminRole(user.role?.name) || user.username?.toLowerCase() === 'superadmin')) {
      return { error: 'Forbidden: Cannot set password for a Superadmin account', status: 403 } as const;
    }

    const policyError = passwordPolicyIssue(newPassword);
    if (policyError) {
      return { error: policyError, status: 400 } as const;
    }

    const newHash = await bcrypt.hash(newPassword, 12);
    await prisma.user.update({
      where: { id: targetUserId },
      data: {
        passwordHash: newHash,
        adminPasswordEnc: encryptPasswordForAdmin(newPassword),
        isFirstLogin: true,
        updatedBy: requesterId,
      },
    });
    await deleteSession(targetUserId, user.roleId);
    await clearLoginLock({
      userId: targetUserId,
      aliases: [user.username ?? '', user.employee?.generalInfo?.employeeCode ?? '', user.employeeId != null ? String(user.employeeId) : ''].filter(Boolean),
    });

    return {
      loginId: user.username ?? user.employee?.generalInfo?.employeeCode ?? null,
      password: newPassword,
      message: 'Password updated',
    };
  },

  async getMe(user: NonNullable<Express.Request['user']>) {
    const emailStatus = await otpService.getEmailVerificationStatus(
      user.id,
      user.employeeId ?? null,
    );
    const dbUser = await prisma.user.findUnique({
      where: { id: user.id },
      include: {
        role: { include: { permissions: true } },
        employee: { include: { generalInfo: { select: { employeeCode: true } } } },
      },
    });
    const dbRoleName = dbUser?.role?.name ?? user.roleName ?? user.role ?? 'EMPLOYEE';
    const companyAdminGranted = dbUser?.companyAdminGranted === true || user.companyAdminGranted === true;
    const effectiveRoleName = effectiveCompanyAdminRoleName(dbRoleName, companyAdminGranted);
    const subOrganization = user.subOrganization ?? dbUser?.subOrganization ?? null;
    let permissions = user.permissions;
    let employeeViewScope: 'NONE' | 'SELF' | 'INSTITUTE' | 'UNIVERSITY' =
      user.employeeViewScope ?? 'NONE';
    let organizationId = user.organizationId ?? null;

    if (isSystemAdminRole(effectiveRoleName) && !isSuperAdminRole(effectiveRoleName)) {
      const orgLive = await resolveSystemAdminPermissions(subOrganization);
      permissions = orgLive?.permissions ?? {};
      employeeViewScope = orgLive?.employeeViewScope ?? 'NONE';
      organizationId = orgLive?.organizationId ?? null;
    } else if (dbUser?.roleId) {
      const live = await permissionsForUser(user.id, dbUser.roleId);
      permissions = live?.permissions ?? buildPermissionsMap(dbUser.role?.permissions ?? []);
      employeeViewScope = live?.employeeViewScope ?? user.employeeViewScope ?? 'NONE';
      if (isSuperAdminRole(effectiveRoleName)) {
        if (employeeViewScope === 'NONE' || employeeViewScope === 'SELF') {
          employeeViewScope = 'UNIVERSITY';
        }
      }
    }

    const isSuperAdmin = isSuperAdminRole(effectiveRoleName);
    const enabledModules = await resolveEnabledModules(subOrganization, isSuperAdmin);
    const needsEmergencyContact =
      user.employeeId != null &&
      !(await familyService.hasEmergencyContact(user.employeeId));
    const onTrip =
      user.employeeId != null && (await hasOpenTrip(user.employeeId));

    // Keep trip sessions alive: refresh JWT + Redis on every /me so the
    // employee is not auto-kicked mid-trip when the original JWT expires.
    let refreshedToken: string | undefined;
    if (onTrip) {
      try {
        const currentSession = await redis.get(`session:${user.id}`);
        // CRITICAL: Only refresh if this user's session is STILL the active session in Redis!
        // If displaced by another login, do NOT overwrite Redis or mint a new token!
        if (currentSession && (user.token == null || currentSession === user.token)) {
          const isRememberMe = Boolean(user.rememberMe);
          const tripTtl = isRememberMe ? 30 * 24 * 60 * 60 : SESSION_TTL;
          refreshedToken = jwt.sign(
            {
              sub: user.id,
              employeeId: user.employeeId ?? null,
              roleId: dbUser?.roleId ?? user.roleId,
              roleName: effectiveRoleName,
              companyAdminGranted,
              subOrganization,
              organizationId,
              tenantOrgId: (() => {
                try {
                  const current = user.token ? jwt.decode(user.token) as jwt.JwtPayload | null : null;
                  return (current?.tenantOrgId as string | null | undefined) ?? null;
                } catch {
                  return null;
                }
              })(),
              employeeViewScope,
              permissions,
              enabledModules,
              rememberMe: isRememberMe,
            },
            env.JWT_SECRET,
            { expiresIn: isRememberMe ? '30d' : '8h' },
          );
          await redis.set(`session:${user.id}`, refreshedToken, { EX: tripTtl });
        }
      } catch (err) {
        console.warn('Trip session refresh skipped:', err);
        refreshedToken = undefined;
      }
    }

    return {
      id: user.id,
      employeeId: user.employeeId,
      employeeCode: dbUser?.employee?.generalInfo?.employeeCode ?? null,
      roleId: dbUser?.roleId ?? user.roleId,
      roleName: effectiveRoleName,
      role: effectiveRoleName,
      jobRole: dbRoleName,
      companyAdminGranted,
      softwareTourSeen: dbUser?.softwareTourSeenAt != null,
      name: dbUser?.username ?? (user as any).name ?? 'User',
      username: dbUser?.username ?? null,
      permissions,
      employeeViewScope,
      subOrganization,
      organizationId,
      enabledModules,
      needsEmailVerification: emailStatus.needsEmailVerification,
      needsEmergencyContact,
      onTrip,
      ...(refreshedToken ? { token: refreshedToken } : {}),
      pendingEmails: emailStatus.emails.filter((e) => !e.verified),
    };
  },

  async markSoftwareTourSeen(userId: string) {
    await prisma.user.update({
      where: { id: userId },
      data: { softwareTourSeenAt: new Date() },
    });
    return { softwareTourSeen: true };
  },

  /**
   * Self-service forgot password — step 1: send OTP to personal/institute email.
   * Response is deliberately generic when the account/email cannot be used.
   */
  async requestForgotPassword(input: ForgotPasswordRequestInput) {
    const generic = {
      message: 'If an account with a registered email exists, an OTP has been sent.',
      maskedEmail: null as string | null,
      cooldownSeconds: 120,
    };

    if (!isSmtpConfigured()) {
      return {
        error: 'Email is not configured on the server. Contact an administrator to reset your password.',
        status: 503,
      } as const;
    }

    const user = await resolveUserForForgotPassword(input.identifier.trim());
    if (!user || !user.isActive) return generic;

    const email = await resolveEmployeeLoginEmail(user.employeeId);
    if (!email) return generic;

    await connectRedis();
    const otpKey = `forgot_otp:${user.id}`;
    const cooldownKey = `forgot_otp_cd:${user.id}`;
    const remaining = await redis.ttl(cooldownKey);
    if (remaining > 0) {
      return {
        error: `Please wait ${remaining} seconds before requesting a new OTP`,
        status: 429,
      } as const;
    }

    const otp = Math.floor(100000 + Math.random() * 900000).toString();
    await redis.setEx(
      otpKey,
      300,
      JSON.stringify({ otp, email, attempts: 0, createdAt: Date.now() }),
    );
    await redis.setEx(cooldownKey, 120, '1');

    try {
      await sendOtpEmail(email, otp, {
        subject: 'Password reset OTP',
        heading: 'NB INFRA PROJECTS LTD',
        purpose: 'Password reset',
      });
    } catch (err) {
      await redis.del(otpKey);
      await redis.del(cooldownKey);
      console.error('Forgot-password OTP send failed:', err);
      return { error: 'Failed to send OTP email. Try again later.', status: 502 } as const;
    }

    return {
      message: 'OTP sent to your registered email.',
      maskedEmail: maskEmail(email),
      cooldownSeconds: 120,
    };
  },

  /** Step 2: verify OTP → short-lived reset token. */
  async verifyForgotPasswordOtp(input: ForgotPasswordVerifyInput) {
    const user = await resolveUserForForgotPassword(input.identifier.trim());
    if (!user) {
      return { error: 'Invalid or expired OTP. Please request a new code.', status: 400 } as const;
    }

    await connectRedis();
    const otpKey = `forgot_otp:${user.id}`;
    const raw = await redis.get(otpKey);
    if (!raw) {
      return { error: 'Invalid or expired OTP. Please request a new code.', status: 400 } as const;
    }

    const data = JSON.parse(raw) as { otp: string; email: string; attempts: number };
    if (data.otp !== input.otp.trim()) {
      data.attempts = (data.attempts || 0) + 1;
      if (data.attempts >= 3) {
        await redis.del(otpKey);
        return {
          error: 'Too many failed attempts. Please request a new OTP.',
          status: 400,
        } as const;
      }
      await redis.setEx(otpKey, 300, JSON.stringify(data));
      const left = 3 - data.attempts;
      return {
        error: `Incorrect OTP. ${left} attempt${left === 1 ? '' : 's'} remaining.`,
        status: 400,
      } as const;
    }

    await redis.del(otpKey);
    const resetToken = crypto.randomBytes(32).toString('hex');
    await redis.setEx(
      `forgot_reset:${resetToken}`,
      600,
      JSON.stringify({ userId: user.id, email: data.email }),
    );

    return {
      message: 'OTP verified. Set your new password.',
      resetToken,
    };
  },

  /** Step 3: set new password with the same policy as first-login change. */
  async resetForgotPassword(input: ForgotPasswordResetInput) {
    if (input.newPassword !== input.confirmPassword) {
      return { error: 'Passwords do not match', status: 400 } as const;
    }
    const policyError = passwordPolicyIssue(input.newPassword);
    if (policyError) return { error: policyError, status: 400 } as const;

    await connectRedis();
    const key = `forgot_reset:${input.resetToken}`;
    const raw = await redis.get(key);
    if (!raw) {
      return {
        error: 'Reset session expired. Please start forgot password again.',
        status: 400,
      } as const;
    }

    const data = JSON.parse(raw) as { userId: string };
    const user = await prisma.user.findUnique({
      where: { id: data.userId },
      select: { id: true, roleId: true, passwordHash: true, isActive: true },
    });
    if (!user || !user.isActive) {
      await redis.del(key);
      return { error: 'Account not found or disabled', status: 404 } as const;
    }

    const sameAsOld = user.passwordHash
      ? await bcrypt.compare(input.newPassword, user.passwordHash)
      : false;
    if (sameAsOld) {
      return {
        error: 'New password must be different from your current password',
        status: 400,
      } as const;
    }

    const newHash = await bcrypt.hash(input.newPassword, 12);
    await prisma.user.update({
      where: { id: user.id },
      data: {
        passwordHash: newHash,
        adminPasswordEnc: encryptPasswordForAdmin(input.newPassword),
        isFirstLogin: false,
        passwordChangedAt: new Date(),
        loginLockStage: 0,
        loginFailCount: 0,
        loginLockedUntil: null,
        loginBlockedAt: null,
      },
    });

    await redis.del(key);
    await deleteSession(user.id, user.roleId);
    await clearLoginLock({
      userId: user.id,
      aliases: [user.id],
    });

    return { message: 'Password reset successful. Please log in with your new password.' };
  },
};

function maskEmail(email: string): string {
  const [local, domain] = email.split('@');
  if (!domain) return '***';
  const keep = local.slice(0, Math.min(2, local.length));
  return `${keep}***@${domain}`;
}

async function resolveEmployeeLoginEmail(employeeId: number | null): Promise<string | null> {
  if (employeeId == null) return null;
  const addr = await prisma.employeeAddress.findUnique({
    where: { employeeId_addressType: { employeeId, addressType: 'LOCAL' } },
    select: { personalEmail: true, instituteEmail: true },
  });
  const personal = addr?.personalEmail?.trim();
  if (personal) return personal.toLowerCase();
  const institute = addr?.instituteEmail?.trim();
  if (institute) return institute.toLowerCase();
  return null;
}

/** Same identity resolution as login (code / username / employee id / email). */
async function resolveUserForForgotPassword(identifier: string) {
  const id = identifier.trim();
  if (!id) return null;

  const byCode = await prisma.employeeGeneralInfo.findFirst({
    where: { employeeCode: { equals: id, mode: 'insensitive' } },
    select: { employeeId: true },
  });
  if (byCode?.employeeId != null) {
    return prisma.user.findUnique({
      where: { employeeId: byCode.employeeId },
      select: { id: true, employeeId: true, isActive: true, username: true },
    });
  }

  let user = await prisma.user.findFirst({
    where: { username: { equals: id, mode: 'insensitive' } },
    select: { id: true, employeeId: true, isActive: true, username: true },
  });
  if (user) return user;

  if (/^\d+$/.test(id)) {
    user = await prisma.user.findUnique({
      where: { employeeId: Number(id) },
      select: { id: true, employeeId: true, isActive: true, username: true },
    });
    if (user) return user;
  }

  if (id.includes('@')) {
    const byEmail = await prisma.employeeAddress.findFirst({
      where: {
        OR: [
          { instituteEmail: { equals: id, mode: 'insensitive' } },
          { personalEmail: { equals: id, mode: 'insensitive' } },
        ],
      },
      select: { employeeId: true },
    });
    if (byEmail?.employeeId != null) {
      return prisma.user.findUnique({
        where: { employeeId: byEmail.employeeId },
        select: { id: true, employeeId: true, isActive: true, username: true },
      });
    }
  }

  return null;
}
