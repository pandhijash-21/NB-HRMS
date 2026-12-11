/**
 * Only allow in-app relative paths (no open redirects / external URLs).
 */
export function sanitizeInternalPath(path: string | null | undefined, fallback = '/notifications'): string {
  const raw = String(path ?? '').trim();
  if (!raw) return fallback;
  if (/^https?:\/\//i.test(raw) || raw.startsWith('//') || raw.includes('://')) {
    return fallback;
  }
  if (raw.startsWith('javascript:') || raw.startsWith('data:')) {
    return fallback;
  }
  const withSlash = raw.startsWith('/') ? raw : `/${raw}`;
  // Block path traversal tricks
  if (withSlash.includes('..')) return fallback;
  return withSlash.slice(0, 500);
}
