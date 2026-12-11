import { Router, Request, Response } from 'express';
import { requireAuth } from '../../middleware/auth';
import { requirePermission } from '../../middleware/rbac';
import { ok, fail } from '../../utils/response';
import { notificationCatalogService } from './catalog.service';

export const notificationAdminRouter = Router();

notificationAdminRouter.use(requireAuth);

notificationAdminRouter.get(
  '/',
  requirePermission('NOTIFICATION_ADMIN', 'READ'),
  async (_req: Request, res: Response) => {
    try {
      const data = await notificationCatalogService.listAll();
      return res.json(ok(data));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

notificationAdminRouter.get(
  '/audits',
  requirePermission('NOTIFICATION_ADMIN', 'READ'),
  async (req: Request, res: Response) => {
    try {
      const limit = req.query.limit ? Number(req.query.limit) : 50;
      const data = await notificationCatalogService.listAudits(limit);
      return res.json(ok(data));
    } catch (e: unknown) {
      return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
    }
  },
);

notificationAdminRouter.patch(
  '/:key',
  requirePermission('NOTIFICATION_ADMIN', 'WRITE'),
  async (req: Request, res: Response) => {
    try {
      const data = await notificationCatalogService.updateChannels(
        String(req.params.key),
        req.user!.id,
        {
          enabledInbox: req.body?.enabledInbox,
          enabledPush: req.body?.enabledPush,
          enabledEmail: req.body?.enabledEmail,
        },
      );
      return res.json(ok(data));
    } catch (e: unknown) {
      const status = (e as { status?: number })?.status ?? 400;
      return res.status(status).json(fail(e instanceof Error ? e.message : 'Update failed'));
    }
  },
);

notificationAdminRouter.post(
  '/:key/recipients',
  requirePermission('NOTIFICATION_ADMIN', 'WRITE'),
  async (req: Request, res: Response) => {
    try {
      const data = await notificationCatalogService.addRecipient(
        String(req.params.key),
        req.user!.id,
        {
          kind: String(req.body?.kind ?? ''),
          value: String(req.body?.value ?? ''),
        },
      );
      return res.json(ok(data));
    } catch (e: unknown) {
      const status = (e as { status?: number })?.status ?? 400;
      return res.status(status).json(fail(e instanceof Error ? e.message : 'Add failed'));
    }
  },
);

notificationAdminRouter.delete(
  '/:key/recipients/:recipientId',
  requirePermission('NOTIFICATION_ADMIN', 'WRITE'),
  async (req: Request, res: Response) => {
    try {
      const data = await notificationCatalogService.removeRecipient(
        String(req.params.key),
        String(req.params.recipientId),
        req.user!.id,
      );
      return res.json(ok(data));
    } catch (e: unknown) {
      const status = (e as { status?: number })?.status ?? 400;
      return res.status(status).json(fail(e instanceof Error ? e.message : 'Delete failed'));
    }
  },
);
