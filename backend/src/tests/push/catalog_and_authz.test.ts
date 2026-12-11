import assert from 'node:assert/strict';
import { kindToCatalogKey, catalogRequiredModule } from '../../modules/notification-admin/catalog.types';
import { checkRateLimit, _resetRateLimitsForTests } from '../../modules/push/rateLimit';
import { sanitizeCrmPushBody } from '../../modules/push/pushKinds';
import { isWithinQuietHours, DEFAULT_QUIET_HOURS } from '../../modules/push/quietHours';

console.log('--- Catalog / authz / rate-limit / edge tests ---');

assert.equal(kindToCatalogKey('visitor_checkin'), 'visitor_host');
assert.equal(kindToCatalogKey('crm_lead'), 'crm_lead');
assert.equal(kindToCatalogKey('tracking_location_unavailable'), 'tracking_location_unavailable');
assert.equal(catalogRequiredModule('crm_lead'), 'CRM');
assert.equal(catalogRequiredModule('visitor_host'), null);
assert.equal(catalogRequiredModule('announce'), null);

// Quiet hours wrap + disabled
assert.equal(
  isWithinQuietHours({ ...DEFAULT_QUIET_HOURS, start: '09:00', end: '17:00' }, new Date('2026-06-11T05:00:00.000Z')),
  true,
);
assert.equal(
  isWithinQuietHours({ ...DEFAULT_QUIET_HOURS, start: '09:00', end: '17:00' }, new Date('2026-06-11T14:00:00.000Z')),
  false,
);

assert.equal(sanitizeCrmPushBody('secret phone 999', 'crm_lead'), 'A new lead requires your attention');

_resetRateLimitsForTests();
for (let i = 0; i < 20; i++) {
  assert.equal(checkRateLimit('t:user', 20, 60_000).ok, true);
}
const blocked = checkRateLimit('t:user', 20, 60_000);
assert.equal(blocked.ok, false);

console.log('All catalog / authz / rate-limit / edge tests passed.');
