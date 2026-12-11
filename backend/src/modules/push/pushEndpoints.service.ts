import { prisma } from '../../config/prisma';
import type { PushChannel } from './senders/types';

const ALLOWED_CHANNELS = new Set<PushChannel>(['web_push', 'apns', 'ntfy', 'unifiedpush']);

export type RegisterEndpointInput = {
  channel: string;
  endpoint: string;
  p256dh?: string | null;
  auth?: string | null;
  platform?: string | null;
  deviceId?: string | null;
  appVersion?: string | null;
};

function normalizeChannel(raw: string): PushChannel {
  const c = String(raw || '').trim().toLowerCase() as PushChannel;
  if (!ALLOWED_CHANNELS.has(c)) {
    throw Object.assign(new Error(`Unsupported push channel: ${raw}`), { status: 400 });
  }
  return c;
}

export const pushEndpointsService = {
  async register(userId: string, input: RegisterEndpointInput) {
    const channel = normalizeChannel(input.channel);
    const endpoint = String(input.endpoint || '').trim();
    if (endpoint.length < 8) {
      throw Object.assign(new Error('endpoint is required'), { status: 400 });
    }
    if (channel === 'web_push' && (!input.p256dh || !input.auth)) {
      throw Object.assign(new Error('web_push requires p256dh and auth keys'), { status: 400 });
    }

    const existing = await prisma.devicePushEndpoint.findFirst({
      where: { userId, channel, endpoint },
    });

    if (existing) {
      return prisma.devicePushEndpoint.update({
        where: { id: existing.id },
        data: {
          p256dh: input.p256dh ?? existing.p256dh,
          auth: input.auth ?? existing.auth,
          platform: input.platform ?? existing.platform,
          deviceId: input.deviceId ?? existing.deviceId,
          appVersion: input.appVersion ?? existing.appVersion,
          lastSeenAt: new Date(),
          revokedAt: null,
        },
      });
    }

    return prisma.devicePushEndpoint.create({
      data: {
        userId,
        channel,
        endpoint,
        p256dh: input.p256dh ?? null,
        auth: input.auth ?? null,
        platform: input.platform ?? null,
        deviceId: input.deviceId ?? null,
        appVersion: input.appVersion ?? null,
      },
    });
  },

  async listActive(userId: string) {
    return prisma.devicePushEndpoint.findMany({
      where: { userId, revokedAt: null },
      orderBy: { lastSeenAt: 'desc' },
    });
  },

  async listActiveForUsers(userIds: string[]) {
    const unique = [...new Set(userIds.filter(Boolean))];
    if (!unique.length) return [];
    return prisma.devicePushEndpoint.findMany({
      where: { userId: { in: unique }, revokedAt: null },
    });
  },

  async revokeEndpoint(userId: string, endpointId: string) {
    const row = await prisma.devicePushEndpoint.findFirst({
      where: { id: endpointId, userId },
    });
    if (!row) throw Object.assign(new Error('Endpoint not found'), { status: 404 });
    if (row.revokedAt) return row;
    return prisma.devicePushEndpoint.update({
      where: { id: row.id },
      data: { revokedAt: new Date() },
    });
  },

  async revokeByEndpoint(userId: string, endpoint: string) {
    await prisma.devicePushEndpoint.updateMany({
      where: { userId, endpoint, revokedAt: null },
      data: { revokedAt: new Date() },
    });
    return { ok: true };
  },

  /** Revoke all active endpoints for a user (logout / session displace). */
  async revokeAllForUser(userId: string) {
    const result = await prisma.devicePushEndpoint.updateMany({
      where: { userId, revokedAt: null },
      data: { revokedAt: new Date() },
    });
    return { revoked: result.count };
  },

  async touch(userId: string, endpointId: string) {
    return prisma.devicePushEndpoint.updateMany({
      where: { id: endpointId, userId, revokedAt: null },
      data: { lastSeenAt: new Date() },
    });
  },
};
