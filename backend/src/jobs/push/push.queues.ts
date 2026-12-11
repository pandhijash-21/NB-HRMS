import { Queue } from 'bullmq';
import { getBullmqConnection } from '../../config/bullmq';

export const PUSH_QUEUE_NAMES = {
  DISPATCH: 'push:dispatch',
  SCHEDULED: 'push:scheduled',
} as const;

let _dispatch: Queue | null = null;
let _scheduled: Queue | null = null;

function connection() {
  return getBullmqConnection();
}

/** Lazy so importing notifyUsers during app boot cannot block / crash before /health listens. */
export function getPushDispatchQueue(): Queue {
  if (!_dispatch) {
    _dispatch = new Queue(PUSH_QUEUE_NAMES.DISPATCH, { connection: connection() });
  }
  return _dispatch;
}

export function getPushScheduledQueue(): Queue {
  if (!_scheduled) {
    _scheduled = new Queue(PUSH_QUEUE_NAMES.SCHEDULED, { connection: connection() });
  }
  return _scheduled;
}

/** @deprecated Prefer getPushDispatchQueue() — kept for existing imports. */
export const pushDispatchQueue = {
  add: (...args: Parameters<Queue['add']>) => getPushDispatchQueue().add(...args),
} as Pick<Queue, 'add'>;

export const pushScheduledQueue = {
  add: (...args: Parameters<Queue['add']>) => getPushScheduledQueue().add(...args),
  getRepeatableJobs: () => getPushScheduledQueue().getRepeatableJobs(),
  removeRepeatableByKey: (key: string) => getPushScheduledQueue().removeRepeatableByKey(key),
} as Pick<Queue, 'add' | 'getRepeatableJobs' | 'removeRepeatableByKey'>;
