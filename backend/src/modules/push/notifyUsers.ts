import { prisma } from '../../config/prisma';
import { emitPushNotify } from '../collaboration/socket';
import { sseService } from '../events/sse.service';
import { sanitizeInternalPath } from './pathSanitize';
import { sanitizeCrmPushBody } from './pushKinds';
import { pushDispatchQueue } from '../../jobs/push/push.queues';

export type NotifyUsersInput = {
  userIds: string[];
  title: string;
  body: string;
  kind: string;
  path?: string | null;
  senderId?: string | null;
  /** Persist UserNotification inbox rows (default true). */
  persist?: boolean;
  /** Emit Socket.io + SSE push_notify (default true). */
  socket?: boolean;
  /** Enqueue offline OS push via BullMQ (default true). */
  push?: boolean;
  /** Optional stable id for client dedupe / deep link. */
  id?: string;
  /**
   * Override OS push body (e.g. CRM lock-screen redaction).
   * Inbox/socket still use `body` unless omitted.
   */
  pushBody?: string;
};

/**
 * Unified notify helper: inbox + live socket/SSE + offline OS push enqueue.
 */
export async function notifyUsers(input: NotifyUsersInput): Promise<{ recipients: number }> {
  const unique = [...new Set((input.userIds || []).filter(Boolean))];
  if (!unique.length) return { recipients: 0 };

  const title = String(input.title || '').trim().slice(0, 120) || 'Notification';
  const body = String(input.body || '').trim().slice(0, 4000) || '';
  const kind = String(input.kind || 'announce').trim().slice(0, 64) || 'announce';
  const path = sanitizeInternalPath(input.path, '/notifications');
  const persist = input.persist !== false;
  const socket = input.socket !== false;
  const push = input.push !== false;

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
    const osBody = input.pushBody != null
      ? String(input.pushBody)
      : sanitizeCrmPushBody(body, kind);
    try {
      await pushDispatchQueue.add(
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
          removeOnComplete: 1000,
          removeOnFail: 5000,
          attempts: 3,
          backoff: { type: 'exponential', delay: 2000 },
        },
      );
    } catch (err) {
      // Redis down → skip offline push; live path already attempted.
      console.warn('[notifyUsers] push enqueue failed:', err);
    }
  }

  return { recipients: unique.length };
}
