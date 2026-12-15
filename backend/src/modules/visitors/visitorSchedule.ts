/** Asia/Kolkata schedule helpers for expected visitor entry codes. */

export const VISITOR_TZ = 'Asia/Kolkata';

/** Fixed IST offset (no DST). */
const KOLKATA_OFFSET_MS = (5 * 60 + 30) * 60 * 1000;

/**
 * Grace after the scheduled instant so late evening arrivals past local midnight
 * can still redeem (in addition to the full scheduled calendar day).
 */
export const SCHEDULE_WINDOW_AFTER_MS = 2 * 60 * 60 * 1000;

/** 1-hour early check-in buffer before the scheduled instant. */
export const SCHEDULE_WINDOW_BEFORE_MS = 60 * 60 * 1000;

export function parseExpectedAt(input?: string | Date | null): Date | null {
  if (input == null) return null;
  const d = input instanceof Date ? input : new Date(input);
  if (Number.isNaN(d.getTime())) return null;
  return d;
}

/** Format a Date in Asia/Kolkata for WhatsApp / UI copy. */
export function formatInKolkata(date: Date): string {
  return new Intl.DateTimeFormat('en-IN', {
    timeZone: VISITOR_TZ,
    weekday: 'short',
    year: 'numeric',
    month: 'short',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hour12: true,
  }).format(date);
}

export function formatKolkataDate(date: Date): string {
  return new Intl.DateTimeFormat('en-IN', {
    timeZone: VISITOR_TZ,
    weekday: 'short',
    year: 'numeric',
    month: 'short',
    day: '2-digit',
  }).format(date);
}

export function formatKolkataTime(date: Date): string {
  return new Intl.DateTimeFormat('en-IN', {
    timeZone: VISITOR_TZ,
    hour: '2-digit',
    minute: '2-digit',
    hour12: true,
  }).format(date);
}

function kolkataYmd(date: Date): { y: number; m: number; d: number } {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: VISITOR_TZ,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(date);
  const get = (type: string) => Number(parts.find((p) => p.type === type)?.value);
  return { y: get('year'), m: get('month'), d: get('day') };
}

/** Midnight Asia/Kolkata on the calendar day of `date`. */
export function startOfKolkataDay(date: Date): Date {
  const { y, m, d } = kolkataYmd(date);
  // Local midnight IST = that civil date 00:00+05:30.
  return new Date(Date.UTC(y, m - 1, d, 0, 0, 0, 0) - KOLKATA_OFFSET_MS);
}

/** Last millisecond of the Asia/Kolkata calendar day of `date`. */
export function endOfKolkataDay(date: Date): Date {
  return new Date(startOfKolkataDay(date).getTime() + 24 * 60 * 60 * 1000 - 1);
}

/**
 * Check-in is allowed starting 1 hour before `expectedAt` (`SCHEDULE_WINDOW_BEFORE_MS`),
 * with no restrictive cutoff after `expectedAt` for the rest of the scheduled Asia/Kolkata day
 * (plus {@link SCHEDULE_WINDOW_AFTER_MS} evening grace past midnight if needed).
 */
export function scheduleWindow(expectedAt: Date): { start: Date; end: Date } {
  const earlyStart = new Date(expectedAt.getTime() - SCHEDULE_WINDOW_BEFORE_MS);
  const dayEnd = endOfKolkataDay(expectedAt);
  const graceEnd = new Date(expectedAt.getTime() + SCHEDULE_WINDOW_AFTER_MS);
  return {
    start: earlyStart,
    end: graceEnd.getTime() > dayEnd.getTime() ? graceEnd : dayEnd,
  };
}

export function isWithinScheduleWindow(expectedAt: Date, now = new Date()): boolean {
  const { start, end } = scheduleWindow(expectedAt);
  return now.getTime() >= start.getTime() && now.getTime() <= end.getTime();
}

/** Visitor-facing explanation when redeem/scan is outside the allowed window. */
export function scheduleWindowRefusalMessage(expectedAt: Date, now = new Date()): string {
  const { start, end } = scheduleWindow(expectedAt);
  const scheduled = formatInKolkata(expectedAt);
  const openFrom = formatInKolkata(start);
  const openUntil = formatInKolkata(end);
  const day = formatKolkataDate(expectedAt);

  if (now.getTime() < start.getTime()) {
    return (
      `Too early to check in. Your visit is scheduled for ${scheduled} Asia/Kolkata. ` +
      `Early check-in opens 1 hour before your slot (from ${openFrom}).`
    );
  }
  if (now.getTime() > end.getTime()) {
    return (
      `This entry code expired after ${openUntil} Asia/Kolkata ` +
      `(visit was scheduled for ${scheduled}). Please ask reception for help.`
    );
  }
  return (
    `Entry code is only valid on ${day} Asia/Kolkata ` +
    `(${openFrom} – ${openUntil}; scheduled ${scheduled}).`
  );
}

export function normalizeIndianMobile(phone?: string | null): string | null {
  const digits = String(phone || '').replace(/\D/g, '');
  if (digits.length < 10) return null;
  const last10 = digits.slice(-10);
  if (!/^[6-9]\d{9}$/.test(last10)) return null;
  return last10;
}
