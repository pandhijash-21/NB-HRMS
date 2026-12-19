import assert from 'node:assert/strict';
import {
  computeSmsAlertLevel,
  computeSmsSegments,
  normalizeIndianMobile91,
} from '../modules/crm/sms.service';

console.log('--- Running MSG91 SMS normalization & usage/alert tests ---');

assert.equal(normalizeIndianMobile91('9876543210'), '919876543210');
assert.equal(normalizeIndianMobile91('+91 98765-43210'), '919876543210');
assert.equal(normalizeIndianMobile91('09876543210'), '919876543210');
assert.equal(normalizeIndianMobile91('12345'), '');

assert.equal(computeSmsSegments('Hello!'), 1);
assert.equal(computeSmsSegments('a'.repeat(160)), 1);
assert.equal(computeSmsSegments('a'.repeat(161)), 2);

assert.equal(computeSmsAlertLevel(50, 80), 'OK');
assert.equal(computeSmsAlertLevel(80, 80), 'WARNING');
assert.equal(computeSmsAlertLevel(90, 80), 'CRITICAL');
assert.equal(computeSmsAlertLevel(100, 80), 'EXHAUSTED');

console.log('All MSG91 SMS helper & quota alert tests passed.');
