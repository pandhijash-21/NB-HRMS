import { Router, Request, Response } from 'express';
import { requireAuth } from '../../middleware/auth';
import { ok, fail } from '../../utils/response';
import { visitorService } from './visitor.service';

export const visitorRouter = Router();

// List visitors with optional status and search filters
visitorRouter.get('/', requireAuth, async (req: Request, res: Response) => {
  try {
    const status = req.query.status as string | undefined;
    const search = req.query.search as string | undefined;
    const subOrg = (req.query.subOrganization as string | undefined) || (req as any).user?.subOrganization;
    const list = await visitorService.list({ status, search, subOrganization: subOrg });
    return res.json(ok(list));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to list visitors'));
  }
});

// Front desk stats (in-building, expected, today, checked out, overstay)
visitorRouter.get('/stats', requireAuth, async (req: Request, res: Response) => {
  try {
    const subOrg = (req.query.subOrganization as string | undefined) || (req as any).user?.subOrganization;
    const stats = await visitorService.getStats(subOrg);
    return res.json(ok(stats));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to fetch visitor stats'));
  }
});

// Quick phone lookup for returning visitors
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
visitorRouter.post('/check-in', requireAuth, async (req: Request, res: Response) => {
  try {
    const userId = (req as any).user?.id;
    const subOrg = req.body.subOrganization || (req as any).user?.subOrganization;
    const visitor = await visitorService.checkIn({ ...req.body, subOrganization: subOrg }, userId);
    return res.json(ok(visitor));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to check in visitor'));
  }
});

// Check-out visitor
visitorRouter.patch('/:id/check-out', requireAuth, async (req: Request, res: Response) => {
  try {
    const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
    const visitor = await visitorService.checkOut(id, req.body.remarks);
    return res.json(ok(visitor));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to check out visitor'));
  }
});

// Pre-register expected visitor
visitorRouter.post('/pre-register', requireAuth, async (req: Request, res: Response) => {
  try {
    const userId = (req as any).user?.id;
    const subOrg = req.body.subOrganization || (req as any).user?.subOrganization;
    const visitor = await visitorService.preRegister({ ...req.body, subOrganization: subOrg }, userId);
    return res.json(ok(visitor));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to pre-register visitor'));
  }
});

// ── Couriers ─────────────────────────────────────────────────────────────────

visitorRouter.get('/couriers', requireAuth, async (req: Request, res: Response) => {
  try {
    const status = req.query.status as string | undefined;
    const subOrg = (req.query.subOrganization as string | undefined) || (req as any).user?.subOrganization;
    const list = await visitorService.listCouriers({ status, subOrganization: subOrg });
    return res.json(ok(list));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to list couriers'));
  }
});

visitorRouter.post('/couriers', requireAuth, async (req: Request, res: Response) => {
  try {
    const userId = (req as any).user?.id;
    const subOrg = req.body.subOrganization || (req as any).user?.subOrganization;
    const courier = await visitorService.createCourier({ ...req.body, subOrganization: subOrg, receivedById: userId });
    return res.json(ok(courier));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to create courier log'));
  }
});

visitorRouter.patch('/couriers/:id/collect', requireAuth, async (req: Request, res: Response) => {
  try {
    const id = Array.isArray(req.params.id) ? req.params.id[0] : req.params.id;
    const courier = await visitorService.collectCourier(id, req.body.remarks);
    return res.json(ok(courier));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to collect courier'));
  }
});

// ── Config ───────────────────────────────────────────────────────────────────

visitorRouter.get('/config', requireAuth, async (req: Request, res: Response) => {
  try {
    const subOrg = (req.query.subOrganization as string | undefined) || (req as any).user?.subOrganization;
    const config = await visitorService.getConfig(subOrg);
    return res.json(ok(config));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to fetch config'));
  }
});

visitorRouter.patch('/config', requireAuth, async (req: Request, res: Response) => {
  try {
    const subOrg = (req.query.subOrganization as string | undefined) || (req as any).user?.subOrganization;
    const config = await visitorService.updateConfig(subOrg, req.body);
    return res.json(ok(config));
  } catch (e: any) {
    return res.status(400).json(fail(e.message || 'Failed to update config'));
  }
});
