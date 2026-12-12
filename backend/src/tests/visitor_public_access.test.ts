import assert from 'node:assert/strict';
import { isPublicCrmIngressPath } from '../middleware/vpnPublicPaths';

console.log('--- Running visitor public access (VPN exempt) tests ---');

const mustExempt = [
  '/visitor-scanner/c3c1415ccec8b1f3b4f4878eb0ef6c18029b94ccc2ec0cd0',
  '/visitor-pass/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  '/visitor-entry',
  '/visitor-entry/bldg-1',
  '/api/visitors/public/scanner/c3c1415ccec8b1f3b4f4878eb0ef6c18029b94ccc2ec0cd0',
  '/api/visitors/public/scanner/c3c1415ccec8b1f3b4f4878eb0ef6c18029b94ccc2ec0cd0/unlock',
  '/api/visitors/public/scanner/session/scan',
  '/api/visitors/public/pass/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  '/api/visitors/public/entry/meta/bldg-1',
  '/api/visitors/public/entry/hosts',
  '/api/visitors/public/entry/check-in',
  '/api/visitors/public/entry/redeem-code',
];

for (const path of mustExempt) {
  assert.equal(isPublicCrmIngressPath(path), true, `expected VPN exempt: ${path}`);
  console.log(`  ✓ exempt ${path}`);
}

const mustBlockGate = [
  '/api/visitors/scanner-links',
  '/api/visitors/scan',
  '/api/auth/login',
  '/home',
  '/crm/dashboard',
];

for (const path of mustBlockGate) {
  assert.equal(isPublicCrmIngressPath(path), false, `expected NOT VPN exempt: ${path}`);
  console.log(`  ✓ not exempt ${path}`);
}

console.log('All visitor public access tests passed.');
