import { URGENT_PUSH_KINDS } from './pushKinds';

export type QuietHoursConfig = {
  enabled: boolean;
  /** HH:mm */
  start: string;
  /** HH:mm */
  end: string;
  /** IANA tz, default Asia/Kolkata */
  timezone: string;
};

export const DEFAULT_QUIET_HOURS: QuietHoursConfig = {
  enabled: true,
  start: '22:00',
  end: '07:00',
  timezone: 'Asia/Kolkata',
};

function parseHm(hm: string): number | null {
  const m = /^(\d{1,2}):(\d{2})$/.exec(String(hm || '').trim());
  if (!m) return null;
  const h = Number(m[1]);
  const min = Number(m[2]);
  if (!Number.isFinite(h) || !Number.isFinite(min) || h > 23 || min > 59) return null;
  return h * 60 + min;
}

/** Minutes since local midnight in the given IANA timezone. */
export function localMinutesNow(date: Date, timeZone: string): number {
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: timeZone || 'Asia/Kolkata',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  }).formatToParts(date);
  const hour = Number(parts.find((p) => p.type === 'hour')?.value ?? '0');
  const minute = Number(parts.find((p) => p.type === 'minute')?.value ?? '0');
  // en-GB can emit 24:00 at midnight in some engines — normalize
  const h = hour === 24 ? 0 : hour;
  return h * 60 + minute;
}

/**
 * Quiet hours spanning midnight (e.g. 22:00–07:00) are active when
 * now >= start OR now < end.
 */
export function isWithinQuietHours(
  config: QuietHoursConfig,
  now: Date = new Date(),
): boolean {
  if (!config.enabled) return false;
  const start = parseHm(config.start);
  const end = parseHm(config.end);
  if (start == null || end == null) return false;
  const mins = localMinutesNow(now, config.timezone || 'Asia/Kolkata');
  if (start === end) return true; // treat as always quiet
  if (start < end) {
    return mins >= start && mins < end;
  }
  // wraps midnight
  return mins >= start || mins < end;
}

/** Whether OS push should be suppressed for this kind under quiet hours. */
export function shouldSuppressOsPush(
  kind: string,
  config: QuietHoursConfig,
  now: Date = new Date(),
): boolean {
  if (URGENT_PUSH_KINDS.has(String(kind || '').toLowerCase())) return false;
  return isWithinQuietHours(config, now);
}
