import { prisma } from '../../../config/prisma';
import { webPushSender } from './webPush.sender';
import { apnsSender } from './apns.sender';
import { ntfySender, unifiedPushSender } from './ntfy.sender';
import type { PushEndpointRow, PushSendPayload, PushSender, SendResult } from './types';

const senders: Record<string, PushSender> = {
  web_push: webPushSender,
  apns: apnsSender,
  ntfy: ntfySender,
  unifiedpush: unifiedPushSender,
};

export async function sendToEndpoint(
  endpoint: PushEndpointRow,
  payload: PushSendPayload,
): Promise<SendResult> {
  const sender = senders[endpoint.channel];
  if (!sender) {
    return { ok: false, error: `unknown channel ${endpoint.channel}` };
  }
  if (!sender.isConfigured()) {
    return { ok: true, skipped: true };
  }
  const result = await sender.send(endpoint, payload);
  if (result.gone) {
    try {
      await prisma.devicePushEndpoint.update({
        where: { id: endpoint.id },
        data: { revokedAt: new Date() },
      });
    } catch (err) {
      console.warn('[push] failed to revoke gone endpoint', endpoint.id, err);
    }
  } else if (result.ok && !result.skipped) {
    try {
      await prisma.devicePushEndpoint.update({
        where: { id: endpoint.id },
        data: { lastSeenAt: new Date() },
      });
    } catch (_) {}
  }
  return result;
}

export function pushChannelStatus() {
  return {
    web_push: webPushSender.isConfigured(),
    apns: apnsSender.isConfigured(),
    ntfy: ntfySender.isConfigured(),
    unifiedpush: unifiedPushSender.isConfigured(),
  };
}
