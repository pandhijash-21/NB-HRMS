import { prisma } from '../../config/prisma';
import { notifyUsers } from '../../modules/push/notifyUsers';
import { Worker } from 'bullmq';
import { getBullmqConnection } from '../../config/bullmq';
import { PUSH_QUEUE_NAMES, pushScheduledQueue } from './push.queues';

/**
 * Scheduled / reminder jobs (punch, approvals pending, visitor expected).
 * Idempotent via BullMQ jobId = idempotencyKey.
 */
export type ScheduledPushJob = {
  idempotencyKey: string;
  type: 'punch_reminder' | 'approvals_pending' | 'visitor_expected' | 'custom';
  userIds: string[];
  title: string;
  body: string;
  kind: string;
  path?: string;
};

export async function enqueueScheduledPush(
  job: ScheduledPushJob,
  opts?: { delayMs?: number; repeat?: { pattern: string; tz?: string } },
) {
  const jobId = job.idempotencyKey.slice(0, 120);
  if (opts?.repeat) {
    await pushScheduledQueue.add('scheduled', job, {
      jobId,
      repeat: {
        pattern: opts.repeat.pattern,
        tz: opts.repeat.tz || 'Asia/Kolkata',
      },
      removeOnComplete: 500,
      removeOnFail: 2000,
    });
    return;
  }
  await pushScheduledQueue.add('scheduled', job, {
    jobId,
    delay: opts?.delayMs ?? 0,
    removeOnComplete: 500,
    removeOnFail: 2000,
    attempts: 2,
  });
}

export function startPushScheduledWorker() {
  const connection = getBullmqConnection();
  return new Worker(
    PUSH_QUEUE_NAMES.SCHEDULED,
    async (job) => {
      const data = job.data as ScheduledPushJob;
      let userIds = [...new Set((data.userIds || []).filter(Boolean))];
      if (!userIds.length && data.type === 'approvals_pending') {
        userIds = await resolveApprovalsPendingRecipients();
      }
      if (!userIds.length) return { ok: true, skipped: true };
      await notifyUsers({
        userIds,
        title: data.title,
        body: data.body,
        kind: data.kind || data.type,
        path: data.path,
        persist: true,
        socket: true,
        push: true,
        id: data.idempotencyKey,
      });
      return { ok: true, recipients: userIds.length };
    },
    { connection, concurrency: 2 },
  );
}

/** Daily Asia/Kolkata repeatables for catch-up style reminders (opt-in kinds). */
export async function ensurePushRepeatableJobs() {
  // Clear prior repeatables for this queue name pattern then re-add.
  const existing = await pushScheduledQueue.getRepeatableJobs();
  for (const r of existing) {
    if (r.id?.startsWith('push-repeat:') || r.name === 'scheduled') {
      try {
        await pushScheduledQueue.removeRepeatableByKey(r.key);
      } catch (_) {}
    }
  }

  // Approvals pending digest — 10:00 Asia/Kolkata weekdays
  await pushScheduledQueue.add(
    'scheduled',
    {
      idempotencyKey: 'push-repeat:approvals-pending-daily',
      type: 'approvals_pending',
      userIds: [], // resolved in worker wrapper below via dedicated processor
      title: 'Approvals pending',
      body: 'You have leave or purchase items waiting for review',
      kind: 'leave',
      path: '/leave/approvals',
    } satisfies ScheduledPushJob,
    {
      jobId: 'push-repeat:approvals-pending-daily',
      repeat: { pattern: '0 10 * * 1-5', tz: 'Asia/Kolkata' },
    },
  );
}

/**
 * Enrich empty-userIds digest jobs by querying pending approvers.
 * Called from a thin wrapper around the scheduled worker when needed.
 */
export async function resolveApprovalsPendingRecipients(): Promise<string[]> {
  const steps = await prisma.leaveApprovalStep.findMany({
    where: {
      action: null,
      isSuperseded: false,
      approverUserId: { not: null },
      application: { status: 'PENDING' },
    },
    select: { approverUserId: true },
    take: 500,
  });
  return [...new Set(steps.map((s) => s.approverUserId!).filter(Boolean))];
}
