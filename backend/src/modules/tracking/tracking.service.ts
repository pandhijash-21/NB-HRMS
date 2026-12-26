import { prisma } from '../../config/prisma';
import { getRedisClient, connectRedis } from '../../config/redis';
import {
  heartbeatKey,
  isLegacyPlatformLiveLocationKey,
  legacyPlatformHeartbeatKey,
  legacyPlatformTripGateKey,
  isTrackingScopeReady,
  liveLocationKey,
  liveLocationScanPattern,
  locationAlertLockKey,
  parseLiveLocationEmployeeId,
  tripGateKey,
} from './tracking.redis';
import { TrackingEventType } from '@prisma/client';
import jwt from 'jsonwebtoken';
import { env } from '../../config/env';
import { deriveDayInOut } from '../attendance/dayPunch.rules';
import {
  getRecentLocationAlerts,
  notifyAdminsLocationUnavailable,
  resolveLocationAlert,
} from './tracking.alerts';

export interface LiveLocation {
  employeeId: number;
  latitude: number;
  longitude: number;
  heading: number;
  updatedAt: string;
  fullName?: string;
  designation?: string;
  photoUrl?: string | null;
  isPunchedIn?: boolean;
  isOutsideGeofence?: boolean;
  tripId?: string | null;
  /** ISO time when the employee last started being stationary on the current trip */
  stoppedSince?: string | null;
  /** Last known geofence membership (for leave → start trip edge detection) */
  geofenceInside?: boolean;
  lastInsideGeofenceId?: string | null;
  outsideStreak?: number;
  insideStreak?: number;
}

function getDistanceFromLatLonInKm(lat1: number, lon1: number, lat2: number, lon2: number) {
  var R = 6371;
  var dLat = deg2rad(lat2-lat1);
  var dLon = deg2rad(lon2-lon1); 
  var a = 
    Math.sin(dLat/2) * Math.sin(dLat/2) +
    Math.cos(deg2rad(lat1)) * Math.cos(deg2rad(lat2)) * 
    Math.sin(dLon/2) * Math.sin(dLon/2)
    ; 
  var c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1-a)); 
  return R * c;
}

function deg2rad(deg: number) {
  return deg * (Math.PI/180)
}

type TripRow = {
  id: string;
  employeeId: number;
  startTime: Date;
  endTime: Date | null;
};

const ROUTE_DISPLAY_MAX_POINTS = 150;

function downsamplePoints<T>(points: T[], maxPoints: number): T[] {
  if (points.length <= maxPoints) return points;
  if (maxPoints < 2) return points.slice(0, maxPoints);
  const last = points.length - 1;
  const out: T[] = [];
  for (let i = 0; i < maxPoints; i++) {
    const idx = Math.round((i * last) / (maxPoints - 1));
    out.push(points[idx]!);
  }
  return out;
}

function haversineDistanceKm(
  points: Array<{ latitude: number; longitude: number }>,
): number {
  let total = 0;
  for (let i = 1; i < points.length; i++) {
    total += getDistanceFromLatLonInKm(
      points[i - 1]!.latitude,
      points[i - 1]!.longitude,
      points[i]!.latitude,
      points[i]!.longitude,
    );
  }
  return total;
}

/** Best-effort OSRM snap after the trip is already closed (non-blocking). */
async function enrichTripGeometry(tripId: string) {
  const tripPoints = await prisma.locationHistory.findMany({
    where: { tripId },
    orderBy: { timestamp: 'asc' },
    select: { latitude: true, longitude: true },
  });
  if (tripPoints.length < 2) return;

  let samplePoints = tripPoints;
  if (tripPoints.length > 100) {
    const step = tripPoints.length / 100;
    samplePoints = Array.from({ length: 100 }, (_, i) => tripPoints[Math.floor(i * step)]!);
  }

  try {
    const coordinates = samplePoints.map((p) => `${p.longitude},${p.latitude}`).join(';');
    const osrmUrl = `https://router.project-osrm.org/match/v1/driving/${coordinates}?geometries=geojson&overview=full`;
    const res = await fetch(osrmUrl);
    const osrmData = await res.json();
    if (osrmData.code === 'Ok' && osrmData.matchings?.length > 0) {
      const bestMatch = osrmData.matchings[0];
      await prisma.trip.update({
        where: { id: tripId },
        data: {
          distanceKm: bestMatch.distance / 1000.0,
          routeGeometry: JSON.stringify(bestMatch.geometry),
        },
      });
    }
  } catch (err) {
    console.error('[tracking] OSRM enrich failed', err);
  }
}

/** Close a trip quickly (haversine + stats); OSRM runs in the background. */
async function finalizeTrip(
  trip: TripRow,
  tip: {
    latitude: number;
    longitude: number;
    heading: number;
    endLocationId: string | null;
  },
) {
  // Keep the enter/punch-out tip on the trip so the route is complete.
  try {
    await prisma.locationHistory.create({
      data: {
        employeeId: trip.employeeId,
        latitude: tip.latitude,
        longitude: tip.longitude,
        heading: tip.heading,
        tripId: trip.id,
      },
    });
  } catch (err) {
    console.error('[tracking] tip point save failed', err);
  }

  const tripPoints = await prisma.locationHistory.findMany({
    where: { tripId: trip.id },
    orderBy: { timestamp: 'asc' },
    select: { latitude: true, longitude: true, timestamp: true },
  });

  let activeTime = 0;
  let idleTime = 0;
  let windowStartPoint = tripPoints[0];
  if (windowStartPoint) {
    for (let i = 1; i < tripPoints.length; i++) {
      const p = tripPoints[i]!;
      const timeDiffSec =
        (new Date(p.timestamp).getTime() - new Date(windowStartPoint.timestamp).getTime()) /
        1000;
      const distKm = getDistanceFromLatLonInKm(
        windowStartPoint.latitude,
        windowStartPoint.longitude,
        p.latitude,
        p.longitude,
      );
      if (timeDiffSec >= 180) {
        if (distKm < 0.02) idleTime += timeDiffSec;
        else activeTime += timeDiffSec;
        windowStartPoint = p;
      }
    }
  }

  const totalDistanceKm = haversineDistanceKm(tripPoints);

  let gapCount = 0;
  let totalGapDuration = 0;
  try {
    const events = await prisma.trackingEvent.findMany({ where: { tripId: trip.id } });
    gapCount = events.filter((e) => e.eventType !== 'MANUAL_PAUSE').length;
    for (const ev of events) {
      if (ev.eventType !== 'MANUAL_PAUSE' && ev.endTime) {
        totalGapDuration += (ev.endTime.getTime() - ev.timestamp.getTime()) / 1000;
      }
    }
  } catch (err) {
    console.error('[tracking] gap calc skipped', err);
  }

  const tripDurationSec = (Date.now() - trip.startTime.getTime()) / 1000;
  const trackingUptimePercent =
    tripDurationSec > 0
      ? Math.max(0, 100 * (1 - totalGapDuration / tripDurationSec))
      : 100.0;

  await prisma.trip.update({
    where: { id: trip.id },
    data: {
      endTime: new Date(),
      distanceKm: totalDistanceKm,
      endLocationId: tip.endLocationId,
      activeTime: Math.round(activeTime),
      idleTime: Math.round(idleTime),
      trackingUptimePercent,
      gapCount,
      totalGapDuration: Math.round(totalGapDuration),
    },
  });

  // Do not block live pings / geofence enter on public OSRM.
  void enrichTripGeometry(trip.id);
}

export const trackingService = {
  async updateLocation(params: { employeeId: number; latitude: number; longitude: number; heading: number }) {
    if (!isTrackingScopeReady()) {
      throw new Error('Company tracking is unavailable');
    }
    await connectRedis();
    const redis = getRedisClient();
    const key = liveLocationKey(params.employeeId);
    
    let empInfo: LiveLocation | null = null;
    let existing = await redis.get(key);
    if (!existing && liveLocationKey(params.employeeId).startsWith('live_location:platform:')) {
      existing = await redis.get(`live_location:${params.employeeId}`);
    }
    
    if (existing) {
      try {
        empInfo = JSON.parse(existing);
      } catch (e) {}
    }

    const prevLat = empInfo?.latitude;
    const prevLng = empInfo?.longitude;
    const prevStoppedSince = empInfo?.stoppedSince ?? null;
    
    if (!empInfo?.fullName) {
      const emp = await prisma.employee.findUnique({
        where: { id: params.employeeId },
        select: {
          photoUrl: true,
          generalInfo: { select: { fullName: true, designation: true } },
        },
      });
      if (emp) {
        empInfo = {
          employeeId: params.employeeId,
          latitude: params.latitude,
          longitude: params.longitude,
          heading: params.heading,
          updatedAt: new Date().toISOString(),
          fullName: emp.generalInfo?.fullName,
          designation: emp.generalInfo?.designation || '',
          photoUrl: emp.photoUrl ?? null,
        };
      } else {
        throw new Error('Employee not found');
      }
    } else {
      empInfo.latitude = params.latitude;
      empInfo.longitude = params.longitude;
      empInfo.heading = params.heading;
      empInfo.updatedAt = new Date().toISOString();
      if (empInfo.photoUrl === undefined) {
        try {
          const emp = await prisma.employee.findUnique({
            where: { id: params.employeeId },
            select: { photoUrl: true },
          });
          empInfo.photoUrl = emp?.photoUrl ?? null;
        } catch (_) {}
      }
    }

    // Determine isPunchedIn and isOutsideGeofence
    const istNow = new Date(Date.now() + 330 * 60 * 1000);
    const y = istNow.getUTCFullYear();
    const m = istNow.getUTCMonth();
    const d = istNow.getUTCDate();
    const startOfDay = new Date(Date.UTC(y, m, d, -5, -30, 0, 0)); // IST 00:00:00 -> UTC -5:30
    const endOfDay = new Date(Date.UTC(y, m, d, 18, 29, 59, 999)); // IST 23:59:59 -> UTC 18:29:59

    const punches = await prisma.attendancePunch.findMany({
      where: {
        employeeId: params.employeeId,
        punchAt: { gte: startOfDay, lte: endOfDay }
      },
      orderBy: { punchAt: 'asc' },
      select: { punchAt: true, source: true },
    });

    // On-duty for tracking: prefer mobile punch pairs so a mid-day machine scan
    // does not clear "punched in" and block trip start/recording.
    const mobilePunches = punches.filter((p) => String(p.source) === 'MOBILE_APP');
    let isPunchedIn: boolean;
    if (mobilePunches.length > 0) {
      isPunchedIn = mobilePunches.length % 2 === 1;
    } else {
      const { firstIn, lastOut } = deriveDayInOut(punches);
      isPunchedIn = Boolean(firstIn) && !lastOut;
      if (!isPunchedIn && punches.length > 0) {
        isPunchedIn = punches.length % 2 === 1;
      }
    }
    let isOutsideGeofence = false;
    let currentTripId: string | null = null;

    // Always resolve any open trip (even if punched out) so we can close it.
    // Collapse duplicates from overlapping pings so only one trip stays open.
    const openTrips = await prisma.trip.findMany({
      where: { employeeId: params.employeeId, endTime: null },
      orderBy: { startTime: 'desc' },
    });
    if (openTrips.length > 1) {
      for (const extra of openTrips.slice(1)) {
        try {
          await prisma.trip.update({
            where: { id: extra.id },
            data: { endTime: new Date() },
          });
        } catch (err) {
          console.error('[tracking] failed to close duplicate open trip', extra.id, err);
        }
      }
    }
    const activeTrip = openTrips[0] ?? null;
    currentTripId = activeTrip?.id || null;

    const gateKey = tripGateKey(params.employeeId);
    try {
      let gateRaw = await redis.get(gateKey);
      if (!gateRaw) {
        const legacyGate = legacyPlatformTripGateKey(params.employeeId);
        if (legacyGate) gateRaw = await redis.get(legacyGate);
      }
      if (gateRaw) {
        const gate = JSON.parse(gateRaw) as {
          geofenceInside?: boolean;
          outsideStreak?: number;
          insideStreak?: number;
          lastInsideGeofenceId?: string | null;
        };
        if (empInfo.geofenceInside === undefined && gate.geofenceInside !== undefined) {
          empInfo.geofenceInside = gate.geofenceInside;
        }
        if (empInfo.outsideStreak == null && gate.outsideStreak != null) {
          empInfo.outsideStreak = gate.outsideStreak;
        }
        if (empInfo.insideStreak == null && gate.insideStreak != null) {
          empInfo.insideStreak = gate.insideStreak;
        }
        if (!empInfo.lastInsideGeofenceId && gate.lastInsideGeofenceId) {
          empInfo.lastInsideGeofenceId = gate.lastInsideGeofenceId;
        }
      }
    } catch (err) {
      console.warn('[tracking] trip gate restore skipped', err);
    }

    // Punch-out while a trip is open → end & save the trip (so it shows in Trips / Hub).
    if (!isPunchedIn && activeTrip) {
      try {
        await finalizeTrip(activeTrip, {
          latitude: params.latitude,
          longitude: params.longitude,
          heading: params.heading,
          endLocationId: null,
        });
      } catch (err) {
        console.error('[tracking] failed to finalize trip on punch-out', err);
        try {
          await prisma.trip.update({
            where: { id: activeTrip.id },
            data: { endTime: new Date() },
          });
        } catch (e2) {
          console.error('[tracking] failed hard-end trip', e2);
        }
      }
      currentTripId = null;
    }

    const activeLocs = await prisma.attendanceLocation.findMany({
      where: { isActive: true, deletedAt: null },
    });

    const wasInside = empInfo.geofenceInside === true;
    const lastInsideGeofenceId = empInfo.lastInsideGeofenceId ?? null;
    let outsideStreak = Number(empInfo.outsideStreak || 0);
    let insideStreak = Number(empInfo.insideStreak || 0);

    if (activeLocs.length > 0) {
      let insideAny = false;
      let enteredGeofenceId: string | null = null;
      let nearestExcessKm = Number.POSITIVE_INFINITY;
      for (const loc of activeLocs) {
        const dist = getDistanceFromLatLonInKm(
          params.latitude,
          params.longitude,
          loc.latitude,
          loc.longitude,
        );
        const excess = dist - loc.radiusKm;
        if (excess < nearestExcessKm) nearestExcessKm = excess;
        if (dist <= loc.radiusKm) {
          insideAny = true;
          enteredGeofenceId = loc.id;
          break;
        }
      }
      isOutsideGeofence = !insideAny;

      if (insideAny) {
        insideStreak += 1;
        outsideStreak = 0;
      } else {
        outsideStreak += 1;
        insideStreak = 0;
      }

      // Leave any geofence → start trip.
      // One ping that is clearly past the fence (30m) is enough, so a dropped
      // second ping cannot skip the trip. Barely-outside fixes still need two
      // pings so GPS flicker at the boundary does not open a trip.
      const clearlyOutside = nearestExcessKm >= 0.03 && nearestExcessKm < Number.POSITIVE_INFINITY;
      // Symmetric: clearly inside (≥30m inside radius) ends on first ping.
      const clearlyInside = nearestExcessKm <= -0.03;
      const mayStartTrip = wasInside || isPunchedIn;
      const readyToStart =
        isOutsideGeofence &&
        !currentTripId &&
        mayStartTrip &&
        (clearlyOutside || outsideStreak >= 2);
      if (readyToStart) {
        try {
          const newTrip = await prisma.trip.create({
            data: {
              employeeId: params.employeeId,
              startLocationId: lastInsideGeofenceId,
            },
          });
          currentTripId = newTrip.id;
          console.log(
            `[tracking] trip started ${currentTripId} for employee ${params.employeeId} (left geofence)`,
          );
        } catch (err) {
          console.error('[tracking] trip.create failed', err);
        }
      } else if (
        !isOutsideGeofence &&
        currentTripId &&
        (clearlyInside || insideStreak >= 2)
      ) {
        // Enter any geofence → complete trip
        const tripToEnd =
          activeTrip && activeTrip.id === currentTripId
            ? activeTrip
            : await prisma.trip.findUnique({ where: { id: currentTripId } });
        if (tripToEnd && !tripToEnd.endTime) {
          try {
            await finalizeTrip(tripToEnd, {
              latitude: params.latitude,
              longitude: params.longitude,
              heading: params.heading,
              endLocationId: enteredGeofenceId,
            });
            console.log(
              `[tracking] trip ended ${tripToEnd.id} for employee ${params.employeeId} (entered geofence)`,
            );
          } catch (err) {
            console.error('[tracking] failed to finalize trip on geofence enter', err);
            try {
              await prisma.trip.update({
                where: { id: tripToEnd.id },
                data: { endTime: new Date(), endLocationId: enteredGeofenceId },
              });
            } catch (e2) {
              console.error('[tracking] failed hard-end trip', e2);
            }
          }
        }
        currentTripId = null;
      }

      // Record GPS on the open trip (and while punched-in for trail continuity).
      if (currentTripId || isPunchedIn) {
        try {
          await prisma.locationHistory.create({
            data: {
              employeeId: params.employeeId,
              latitude: params.latitude,
              longitude: params.longitude,
              heading: params.heading,
              tripId: currentTripId,
            },
          });
        } catch (err) {
          console.error('[tracking] locationHistory.create failed', err);
        }
      }

      empInfo.geofenceInside = insideAny;
      if (insideAny && enteredGeofenceId) {
        empInfo.lastInsideGeofenceId = enteredGeofenceId;
      }
      empInfo.outsideStreak = outsideStreak;
      empInfo.insideStreak = insideStreak;
    } else if (isPunchedIn) {
      // No geofences configured — still track trips while punched in (field mode)
      isOutsideGeofence = true;
      if (!currentTripId) {
        try {
          const newTrip = await prisma.trip.create({
            data: { employeeId: params.employeeId },
          });
          currentTripId = newTrip.id;
          console.log(`[tracking] field-mode trip started ${currentTripId}`);
        } catch (err) {
          console.error('[tracking] field-mode trip.create failed', err);
        }
      }
      try {
        await prisma.locationHistory.create({
          data: {
            employeeId: params.employeeId,
            latitude: params.latitude,
            longitude: params.longitude,
            heading: params.heading,
            tripId: currentTripId,
          },
        });
      } catch (err) {
        console.error('[tracking] locationHistory.create failed', err);
      }
      empInfo.geofenceInside = false;
      empInfo.outsideStreak = 0;
      empInfo.insideStreak = 0;
    } else {
      // Logged in but no active geofences and not punched in — keep membership flags warm.
      empInfo.outsideStreak = outsideStreak;
      empInfo.insideStreak = insideStreak;
    }

    empInfo.isPunchedIn = isPunchedIn;
    empInfo.isOutsideGeofence = isOutsideGeofence;
    empInfo.tripId = currentTripId;

    try {
      await redis.setEx(
        tripGateKey(params.employeeId),
        12 * 60 * 60,
        JSON.stringify({
          geofenceInside: empInfo.geofenceInside === true,
          outsideStreak: Number(empInfo.outsideStreak || 0),
          insideStreak: Number(empInfo.insideStreak || 0),
          lastInsideGeofenceId: empInfo.lastInsideGeofenceId ?? null,
        }),
      );
    } catch (err) {
      console.warn('[tracking] trip gate save skipped', err);
    }

    // Stopped timer: while on a trip, if displacement < ~20m keep/start stoppedSince
    if (currentTripId && prevLat != null && prevLng != null) {
      const movedKm = getDistanceFromLatLonInKm(
        prevLat,
        prevLng,
        params.latitude,
        params.longitude,
      );
      if (movedKm < 0.02) {
        empInfo.stoppedSince = prevStoppedSince ?? new Date().toISOString();
      } else {
        empInfo.stoppedSince = null;
      }
    } else if (!currentTripId) {
      empInfo.stoppedSince = null;
    } else {
      // First ping of a trip â€” not stopped yet
      empInfo.stoppedSince = null;
    }
    
    // Store in Redis with TTL of 2 minutes (120 seconds)
    // If they don't ping within 2 minutes, they disappear from the live map
    await redis.setEx(key, 120, JSON.stringify(empInfo));

    if (isPunchedIn) {
      try {
        await resolveLocationAlert(params.employeeId);
      } catch {
        /* ignore */
      }
    }
    
    return { success: true };
  },

  async processHeartbeat(params: { 
    employeeId: number; 
    batteryLevel: number | null; 
    networkStatus: string | null; 
    permissionStatus: string | null; 
    locationServiceEnabled: boolean; 
    lastKnownGapReason: string | null;
  }) {
    await connectRedis();
    const redis = getRedisClient();
    
    const activeTrip = await prisma.trip.findFirst({
      where: { employeeId: params.employeeId, endTime: null },
      orderBy: { startTime: 'desc' }
    });
    
    if (!activeTrip) return;

    if (params.lastKnownGapReason) {
      const lastInferredGap = await prisma.trackingEvent.findFirst({
        where: {
          tripId: activeTrip.id,
          source: 'INFERRED_FROM_HEARTBEAT_GAP',
        },
        orderBy: { timestamp: 'desc' }
      });
      
      if (lastInferredGap && lastInferredGap.confidence === 'LOW') {
        let mappedType: TrackingEventType = 'BACKGROUND_SERVICE_KILLED';
        if (params.lastKnownGapReason === 'NETWORK_UNAVAILABLE') mappedType = 'NETWORK_UNAVAILABLE';
        else if (params.lastKnownGapReason === 'DEVICE_RESTARTED') mappedType = 'DEVICE_RESTARTED';
        else if (params.lastKnownGapReason === 'APP_FORCE_CLOSED') mappedType = 'APP_FORCE_CLOSED';
        else if (params.lastKnownGapReason === 'BATTERY_DIED') mappedType = 'BATTERY_DIED';
        
        await prisma.trackingEvent.update({
          where: { id: lastInferredGap.id },
          data: {
            eventType: mappedType,
            gapReasonId: params.lastKnownGapReason,
            confidence: 'HIGH',
            endTime: new Date()
          }
        });
      }
    }
    
    if (params.permissionStatus && !isLocationPermissionOk(params.permissionStatus)) {
      await prisma.trackingEvent.create({
        data: {
          employeeId: params.employeeId,
          tripId: activeTrip.id,
          eventType: 'LOCATION_PERMISSION_REVOKED',
          batteryLevel: params.batteryLevel,
          networkStatus: params.networkStatus,
          source: 'EXPLICIT_EVENT',
          confidence: 'HIGH'
        }
      });
    } else if (!params.locationServiceEnabled) {
      await prisma.trackingEvent.create({
        data: {
          employeeId: params.employeeId,
          tripId: activeTrip.id,
          eventType: 'LOCATION_SERVICE_DISABLED',
          batteryLevel: params.batteryLevel,
          networkStatus: params.networkStatus,
          source: 'EXPLICIT_EVENT',
          confidence: 'HIGH'
        }
      });
    }
    
    const key = heartbeatKey(params.employeeId);
    await redis.setEx(key, 90, new Date().toISOString());
  },

  async checkMissingHeartbeats() {
    await connectRedis();
    const redis = getRedisClient();
    
    const activeTrips = await prisma.trip.findMany({
      where: { endTime: null }
    });
    
    for (const trip of activeTrips) {
      const key = heartbeatKey(trip.employeeId);
      let exists = await redis.exists(key);
      if (!exists) {
        const legacy = legacyPlatformHeartbeatKey(trip.employeeId);
        if (legacy) exists = await redis.exists(legacy);
      }
      if (!exists) {
        const lastEvent = await prisma.trackingEvent.findFirst({
          where: { tripId: trip.id },
          orderBy: { timestamp: 'desc' }
        });
        
        if (!lastEvent || (lastEvent.source !== 'INFERRED_FROM_HEARTBEAT_GAP' || lastEvent.endTime != null)) {
          await prisma.trackingEvent.create({
            data: {
              employeeId: trip.employeeId,
              tripId: trip.id,
              eventType: 'BACKGROUND_SERVICE_KILLED',
              source: 'INFERRED_FROM_HEARTBEAT_GAP',
              confidence: 'LOW'
            }
          });
        }
      }
    }

    await this.reconcileOrphanOpenTrips();
    await this.checkPunchWindowLocationGaps();
  },

  /**
   * If an open trip has no live Redis session and the last GPS point is inside
   * a geofence, close the trip. Recovers the stuck "signed out but trip active"
   * state that blocks re-login.
   */
  async reconcileOrphanOpenTrips() {
    const openTrips = await prisma.trip.findMany({
      where: { endTime: null },
      include: {
        employee: { select: { userId: true } },
      },
    });
    if (openTrips.length === 0) return;

    await connectRedis();
    const redis = getRedisClient();
    const locations = await prisma.attendanceLocation.findMany({
      where: { isActive: true, deletedAt: null },
    });
    if (locations.length === 0) return;

    for (const trip of openTrips) {
      try {
        const userId = trip.employee?.userId;
        if (userId) {
          const sessionToken = await redis.get(`session:${userId}`);
          if (typeof sessionToken === 'string' && sessionToken.length > 0) {
            // Session still present — only auto-close if JWT is already dead.
            try {
              jwt.verify(sessionToken, env.JWT_SECRET);
              continue; // Live session — wait for updateLocation to end trip.
            } catch {
              await redis.del(`session:${userId}`);
            }
          }
        }

        const lastPoint = await prisma.locationHistory.findFirst({
          where: { employeeId: trip.employeeId },
          orderBy: { timestamp: 'desc' },
        });
        if (!lastPoint) continue;

        let insideLocId: string | null = null;
        for (const loc of locations) {
          const dist = getDistanceFromLatLonInKm(
            lastPoint.latitude,
            lastPoint.longitude,
            loc.latitude,
            loc.longitude,
          );
          if (dist <= loc.radiusKm) {
            insideLocId = loc.id;
            break;
          }
        }
        if (!insideLocId) continue;

        try {
          await finalizeTrip(trip, {
            latitude: lastPoint.latitude,
            longitude: lastPoint.longitude,
            heading: lastPoint.heading ?? 0,
            endLocationId: insideLocId,
          });
          console.log(
            `[tracking] orphan trip ${trip.id} ended (inside geofence, no live session)`,
          );
        } catch (err) {
          console.error('[tracking] orphan trip finalize failed', trip.id, err);
          await prisma.trip.update({
            where: { id: trip.id },
            data: { endTime: new Date(), endLocationId: insideLocId },
          });
        }
      } catch (err) {
        console.error('[tracking] orphan trip reconcile skipped', trip.id, err);
      }
    }
  },

  async getAllLiveLocations(): Promise<LiveLocation[]> {
    if (!isTrackingScopeReady()) return [];
    await connectRedis();
    const redis = getRedisClient();
    const keys = await redis.keys(liveLocationScanPattern());
    if (liveLocationScanPattern().startsWith('live_location:platform:')) {
      const legacy = await redis.keys('live_location:*');
      for (const k of legacy) {
        if (isLegacyPlatformLiveLocationKey(k) && !keys.includes(k)) keys.push(k);
      }
    }

    if (keys.length === 0) return [];

    const data = await redis.mGet(keys);
    const locations: LiveLocation[] = [];
    
    for (const item of data) {
      if (item) {
        try {
          locations.push(JSON.parse(item));
        } catch (e) {}
      }
    }

    if (locations.length === 0) return locations;

    const ids = [...new Set(locations.map((l) => l.employeeId).filter((id) => Number.isFinite(id)))];
    const existing = await prisma.employee.findMany({
      where: { id: { in: ids } },
      select: { id: true },
    });
    const allowed = new Set(existing.map((e) => e.id));
    return locations.filter((l) => allowed.has(l.employeeId));
  },

  async getAllTrips(employeeId?: number) {
    return prisma.trip.findMany({
      where: employeeId ? { employeeId } : undefined,
      // Omit routeGeometry — large Text blob unused by list UIs and freezes the Trips screen.
      select: {
        id: true,
        employeeId: true,
        startLocationId: true,
        endLocationId: true,
        startTime: true,
        endTime: true,
        distanceKm: true,
        activeTime: true,
        idleTime: true,
        trackingUptimePercent: true,
        gapCount: true,
        totalGapDuration: true,
        employee: {
          select: {
            id: true,
            generalInfo: {
              select: { fullName: true, employeeCode: true, designation: true },
            },
          },
        },
      },
      orderBy: { startTime: 'desc' },
    });
  },

  async getTripRoute(tripId: string, opts?: { maxPoints?: number; preferGeometry?: boolean }) {
    const maxPoints = opts?.maxPoints ?? ROUTE_DISPLAY_MAX_POINTS;
    const preferGeometry = opts?.preferGeometry !== false;

    const trip = await prisma.trip.findUnique({
      where: { id: tripId },
      select: {
        id: true,
        employeeId: true,
        startLocationId: true,
        endLocationId: true,
        startTime: true,
        endTime: true,
        distanceKm: true,
        routeGeometry: true,
        activeTime: true,
        idleTime: true,
        trackingUptimePercent: true,
        gapCount: true,
        totalGapDuration: true,
        employee: {
          select: {
            photoUrl: true,
            generalInfo: { select: { fullName: true } },
          },
        },
      },
    });
    if (!trip) throw new Error('Trip not found');

    const rawRoute = await prisma.locationHistory.findMany({
      where: { tripId },
      orderBy: { timestamp: 'asc' },
      select: { latitude: true, longitude: true, heading: true, timestamp: true },
    });

    type RoutePt = {
      latitude: number;
      longitude: number;
      heading: number | null;
      timestamp: Date | string;
    };

    let route: RoutePt[] = rawRoute;

    // Prefer stored snapped geometry when present (far fewer points, already road-matched).
    if (preferGeometry && trip.routeGeometry) {
      try {
        const geo = JSON.parse(trip.routeGeometry) as {
          type?: string;
          coordinates?: [number, number][];
        };
        if (geo?.type === 'LineString' && Array.isArray(geo.coordinates) && geo.coordinates.length > 1) {
          const n = geo.coordinates.length;
          route = geo.coordinates.map(([lng, lat], i) => {
            const rawIdx =
              rawRoute.length <= 1
                ? 0
                : Math.min(
                    rawRoute.length - 1,
                    Math.round((i * (rawRoute.length - 1)) / Math.max(1, n - 1)),
                  );
            const raw = rawRoute[rawIdx];
            return {
              latitude: lat,
              longitude: lng,
              heading: raw?.heading ?? null,
              timestamp: raw?.timestamp ?? trip.startTime,
            };
          });
        }
      } catch {
        /* keep rawRoute */
      }
    }

    const displayRoute =
      maxPoints > 0 ? downsamplePoints(route, maxPoints) : route;
    const { routeGeometry: _omitGeom, ...tripSafe } = trip;

    return {
      trip: tripSafe,
      route: displayRoute,
      pointCount: rawRoute.length,
    };
  },

  async getHubKPIs(employeeId?: number) {
    const whereClause = employeeId ? { employeeId } : {};
    
    // Aggregate overall KPI stats from Trip records
    const trips = await prisma.trip.findMany({ where: whereClause });
    
    let totalDistanceKm = 0;
    let totalActiveTime = 0;
    let totalIdleTime = 0;
    let totalGaps = 0;
    let totalUptimePercent = 0;
    let uptimeSamples = 0;
    
    for (const t of trips) {
      totalDistanceKm += t.distanceKm;
      totalActiveTime += t.activeTime;
      totalIdleTime += t.idleTime;
      totalGaps += t.gapCount;
      if (t.endTime) {
        totalUptimePercent += t.trackingUptimePercent;
        uptimeSamples++;
      }
    }
    
    const averageUptimePercent = uptimeSamples > 0 ? (totalUptimePercent / uptimeSamples) : 100.0;
    
    return {
      totalDistanceKm,
      totalActiveTime,
      totalIdleTime,
      totalGaps,
      averageUptimePercent,
      tripCount: trips.length
    };
  },

  async getTripEvents(tripId: string) {
    const events = await prisma.trackingEvent.findMany({
      where: { tripId },
      orderBy: { timestamp: 'asc' }
    });
    return events;
  },

  /**
   * Employee-wise location availability between punch-in and punch-out for a day.
   * Uses location_history silence (>120s) + tracking_events for reasons.
   */
  async getHubDayAvailability(params: { date: string; employeeId?: number }) {
    const ymd = String(params.date || '').trim();
    if (!/^\d{4}-\d{2}-\d{2}$/.test(ymd)) {
      throw new Error('Invalid date. Expected YYYY-MM-DD');
    }

    const fromUtc = new Date(`${ymd}T00:00:00+05:30`);
    const toExclusive = new Date(fromUtc.getTime() + 24 * 60 * 60 * 1000);
    const now = new Date();

    const punchWhere: {
      punchAt: { gte: Date; lt: Date };
      employeeId?: number;
    } = { punchAt: { gte: fromUtc, lt: toExclusive } };
    if (params.employeeId) punchWhere.employeeId = params.employeeId;

    const punches = await prisma.attendancePunch.findMany({
      where: punchWhere,
      orderBy: [{ employeeId: 'asc' }, { punchAt: 'asc' }],
      select: { employeeId: true, punchAt: true, source: true },
    });

    const byEmployee = new Map<number, Array<{ punchAt: Date; source: string }>>();
    for (const p of punches) {
      const arr = byEmployee.get(p.employeeId) ?? [];
      arr.push({ punchAt: p.punchAt, source: String(p.source) });
      byEmployee.set(p.employeeId, arr);
    }

    const employeeIds = [...byEmployee.keys()];
    if (employeeIds.length === 0) {
      return { date: ymd, employees: [] };
    }

    const liveById = new Map<number, { latitude: number; longitude: number }>();
    if (ymd === todayIstYmd()) {
      try {
        const live = await this.getAllLiveLocations();
        for (const loc of live) {
          if (Number.isFinite(loc.employeeId)) {
            liveById.set(loc.employeeId, {
              latitude: loc.latitude,
              longitude: loc.longitude,
            });
          }
        }
      } catch {
        /* live overlay is optional */
      }
    }

    const employees = await prisma.employee.findMany({
      where: { id: { in: employeeIds } },
      include: {
        generalInfo: {
          select: { fullName: true, employeeCode: true, designation: true, department: true },
        },
      },
    });
    const empMap = new Map(employees.map((e) => [e.id, e]));

    const locationPoints = await prisma.locationHistory.findMany({
      where: {
        employeeId: { in: employeeIds },
        timestamp: { gte: fromUtc, lt: toExclusive },
      },
      orderBy: { timestamp: 'asc' },
      select: { employeeId: true, timestamp: true, latitude: true, longitude: true },
    });

    const events = await prisma.trackingEvent.findMany({
      where: {
        employeeId: { in: employeeIds },
        timestamp: { gte: fromUtc, lt: toExclusive },
        eventType: { not: 'MANUAL_PAUSE' },
      },
      orderBy: { timestamp: 'asc' },
      select: {
        employeeId: true,
        eventType: true,
        timestamp: true,
        endTime: true,
        confidence: true,
        source: true,
      },
    });

    const pointsByEmp = new Map<number, Array<{ timestamp: Date; latitude: number; longitude: number }>>();
    for (const p of locationPoints) {
      const arr = pointsByEmp.get(p.employeeId) ?? [];
      arr.push({ timestamp: p.timestamp, latitude: p.latitude, longitude: p.longitude });
      pointsByEmp.set(p.employeeId, arr);
    }

    const eventsByEmp = new Map<number, typeof events>();
    for (const ev of events) {
      const arr = eventsByEmp.get(ev.employeeId) ?? [];
      arr.push(ev);
      eventsByEmp.set(ev.employeeId, arr);
    }

    const rows = employeeIds
      .map((id) => {
        const emp = empMap.get(id);
        const dayPunches = byEmployee.get(id) ?? [];
        const { firstIn, lastOut } = deriveTrackingDutyWindow(dayPunches);
        if (!firstIn) return null;

        const punchIn = new Date(firstIn);
        const punchOut = lastOut ? new Date(lastOut) : (now < toExclusive ? now : new Date(toExclusive.getTime() - 1));
        const windowEnd = punchOut.getTime() < punchIn.getTime() ? punchIn : punchOut;
        const pts = (pointsByEmp.get(id) ?? []).filter(
          (t) => t.timestamp.getTime() >= punchIn.getTime() && t.timestamp.getTime() <= windowEnd.getTime(),
        );
        const live = liveById.get(id) ?? null;

        return buildEmployeeAvailability({
          employeeId: id,
          fullName: emp?.generalInfo?.fullName ?? `Employee #${id}`,
          employeeCode: emp?.generalInfo?.employeeCode ?? null,
          designation: emp?.generalInfo?.designation ?? null,
          department: emp?.generalInfo?.department ?? null,
          punchIn,
          punchOut: lastOut ? new Date(lastOut) : null,
          stillOnDuty: !lastOut,
          points: pts,
          events: eventsByEmp.get(id) ?? [],
          windowEnd,
          isLiveNow: live != null,
          liveLatitude: live?.latitude ?? null,
          liveLongitude: live?.longitude ?? null,
        });
      })
      .filter((r): r is NonNullable<typeof r> => r != null)
      .sort((a, b) => a.fullName.localeCompare(b.fullName));

    return { date: ymd, employees: rows };
  },

  async getEmployeeAvailability(params: { employeeId: number; date: string }) {
    const day = await this.getHubDayAvailability({
      date: params.date,
      employeeId: params.employeeId,
    });
    const row = day.employees.find((e) => e.employeeId === params.employeeId);
    if (!row) {
      return {
        date: params.date,
        employeeId: params.employeeId,
        punchIn: null,
        punchOut: null,
        stillOnDuty: false,
        availableSeconds: 0,
        unavailableSeconds: 0,
        dutySeconds: 0,
        availablePercent: 0,
        gapCount: 0,
        segments: [],
        fullName: `Employee #${params.employeeId}`,
        employeeCode: null,
        designation: null,
        department: null,
        currentlyAvailable: false,
        isLive: false,
        alertActive: false,
        pingCount: 0,
        lastKnownLatitude: null,
        lastKnownLongitude: null,
        lastKnownAt: null,
        lastPingAgeSeconds: null,
        currentStatus: 'UNAVAILABLE',
      };
    }
    return { date: params.date, ...row };
  },

  async getRecentAlerts() {
    return getRecentLocationAlerts();
  },

  async getLiveBoard() {
    const locations = await this.getAllLiveLocations();
    const ymd = todayIstYmd();
    const day = await this.getHubDayAvailability({ date: ymd });
    const alerts = await getRecentLocationAlerts();
    const liveIds = new Set(locations.map((l) => l.employeeId));

    const employees = day.employees.map((emp) => {
      const isLive = liveIds.has(emp.employeeId);
      const currentlyAvailable = isLive || emp.currentlyAvailable;
      return {
        ...emp,
        isLive,
        currentlyAvailable,
        alertActive: currentlyAvailable ? false : Boolean(emp.alertActive),
      };
    });

    return { date: ymd, locations, employees, alerts };
  },

  async exportTripRecording(tripId: string, format: 'gpx' | 'csv' | 'json') {
    const { trip, route } = await this.getTripRoute(tripId, {
      maxPoints: 0,
      preferGeometry: false,
    });
    const name = trip.employee?.generalInfo?.fullName ?? `employee-${trip.employeeId}`;
    const safe = name.replace(/[^a-zA-Z0-9._-]+/g, '_').slice(0, 40);
    const start = new Date(trip.startTime).toISOString().slice(0, 10);
    const base = `trip_${safe}_${start}_${tripId.slice(0, 8)}`;

    if (format === 'json') {
      return {
        filename: `${base}.json`,
        contentType: 'application/json; charset=utf-8',
        body: JSON.stringify({ trip, route }, null, 2),
      };
    }

    if (format === 'csv') {
      const lines = ['timestamp,latitude,longitude,heading'];
      for (const p of route) {
        lines.push(
          `${new Date(p.timestamp).toISOString()},${p.latitude},${p.longitude},${p.heading ?? ''}`,
        );
      }
      return {
        filename: `${base}.csv`,
        contentType: 'text/csv; charset=utf-8',
        body: lines.join('\n'),
      };
    }

    const trkpts = route
      .map((p) => {
        const iso = new Date(p.timestamp).toISOString();
        return `      <trkpt lat="${p.latitude}" lon="${p.longitude}"><time>${iso}</time></trkpt>`;
      })
      .join('\n');

    const gpx = `<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="NB-HRMS" xmlns="http://www.topografix.com/GPX/1/1">
  <metadata>
    <name>${xmlEscape(name)} trip ${start}</name>
    <time>${new Date(trip.startTime).toISOString()}</time>
  </metadata>
  <trk>
    <name>${xmlEscape(name)}</name>
    <trkseg>
${trkpts}
    </trkseg>
  </trk>
</gpx>
`;
    return {
      filename: `${base}.gpx`,
      contentType: 'application/gpx+xml; charset=utf-8',
      body: gpx,
    };
  },

  async checkPunchWindowLocationGaps() {
    const ymd = todayIstYmd();
    const day = await this.getHubDayAvailability({ date: ymd });
    let redis: ReturnType<typeof getRedisClient> | null = null;
    try {
      redis = getRedisClient();
    } catch {
      redis = null;
    }

    const liveIds = new Set<number>();
    if (redis && isTrackingScopeReady()) {
      try {
        const keys = await redis.keys(liveLocationScanPattern());
        if (liveLocationScanPattern().startsWith('live_location:platform:')) {
          const legacy = await redis.keys('live_location:*');
          for (const k of legacy) {
            if (isLegacyPlatformLiveLocationKey(k) && !keys.includes(k)) keys.push(k);
          }
        }
        for (const k of keys) {
          const id = parseLiveLocationEmployeeId(k);
          if (id != null && Number.isFinite(id)) liveIds.add(id);
        }
      } catch {
        /* ignore */
      }
    }

    for (const emp of day.employees) {
      const lastSeg = emp.segments[emp.segments.length - 1];
      const isLive = liveIds.has(emp.employeeId);
      const gpsOn = isLive || emp.currentlyAvailable;

      if (!emp.stillOnDuty || gpsOn || !lastSeg || lastSeg.status !== 'UNAVAILABLE') {
        await resolveLocationAlert(emp.employeeId);
        continue;
      }

      if (lastSeg.durationSeconds < ALERT_AFTER_SEC) {
        continue;
      }

      const lockKey = locationAlertLockKey(emp.employeeId);
      const gapStart = lastSeg.start;
      if (redis) {
        try {
          const existing = await redis.get(lockKey);
          if (existing === gapStart) continue;
          await redis.set(lockKey, gapStart);
        } catch {
          /* still notify once this cycle */
        }
      }

      await notifyAdminsLocationUnavailable({
        id: `${emp.employeeId}-${gapStart}`,
        employeeId: emp.employeeId,
        fullName: emp.fullName,
        employeeCode: emp.employeeCode,
        designation: emp.designation,
        department: emp.department,
        punchIn: emp.punchIn,
        punchOut: emp.punchOut,
        unavailableSince: gapStart,
        durationSeconds: lastSeg.durationSeconds,
        reason: lastSeg.reason,
        confidence: lastSeg.confidence,
        lastKnownLatitude: emp.lastKnownLatitude,
        lastKnownLongitude: emp.lastKnownLongitude,
        lastKnownAt: emp.lastKnownAt,
        tripId: null,
        notifiedAt: new Date().toISOString(),
      });
    }
  },

  async listSettings() {
    const defaults = [
      {
        key: 'trip_retention_days',
        value: '90',
        description:
          'Closed trips older than this many days are deleted automatically. Set 0 to keep forever.',
      },
    ];
    const rows = await prisma.trackingSetting.findMany({ orderBy: { key: 'asc' } });
    const map = new Map(rows.map((r) => [r.key, r]));
    for (const d of defaults) {
      if (!map.has(d.key)) {
        const created = await prisma.trackingSetting.create({
          data: { key: d.key, value: d.value, description: d.description, updatedBy: 'system' },
        });
        map.set(d.key, created);
      }
    }
    return [...map.values()].sort((a, b) => a.key.localeCompare(b.key));
  },

  async getTripRetentionDays(): Promise<number> {
    const row = await prisma.trackingSetting.findUnique({
      where: { key: 'trip_retention_days' },
    });
    const n = Number.parseInt(String(row?.value ?? '90'), 10);
    if (!Number.isFinite(n) || n < 0) return 90;
    return Math.min(n, 3650);
  },

  async updateSetting(key: string, value: string, actorId: string) {
    if (key !== 'trip_retention_days') {
      throw new Error('Unknown tracking setting');
    }
    const n = Number.parseInt(String(value).trim(), 10);
    if (!Number.isFinite(n) || n < 0 || n > 3650) {
      throw new Error('trip_retention_days must be an integer from 0 to 3650 (0 = keep forever)');
    }
    return prisma.trackingSetting.upsert({
      where: { key },
      create: {
        key,
        value: String(n),
        description:
          'Closed trips older than this many days are deleted automatically. Set 0 to keep forever.',
        updatedBy: actorId,
      },
      update: { value: String(n), updatedBy: actorId },
    });
  },

  /** Deletes closed trips (and their points) older than the configured retention window. */
  async purgeExpiredTrips() {
    const days = await this.getTripRetentionDays();
    if (days <= 0) {
      return { skipped: true, days, deletedTrips: 0, deletedPoints: 0 };
    }
    const cutoff = new Date(Date.now() - days * 24 * 60 * 60 * 1000);

    const oldTrips = await prisma.trip.findMany({
      where: {
        endTime: { not: null, lt: cutoff },
      },
      select: { id: true },
    });
    const tripIds = oldTrips.map((t) => t.id);

    let deletedPoints = 0;
    if (tripIds.length > 0) {
      const pts = await prisma.locationHistory.deleteMany({
        where: { tripId: { in: tripIds } },
      });
      deletedPoints += pts.count;
      await prisma.trip.deleteMany({ where: { id: { in: tripIds } } });
    }

    // Orphan GPS points (no trip) older than cutoff
    const orphans = await prisma.locationHistory.deleteMany({
      where: { tripId: null, timestamp: { lt: cutoff } },
    });
    deletedPoints += orphans.count;

    return {
      skipped: false,
      days,
      cutoff: cutoff.toISOString(),
      deletedTrips: tripIds.length,
      deletedPoints,
    };
  },
};

/** Silence longer than Redis live TTL is a real GPS-off slot (native pings ~2–8s). */
const AVAILABILITY_GAP_MS = 120_000;
/** First GPS fix after punch-in is allowed this long before counting as off. */
const GPS_WARMUP_MS = 120_000;
/** Admin alert only after confirmed off this long — no instant false alarms. */
const ALERT_AFTER_SEC = 180;

/**
 * Tracking duty window: mobile punch pairs win so a mid-day machine scan
 * does not close the GPS window while the employee is still on duty.
 */
function deriveTrackingDutyWindow(
  punches: Array<{ punchAt: Date; source: string }>,
): { firstIn: Date | null; lastOut: Date | null } {
  const ordered = [...punches].sort(
    (a, b) => a.punchAt.getTime() - b.punchAt.getTime(),
  );
  const mobile = ordered.filter((p) => String(p.source) === 'MOBILE_APP');
  if (mobile.length > 0) {
    return {
      firstIn: mobile[0]!.punchAt,
      lastOut: mobile.length >= 2 ? mobile[1]!.punchAt : null,
    };
  }
  const derived = deriveDayInOut(ordered);
  return {
    firstIn: derived.firstIn ? new Date(derived.firstIn) : null,
    lastOut: derived.lastOut ? new Date(derived.lastOut) : null,
  };
}

function todayIstYmd() {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Kolkata',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(new Date());
}

function xmlEscape(value: string) {
  return value
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function isLocationPermissionOk(status: string | null) {
  if (!status) return true;
  const s = status.toLowerCase().replace(/[\s-]/g, '_');
  return [
    'granted',
    'always',
    'whileinuse',
    'while_in_use',
    'authorizedalways',
    'authorizedwheninuse',
    'allow',
    'allowed',
  ].includes(s);
}

type PingPoint = { timestamp: Date; latitude: number; longitude: number };

type AvailabilitySegment = {
  start: string;
  end: string;
  status: 'AVAILABLE' | 'UNAVAILABLE';
  durationSeconds: number;
  reason: string | null;
  confidence: string | null;
  lastKnownLatitude: number | null;
  lastKnownLongitude: number | null;
};

function buildEmployeeAvailability(input: {
  employeeId: number;
  fullName: string;
  employeeCode: string | null;
  designation: string | null;
  department: string | null;
  punchIn: Date;
  punchOut: Date | null;
  stillOnDuty: boolean;
  points: PingPoint[];
  events: Array<{
    eventType: string;
    timestamp: Date;
    endTime: Date | null;
    confidence: string;
    source: string;
  }>;
  windowEnd: Date;
  isLiveNow?: boolean;
  liveLatitude?: number | null;
  liveLongitude?: number | null;
}) {
  const segments = buildAvailabilitySegments(
    input.punchIn,
    input.windowEnd,
    input.points,
    input.events,
    Boolean(input.isLiveNow),
  );

  let availableSeconds = 0;
  let unavailableSeconds = 0;
  let gapCount = 0;
  for (const s of segments) {
    if (s.status === 'AVAILABLE') availableSeconds += s.durationSeconds;
    else {
      unavailableSeconds += s.durationSeconds;
      gapCount += 1;
    }
  }
  const dutySeconds = availableSeconds + unavailableSeconds;
  const availablePercent =
    dutySeconds > 0 ? Math.round((availableSeconds / dutySeconds) * 1000) / 10 : 0;

  const lastPing = input.points.length ? input.points[input.points.length - 1]! : null;
  const lastPingAgeSeconds = lastPing
    ? Math.max(0, Math.round((input.windowEnd.getTime() - lastPing.timestamp.getTime()) / 1000))
    : input.isLiveNow
      ? 0
      : null;
  const lastSeg = segments[segments.length - 1];
  const currentlyAvailable =
    Boolean(input.isLiveNow) ||
    (lastPingAgeSeconds != null && lastPingAgeSeconds <= AVAILABILITY_GAP_MS / 1000);
  const alertActive =
    input.stillOnDuty &&
    !currentlyAvailable &&
    lastSeg?.status === 'UNAVAILABLE' &&
    lastSeg.durationSeconds >= ALERT_AFTER_SEC;

  return {
    employeeId: input.employeeId,
    fullName: input.fullName,
    employeeCode: input.employeeCode,
    designation: input.designation,
    department: input.department,
    punchIn: input.punchIn.toISOString(),
    punchOut: input.punchOut ? input.punchOut.toISOString() : null,
    stillOnDuty: input.stillOnDuty,
    availableSeconds,
    unavailableSeconds,
    dutySeconds,
    availablePercent,
    gapCount,
    pingCount: input.points.length,
    lastKnownLatitude: lastPing?.latitude ?? input.liveLatitude ?? null,
    lastKnownLongitude: lastPing?.longitude ?? input.liveLongitude ?? null,
    lastKnownAt: lastPing?.timestamp.toISOString() ?? (input.isLiveNow ? input.windowEnd.toISOString() : null),
    lastPingAgeSeconds,
    currentlyAvailable,
    isLive: Boolean(input.isLiveNow),
    currentStatus: currentlyAvailable ? 'AVAILABLE' : lastSeg?.status ?? 'UNAVAILABLE',
    alertActive,
    segments,
  };
}

function buildAvailabilitySegments(
  punchIn: Date,
  windowEnd: Date,
  points: PingPoint[],
  events: Array<{
    eventType: string;
    timestamp: Date;
    endTime: Date | null;
    confidence: string;
    source: string;
  }>,
  isLiveNow = false,
): AvailabilitySegment[] {
  const startMs = punchIn.getTime();
  const endMs = windowEnd.getTime();
  if (endMs <= startMs) return [];

  const sorted = [...points]
    .filter((p) => p.timestamp.getTime() >= startMs && p.timestamp.getTime() <= endMs)
    .sort((a, b) => a.timestamp.getTime() - b.timestamp.getTime());

  const raw: Array<{ start: number; end: number; status: 'AVAILABLE' | 'UNAVAILABLE' }> = [];

  const pushSeg = (a: number, b: number, status: 'AVAILABLE' | 'UNAVAILABLE') => {
    const s = Math.max(a, startMs);
    const e = Math.min(b, endMs);
    if (e <= s) return;
    const last = raw[raw.length - 1];
    if (last && last.status === status && last.end === s) {
      last.end = e;
      return;
    }
    raw.push({ start: s, end: e, status });
  };

  if (sorted.length === 0) {
    const openMs = endMs - startMs;
    if (isLiveNow || openMs < GPS_WARMUP_MS) {
      pushSeg(startMs, endMs, 'AVAILABLE');
    } else {
      pushSeg(startMs, endMs, 'UNAVAILABLE');
    }
  } else {
    const first = sorted[0]!.timestamp.getTime();
    if (first - startMs > GPS_WARMUP_MS && first - startMs > AVAILABILITY_GAP_MS) {
      pushSeg(startMs, first, 'UNAVAILABLE');
    } else {
      pushSeg(startMs, first, 'AVAILABLE');
    }

    for (let i = 0; i < sorted.length - 1; i++) {
      const cur = sorted[i]!.timestamp.getTime();
      const next = sorted[i + 1]!.timestamp.getTime();
      const gap = next - cur;
      if (gap > AVAILABILITY_GAP_MS) {
        pushSeg(cur, next, 'UNAVAILABLE');
      } else {
        pushSeg(cur, next, 'AVAILABLE');
      }
    }

    const last = sorted[sorted.length - 1]!.timestamp.getTime();
    if (endMs - last > AVAILABILITY_GAP_MS) {
      // Redis still has a live ping — do not mark the open tail as off.
      pushSeg(last, endMs, isLiveNow ? 'AVAILABLE' : 'UNAVAILABLE');
    } else {
      pushSeg(last, endMs, 'AVAILABLE');
    }
  }

  return raw.map((seg) => {
    const durationSeconds = Math.max(0, Math.round((seg.end - seg.start) / 1000));
    let reason: string | null = null;
    let confidence: string | null = null;
    let lastKnownLatitude: number | null = null;
    let lastKnownLongitude: number | null = null;

    const pingBefore = [...sorted].reverse().find((p) => p.timestamp.getTime() <= seg.start);
    if (pingBefore) {
      lastKnownLatitude = pingBefore.latitude;
      lastKnownLongitude = pingBefore.longitude;
    } else if (sorted[0]) {
      lastKnownLatitude = sorted[0].latitude;
      lastKnownLongitude = sorted[0].longitude;
    }

    if (seg.status === 'UNAVAILABLE') {
      const mid = (seg.start + seg.end) / 2;
      const match = events.find((ev) => {
        const evStart = ev.timestamp.getTime();
        const evEnd = (ev.endTime ?? windowEnd).getTime();
        return evStart <= mid && evEnd >= mid;
      }) ?? events.find((ev) => {
        const evStart = ev.timestamp.getTime();
        return evStart >= seg.start && evStart <= seg.end;
      });

      if (match) {
        reason = String(match.eventType);
        confidence = String(match.confidence);
      } else if (sorted.length === 0) {
        reason = 'WAITING_FOR_GPS';
        confidence = 'LOW';
      } else {
        reason = 'NO_LOCATION_PING';
        confidence = 'MEDIUM';
      }
    }

    return {
      start: new Date(seg.start).toISOString(),
      end: new Date(seg.end).toISOString(),
      status: seg.status,
      durationSeconds,
      reason,
      confidence,
      lastKnownLatitude,
      lastKnownLongitude,
    };
  });
}

