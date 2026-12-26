import { getTenantRedisScope } from '../../config/prisma';

function scope(): string {
  return getTenantRedisScope();
}

/** Isolated companies without a registered org id must not read anyone else's tracking. */
export function isTrackingScopeReady(): boolean {
  return scope() !== 'unscoped-isolated';
}

export function liveLocationKey(employeeId: number): string {
  return `live_location:${scope()}:${employeeId}`;
}

export function liveLocationScanPattern(): string {
  return `live_location:${scope()}:*`;
}

/** Pre-isolation NB keys: `live_location:<employeeId>`. Never read these for other companies. */
export function isLegacyPlatformLiveLocationKey(key: string): boolean {
  return scope() === 'platform' && /^live_location:\d+$/.test(key);
}

export function heartbeatKey(employeeId: number): string {
  return `heartbeat:${scope()}:${employeeId}`;
}

export function legacyPlatformHeartbeatKey(employeeId: number): string | null {
  return scope() === 'platform' ? `heartbeat:${employeeId}` : null;
}

export function tripGateKey(employeeId: number): string {
  return `trip_gate:${scope()}:${employeeId}`;
}

export function legacyPlatformTripGateKey(employeeId: number): string | null {
  return scope() === 'platform' ? `trip_gate:${employeeId}` : null;
}

export function locationAlertLockKey(employeeId: number): string {
  return `alert:loc_off:${scope()}:${employeeId}`;
}

export function locationAlertsListKey(): string {
  return `admin:location_alerts:${scope()}`;
}

export function locationAlertsActiveKey(): string {
  return `admin:location_alerts_active:${scope()}`;
}

export function parseLiveLocationEmployeeId(key: string): number | null {
  const scoped = key.match(/^live_location:[^:]+:(\d+)$/);
  if (scoped) return Number(scoped[1]);
  if (isLegacyPlatformLiveLocationKey(key)) return Number(key.split(':')[1]);
  return null;
}
