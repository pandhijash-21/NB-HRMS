import assert from 'node:assert/strict';
import {
  isWithinQuietHours,
  shouldSuppressOsPush,
  localMinutesNow,
  DEFAULT_QUIET_HOURS,
} from '../../modules/push/quietHours';
import {
  kindToModule,
  sanitizeCrmPushBody,
  URGENT_PUSH_KINDS,
} from '../../modules/push/pushKinds';
import { sanitizeInternalPath } from '../../modules/push/pathSanitize';

console.log('--- Push quiet hours / prefs / path tests ---');

// Quiet hours 22:00–07:00 wraps midnight
assert.equal(
  isWithinQuietHours({ ...DEFAULT_QUIET_HOURS, enabled: true }, new Date('2026-06-11T17:30:00.000Z')), // 23:00 IST
  true,
  '23:00 IST should be quiet',
);
assert.equal(
  isWithinQuietHours({ ...DEFAULT_QUIET_HOURS, enabled: true }, new Date('2026-06-11T01:00:00.000Z')), // 06:30 IST
  true,
  '06:30 IST should be quiet',
);
assert.equal(
  isWithinQuietHours({ ...DEFAULT_QUIET_HOURS, enabled: true }, new Date('2026-06-11T05:00:00.000Z')), // 10:30 IST
  false,
  '10:30 IST should NOT be quiet',
);
assert.equal(
  isWithinQuietHours({ ...DEFAULT_QUIET_HOURS, enabled: false }, new Date('2026-06-11T17:30:00.000Z')),
  false,
  'disabled quiet hours never suppress',
);

assert.equal(shouldSuppressOsPush('leave', DEFAULT_QUIET_HOURS, new Date('2026-06-11T17:30:00.000Z')), true);
assert.equal(shouldSuppressOsPush('visitor_checkin', DEFAULT_QUIET_HOURS, new Date('2026-06-11T17:30:00.000Z')), false);
assert.equal(shouldSuppressOsPush('push_test', DEFAULT_QUIET_HOURS, new Date('2026-06-11T17:30:00.000Z')), false);
assert.ok(URGENT_PUSH_KINDS.has('visitor_checkin'));
assert.ok(URGENT_PUSH_KINDS.has('push_test'));

assert.equal(kindToModule('crm_lead'), 'crm');
assert.equal(kindToModule('wfh'), 'leave');
assert.equal(sanitizeCrmPushBody('John (9999999999) · Ads', 'crm_lead'), 'A new lead requires your attention');
assert.equal(sanitizeCrmPushBody('Leave approved', 'leave'), 'Leave approved');

assert.equal(sanitizeInternalPath('/leave/approvals'), '/leave/approvals');
assert.equal(sanitizeInternalPath('https://evil.com/x'), '/notifications');
assert.equal(sanitizeInternalPath('../etc/passwd'), '/notifications');
assert.equal(sanitizeInternalPath('leave/history'), '/leave/history');

const mins = localMinutesNow(new Date('2026-06-11T05:00:00.000Z'), 'Asia/Kolkata');
assert.ok(mins >= 10 * 60 && mins < 11 * 60, `expected ~10:30 IST minutes, got ${mins}`);

console.log('All push quiet hours / prefs / path tests passed.');
