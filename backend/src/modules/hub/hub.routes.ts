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

// Explicit profile endpoint
hubRouter.get('/profile', hubController.getPartnerByIdentifier);
hubRouter.get('/profile/:identifier', hubController.getPartnerByIdentifier);

// Collection operations
hubRouter.get('/', hubController.getPartners);
hubRouter.post('/', hubController.createPartner);

// Item operations (fetch by email or username, update by ID, delete by ID)
hubRouter.get('/:identifier', hubController.getPartnerByIdentifier);
hubRouter.put('/:id', hubController.updatePartner);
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
