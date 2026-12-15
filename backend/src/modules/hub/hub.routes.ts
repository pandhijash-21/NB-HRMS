import { Router, Request, Response, NextFunction } from 'express';
import { requirePermission, type PermissionAction } from '../../middleware/rbac';
import { hubController } from './hub.controller';
import { hubApiService } from './hub.service';

export const hubRouter = Router();

function actionFor(method: string): PermissionAction {
  return ['POST', 'PUT', 'PATCH', 'DELETE'].includes(method) ? 'WRITE' : 'READ';
}

function requirePartners(req: Request, res: Response, next: NextFunction) {
  const user = (req as any).user;
  const roleUpper = String(user?.roleName || user?.role || '').toUpperCase();
  const isCpRole = roleUpper === 'CP' || roleUpper === 'PARTNER' || roleUpper.includes('CHANNEL_PARTNER');
  if (isCpRole && req.method === 'GET') {
    return next();
  }
  return requirePermission('CRM_PARTNERS', actionFor(req.method))(req, res, next);
}

hubRouter.use(requirePartners);

// Connectivity probe (must precede /:identifier)
hubRouter.get('/health', hubController.health);

// CP Hierarchy & Self Dashboard (must precede /:identifier)
hubRouter.get('/hierarchy', hubController.getHierarchy);
hubRouter.get('/my-dashboard', hubController.getMyDashboard);

// Trash / archived records (must precede /:identifier)
hubRouter.get('/trash', hubController.getTrash);
hubRouter.get('/trash/records', hubController.getTrash);

// CRM-managed Hub admins (must precede /:identifier)
hubRouter.get('/admins', hubController.getHubAdmins);
hubRouter.put('/admins', hubController.setHubAdmins);

// Configurable New CP display count for NB Hub (must precede /:identifier)
hubRouter.get('/new-cp-limit', hubController.getNewCpLimit);
hubRouter.put('/new-cp-limit', hubController.setNewCpLimit);

// Explicit profile endpoint
hubRouter.get('/profile', hubController.getPartnerByIdentifier);
hubRouter.get('/profile/:identifier', hubController.getPartnerByIdentifier);

// Collection operations
hubRouter.get('/', hubController.getPartners);
hubRouter.post('/', hubController.createPartner);

// Item operations (fetch by email or username, update by ID, delete by ID)
hubRouter.get('/:identifier', hubController.getPartnerByIdentifier);
hubRouter.put('/:id', hubController.updatePartner);
hubRouter.patch('/:id/commission', hubController.updatePartnerCommission);
hubRouter.delete('/:id', hubController.deletePartner);

// =============================================================================
// Direct Bridge Router for standalone NB Hub app (authenticated via x-hub-bridge-key)
// =============================================================================
export const hubBridgeRouter = Router();

function requireHubBridgeKey(req: Request, res: Response, next: NextFunction) {
  const expected = (process.env.NB_HUB_BRIDGE_KEY || 'nb_hub_sync_2026_secure_key').trim();
  const provided = String(req.headers['x-hub-bridge-key'] || '').trim();
  if (!provided || provided !== expected) {
    return res.status(401).json({ success: false, message: 'Invalid NB Hub bridge key' });
  }
  return next();
}

hubBridgeRouter.use(requireHubBridgeKey);

hubBridgeRouter.get('/hierarchy', async (req: Request, res: Response) => {
  try {
    const search = req.query.search ? String(req.query.search) : undefined;
    const scope = req.query.scope ? String(req.query.scope) : undefined;
    const data = await hubApiService.getPartnersHierarchy({ search, scope });
    res.json({ success: true, data });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to fetch CP hierarchy' });
  }
});

hubBridgeRouter.get('/my-clients', async (req: Request, res: Response) => {
  try {
    const partnerId = req.query.partnerId ? String(req.query.partnerId) : undefined;
    const identifier = req.query.identifier ? String(req.query.identifier) : undefined;
    const search = req.query.search ? String(req.query.search) : undefined;
    if (!partnerId && !identifier) {
      return res.status(400).json({ success: false, message: 'partnerId or identifier is required' });
    }
    const list = await hubApiService.getPartnersHierarchy({ partnerId, identifier, search });
    res.json({ success: true, data: list[0] ?? null });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to fetch CP client data' });
  }
});

/**
 * Hub app: resolve an admin's granted profiles (CP / CA / MEMBER).
 * Admins must only show Hub sections matching these profiles.
 */
hubBridgeRouter.get('/admin-access', async (req: Request, res: Response) => {
  try {
    const code = String(req.query.employeeCode || req.query.employee_code || '').trim();
    if (!code) {
      return res.status(400).json({ success: false, message: 'employeeCode is required' });
    }
    const { prisma } = await import('../../config/prisma');
    const row = await prisma.app2HubAdmin.findFirst({
      where: { employeeCode: code, isActive: true },
    });
    if (!row) {
      return res.json({
        success: true,
        data: {
          isAdmin: false,
          employeeCode: code,
          profiles: [] as string[],
        },
      });
    }
    const allowed = new Set(['CP', 'CA', 'DSA', 'MEMBER']);
    const profiles = (row.profiles || [])
      .map((p) => String(p || '').trim().toUpperCase())
      .filter((p) => allowed.has(p));
    const effectiveProfiles = profiles.length ? profiles : ['CP', 'CA', 'DSA', 'MEMBER'];
    res.json({
      success: true,
      data: {
        isAdmin: true,
        employeeCode: row.employeeCode,
        fullName: row.fullName,
        email: row.email,
        profiles: effectiveProfiles,
        uiSections: {
          showCpSection: effectiveProfiles.includes('CP'),
          showCaSection: effectiveProfiles.includes('CA'),
          showDsaSection: effectiveProfiles.includes('DSA'),
          showMemberSection: effectiveProfiles.includes('MEMBER'),
          allowedSections: effectiveProfiles,
        },
      },
    });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to resolve Hub admin access' });
  }
});

/** Hub app: list all active CRM-managed admins with profiles. */
hubBridgeRouter.get('/admins', async (_req: Request, res: Response) => {
  try {
    const { hubAdminsService } = await import('./hub-admins.service');
    res.json({ success: true, data: await hubAdminsService.list() });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to list Hub admins' });
  }
});

/** Hub app: fetch configurable New CP tab limit (x). */
hubBridgeRouter.get('/new-cp-limit', hubController.getNewCpLimit);

/** Hub app: allow active Hub Admins to decide/update CP/CA/DSA commission rate. */
hubBridgeRouter.patch('/partners/:id/commission', async (req: Request, res: Response) => {
  try {
    const partnerId = String(req.params.id || '').trim();
    if (!partnerId) {
      return res.status(400).json({ success: false, message: 'Partner ID is required' });
    }
    const employeeCode = String(
      req.body?.employeeCode || req.body?.employee_code || req.headers['x-hub-admin-code'] || '',
    ).trim();
    if (employeeCode) {
      const { prisma } = await import('../../config/prisma');
      const adminRow = await prisma.app2HubAdmin.findFirst({
        where: { employeeCode, isActive: true },
      });
      if (!adminRow) {
        return res.status(403).json({ success: false, message: 'Only active Hub Admins can update partner commission' });
      }
    }
    const rawRate = req.body?.commissionRate ?? req.body?.commission_rate;
    const commissionRate = rawRate === null || rawRate === '' ? null : Number(rawRate);
    if (commissionRate !== null && (!Number.isFinite(commissionRate) || commissionRate < 0 || commissionRate > 100)) {
      return res.status(400).json({ success: false, message: 'commissionRate must be between 0 and 100' });
    }
    const commissionNotes =
      req.body?.commissionNotes ?? req.body?.commission_notes ?? undefined;
    const saved = await hubApiService.upsertPartnerAssignment({
      hubPartnerId: partnerId,
      commissionRate,
      commissionNotes,
    });
    res.json({ success: true, data: saved });
  } catch (err: any) {
    res.status(500).json({ success: false, message: err.message || 'Failed to update partner commission' });
  }
});
