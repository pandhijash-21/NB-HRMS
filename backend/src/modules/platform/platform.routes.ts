import { Router, Request, Response } from 'express';
import { requireAuth } from '../../middleware/auth';
import { requireSuperAdmin } from '../../middleware/rbac';
import { ok, fail } from '../../utils/response';
import { platformService } from './platform.service';
import { brandingService } from './branding.service';
import { maintenanceService } from './maintenance.service';
import { authService } from '../auth/auth.service';
import { runWithTenantPrisma } from '../../config/prisma';
import { getTenantPrismaForOrg } from '../../config/tenantDb';

export const platformRouter = Router();

// Apply Superadmin authentication guard to ALL platform routes
platformRouter.use(requireAuth, requireSuperAdmin());

// Route /companies/:id/* requests into that company's isolated DB when applicable.
// Registry lifecycle (trash / restore / purge) must stay on the platform DB.
platformRouter.param('id', async (req, _res, next, id) => {
  const path = req.path || '';
  const isCompanyPath = path.startsWith('/companies/');
  const isRegistryLifecycle =
    req.method === 'DELETE' ||
    path.endsWith('/restore') ||
    path.includes('/permanent');
  if (isCompanyPath && !isRegistryLifecycle) {
    try {
      const match = await getTenantPrismaForOrg(String(id));
      if (match) {
        return runWithTenantPrisma(match.client, () => next());
      }
    } catch {
      // fall through to default platformPrisma
    }
  }
  return next();
});

const p = (v: string | string[]) => (Array.isArray(v) ? v[0] : v);

/**
 * SaaS Platform Overview & Health Metrics
 */
platformRouter.get('/stats', async (_req: Request, res: Response) => {
  try {
    const stats = await platformService.getStats();
    return res.json(ok(stats));
  } catch (err: unknown) {
    return res.status(500).json(fail(err instanceof Error ? err.message : 'Failed to fetch platform metrics'));
  }
});

/**
 * List all client companies (Tenants)
 */
platformRouter.get('/companies', async (_req: Request, res: Response) => {
  try {
    const companies = await platformService.listCompanies();
    return res.json(ok(companies));
  } catch (err: unknown) {
    return res.status(500).json(fail(err instanceof Error ? err.message : 'Failed to list companies'));
  }
});

/**
 * Onboard a new client company & provision their initial System Admin account
 */
platformRouter.post('/companies', async (req: Request, res: Response) => {
  try {
    const result = await platformService.onboardCompany(req.body);
    return res.status(201).json(ok(result));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to onboard company'));
  }
});

/**
 * Update client company profile, status (Active/Suspended), or module entitlements
 */
platformRouter.patch('/companies/:id', async (req: Request, res: Response) => {
  try {
    const id = p(req.params.id);
    const updated = await platformService.updateCompany(id, req.body);
    return res.json(ok(updated));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to update company'));
  }
});

/**
 * Per-company System Admin capability matrix
 */
platformRouter.get('/companies/:id/admin-permissions', async (req: Request, res: Response) => {
  try {
    const id = p(req.params.id);
    const { orgAdminPermissionService } = await import('./org-admin-permission.service');
    const result = await orgAdminPermissionService.getForOrganization(id);
    if (result && typeof result === 'object' && 'error' in result) {
      return res.status((result as { status?: number }).status ?? 400).json(fail((result as { error: string }).error));
    }
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(500).json(fail(err instanceof Error ? err.message : 'Failed to load admin permissions'));
  }
});

platformRouter.get('/companies/:id/people', async (req: Request, res: Response) => {
  try {
    const id = p(req.params.id);
    const search = typeof req.query.search === 'string' ? req.query.search : undefined;
    const people = await platformService.listCompanyPeople(id, search);
    return res.json(ok(people));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to list company people'));
  }
});

platformRouter.post('/companies/:id/people/:employeeId/grant-admin', async (req: Request, res: Response) => {
  try {
    const id = p(req.params.id);
    const employeeId = Number(p(req.params.employeeId));
    if (!Number.isInteger(employeeId) || employeeId <= 0) {
      return res.status(400).json(fail('Invalid employee id'));
    }
    const people = await platformService.grantCompanyAdmin(id, employeeId, req.user!.id);
    return res.json(ok(people));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to grant company admin'));
  }
});

platformRouter.post('/companies/:id/people/:employeeId/revoke-admin', async (req: Request, res: Response) => {
  try {
    const id = p(req.params.id);
    const employeeId = Number(p(req.params.employeeId));
    if (!Number.isInteger(employeeId) || employeeId <= 0) {
      return res.status(400).json(fail('Invalid employee id'));
    }
    const people = await platformService.revokeCompanyAdmin(id, employeeId, req.user!.id);
    return res.json(ok(people));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to revoke company admin'));
  }
});

platformRouter.patch('/companies/:id/admin-permissions/:moduleKey', async (req: Request, res: Response) => {
  try {
    const id = p(req.params.id);
    const moduleKey = p(req.params.moduleKey).toUpperCase();
    const { orgAdminPermissionService } = await import('./org-admin-permission.service');
    const result = await orgAdminPermissionService.patchModule(
      id,
      moduleKey,
      req.body ?? {},
      req.user!.id,
    );
    if (result && typeof result === 'object' && 'error' in result) {
      return res.status((result as { status?: number }).status ?? 400).json(fail((result as { error: string }).error));
    }
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to update admin permission'));
  }
});

platformRouter.post('/companies/:id/admin-permissions/batch', async (req: Request, res: Response) => {
  try {
    const id = p(req.params.id);
    const category = String(req.body?.category ?? 'ALL');
    const enable = req.body?.enable === true;
    const { orgAdminPermissionService } = await import('./org-admin-permission.service');
    const result = await orgAdminPermissionService.batchSetCategory(
      id,
      category,
      enable,
      req.user!.id,
    );
    if (result && typeof result === 'object' && 'error' in result) {
      return res.status((result as { status?: number }).status ?? 400).json(fail((result as { error: string }).error));
    }
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to batch update admin permissions'));
  }
});

/**
 * List all client company System Admins
 */
platformRouter.get('/admins', async (_req: Request, res: Response) => {
  try {
    const admins = await platformService.listSystemAdmins();
    return res.json(ok(admins));
  } catch (err: unknown) {
    return res.status(500).json(fail(err instanceof Error ? err.message : 'Failed to list admins'));
  }
});

/**
 * List all admins and associated company employee accounts for Superadmin inspection & auth bypass
 */
platformRouter.get('/accounts', async (req: Request, res: Response) => {
  try {
    const companyName = typeof req.query.companyName === 'string' ? req.query.companyName : undefined;
    const roleType = req.query.roleType as 'ALL' | 'ADMIN' | 'STAFF' | undefined;
    const search = typeof req.query.search === 'string' ? req.query.search : undefined;
    const limit = req.query.limit ? Math.min(Math.max(Number(req.query.limit), 1), 200) : 100;
    const offset = req.query.offset ? Math.max(Number(req.query.offset), 0) : 0;

    const result = await platformService.listAllAccounts({
      companyName,
      roleType,
      search,
      limit,
      offset,
    });
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(500).json(fail(err instanceof Error ? err.message : 'Failed to list accounts'));
  }
});

/**
 * Superadmin Auth Bypass: Login as any admin or associated user account without ID / password
 */
platformRouter.post('/impersonate', async (req: Request, res: Response) => {
  try {
    const targetUserId = req.body?.targetUserId;
    if (!targetUserId || typeof targetUserId !== 'string') {
      return res.status(400).json(fail('targetUserId is required'));
    }
    const result = await authService.impersonate(req.user!.id, targetUserId);
    if ('error' in result) {
      return res.status((result as { status?: number }).status || 400).json(fail((result as { error: string }).error));
    }
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(500).json(fail(err instanceof Error ? err.message : 'Failed to impersonate user'));
  }
});

/**
 * Revert / exit active impersonation session
 */
platformRouter.post('/revert-impersonation', async (req: Request, res: Response) => {
  try {
    const targetUserId = req.body?.targetUserId;
    if (!targetUserId || typeof targetUserId !== 'string') {
      return res.status(400).json(fail('targetUserId is required'));
    }
    const result = await authService.revertImpersonation(req.user!.id, targetUserId);
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(500).json(fail(err instanceof Error ? err.message : 'Failed to revert impersonation'));
  }
});

/**
 * Reset a client company System Admin's password
 */
platformRouter.post('/admins/:id/reset-password', async (req: Request, res: Response) => {
  try {
    const id = p(req.params.id);
    const newPassword = String(req.body.newPassword ?? '');
    const result = await platformService.resetAdminPassword(id, newPassword);
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to reset password'));
  }
});

/**
 * Unlock a locked client company System Admin account
 */
platformRouter.post('/admins/:id/unlock', async (req: Request, res: Response) => {
  try {
    const id = p(req.params.id);
    const result = await platformService.unlockAdminAccount(id);
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to unlock account'));
  }
});

/**
 * Move a client company to Trash (30-day soft delete)
 */
platformRouter.delete('/companies/:id', async (req: Request, res: Response) => {
  try {
    const id = p(req.params.id);
    const superadminPassword = req.body?.superadminPassword || req.headers['x-superadmin-password'] || req.query.superadminPassword;
    const result = await platformService.trashCompany(id, superadminPassword ? String(superadminPassword) : undefined, req.user?.id);
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to move company to trash'));
  }
});

/**
 * Restore a client company from Trash
 */
platformRouter.post('/companies/:id/restore', async (req: Request, res: Response) => {
  try {
    const id = p(req.params.id);
    const result = await platformService.restoreCompany(id);
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to restore company'));
  }
});

/**
 * Permanently purge a client company
 */
platformRouter.delete('/companies/:id/permanent', async (req: Request, res: Response) => {
  try {
    const id = p(req.params.id);
    const superadminPassword = req.body?.superadminPassword || req.headers['x-superadmin-password'] || req.query.superadminPassword;
    const result = await platformService.purgeCompany(id, superadminPassword ? String(superadminPassword) : undefined, req.user?.id);
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to permanently delete company'));
  }
});

/**
 * Move a System Admin to Trash (30-day soft delete)
 */
platformRouter.delete('/admins/:id', async (req: Request, res: Response) => {
  try {
    const id = p(req.params.id);
    const superadminPassword = req.body?.superadminPassword || req.headers['x-superadmin-password'] || req.query.superadminPassword;
    const result = await platformService.trashAdmin(id, superadminPassword ? String(superadminPassword) : undefined, req.user?.id);
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to move admin to trash'));
  }
});

/**
 * Restore a System Admin from Trash
 */
platformRouter.post('/admins/:id/restore', async (req: Request, res: Response) => {
  try {
    const id = p(req.params.id);
    const result = await platformService.restoreAdmin(id);
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to restore admin'));
  }
});

/**
 * Permanently purge a System Admin
 */
platformRouter.delete('/admins/:id/permanent', async (req: Request, res: Response) => {
  try {
    const id = p(req.params.id);
    const superadminPassword = req.body?.superadminPassword || req.headers['x-superadmin-password'] || req.query.superadminPassword;
    const result = await platformService.purgeAdmin(id, superadminPassword ? String(superadminPassword) : undefined, req.user?.id);
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to permanently delete admin'));
  }
});

/**
 * App release policy. Clients below min_version are blocked.
 * Clients below max_version (the latest) see a dismissible update notice.
 */
platformRouter.get('/app-version', async (_req: Request, res: Response) => {
  try {
    const policy = await brandingService.getAppVersionPolicy();
    return res.json(ok(policy));
  } catch (err: unknown) {
    return res.status(500).json(fail(err instanceof Error ? err.message : 'Failed to load app version'));
  }
});

platformRouter.put('/app-version', async (req: Request, res: Response) => {
  try {
    const policy = await brandingService.setAppVersionPolicy({
      minVersion: req.body?.minVersion,
      maxVersion: req.body?.maxVersion,
      updateUrlWeb: req.body?.updateUrlWeb,
      updateUrlAndroid: req.body?.updateUrlAndroid,
      updateUrlIos: req.body?.updateUrlIos,
      updatedBy: req.user?.id ?? null,
    });
    return res.json(ok(policy));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to save app version'));
  }
});

/**
 * Modular Maintenance Policy.
 * Superadmin can put the whole system or specific modules (CRM, HRMS, ERP, COLLAB) under maintenance.
 */
platformRouter.get('/maintenance', async (_req: Request, res: Response) => {
  try {
    const policy = await maintenanceService.getPolicy();
    return res.json(ok(policy));
  } catch (err: unknown) {
    return res.status(500).json(fail(err instanceof Error ? err.message : 'Failed to load maintenance policy'));
  }
});

platformRouter.put('/maintenance', async (req: Request, res: Response) => {
  try {
    const policy = await maintenanceService.setPolicy(req.body ?? {}, req.user?.id ?? null);
    return res.json(ok(policy));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to save maintenance policy'));
  }
});

/**
 * Retrieve all items in Trash with 30-day countdown
 */
platformRouter.get('/trash', async (_req: Request, res: Response) => {
  try {
    const trash = await platformService.getTrash();
    return res.json(ok(trash));
  } catch (err: unknown) {
    return res.status(500).json(fail(err instanceof Error ? err.message : 'Failed to fetch trash items'));
  }
});

/**
 * Empty all Trash immediately
 */
platformRouter.delete('/trash/empty', async (req: Request, res: Response) => {
  try {
    const superadminPassword = req.body?.superadminPassword || req.headers['x-superadmin-password'] || req.query.superadminPassword;
    const result = await platformService.emptyTrash(superadminPassword ? String(superadminPassword) : undefined, req.user?.id);
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(500).json(fail(err instanceof Error ? err.message : 'Failed to empty trash'));
  }
});

/**
 * Purge all tenant / client data for clean database state
 */
platformRouter.post('/purge-all', async (req: Request, res: Response) => {
  try {
    const superadminPassword = req.body?.superadminPassword || req.headers['x-superadmin-password'] || req.query.superadminPassword;
    const result = await platformService.purgeAllData(superadminPassword ? String(superadminPassword) : undefined, req.user?.id);
    return res.json(ok(result));
  } catch (err: unknown) {
    return res.status(400).json(fail(err instanceof Error ? err.message : 'Failed to purge database data'));
  }
});

