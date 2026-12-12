/** Asia/Kolkata schedule helpers for expected visitor entry codes. */

export const VISITOR_TZ = 'Asia/Kolkata';

/** Valid from expectedAt - 30m through expectedAt + 2h (default window). */
export const SCHEDULE_WINDOW_BEFORE_MS = 30 * 60 * 1000;
export const SCHEDULE_WINDOW_AFTER_MS = 2 * 60 * 60 * 1000;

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

export function scheduleWindow(expectedAt: Date): { start: Date; end: Date } {
  return {
    start: new Date(expectedAt.getTime() - SCHEDULE_WINDOW_BEFORE_MS),
    end: new Date(expectedAt.getTime() + SCHEDULE_WINDOW_AFTER_MS),
  };
}

export function isWithinScheduleWindow(expectedAt: Date, now = new Date()): boolean {
  const { start, end } = scheduleWindow(expectedAt);
  return now.getTime() >= start.getTime() && now.getTime() <= end.getTime();
}

export function normalizeIndianMobile(phone?: string | null): string | null {
  const digits = String(phone || '').replace(/\D/g, '');
  if (digits.length < 10) return null;
  const last10 = digits.slice(-10);
  if (!/^[6-9]\d{9}$/.test(last10)) return null;
  return last10;
}
