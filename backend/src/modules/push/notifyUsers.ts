import { prisma } from '../../config/prisma';
import { emitPushNotify } from '../collaboration/socket';
import { sseService } from '../events/sse.service';
import { notificationCatalogService } from '../notification-admin/catalog.service';
import { kindToCatalogKey } from '../notification-admin/catalog.types';
import { sanitizeInternalPath } from './pathSanitize';
import { sanitizeCrmPushBody } from './pushKinds';
import { filterRecipientsForKind } from './recipientFilter';
import { getPushDispatchQueue } from '../../jobs/push/push.queues';

export type NotifyUsersInput = {
  userIds: string[];
  title: string;
  body: string;
  kind: string;
  path?: string | null;
  senderId?: string | null;
  persist?: boolean;
  socket?: boolean;
  push?: boolean;
  id?: string;
  pushBody?: string;
  /**
   * When true, do not filter recipients by RBAC module READ
   * (use for explicit event targets: host, assignee, applicant, approver step).
   */
  skipPermissionFilter?: boolean;
  /** Override catalog key for channel toggles. */
  catalogKey?: string | null;
};

/**
 * Unified notify helper: inbox + live socket/SSE + offline OS push enqueue.
 * Honors global catalog channel toggles and optional RBAC recipient filtering.
 */
export async function notifyUsers(input: NotifyUsersInput): Promise<{ recipients: number }> {
  let unique = [...new Set((input.userIds || []).filter(Boolean))];
  if (!unique.length) return { recipients: 0 };

  const catalogKey =
    input.catalogKey !== undefined ? input.catalogKey : kindToCatalogKey(input.kind);

  try {
    unique = await filterRecipientsForKind(unique, input.kind, {
      skipPermissionFilter: input.skipPermissionFilter,
    });
  } catch (err) {
    console.warn('[notifyUsers] recipient filter failed; sending unfiltered', err);
  }
  if (!unique.length) return { recipients: 0 };

  // Merge catalog extra user recipients (roles/users) when catalog key known
  if (catalogKey) {
    try {
      const extras = await notificationCatalogService.resolveExtraUserIds(catalogKey);
      if (extras.length) {
        unique = [...new Set([...unique, ...extras])];
      }
    } catch (_) {}
  }

  const title = String(input.title || '').trim().slice(0, 120) || 'Notification';
  const body = String(input.body || '').trim().slice(0, 4000) || '';
  const kind = String(input.kind || 'announce').trim().slice(0, 64) || 'announce';
  const path = sanitizeInternalPath(input.path, '/notifications');

  const wantPersist = input.persist !== false;
  const wantSocket = input.socket !== false;
  const wantPush = input.push !== false;

  const [inboxOn, pushOn] = await Promise.all([
    wantPersist
      ? notificationCatalogService.isChannelEnabled(catalogKey, 'inbox')
      : Promise.resolve(false),
    wantPush
      ? notificationCatalogService.isChannelEnabled(catalogKey, 'push')
      : Promise.resolve(false),
  ]);

  const persist = wantPersist && inboxOn;
  const socket = wantSocket; // live in-app always follows wantSocket (online UX)
  const push = wantPush && pushOn;

  if (persist) {
    try {
      const createdAt = new Date();
      await prisma.userNotification.createMany({
        data: unique.map((userId) => ({
          userId,
          title,
          body,
          kind,
          path,
          senderId: input.senderId ?? null,
          createdAt,
        })),
      });
    } catch (err) {
      console.warn('[notifyUsers] persist failed:', err);
    }
  }

  const livePayload = {
    kind,
    title,
    body,
    path,
    senderId: input.senderId ?? undefined,
    id: input.id,
  };

  if (socket) {
    try {
      emitPushNotify(unique, livePayload);
    } catch (_) {}
    for (const userId of unique) {
      try {
        sseService.toUser(userId, 'push_notify', livePayload);
      } catch (_) {}
    }
  }

  if (push) {
    const osBody =
      input.pushBody != null ? String(input.pushBody) : sanitizeCrmPushBody(body, kind);
    const jobId = input.id ? `push:${String(input.id).slice(0, 100)}` : undefined;
    try {
      await getPushDispatchQueue().add(
        'dispatch',
        {
          userIds: unique,
          title,
          body: osBody,
          kind,
          path,
          id: input.id,
        },
        {
          jobId,
          removeOnComplete: 1000,
          removeOnFail: 5000,
          attempts: 3,
          backoff: { type: 'exponential', delay: 2000 },
        },
      );
    } catch (err: unknown) {
      // Duplicate jobId is OK (idempotent). If Redis/BullMQ is down, dispatch inline so OS push still works.
      const msg = err instanceof Error ? err.message : String(err);
      if (!/already exists|duplicat/i.test(msg)) {
        console.warn('[notifyUsers] push enqueue failed, falling back to direct dispatch:', msg);
        try {
          const { dispatchPushToUsers } = await import('../../jobs/push/pushDispatch.worker');
          await dispatchPushToUsers({
            userIds: unique,
            title,
            body: osBody,
            kind,
            path,
            id: input.id,
          });
        } catch (directErr) {
          console.warn('[notifyUsers] direct push fallback failed:', directErr);
        }
      }
    }
  }

  return { recipients: unique.length };
}
