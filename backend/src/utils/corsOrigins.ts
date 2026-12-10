import { env } from '../config/env';

const configuredCorsOrigins =
  env.CORS_ALLOWED_ORIGINS?.split(',')
    .map((o) => o.trim())
    .filter(Boolean) ?? ['http://localhost:3000', 'http://localhost:9695'];

/** Allow configured origins, localhost (dev), file:/// (null origin), and prod CRM / site hosts. */
export function isAllowedCorsOrigin(origin: string | undefined): boolean {
  if (!origin || origin === 'null') return true;
  if (configuredCorsOrigins.includes(origin)) return true;
  if (/^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin)) return true;
  if (/^https:\/\/(www\.)?nbdeveloper\.co\.in$/i.test(origin)) return true;
  if (/^https:\/\/(www\.)?nbsince1946\.com$/i.test(origin)) return true;
  if (/^https:\/\/crm\.nbsince1946\.com$/i.test(origin)) return true;
  if (/^https:\/\/hub\.nbsince1946\.com$/i.test(origin)) return true;
  if (/^https:\/\/crm\.nbdeveloper\.co\.in$/i.test(origin)) return true;
  return false;
}

export function allowedCorsOriginList(): string[] {
  const set = new Set(configuredCorsOrigins);
  set.add('https://crm.nbsince1946.com');
  set.add('https://hub.nbsince1946.com');
  set.add('https://nbsince1946.com');
  set.add('https://www.nbsince1946.com');
  set.add('https://crm.nbdeveloper.co.in');
  return [...set];
}
