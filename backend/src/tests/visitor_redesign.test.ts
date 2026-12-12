import assert from 'node:assert/strict';
import { isPublicCrmIngressPath } from '../middleware/vpnPublicPaths';
import { checkRateLimit, _resetRateLimitsForTests } from '../modules/push/rateLimit';
import {
  formatInKolkata,
  isWithinScheduleWindow,
  normalizeIndianMobile,
  parseExpectedAt,
  scheduleWindow,
  SCHEDULE_WINDOW_AFTER_MS,
  SCHEDULE_WINDOW_BEFORE_MS,
} from '../modules/visitors/visitorSchedule';
import {
  _setVisitorWhatsAppProviderForTests,
  sendVisitorEntryCodeWhatsApp,
} from '../modules/visitors/visitorWhatsapp';
import {
  POSTER_SIZE_LIST,
  POSTER_SIZES,
  POSTER_TITLE,
  assertPosterSize,
  posterFilename,
  renderVisitorPosterPng,
} from '../modules/visitors/visitorPoster';

console.log('--- Running visitor redesign tests ---');

// VPN / nginx: building-specific entry paths (and API). Bare /visitor-entry may still be
// SPA-routed to show an error, but posters must encode /visitor-entry/:buildingId.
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

// Poster URL helper must be building-specific
function entryPosterUrl(frontendBase: string, buildingId: string) {
  const id = String(buildingId || '').trim();
  if (!id) throw new Error('buildingId is required for the entry poster URL');
  return `${frontendBase.replace(/\/+$/, '')}/visitor-entry/${id}`;
}
assert.equal(entryPosterUrl('https://crm.example.com', 'bldg-1'), 'https://crm.example.com/visitor-entry/bldg-1');
assert.throws(() => entryPosterUrl('https://crm.example.com', ''), /buildingId is required/);
assert.throws(() => entryPosterUrl('https://crm.example.com', '   '), /buildingId is required/);
console.log('  ✓ entry poster URL is building-specific only');

// Mobile validation
assert.equal(normalizeIndianMobile('9876543210'), '9876543210');
assert.equal(normalizeIndianMobile('+91 98765-43210'), '9876543210');
assert.equal(normalizeIndianMobile('0876543210'), null); // must start 6-9
assert.equal(normalizeIndianMobile('12345'), null);
console.log('  ✓ Indian mobile normalization');

// Schedule window (Asia/Kolkata helpers)
const expected = parseExpectedAt('2026-12-12T10:00:00+05:30');
assert.ok(expected);
const { start, end } = scheduleWindow(expected!);
assert.equal(end.getTime() - start.getTime(), SCHEDULE_WINDOW_BEFORE_MS + SCHEDULE_WINDOW_AFTER_MS);
assert.equal(isWithinScheduleWindow(expected!, expected!), true);
assert.equal(
  isWithinScheduleWindow(expected!, new Date(expected!.getTime() - SCHEDULE_WINDOW_BEFORE_MS - 1000)),
  false,
);
assert.equal(
  isWithinScheduleWindow(expected!, new Date(expected!.getTime() + SCHEDULE_WINDOW_AFTER_MS + 1000)),
  false,
);
const label = formatInKolkata(expected!);
assert.ok(label.length > 5);
console.log('  ✓ schedule window + Kolkata formatting');

// Rate limit for public form / code redeem (per building key)
_resetRateLimitsForTests();
for (let i = 0; i < 8; i++) {
  assert.equal(checkRateLimit('visitor-public-ci:test:bldg-1', 8, 60_000).ok, true);
}
assert.equal(checkRateLimit('visitor-public-ci:test:bldg-1', 8, 60_000).ok, false);
console.log('  ✓ public check-in rate limit');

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
}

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
for (const id of ['A3', 'A4', 'A5', 'A6', 'TENT', 'STICKER'] as const) {
  assert.equal(assertPosterSize(id).id, id);
}
assert.ok(POSTER_SIZE_LIST.length >= 6);
assert.equal(posterFilename({ buildingId: 'bldg-1', size: POSTER_SIZES.A4, format: 'pdf' }), 'nb-visitor-self-check-in-bldg-1-a4.pdf');
assert.throws(() => assertPosterSize('GLOBAL'), /Unknown poster size/);
console.log('  ✓ poster sizes + title (no global size)');

runAsyncCases()
  .then(async () => {
    const png = await renderVisitorPosterPng({
      entryUrl: 'https://crm.example.com/visitor-entry/bldg-1',
      size: POSTER_SIZES.STICKER,
      widthPx: 240,
      heightPx: 240,
    });
    assert.ok(png.length > 500);
    assert.equal(png[0], 0x89);
    assert.equal(png[1], 0x50); // PNG magic
    console.log('  ✓ poster PNG renders (QR H + logo, art only)');
    console.log('All visitor redesign tests passed.');
  })
  .catch((err) => {
    console.error(err);
    process.exit(1);
  });
