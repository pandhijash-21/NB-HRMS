import { sseService } from '../events/sse.service';
import { getRedisClient } from '../../config/redis';

const ALERTS_KEY = 'admin:location_alerts';
const ACTIVE_ALERTS_KEY = 'admin:location_alerts_active';
const ALERTS_MAX = 50;

export type LocationUnavailableAlert = {
  id: string;
  employeeId: number;
  fullName: string;
  employeeCode: string | null;
  designation: string | null;
  department: string | null;
  punchIn: string | null;
  punchOut: string | null;
  unavailableSince: string;
  durationSeconds: number;
  reason: string | null;
  confidence: string | null;
  lastKnownLatitude: number | null;
  lastKnownLongitude: number | null;
  lastKnownAt: string | null;
  tripId: string | null;
  notifiedAt: string;
  resolvedAt?: string | null;
  active?: boolean;
};

export async function pushRecentAlert(alert: LocationUnavailableAlert) {
  try {
    const redis = getRedisClient();
    const payload = JSON.stringify({ ...alert, active: true, resolvedAt: null });
    await redis.hSet(ACTIVE_ALERTS_KEY, String(alert.employeeId), payload);
    await redis.expire(ACTIVE_ALERTS_KEY, 60 * 60 * 24);
    await redis.lPush(ALERTS_KEY, payload);
    await redis.lTrim(ALERTS_KEY, 0, ALERTS_MAX - 1);
    await redis.expire(ALERTS_KEY, 60 * 60 * 24);
  } catch (err) {
    console.warn('[tracking-alert] redis push failed', err);
  }
  try {
    const { prisma } = await import('../../config/prisma');
    const admins = await prisma.user.findMany({
      where: {
        isActive: true,
        deletedAt: null,
        role: { name: { in: ['SUPER_ADMIN', 'SYSTEM_ADMIN', 'ADMIN', 'HR'] } },
      },
      select: { id: true },
      take: 25,
    });
    if (admins.length) {
      const { notifyUsers } = await import('../push/notifyUsers');
      void notifyUsers({
        userIds: admins.map((a) => a.id),
        title: 'Location unavailable',
        body: `${alert.fullName}'s location is unavailable (${alert.reason || 'signal lost'})`,
        kind: 'tracking_location_unavailable',
        path: '/tracking',
        id: `loc-unavail:${alert.id}`,
        catalogKey: 'tracking_location_unavailable',
        skipPermissionFilter: true,
      });
    }
  } catch (_) {}
}

export async function getActiveLocationAlerts(): Promise<LocationUnavailableAlert[]> {
  try {
    const redis = getRedisClient();
    const raw = await redis.hVals(ACTIVE_ALERTS_KEY);
    return raw
      .map((item) => {
        try {
          return JSON.parse(item) as LocationUnavailableAlert;
        } catch {
          return null;
        }
      })
      .filter((x): x is LocationUnavailableAlert => x != null && x.active !== false)
      .sort((a, b) => String(b.notifiedAt).localeCompare(String(a.notifiedAt)));
  } catch {
    return [];
  }
}

export async function getRecentLocationAlerts(): Promise<LocationUnavailableAlert[]> {
  return getActiveLocationAlerts();
}

export async function resolveLocationAlert(employeeId: number): Promise<LocationUnavailableAlert | null> {
  try {
    const redis = getRedisClient();
    await redis.del(`alert:loc_off:${employeeId}`);
    const existing = await redis.hGet(ACTIVE_ALERTS_KEY, String(employeeId));
    if (!existing) return null;
    const parsed = JSON.parse(existing) as LocationUnavailableAlert;
    const resolved: LocationUnavailableAlert = {
      ...parsed,
      active: false,
      resolvedAt: new Date().toISOString(),
    };
    await redis.hDel(ACTIVE_ALERTS_KEY, String(employeeId));
    sseService.toAdmins('location_available', resolved);
    return resolved;
  } catch (err) {
    console.warn('[tracking-alert] resolve failed', err);
    return null;
  }
}

/**
 * Record a location-unavailable alert for admins (Redis + live SSE).
 * Email is intentionally not sent — Tracking Hub / in-app alerts are enough.
 */
export async function notifyAdminsLocationUnavailable(alert: LocationUnavailableAlert) {
  await pushRecentAlert(alert);
  sseService.toAdmins('location_unavailable', alert);
}
