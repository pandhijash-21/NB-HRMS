import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

/**
 * Contract: location-unavailable admin alerts must never send email.
 * In-app Redis + SSE fan-out in tracking.alerts.ts remains allowed.
 */
console.log('--- Running location-unavailable no-email tests ---');

const alertsPath = path.resolve(__dirname, '../modules/tracking/tracking.alerts.ts');
const servicePath = path.resolve(__dirname, '../modules/tracking/tracking.service.ts');
const alertsSrc = fs.readFileSync(alertsPath, 'utf8');
const serviceSrc = fs.readFileSync(servicePath, 'utf8');

assert.match(
  alertsSrc,
  /export async function notifyAdminsLocationUnavailable/,
  'notifyAdminsLocationUnavailable must still exist for in-app alerts',
);
console.log('  ✓ notifyAdminsLocationUnavailable is exported');

assert.match(
  alertsSrc,
  /sseService\.toAdmins\(\s*['"]location_unavailable['"]/,
  'SSE location_unavailable fan-out must remain',
);
console.log('  ✓ SSE location_unavailable fan-out kept');

assert.match(alertsSrc, /pushRecentAlert/, 'Redis alert persistence must remain');
console.log('  ✓ Redis alert push kept');

assert.doesNotMatch(
  alertsSrc,
  /sendMail|nodemailer|createTransport|SMTP_|Location unavailable —|Live location unavailable/,
  'tracking.alerts must not send or build location-unavailable email',
);
console.log('  ✓ no email send / mail template in tracking.alerts');

assert.doesNotMatch(
  serviceSrc,
  /sendMail|nodemailer|Location unavailable —/,
  'tracking.service must not send location-unavailable email itself',
);
console.log('  ✓ tracking.service does not send the email');

assert.match(
  serviceSrc,
  /notifyAdminsLocationUnavailable/,
  'scheduler/service must still raise in-app location alerts',
);
console.log('  ✓ service still triggers in-app notify');

console.log('All location-unavailable no-email tests passed.');
