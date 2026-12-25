import type { NextFunction, Request, Response } from 'express';
import { prisma } from '../config/prisma';
import {
  buildPermissionsMap,
  isSuperAdminRole,
  isSystemAdminRole,
  resolveSystemAdminPermissions,
} from '../modules/auth/permissions-map';
import { fail } from '../utils/response';

export type PermissionAction = 'READ' | 'WRITE' | 'APPROVE' | 'DELETE' | 'EXPORT';

async function refreshUserPermissions(req: Request): Promise<boolean> {
  if (!req.user) return false;
  const roleName = req.user.roleName ?? req.user.role;
  if (isSystemAdminRole(roleName) && !isSuperAdminRole(roleName)) {
    const orgLive = await resolveSystemAdminPermissions(req.user.subOrganization);
    if (!orgLive) return false;
    req.user.permissions = orgLive.permissions;
    req.user.employeeViewScope = orgLive.employeeViewScope;
    req.user.organizationId = orgLive.organizationId;
    return true;
  }
  if (!req.user.roleId) return false;
  const role = await prisma.role.findUnique({
    where: { id: req.user.roleId },
    include: { permissions: true },
  });
  if (!role) return false;
  req.user.permissions = buildPermissionsMap(role.permissions);
  return true;
}

/**
 * New permission middleware — checks the granular permissions map from the JWT.
 * Falls back to DB when JWT is stale (e.g. new module added after login).
 * Usage: requirePermission('PERSONAL_INFO', 'WRITE')
 */
export function requirePermission(moduleKey: string, action: PermissionAction) {
  return async (req: Request, res: Response, next: NextFunction) => {
    if (!req.user) return res.status(401).json(fail('Unauthenticated'));

    if (isSuperAdminRole(req.user.roleName ?? req.user.role)) {
      return next();
    }

    let actions = req.user.permissions?.[moduleKey] ?? [];
    if (!actions.includes(action)) {
      await refreshUserPermissions(req);
      actions = req.user.permissions?.[moduleKey] ?? [];
    }
    if (!actions.includes(action)) {
      return res
        .status(403)
        .json(fail(`You do not have ${action} permission on ${moduleKey}`));
    }

    return next();
  };
}

/**
 * Allow when the user has ANY of the listed actions on a single module
 * (e.g. PURCHASE WRITE or APPROVE for request approval).
 */
export function requireAnyAction(moduleKey: string, actions: PermissionAction[]) {
  return async (req: Request, res: Response, next: NextFunction) => {
    if (!req.user) return res.status(401).json(fail('Unauthenticated'));

    if (isSuperAdminRole(req.user.roleName ?? req.user.role)) {
      return next();
    }

    const has = (acts: string[]) => {
      const owned = req.user?.permissions?.[moduleKey] ?? [];
      return acts.some((a) => owned.includes(a));
    };

    if (!has(actions)) {
      await refreshUserPermissions(req);
    }
    if (!has(actions)) {
      return res
        .status(403)
        .json(fail(`You do not have ${actions.join('/')} permission on ${moduleKey}`));
    }
    return next();
  };
}

/**
 * Check if the user has permission on ANY of the specified module keys.
 * Allows checking granular submodule keys with fallback to parent module keys (e.g. ['DPR', 'WORK_ORDERS']).
 */
export function requireAnyPermission(moduleKeys: string[], action: PermissionAction) {
  return async (req: Request, res: Response, next: NextFunction) => {
    if (!req.user) return res.status(401).json(fail('Unauthenticated'));

    if (isSuperAdminRole(req.user.roleName ?? req.user.role)) {
      return next();
    }

    const hasAny = (keys: string[]) => {
      for (const k of keys) {
        const actions = req.user?.permissions?.[k] ?? [];
        if (actions.includes(action)) return true;
      }
      return false;
    };

    if (hasAny(moduleKeys)) {
      return next();
    }

    await refreshUserPermissions(req);

    if (hasAny(moduleKeys)) {
      return next();
    }

    return res
      .status(403)
      .json(fail(`You do not have ${action} permission on ${moduleKeys.join(' or ')}`));
  };
}

/**
 * Fine-grained feature key with parent-module fallback (backward compatible).
 * Example: requireFeatureOrParent('DESK_SCANNER_LINK', 'VISITOR_DESK', 'WRITE')
 */
export function requireFeatureOrParent(
  featureKey: string | string[],
  parentKey: string,
  action: PermissionAction,
) {
  const features = Array.isArray(featureKey) ? featureKey : [featureKey];
  return requireAnyPermission([...features, parentKey], action);
}

/**
 * Allow when the user has ANY of the actions on ANY of the modules
 * (e.g. PURCHASE_PR|PURCHASE with APPROVE|WRITE).
 */
export function requireAnyModuleAnyAction(moduleKeys: string[], actions: PermissionAction[]) {
  return async (req: Request, res: Response, next: NextFunction) => {
    if (!req.user) return res.status(401).json(fail('Unauthenticated'));

    if (isSuperAdminRole(req.user.roleName ?? req.user.role)) {
      return next();
    }

    const has = (keys: string[]) => {
      for (const k of keys) {
        const owned = req.user?.permissions?.[k] ?? [];
        if (actions.some((a) => owned.includes(a))) return true;
      }
      return false;
    };

    if (!has(moduleKeys)) {
      await refreshUserPermissions(req);
    }
    if (!has(moduleKeys)) {
      return res
        .status(403)
        .json(
          fail(
            `You do not have ${actions.join('/')} permission on ${moduleKeys.join(' or ')}`,
          ),
        );
    }
    return next();
  };
}

/** Enforce that the user has module permission, and either accesses their own record or has elevated role/scope. */
export function requireSelfEmployeeOrPermission(
  paramName: string,
  moduleKey: string,
  action: PermissionAction,
) {
  return async (req: Request, res: Response, next: NextFunction) => {
    if (!req.user) return res.status(401).json(fail('Unauthenticated'));

    if (isSuperAdminRole(req.user.roleName ?? req.user.role)) {
      return next();
    }

    // 1. User MUST have the action permission on moduleKey
    let actions = req.user.permissions?.[moduleKey] ?? [];
    if (!actions.includes(action)) {
      await refreshUserPermissions(req);
      actions = req.user.permissions?.[moduleKey] ?? [];
    }
    if (!actions.includes(action)) {
      return res
        .status(403)
        .json(fail(`You do not have ${action} permission on ${moduleKey}`));
    }

    const raw = req.params[paramName];
    const targetId = Number(Array.isArray(raw) ? raw[0] : raw);
    const selfId = req.user.employeeId;

    // 2. If it's self-access, permitted since user holds the permission
    if (Number.isFinite(targetId) && selfId != null && selfId === targetId) {
      return next();
    }

    // 3. Accessing another employee's record requires elevated role or workforce view scope
    const elevatedRoles = ['ADMIN', 'HR', 'HR_MANAGER', 'HOI', 'REGISTRAR', 'VC'];
    const roleName = String(req.user.roleName ?? req.user.role ?? '').toUpperCase();
    if (elevatedRoles.includes(roleName) && (req.user.permissions?.[moduleKey] ?? []).includes(action)) {
      return next();
    }

    const scope = req.user.employeeViewScope;
    if (scope === 'INSTITUTE' || scope === 'UNIVERSITY') {
      return next();
    }

    return res.status(403).json(fail('You can only access your own profile record.'));
  };
}

/**
 * Employees may read their own profile salary/slip without SALARY permission.
 * Viewing another employee's record still requires the module permission.
 */
export function requireOwnEmployeeOrPermission(
  paramName: string,
  moduleKey: string,
  action: PermissionAction,
) {
  return async (req: Request, res: Response, next: NextFunction) => {
    if (!req.user) return res.status(401).json(fail('Unauthenticated'));

    const raw = req.params[paramName];
    const targetId = Number(Array.isArray(raw) ? raw[0] : raw);
    const selfId = req.user.employeeId;
    if (Number.isFinite(targetId) && selfId != null && selfId === targetId) {
      return next();
    }

    return requireSelfEmployeeOrPermission(paramName, moduleKey, action)(req, res, next);
  };
}

/**
 * Backward-compatible role guard — still used by existing personal-education routes.
 * Checks req.user.roleName (or req.user.role alias).
 */
export function requireRole(allowed: string[]) {
  return (req: Request, res: Response, next: NextFunction) => {
    if (!req.user) return res.status(401).json(fail('Unauthenticated'));
    const role = req.user.roleName ?? req.user.role;
    if (!role || !allowed.includes(role)) {
      return res.status(403).json(fail('Forbidden'));
    }
    return next();
  };
}

/**
 * Superadmin-only guard — restricts route strictly to the SaaS Platform Provider (SUPERADMIN).
 * Client company System Admins and regular users will be rejected with 403.
 */
export function requireSuperAdmin() {
  return (req: Request, res: Response, next: NextFunction) => {
    if (!req.user) return res.status(401).json(fail('Unauthenticated'));
    const role = req.user.roleName ?? req.user.role;
    if (!isSuperAdminRole(role)) {
      return res
        .status(403)
        .json(fail('Forbidden: Requires SaaS Platform Superadmin privileges'));
    }
    return next();
  };
}

