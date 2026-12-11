import { Queue } from 'bullmq';
import { getBullmqConnection } from '../../config/bullmq';

export const PUSH_QUEUE_NAMES = {
  DISPATCH: 'push:dispatch',
  SCHEDULED: 'push:scheduled',
} as const;

const connection = getBullmqConnection();

export const pushDispatchQueue = new Queue(PUSH_QUEUE_NAMES.DISPATCH, { connection });
export const pushScheduledQueue = new Queue(PUSH_QUEUE_NAMES.SCHEDULED, { connection });
