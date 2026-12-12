/** Simple in-memory sliding window rate limiter (per process) with stale bucket eviction. */
interface Bucket {
  timestamps: number[];
  expiresAt: number;
}

const buckets = new Map<string, Bucket>();
let lastSweepAt = 0;

function sweepExpiredBuckets(now: number) {
  if (buckets.size < 250 && now - lastSweepAt < 60_000) return;
  lastSweepAt = now;
  for (const [k, b] of buckets.entries()) {
    if (b.expiresAt <= now || b.timestamps.length === 0) {
      buckets.delete(k);
    }
  }
}

export function checkRateLimit(
  key: string,
  limit: number,
  windowMs: number,
): { ok: true } | { ok: false; retryAfterSec: number } {
  const now = Date.now();
  sweepExpiredBuckets(now);
  const cutoff = now - windowMs;
  const existing = buckets.get(key);
  const prev = existing ? existing.timestamps.filter((t) => t > cutoff) : [];
  if (prev.length >= limit) {
    const retryAfterSec = Math.max(1, Math.ceil((prev[0] + windowMs - now) / 1000));
    buckets.set(key, { timestamps: prev, expiresAt: prev[prev.length - 1] + windowMs });
    return { ok: false, retryAfterSec };
  }
  prev.push(now);
  buckets.set(key, { timestamps: prev, expiresAt: now + windowMs });
  return { ok: true };
}

/** Test helpers */
export function _resetRateLimitsForTests() {
  buckets.clear();
  lastSweepAt = 0;
}

export function _getRateLimitBucketCountForTests() {
  return buckets.size;
}
