import { Worker, Queue } from 'bullmq';
import { getBullmqConnection } from '../../config/bullmq';
import { prisma } from '../../config/prisma';

export const PUSH_PRUNE_QUEUE = 'push:prune';

let _pruneQueue: Queue | null = null;

function getPushPruneQueue(): Queue {
  if (!_pruneQueue) {
    _pruneQueue = new Queue(PUSH_PRUNE_QUEUE, { connection: getBullmqConnection() });
  }
  return _pruneQueue;
}

/** Remove revoked endpoints older than 30 days. */
export function startPushPruneWorker() {
  return new Worker(
    PUSH_PRUNE_QUEUE,
    async () => {
      const cutoff = new Date(Date.now() - 30 * 24 * 60 * 60 * 1000);
      const deleted = await prisma.devicePushEndpoint.deleteMany({
        where: {
          revokedAt: { not: null, lt: cutoff },
        },
      });
      return { deleted: deleted.count };
    },
    { connection: getBullmqConnection() },
  );
}

export async function ensurePushPruneRepeatable() {
  const q = getPushPruneQueue();
  const existing = await q.getRepeatableJobs();
  for (const r of existing) {
    if (String(r.id || '').startsWith('push-prune:')) {
      try {
        await q.removeRepeatableByKey(r.key);
      } catch (_) {}
    }
  }
  await q.add(
    'prune',
    {},
    {
      jobId: 'push-prune:daily',
      repeat: { pattern: '15 3 * * *', tz: 'Asia/Kolkata' },
      removeOnComplete: 50,
      removeOnFail: 50,
    },
  );
}
