import { Worker } from 'bullmq';
import { getBullmqConnection } from '../../config/bullmq';
import { pushEndpointsService } from '../../modules/push/pushEndpoints.service';
import { pushPreferencesService } from '../../modules/push/pushPreferences.service';
import { sendToEndpoint } from '../../modules/push/senders/dispatch';
import { PUSH_QUEUE_NAMES } from './push.queues';

export type PushDispatchJob = {
  userIds: string[];
  title: string;
  body: string;
  kind: string;
  path?: string;
  id?: string;
};

export function startPushDispatchWorker() {
  const connection = getBullmqConnection();

  return new Worker(
    PUSH_QUEUE_NAMES.DISPATCH,
    async (job) => {
      const data = job.data as PushDispatchJob;
      const userIds = [...new Set((data.userIds || []).filter(Boolean))];
      if (!userIds.length) return { sent: 0, skipped: 0 };

      const allowed = await pushPreferencesService.filterUsersForOsPush(userIds, data.kind);
      if (!allowed.length) return { sent: 0, skipped: userIds.length };

      const endpoints = await pushEndpointsService.listActiveForUsers(allowed);
      let sent = 0;
      let skipped = 0;
      let failed = 0;

      for (const ep of endpoints) {
        const result = await sendToEndpoint(
          {
            id: ep.id,
            userId: ep.userId,
            channel: ep.channel,
            endpoint: ep.endpoint,
            p256dh: ep.p256dh,
            auth: ep.auth,
            platform: ep.platform,
          },
          {
            title: data.title,
            body: data.body,
            kind: data.kind,
            path: data.path,
            id: data.id,
          },
        );
        if (result.skipped) skipped += 1;
        else if (result.ok) sent += 1;
        else failed += 1;
      }

      return { sent, skipped, failed, endpoints: endpoints.length };
    },
    { connection, concurrency: 5 },
  );
}
