/** Simple in-memory sliding window rate limiter (per process). */
const buckets = new Map<string, number[]>();

export function checkRateLimit(
  key: string,
  limit: number,
  windowMs: number,
): { ok: true } | { ok: false; retryAfterSec: number } {
  const now = Date.now();
  const cutoff = now - windowMs;
  const prev = (buckets.get(key) || []).filter((t) => t > cutoff);
  if (prev.length >= limit) {
    const retryAfterSec = Math.max(1, Math.ceil((prev[0] + windowMs - now) / 1000));
    buckets.set(key, prev);
    return { ok: false, retryAfterSec };
  }
  prev.push(now);
  buckets.set(key, prev);
  return { ok: true };
}

/** Test helper */
export function _resetRateLimitsForTests() {
  buckets.clear();
}
