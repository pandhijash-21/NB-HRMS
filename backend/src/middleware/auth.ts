import type { NextFunction, Request, Response } from 'express';
import jwt from 'jsonwebtoken';
import { env } from '../config/env';
import { redis, connectRedis } from '../config/redis';
import { prisma, rememberPrismaTenantScope, runWithTenantPrisma } from '../config/prisma';
import { getTenantPrismaForOrg } from '../config/tenantDb';
import { fail } from '../utils/response';
import {
  permissionsForUser,
  getLiveUserRole,
  isSystemAdminRole,
  isSuperAdminRole,
  resolveSystemAdminPermissions,
} from '../modules/auth/permissions-map';

const SESSION_TTL = 30 * 24 * 60 * 60;

/** One active JWT per user id — newer login overwrites Redis and kicks older devices immediately. */
export async function requireAuth(req: Request, res: Response, next: NextFunction) {
  const header = req.headers.authorization;
  const bearer = header?.startsWith('Bearer ') ? header.slice(7) : undefined;
  const queryToken = typeof req.query.token === 'string' ? req.query.token : undefined;
  const token = bearer || queryToken;
  if (!token) return res.status(401).json(fail('Missing bearer token'));

  try {
    const decoded = jwt.verify(token, env.JWT_SECRET) as jwt.JwtPayload;
    const userId = String(decoded.sub ?? '');
    if (!userId) {
      return res.status(401).json(fail('Invalid or expired token'));
    }

    try {
      await connectRedis();
      let sessionToken: string | null = null;
      if (decoded.isImpersonation && decoded.impersonatedBy) {
        sessionToken = await redis.get(`impersonate:${userId}:${decoded.impersonatedBy}`);
        const superAdminSession = await redis.get(`session:${decoded.impersonatedBy}`);
        if (!superAdminSession) {
          return res.status(401).json(fail('Superadmin session has expired. Please log in again.'));
        }
      } else {
        sessionToken = await redis.get(`session:${userId}`);
      }

      if (!sessionToken || sessionToken !== token) {
        const prevToken =
          !decoded.isImpersonation ? await redis.get(`prev_session:${userId}`).catch(() => null) : null;
        if (!prevToken || prevToken !== token) {
          const isDisplaced = Boolean(sessionToken && sessionToken !== token);
          return res.status(401).json(
            fail(
              isDisplaced
                ? 'Session displaced by another sign-in. Please log in again.'
                : 'Session expired. Please log in again.',
            ),
          );
        }
      } else {
        // Sliding expiration window: extend active session TTL
        if (decoded.isImpersonation && decoded.impersonatedBy) {
          await redis.expire(`impersonate:${userId}:${decoded.impersonatedBy}`, 8 * 60 * 60);
        } else {
          await redis.expire(`session:${userId}`, SESSION_TTL);
        }
      }
    } catch (err) {
      // Fail closed: exclusive sessions require Redis. Do not accept bare JWTs.
      console.error('Redis session validation failed:', err);
      return res.status(503).json(
        fail('Session service temporarily unavailable. Please try again shortly.'),
      );
    }

    const tenantOrgId = (decoded.tenantOrgId as string | undefined) || null;
    const tenantHint = tenantOrgId || (decoded.subOrganization as string | undefined) || null;
    const isSuperToken = isSuperAdminRole(String(decoded.roleName ?? ''));
    let tenantMatch = null as Awaited<ReturnType<typeof getTenantPrismaForOrg>>;
    if (!isSuperToken && tenantHint) {
      try {
        tenantMatch = await getTenantPrismaForOrg(tenantHint);
      } catch (err) {
        console.error('Tenant database routing failed:', err);
        return res.status(503).json(fail('Company database is temporarily unavailable. Please try again shortly.'));
      }
    }

    // Isolated companies must never fall back to the NB/platform database.
    if (!isSuperToken && tenantOrgId && !tenantMatch) {
      return res.status(403).json(fail('Your organization is unavailable. Please contact platform support.'));
    }

    if (tenantMatch && !tenantMatch.org.isActive) {
      return res.status(403).json(fail('Your organization has been suspended. Please contact platform support.'));
    }
    if (tenantMatch) {
      rememberPrismaTenantScope(tenantMatch.client, tenantMatch.org.id);
    }

    const executeRequest = async () => {
      let activeRoleId = String(decoded.roleId ?? '');
      let activeRoleName = String(decoded.roleName ?? '');
      let companyAdminGranted = decoded.companyAdminGranted === true;
      try {
        const liveUserRole = await getLiveUserRole(userId);
        if (liveUserRole) {
          activeRoleId = liveUserRole.roleId;
          activeRoleName = liveUserRole.roleName;
          companyAdminGranted = liveUserRole.companyAdminGranted;
        }
      } catch {}

      const jwtPermissions = (decoded.permissions as Record<string, string[]>) ?? {};
      let permissions = jwtPermissions;
      let employeeViewScope =
        (decoded.employeeViewScope as
          | 'NONE'
          | 'SELF'
          | 'INSTITUTE'
          | 'UNIVERSITY'
          | undefined) ?? 'NONE';
      let organizationId =
        (decoded.organizationId as string | null | undefined) ?? null;
      const subOrganization =
        (decoded.subOrganization as string | null | undefined) ?? null;

      try {
        if (isSystemAdminRole(activeRoleName) && !isSuperAdminRole(activeRoleName)) {
          const orgLive = await resolveSystemAdminPermissions(subOrganization);
          if (orgLive) {
            permissions = orgLive.permissions;
            employeeViewScope = orgLive.employeeViewScope;
            organizationId = orgLive.organizationId;
          }
        } else if (activeRoleId) {
          const live = await permissionsForUser(userId, activeRoleId);
          if (live) {
            permissions = live.permissions;
            employeeViewScope = live.employeeViewScope;
          }
        }
      } catch (err) {
        console.warn('Live role permissions lookup failed; using JWT permissions:', err);
      }

      req.user = {
        id: userId,
        employeeId: decoded.employeeId as number | null | undefined,
        roleId: activeRoleId,
        roleName: activeRoleName,
        role: activeRoleName,
        subOrganization,
        organizationId,
        employeeViewScope,
        companyAdminGranted,
        permissions,
        rememberMe: Boolean(decoded.rememberMe),
        token,
        isImpersonation: Boolean(decoded.isImpersonation),
        impersonatedBy: decoded.impersonatedBy as string | undefined,
      };

      return next();
    };

    if (tenantMatch) {
      return runWithTenantPrisma(tenantMatch.client, executeRequest);
    }
    return executeRequest();
  } catch {
    return res.status(401).json(fail('Invalid or expired token'));
  }
}
