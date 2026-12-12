import { Router, Request, Response } from 'express';
import { requireAuth } from '../../middleware/auth';
import { ok, fail } from '../../utils/response';
import { pushEndpointsService } from './pushEndpoints.service';
import { pushPreferencesService } from './pushPreferences.service';
import { getVapidPublicKey } from './senders/webPush.sender';
import { getNtfyToken, ntfyPublicBase } from './senders/ntfy.sender';
import { pushChannelStatus } from './senders/dispatch';
import { PUSH_MODULES } from './pushKinds';
import { checkRateLimit } from './rateLimit';
import { prisma } from '../../config/prisma';
import { notifyUsers } from './notifyUsers';
import { shouldSuppressOsPush, DEFAULT_QUIET_HOURS } from './quietHours';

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

/**
 * Authenticated ntfy subscribe config for Android / desktop clients.
 * Returns public base URL + bearer token (required — anonymous ntfy is denied).
 */
pushRouter.get('/ntfy-config', requireAuth, async (req: Request, res: Response) => {
  try {
    const baseUrl = ntfyPublicBase();
    const token = getNtfyToken();
    const configured = Boolean(baseUrl && token);
    return res.json(
      ok({
        configured,
        baseUrl: configured ? baseUrl : null,
        // Token is required to subscribe; only returned to authenticated sessions.
        token: configured ? token : null,
        topicPrefix: 'nb-',
      }),
    );
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});

/**
 * Self-test: enqueue an OS push + inbox/socket for the calling user.
 * Uses kind `push_test` (bypasses quiet hours). Does not print secrets.
 */
pushRouter.post('/test', requireAuth, async (req: Request, res: Response) => {
  try {
    const rl = checkRateLimit(`push-test:${req.user!.id}`, 5, 60_000);
    if (!rl.ok) {
      res.setHeader('Retry-After', String(rl.retryAfterSec));
      return res.status(429).json(fail('Too many test pushes. Try again shortly.'));
    }
    const title = String(req.body?.title || 'NB CRM test notification').slice(0, 120);
    const body = String(
      req.body?.body || 'Push pipeline OK — if you see this, delivery works on this device.',
    ).slice(0, 500);
    const channels = pushChannelStatus();
    const endpoints = await pushEndpointsService.listActive(req.user!.id);
    const prefs = await pushPreferencesService.getOrCreate(req.user!.id);
    const quiet = shouldSuppressOsPush('announce', {
      enabled: prefs.quietHoursEnabled,
      start: prefs.quietHoursStart,
      end: prefs.quietHoursEnd,
      timezone: prefs.timezone || DEFAULT_QUIET_HOURS.timezone,
    });

    const result = await notifyUsers({
      userIds: [req.user!.id],
      title,
      body,
      kind: 'push_test',
      path: '/notifications',
      persist: true,
      socket: true,
      push: true,
      skipPermissionFilter: true,
      catalogKey: null,
      id: `push-test:${req.user!.id}:${Date.now()}`,
    });

    return res.json(
      ok({
        recipients: result.recipients,
        channels,
        endpointCount: endpoints.length,
        endpoints: endpoints.map((e) => ({
          id: e.id,
          channel: e.channel,
          platform: e.platform,
        })),
        quietHoursWouldSuppressAnnounce: quiet,
        note:
          endpoints.length === 0
            ? 'No device endpoints registered yet — grant notification permission and stay logged in, then retry.'
            : 'Dispatch enqueued. Web needs an active PushSubscription; Android needs ntfy SSE/socket; desktop uses live socket + local notification.',
      }),
    );
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Test failed'));
  }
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
    const rl = checkRateLimit(`push-reg:${req.user!.id}`, 20, 60_000);
    if (!rl.ok) {
      res.setHeader('Retry-After', String(rl.retryAfterSec));
      return res.status(429).json(fail('Too many endpoint registrations. Try again shortly.'));
    }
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
    const status = (e as { status?: number })?.status ?? 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'Register failed'));
  }
});

pushRouter.delete('/endpoints/:id', requireAuth, async (req: Request, res: Response) => {
  try {
    const data = await pushEndpointsService.revokeEndpoint(req.user!.id, String(req.params.id));
    return res.json(ok(data));
  } catch (e: unknown) {
    const status = (e as { status?: number })?.status ?? 400;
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
    const status = (e as { status?: number })?.status ?? 400;
    return res.status(status).json(fail(e instanceof Error ? e.message : 'Update failed'));
  }
});

/** WorkManager / catch-up: unread since cursor for Android fallback. */
pushRouter.get('/catch-up', requireAuth, async (req: Request, res: Response) => {
  try {
    const sinceRaw = req.query.since ? String(req.query.since) : null;
    const since = sinceRaw ? new Date(sinceRaw) : new Date(Date.now() - 24 * 60 * 60 * 1000);
    if (Number.isNaN(since.getTime())) {
      return res.status(400).json(fail('Invalid since timestamp'));
    }
    const rows = await prisma.userNotification.findMany({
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
    // Never leak CRM phone numbers on catch-up → OS local notifications
    const items = rows.map((r) => {
      if (String(r.kind).toLowerCase().startsWith('crm')) {
        return { ...r, body: 'A new lead requires your attention' };
      }
      if (String(r.kind).toLowerCase().includes('payment')) {
        return { ...r, body: 'A payment installment is due soon' };
      }
      return r;
    });
    return res.json(ok({ items, serverTime: new Date().toISOString() }));
  } catch (e: unknown) {
    return res.status(400).json(fail(e instanceof Error ? e.message : 'Failed'));
  }
});
