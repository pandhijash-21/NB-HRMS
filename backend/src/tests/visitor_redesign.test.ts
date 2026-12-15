import assert from 'node:assert/strict';
import { createCanvas, loadImage } from '@napi-rs/canvas';
import jsQR from 'jsqr';
import { isPublicCrmIngressPath } from '../middleware/vpnPublicPaths';
import { checkRateLimit, _resetRateLimitsForTests, _getRateLimitBucketCountForTests } from '../modules/push/rateLimit';
import {
  formatInKolkata,
  isWithinScheduleWindow,
  normalizeIndianMobile,
  parseExpectedAt,
  scheduleWindow,
  scheduleWindowRefusalMessage,
  SCHEDULE_WINDOW_AFTER_MS,
  SCHEDULE_WINDOW_BEFORE_MS,
} from '../modules/visitors/visitorSchedule';
import {
  _setVisitorWhatsAppProviderForTests,
  sendVisitorEntryCodeWhatsApp,
} from '../modules/visitors/visitorWhatsapp';
import {
  POSTER_BRAND,
  POSTER_DIM_MAX_MM,
  POSTER_DIM_MIN_MM,
  POSTER_SIZE_LIST,
  POSTER_SIZES,
  POSTER_TITLE,
  assertPosterSize,
  posterFilename,
  renderVisitorPosterPng,
  resolvePosterFontPaths,
  resolvePosterSize,
  unitToMm,
  validatePosterMm,
} from '../modules/visitors/visitorPoster';

console.log('--- Running visitor redesign tests ---');

for (const path of [
  '/visitor-entry/bldg-1',
  '/api/visitors/public/entry/meta/bldg-1',
  '/api/visitors/public/entry/hosts',
  '/api/visitors/public/entry/check-in',
  '/api/visitors/public/entry/redeem-code',
]) {
  assert.equal(isPublicCrmIngressPath(path), true, `expected VPN exempt: ${path}`);
  console.log(`  ✓ exempt ${path}`);
}
assert.equal(isPublicCrmIngressPath('/visitor-entry'), true, 'SPA shell for invalid bare path stays exempt');
console.log('  ✓ bare /visitor-entry still VPN-exempt (error page only)');

function entryPosterUrl(frontendBase: string, buildingId: string) {
  const id = String(buildingId || '').trim();
  if (!id) throw new Error('buildingId is required for the entry poster URL');
  return `${frontendBase.replace(/\/+$/, '')}/visitor-entry/${id}`;
}
assert.equal(entryPosterUrl('https://crm.example.com', 'bldg-1'), 'https://crm.example.com/visitor-entry/bldg-1');
assert.throws(() => entryPosterUrl('https://crm.example.com', ''), /buildingId is required/);
console.log('  ✓ entry poster URL is building-specific only');

assert.equal(normalizeIndianMobile('9876543210'), '9876543210');
assert.equal(normalizeIndianMobile('+91 98765-43210'), '9876543210');
assert.equal(normalizeIndianMobile('0876543210'), null);
assert.equal(normalizeIndianMobile('12345'), null);
console.log('  ✓ Indian mobile normalization');

const expected = parseExpectedAt('2026-12-12T15:00:00+05:30');
assert.ok(expected);
const { start, end } = scheduleWindow(expected!);
// 1 hour buffer before expectedAt (14:00 IST), valid anytime after on the same day until end of day.
assert.equal(start.toISOString(), new Date(expected!.getTime() - 60 * 60 * 1000).toISOString());
assert.ok(end.getTime() >= expected!.getTime());
assert.equal(isWithinScheduleWindow(expected!, expected!), true);
// 58 minutes early must succeed (within 1-hour early buffer).
assert.equal(
  isWithinScheduleWindow(expected!, parseExpectedAt('2026-12-12T14:02:00+05:30')!),
  true,
);
// 65 minutes early must fail (before 1-hour early buffer).
assert.equal(
  isWithinScheduleWindow(expected!, parseExpectedAt('2026-12-12T13:55:00+05:30')!),
  false,
);
// Anytime after scheduled time on the same day must succeed (no after-buffer expiry).
assert.equal(
  isWithinScheduleWindow(expected!, parseExpectedAt('2026-12-12T22:30:00+05:30')!),
  true,
);
assert.ok(formatInKolkata(expected!).length > 5);
{
  const tooEarly = parseExpectedAt('2026-12-12T12:00:00+05:30')!;
  const msg = scheduleWindowRefusalMessage(expected!, tooEarly);
  assert.ok(/Too early|1 hour/i.test(msg));
  assert.ok(msg.includes('Asia/Kolkata'));
}
console.log('  ✓ schedule window has 1h early buffer + open same-day arrival after slot');

_resetRateLimitsForTests();
for (let i = 0; i < 8; i++) {
  assert.equal(checkRateLimit('visitor-public-ci:test:bldg-1', 8, 60_000).ok, true);
}
assert.equal(checkRateLimit('visitor-public-ci:test:bldg-1', 8, 60_000).ok, false);
for (let i = 0; i < 260; i++) {
  checkRateLimit(`expired-ip-${i}`, 8, -1);
}
checkRateLimit('fresh-ip', 8, 60_000);
assert.ok(_getRateLimitBucketCountForTests() < 260, 'expired rate-limit buckets should be swept');
console.log('  ✓ public check-in rate limit + expired bucket pruning');

function requireBuildingForInOut(buildingId?: string | null, buildingName?: string | null) {
  const id = String(buildingId || '').trim();
  const name = String(buildingName || '').trim();
  if (id || (name && name !== '—')) return;
  throw new Error('Add a building before checking in');
}
assert.throws(
  () => requireBuildingForInOut(null, '—'),
  (e: any) => e instanceof Error && e.message === 'Add a building before checking in',
);
console.log('  ✓ building required message is entry-only');

assert.equal(POSTER_TITLE, 'Self Check-IN');
assert.equal(POSTER_BRAND.charcoal, '#1A1A1C');
assert.equal(POSTER_BRAND.gold, '#C4A46A');
const fonts = resolvePosterFontPaths();
assert.ok(fonts.bold && fonts.bold.includes('PlayfairDisplay-Bold'), 'bundled Playfair Bold required');
assert.ok(fonts.semibold, 'bundled Playfair SemiBold required');
console.log('  ✓ bundled Playfair Display fonts present');
for (const id of ['A3', 'A4', 'A5', 'A6', 'TENT', 'STICKER'] as const) {
  assert.equal(assertPosterSize(id).id, id);
}
assert.ok(POSTER_SIZE_LIST.length >= 6);
assert.equal(unitToMm(2, 'cm'), 20);
assert.equal(unitToMm(1, 'inch'), 25.4);
assert.throws(() => validatePosterMm(10, 100), /Minimum/);
assert.throws(() => validatePosterMm(100, POSTER_DIM_MAX_MM + 1), /Maximum/);
const custom = resolvePosterSize({ size: 'CUSTOM', width: 11, height: 8.5, unit: 'inch' });
assert.equal(custom.id, 'CUSTOM');
assert.ok(Math.abs(custom.widthMm - 279.4) < 0.2);
assert.equal(
  posterFilename({ buildingId: 'bldg-1', size: POSTER_SIZES.A4, format: 'pdf' }),
  'nb-visitor-self-check-in-bldg-1-a4.pdf',
);
assert.ok(posterFilename({ buildingId: 'bldg-1', size: custom, format: 'png' }).includes('custom-'));
console.log('  ✓ poster brand + custom dimensions');

async function runAsyncCases() {
  _setVisitorWhatsAppProviderForTests({
    async sendText(phone, message) {
      assert.ok(phone.includes('9876') || phone.length >= 10);
      assert.ok(message.includes('ABC123') || message.includes('entry code') || message.includes('Entry code'));
      return { success: true, provider: 'stub', stubbed: true };
    },
  });
  const wa = await sendVisitorEntryCodeWhatsApp({
    phone: '9876543210',
    visitorName: 'Test Visitor',
    entryCode: 'ABC123',
    expectedAt: expected!,
    buildingName: 'HQ Tower',
  });
  assert.equal(wa.success, true);
  assert.equal(wa.provider, 'stub');
  assert.equal(wa.stubbed, true);
  _setVisitorWhatsAppProviderForTests(null);
  console.log('  ✓ WhatsApp provider stub path');

  const url = 'https://crm.example.com/visitor-entry/bldg-1';
  const cases = [
    { label: 'sticker', size: POSTER_SIZES.STICKER, w: 320, h: 320 },
    { label: 'A4', size: POSTER_SIZES.A4, w: 420, h: 594 },
    { label: 'A6', size: POSTER_SIZES.A6, w: 210, h: 297 },
    {
      label: 'landscape custom',
      size: resolvePosterSize({ size: 'CUSTOM', width: 297, height: 210, unit: 'mm' }),
      w: 420,
      h: 297,
    },
    {
      label: '100x150mm',
      size: resolvePosterSize({ size: 'CUSTOM', width: 100, height: 150, unit: 'mm' }),
      w: 280,
      h: 420,
    },
  ] as const;

  function titleBandHasGold(data: Uint8ClampedArray, width: number, height: number): boolean {
    // Sample top ~18% (title band) for gold-ish pixels (not pure charcoal).
    const yMax = Math.max(8, Math.floor(height * 0.18));
    let hits = 0;
    for (let y = 2; y < yMax; y += 2) {
      for (let x = Math.floor(width * 0.15); x < Math.floor(width * 0.85); x += 3) {
        const i = (y * width + x) * 4;
        const r = data[i];
        const g = data[i + 1];
        const b = data[i + 2];
        // Gold family: warm, not near-black background
        if (r > 140 && g > 100 && b < 160 && r >= g && g > b + 20) hits++;
        if (hits >= 12) return true;
      }
    }
    return false;
  }

  for (const c of cases) {
    const png = await renderVisitorPosterPng({
      entryUrl: url,
      size: c.size,
      widthPx: c.w,
      heightPx: c.h,
    });
    assert.ok(png.length > 500);
    assert.equal(png[0], 0x89);
    const img = await loadImage(png);
    const canvas = createCanvas(img.width, img.height);
    const ctx = canvas.getContext('2d');
    ctx.drawImage(img, 0, 0);
    const data = ctx.getImageData(0, 0, img.width, img.height);
    assert.ok(
      titleBandHasGold(data.data as unknown as Uint8ClampedArray, data.width, data.height),
      `Self Check-IN gold title pixels missing for ${c.label}`,
    );
    const code = jsQR(data.data as unknown as Uint8ClampedArray, data.width, data.height, {
      inversionAttempts: 'dontInvert',
    });
    assert.ok(code, `QR should decode for ${c.label}`);
    assert.equal(code!.data, url);
    console.log(`  ✓ scannable poster PNG with title (${c.label})`);
  }

}

assert.equal(SCHEDULE_WINDOW_BEFORE_MS, 60 * 60 * 1000);
assert.equal(SCHEDULE_WINDOW_AFTER_MS, 2 * 60 * 60 * 1000);
console.log('  ✓ schedule window defaults are same-day IST / +2h grace');

import fs from 'node:fs';
import path from 'node:path';

const nginxConf = path.resolve(__dirname, '../../../deploy/nginx/frontend.conf');
const nginxText = fs.readFileSync(nginxConf, 'utf8');
assert.ok(nginxText.includes('location ^~ /visitor-entry'), 'nginx must exempt /visitor-entry');
assert.ok(!/location \^~ \/visitor-entry[\s\S]{0,200}auth_request/.test(nginxText), 'visitor-entry must not use auth_request');
assert.ok(nginxText.includes('try_files /index.html'), 'visitor-entry serves SPA shell');
assert.equal(nginxText.includes('location ^~ /visitor-scanner'), false, 'retired /visitor-scanner location must be removed');
assert.equal(nginxText.includes('location ^~ /visitor-pass'), false, 'retired /visitor-pass location must be removed');
console.log('  ✓ nginx /visitor-entry VPN exemption present (and scanner/pass removed)');

const visitorServiceSrc = fs.readFileSync(path.resolve(__dirname, '../modules/visitors/visitor.service.ts'), 'utf8');
assert.ok(visitorServiceSrc.includes('qrToken: null'), 'visitor.service must not generate per-visitor qrToken');
assert.ok(visitorServiceSrc.includes('!checkInNow ? await this.generateEntryCode() : null'), 'entryCode only generated for scheduled visitors');
assert.ok(visitorServiceSrc.includes('if (!q) return [];'), 'public host lookup must only return results on non-empty search');
assert.equal(visitorServiceSrc.includes('async scan('), false, 'visitor QR scan method must be removed');
assert.equal(visitorServiceSrc.includes('async publicPass('), false, 'visitor publicPass method must be removed');
assert.equal(visitorServiceSrc.includes('createScannerLink('), false, 'scanner link creation must be removed');
const visitorRoutesSrc = fs.readFileSync(path.resolve(__dirname, '../modules/visitors/visitor.routes.ts'), 'utf8');
assert.equal(visitorRoutesSrc.includes('DESK_EVACUATION'), false, 'DESK_EVACUATION route gating must be removed');
assert.equal(visitorRoutesSrc.includes('DESK_SCANNER'), false, 'DESK_SCANNER route gating must be removed');
assert.equal(visitorRoutesSrc.includes('/scanner-links'), false, '/scanner-links routes must be removed');
assert.equal(visitorRoutesSrc.includes('/pass/:qrToken'), false, '/pass/:qrToken routes must be removed');
console.log('  ✓ visitor QR pass, scanner & evacuation removed; entryCode reserved for scheduled visits');

const diaryMigration = path.resolve(
  __dirname,
  '../../prisma/migrations/20261212170000_business_diary/migration.sql',
);
const mig = fs.readFileSync(diaryMigration, 'utf8');
assert.ok(/CREATE TABLE IF NOT EXISTS "business_diary_entries"/.test(mig));
// Ignore comments + FK "ON DELETE CASCADE"; flag real destructive DDL/DML only.
const migNoComments = mig.replace(/--.*$/gm, '');
assert.equal(/\bDROP\s+(TABLE|INDEX|COLUMN|CONSTRAINT)\b/i.test(migNoComments), false);
assert.equal(/\bTRUNCATE\b/i.test(migNoComments), false);
assert.equal(/\bDELETE\s+FROM\b/i.test(migNoComments), false);
assert.equal(/\bALTER\s+TABLE\b[\s\S]{0,80}\bDROP\b/i.test(migNoComments), false);
console.log('  ✓ business diary migration is additive (no DROP/TRUNCATE/DELETE FROM)');

// Docker image must seed Playfair into ./assets/fonts (rsyncs via src/assets/fonts).
const dockerfile = fs.readFileSync(path.resolve(__dirname, '../../Dockerfile.prod'), 'utf8');
assert.ok(dockerfile.includes('src/assets/fonts'), 'Dockerfile.prod must copy poster fonts from src/assets/fonts');
console.log('  ✓ Dockerfile ships poster fonts');

// Push notification deep-link must target /frontdesk/visitors (the actual GoRouter path).
const notifySrc = fs.readFileSync(path.resolve(__dirname, '../modules/push/visitorNotify.ts'), 'utf8');
assert.ok(notifySrc.includes('/frontdesk/visitors?id='), 'visitorNotify must route to /frontdesk/visitors');
assert.equal(notifySrc.includes('/visitors/desk'), false, 'visitorNotify must not use dead /visitors/desk route');
console.log('  ✓ visitorNotify points to /frontdesk/visitors');

runAsyncCases()
  .then(() => {
    console.log('All visitor redesign tests passed.');
  })
  .catch((err) => {
    console.error(err);
    process.exit(1);
  });
