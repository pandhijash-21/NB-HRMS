/** Normalize Redis URLs for Hostinger Docker / local compose (`redis://` or TLS `rediss://`). */
export function redisUrlWithTls(raw: string): string {
  const url = String(raw || '').trim();
  if (!url) return url;
  if (url.startsWith('rediss://') || url.startsWith('redis://')) return url;
  return url;
}

export function redisUsesTls(url: string): boolean {
  return String(url || '').trim().startsWith('rediss://');
}
