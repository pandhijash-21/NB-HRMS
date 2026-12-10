import { Router, Request, Response } from 'express';
import { requireAuth } from '../../middleware/auth';
import { requirePermission } from '../../middleware/rbac';
import { ok, fail } from '../../utils/response';
import { hasCompanyAdminPrivileges, isAdminRole } from '../auth/permissions-map';
import { visitorService } from './visitor.service';
import { hubApiService } from '../hub/hub.service';

export const visitorRouter = Router();
visitorRouter.use(requireAuth);
visitorRouter.use((req, res, next) => {
  const action = req.method === 'GET' || req.method === 'HEAD' ? 'READ' : 'WRITE';
  return requirePermission('VISITOR_DESK', action)(req, res, next);
});

async function resolveBuildingScope(req: Request) {
  const user = (req as any).user;
  const isAdmin = hasCompanyAdminPrivileges(user?.roleName, user?.companyAdminGranted) || isAdminRole(user?.roleName);
  const assignment = await visitorService.getOperatorAssignment(user?.id, user?.employeeId);
  const isOperator = Boolean(assignment);

  let effectiveBuildingId: string | undefined;
  if (isOperator && !isAdmin) {
    effectiveBuildingId = assignment?.id;
  } else {
    effectiveBuildingId = (req.query.buildingId as string | undefined) || undefined;
  }

  return { isAdmin, isOperator, assignment, effectiveBuildingId };
}

// ── Building & Desk Operator Management ────────────────────────────────────

// Check current user's operator assignment and admin status
visitorRouter.get('/my-desk', async (req: Request, res: Response) => {
  try {
    const scope = await resolveBuildingScope(req);
    return res.json(ok({
      isAdmin: scope.isAdmin,
      isOperator: scope.isOperator,
      assignedBuilding: scope.assignment,
      effectiveBuildingId: scope.effectiveBuildingId,
    }));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to resolve desk scope'));
  }
});

// List all buildings for front desk
visitorRouter.get('/buildings', async (req: Request, res: Response) => {
  try {
    const subOrg = (req.query.subOrganization as string | undefined) || (req as any).user?.subOrganization;
    const buildings = await visitorService.listBuildings({ subOrganization: subOrg });
    return res.json(ok(buildings));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to list buildings'));
  }
});

// Create building (Admin/HR only)
visitorRouter.post('/buildings', async (req: Request, res: Response) => {
  try {
    const user = (req as any).user;
    const isAdmin = hasCompanyAdminPrivileges(user?.roleName, user?.companyAdminGranted) || isAdminRole(user?.roleName);
    if (!isAdmin) {
      return res.status(403).json(fail('Only administrators or HR managers can add buildings'));
    }
    const subOrg = req.body.subOrganization || user?.subOrganization;
    const building = await visitorService.createBuilding({ ...req.body, subOrganization: subOrg });
    return res.json(ok(building));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to create building'));
  }
});

// Update building & operator assignment (Admin/HR only)
visitorRouter.patch('/buildings/:id', async (req: Request, res: Response) => {
  try {
    const user = (req as any).user;
    const isAdmin = hasCompanyAdminPrivileges(user?.roleName, user?.companyAdminGranted) || isAdminRole(user?.roleName);
    if (!isAdmin) {
      return res.status(403).json(fail('Only administrators or HR managers can edit buildings'));
    }
    const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
    const building = await visitorService.updateBuilding(id, req.body);
    return res.json(ok(building));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to update building'));
  }
});

// Soft-delete building (Admin/HR only)
visitorRouter.delete('/buildings/:id', async (req: Request, res: Response) => {
  try {
    const user = (req as any).user;
    const isAdmin = hasCompanyAdminPrivileges(user?.roleName, user?.companyAdminGranted) || isAdminRole(user?.roleName);
    if (!isAdmin) {
      return res.status(403).json(fail('Only administrators or HR managers can remove buildings'));
    }
    const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
    const building = await visitorService.deleteBuilding(id);
    return res.json(ok(building));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to delete building'));
  }
});

// ── Visitor Logs ───────────────────────────────────────────────────────────

// List visitors with optional status, search, and building scoping
visitorRouter.get('/', async (req: Request, res: Response) => {
  try {
    const status = req.query.status as string | undefined;
    const search = req.query.search as string | undefined;
    const subOrg = (req.query.subOrganization as string | undefined) || (req as any).user?.subOrganization;
    const scope = await resolveBuildingScope(req);
    const list = await visitorService.list({
      status,
      search,
      subOrganization: subOrg,
      buildingId: scope.effectiveBuildingId,
    });
    return res.json(ok(list));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to list visitors'));
  }
});

// Front desk stats (in-building, expected, today, checked out, overstay)
visitorRouter.get('/stats', async (req: Request, res: Response) => {
  try {
    const subOrg = (req.query.subOrganization as string | undefined) || (req as any).user?.subOrganization;
    const scope = await resolveBuildingScope(req);
    const stats = await visitorService.getStats(subOrg, scope.effectiveBuildingId);
    return res.json(ok(stats));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to fetch visitor stats'));
  }
});

// List active Channel Partners from NB Hub for Visitor Desk dropdown
visitorRouter.get('/channel-partners', requireAuth, async (_req: Request, res: Response) => {
  try {
    const partners = await hubApiService.listChannelPartners();
    return res.json(ok(partners));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to fetch channel partners'));
  }
});

// Quick phone lookup for returning visitors & Channel Partners
visitorRouter.get('/lookup/:phone', requireAuth, async (req: Request, res: Response) => {
  try {
    const phone = Array.isArray(req.params.phone) ? req.params.phone[0] : req.params.phone;
    const profile = await visitorService.lookupByPhone(phone);
    return res.json(ok(profile));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to lookup visitor'));
  }
});

// Check-in new visitor
visitorRouter.post('/check-in', async (req: Request, res: Response) => {
  try {
    const userId = (req as any).user?.id;
    const subOrg = req.body.subOrganization || (req as any).user?.subOrganization;
    const scope = await resolveBuildingScope(req);
    const buildingId = req.body.buildingId || scope.effectiveBuildingId;
    const buildingName = req.body.buildingName || scope.assignment?.name;

    const visitor = await visitorService.checkIn(
      {
        ...req.body,
        subOrganization: subOrg,
        buildingId,
        buildingName,
      },
      userId
    );
    return res.json(ok(visitor));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to check in visitor'));
  }
});

// Check-out visitor
visitorRouter.patch('/:id/check-out', async (req: Request, res: Response) => {
  try {
    const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
    const visitor = await visitorService.checkOut(id, req.body.remarks);
    return res.json(ok(visitor));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to check out visitor'));
  }
});

// Pre-register expected visitor
visitorRouter.post('/pre-register', async (req: Request, res: Response) => {
  try {
    const userId = (req as any).user?.id;
    const subOrg = req.body.subOrganization || (req as any).user?.subOrganization;
    const scope = await resolveBuildingScope(req);
    const buildingId = req.body.buildingId || scope.effectiveBuildingId;
    const buildingName = req.body.buildingName || scope.assignment?.name;

    const visitor = await visitorService.preRegister(
      {
        ...req.body,
        subOrganization: subOrg,
        buildingId,
        buildingName,
      },
      userId
    );
    return res.json(ok(visitor));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to pre-register visitor'));
  }
});

// ── Couriers ─────────────────────────────────────────────────────────────────

visitorRouter.get('/couriers', async (req: Request, res: Response) => {
  try {
    const status = req.query.status as string | undefined;
    const subOrg = (req.query.subOrganization as string | undefined) || (req as any).user?.subOrganization;
    const scope = await resolveBuildingScope(req);
    const list = await visitorService.listCouriers({
      status,
      subOrganization: subOrg,
      buildingId: scope.effectiveBuildingId,
    });
    return res.json(ok(list));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to list couriers'));
  }
});

visitorRouter.post('/couriers', async (req: Request, res: Response) => {
  try {
    const userId = (req as any).user?.id;
    const subOrg = req.body.subOrganization || (req as any).user?.subOrganization;
    const scope = await resolveBuildingScope(req);
    const buildingId = req.body.buildingId || scope.effectiveBuildingId;

    const courier = await visitorService.createCourier({
      ...req.body,
      subOrganization: subOrg,
      receivedById: userId,
      buildingId,
    });
    return res.json(ok(courier));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to create courier log'));
  }
});

visitorRouter.patch('/couriers/:id/collect', async (req: Request, res: Response) => {
  try {
    const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
    const courier = await visitorService.collectCourier(id, req.body.remarks);
    return res.json(ok(courier));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to collect courier'));
  }
});

// ── Config ───────────────────────────────────────────────────────────────────

visitorRouter.get('/config', async (req: Request, res: Response) => {
  try {
    const subOrg = (req.query.subOrganization as string | undefined) || (req as any).user?.subOrganization;
    const config = await visitorService.getConfig(subOrg);
    return res.json(ok(config));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to fetch config'));
  }
});

visitorRouter.patch('/config', async (req: Request, res: Response) => {
  try {
    const user = (req as any).user;
    const isAdmin =
      hasCompanyAdminPrivileges(user?.roleName, user?.companyAdminGranted) ||
      isAdminRole(user?.roleName);
    if (!isAdmin) {
      return res.status(403).json(fail('Only administrators can update front-desk config'));
    }
    const subOrg = (req.query.subOrganization as string | undefined) || user?.subOrganization;
    const config = await visitorService.updateConfig(subOrg, req.body);
    return res.json(ok(config));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to update config'));
  }
});
