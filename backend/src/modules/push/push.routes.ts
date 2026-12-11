import { Router, Request, Response } from 'express';
import { requireAuth } from '../../middleware/auth';
import { ok, fail } from '../../utils/response';
import { pushEndpointsService } from './pushEndpoints.service';
import { pushPreferencesService } from './pushPreferences.service';
import { getVapidPublicKey } from './senders/webPush.sender';
import { pushChannelStatus } from './senders/dispatch';
import { PUSH_MODULES } from './pushKinds';

export const pushRouter = Router();

/** Public VAPID key for Web Push subscribe (safe to expose). */
pushRouter.get('/vapid-public-key', (_req: Request, res: Response) => {
  const key = getVapidPublicKey();
  return res.json(
    ok({
      publicKey: key,
      configured: Boolean(key),
      channels: pushChannelStatus(),
    }),
  );
});

pushRouter.get('/endpoints', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await pushEndpointsService.listActive(req.user!.id);
    return res.json(ok(data));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

pushRouter.post('/endpoints', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await pushEndpointsService.register(req.user!.id, {
      channel: String(req.body?.channel ?? ''),
      endpoint: String(req.body?.endpoint ?? ''),
      p256dh: req.body?.p256dh != null ? String(req.body.p256dh) : null,
      auth: req.body?.auth != null ? String(req.body.auth) : null,
      platform: req.body?.platform != null ? String(req.body.platform) : null,
      deviceId: req.body?.deviceId != null ? String(req.body.deviceId) : null,
      appVersion: req.body?.appVersion != null ? String(req.body.appVersion) : null,
    });
    return res.json(ok(data));
  } catch (e: unknown) {
    const status = (e as { status?: number })?.status === 400 ? 400 : 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'Register failed'));
  }
});

pushRouter.delete('/endpoints/:id', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await pushEndpointsService.revokeEndpoint(req.user!.id, String(req.params.id));
    return res.json(ok(data));
  } catch (e: unknown) {
    const status = (e as { status?: number })?.status === 404 ? 404 : 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'Revoke failed'));
  }
});

pushRouter.post('/endpoints/revoke-all', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await pushEndpointsService.revokeAllForUser(req.user!.id);
    return res.json(ok(data));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

pushRouter.get('/preferences', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await pushPreferencesService.getOrCreate(req.user!.id);
    return res.json(ok({ ...data, availableModules: PUSH_MODULES }));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

pushRouter.put('/preferences', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await pushPreferencesService.update(req.user!.id, {
      modules: req.body?.modules,
      quietHoursEnabled: req.body?.quietHoursEnabled,
      quietHoursStart: req.body?.quietHoursStart,
      quietHoursEnd: req.body?.quietHoursEnd,
      timezone: req.body?.timezone,
    });
    return res.json(ok(data));
  } catch (e: unknown) {
    const status = (e as { status?: number })?.status === 400 ? 400 : 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'Update failed'));
  }
});

/** WorkManager / catch-up: unread since cursor for Android fallback. */
pushRouter.get('/catch-up', requireAuth, async (req: Request, res: Response) => {
  try {
    const sinceRaw = req.query.since ? String(req.query.since) : null;
    const since = sinceRaw ? new Date(sinceRaw) : new Date(Date.now() - 24 * 60 * 60 * 1000);
    const rows = await (await import('../../config/prisma')).prisma.userNotification.findMany({
      where: {
        userId: req.user!.id,
        createdAt: { gt: since },
        readAt: null,
      },
      orderBy: { createdAt: 'desc' },
      take: 20,
      select: {
        id: true,
        title: true,
        body: true,
        kind: true,
        path: true,
        createdAt: true,
      },
    });
    return res.json(ok({ items: rows, serverTime: new Date().toISOString() }));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});
