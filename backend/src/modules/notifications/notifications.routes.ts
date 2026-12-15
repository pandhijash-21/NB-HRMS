import { Router, Request, Response } from 'express';
import multer from 'multer';
import { requireAuth } from '../../middleware/auth';
import { ok, fail } from '../../utils/response';
import { uploadService } from '../personal-education/upload.service';
import { notificationsService } from './notifications.service';

const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: 10 * 1024 * 1024 },
});

export const notificationsRouter = Router();

notificationsRouter.get('/', requireAuth, async (req: Request, res: Response) => {
  try {
    const limit = req.query.limit ? Number(req.query.limit) : 50;
    const data = await notificationsService.listForUser(req.user!.id, limit);
    return res.json(ok(data));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to load notifications'));
  }
});

notificationsRouter.get('/unread-count', requireAuth, async (req: Request, res: Response) => {
  try {
    const count = await notificationsService.unreadCount(req.user!.id);
    return res.json(ok({ count }));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

notificationsRouter.post('/broadcast', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await notificationsService.broadcast(
      {
        id: req.user!.id,
        role: req.user!.role ?? req.user!.roleName,
        companyAdminGranted: req.user!.companyAdminGranted,
        subOrganization: req.user!.subOrganization,
      },
      {
        title: String(req.body?.title ?? ''),
        body: String(req.body?.body ?? ''),
        path: req.body?.path != null ? String(req.body.path) : '/notifications',
      },
    );
    return res.json(ok(data));
  } catch (e: unknown) {
    const status = (e as { status?: number })?.status === 403 ? 403 : 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'Broadcast failed'));
  }
});

notificationsRouter.post('/broadcast-rich', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await notificationsService.broadcastRich(
      {
        id: req.user!.id,
        role: req.user!.role ?? req.user!.roleName,
        companyAdminGranted: req.user!.companyAdminGranted,
        subOrganization: req.user!.subOrganization,
      },
      req.body || {},
    );
    return res.json(ok(data));
  } catch (e: unknown) {
    const status = (e as { status?: number })?.status === 403 ? 403 : 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'Dynamic broadcast failed'));
  }
});

function broadcastActor(req: Request) {
  return {
    id: req.user!.id,
    role: req.user!.role ?? req.user!.roleName,
    companyAdminGranted: req.user!.companyAdminGranted,
    subOrganization: req.user!.subOrganization,
  };
}

notificationsRouter.get('/audiences', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await notificationsService.listAudienceLists(broadcastActor(req));
    return res.json(ok(data));
  } catch (e: unknown) {
    const status = (e as { status?: number })?.status === 403 ? 403 : 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'Failed to list audiences'));
  }
});

notificationsRouter.post('/audiences', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await notificationsService.createAudienceList(broadcastActor(req), req.body || {});
    return res.status(201).json(ok(data));
  } catch (e: unknown) {
    const status = (e as { status?: number })?.status === 403 ? 403 : 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'Failed to create audience'));
  }
});

notificationsRouter.delete('/audiences/:id', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await notificationsService.deleteAudienceList(broadcastActor(req), String(req.params.id));
    return res.json(ok(data));
  } catch (e: unknown) {
    const status = (e as { status?: number })?.status === 403 ? 403 : 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'Failed to delete audience'));
  }
});

notificationsRouter.post('/audiences/:id/members', requireAuth, async (req: Request, res: Response) => {
  try {
    const members = Array.isArray(req.body?.members) ? req.body.members : [req.body];
    const data = await notificationsService.addAudienceMembers(
      broadcastActor(req),
      String(req.params.id),
      members,
    );
    return res.json(ok(data));
  } catch (e: unknown) {
    const status = (e as { status?: number })?.status === 403 ? 403 : 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'Failed to add members'));
  }
});

notificationsRouter.post('/audiences/:id/import-csv', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await notificationsService.importCsvToAudienceList(
      broadcastActor(req),
      String(req.params.id),
      String(req.body?.csvText || ''),
    );
    return res.json(ok(data));
  } catch (e: unknown) {
    const status = (e as { status?: number })?.status === 403 ? 403 : 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'CSV import failed'));
  }
});

notificationsRouter.delete('/audiences/:id/members/:memberId', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await notificationsService.removeAudienceMember(
      broadcastActor(req),
      String(req.params.id),
      String(req.params.memberId),
    );
    return res.json(ok(data));
  } catch (e: unknown) {
    const status = (e as { status?: number })?.status === 403 ? 403 : 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'Failed to remove member'));
  }
});

notificationsRouter.get('/partners-targeting', requireAuth, async (req: Request, res: Response) => {
  try {
    const role = req.query.role ? String(req.query.role) : undefined;
    const data = await notificationsService.listPartnersForTargeting(broadcastActor(req), role);
    return res.json(ok(data));
  } catch (e: unknown) {
    const status = (e as { status?: number })?.status === 403 ? 403 : 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'Failed to load partners'));
  }
});

notificationsRouter.get('/users-targeting', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await notificationsService.listUsersForTargeting(broadcastActor(req));
    return res.json(ok(data));
  } catch (e: unknown) {
    const status = (e as { status?: number })?.status === 403 ? 403 : 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'Failed to load users'));
  }
});

notificationsRouter.post('/direct-email', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await notificationsService.sendDirectEmail(broadcastActor(req), req.body || {});
    return res.json(ok(data));
  } catch (e: unknown) {
    const status = (e as { status?: number })?.status === 403 ? 403 : 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'Failed to send direct email'));
  }
});

notificationsRouter.post('/upload-image', requireAuth, upload.single('file'), async (req: Request, res: Response) => {
  try {
    if (!req.file) return res.status(400).json(fail('Image file is required'));
    const url = await uploadService.uploadToCloudinary(req.file, 'notifications/media');
    return res.json(
      ok({
        url,
        fileName: req.file.originalname || null,
        mimeType: req.file.mimetype || null,
      }),
    );
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed to upload image'));
  }
});

notificationsRouter.post('/read-all', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await notificationsService.markAllRead(req.user!.id);
    return res.json(ok(data));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

notificationsRouter.post('/:id/read', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await notificationsService.markRead(req.user!.id, String(req.params.id));
    return res.json(ok(data));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});
