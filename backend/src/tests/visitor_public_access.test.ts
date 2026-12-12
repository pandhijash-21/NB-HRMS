import assert from 'node:assert/strict';
import { isPublicCrmIngressPath } from '../middleware/vpnPublicPaths';

console.log('--- Running visitor public access (VPN exempt) tests ---');

const mustExempt = [
  '/visitor-entry',
  '/visitor-entry/bldg-1',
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
  '/visitor-scanner/c3c1415ccec8b1f3b4f4878eb0ef6c18029b94ccc2ec0cd0',
  '/visitor-pass/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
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

// ── Transport encryption on public visitor endpoints ────────────────────────
// Set minimal env defaults so CI (without .env) can load transportEncryptionMiddleware.
process.env.DATABASE_URL ??= 'postgresql://ci:ci@127.0.0.1:5432/ci';
process.env.REDIS_URL ??= 'redis://127.0.0.1:6379';
process.env.JWT_SECRET ??= 'ci-test-jwt-secret-key-min-32-chars';
process.env.ENCRYPTION_KEY ??= '0'.repeat(64);
process.env.TRANSPORT_SECRET ??= 'nb-crm-double-enc-v2-local';

const { transportEncryptionMiddleware } = require('../middleware/transportEncryption') as typeof import('../middleware/transportEncryption');
const { doubleEncrypt, doubleDecrypt, isEncryptedEnvelope } = require('../utils/transportCrypto') as typeof import('../utils/transportCrypto');

function runTransportMw(opts: {
  path: string;
  headers?: Record<string, string>;
  body?: any;
}) {
  let statusCode = 200;
  let sentBody: unknown;
  let nextCalled = false;

  const req: any = {
    path: opts.path,
    originalUrl: opts.path,
    headers: { 'content-type': 'application/json', ...(opts.headers ?? {}) },
    body: opts.body,
  };
  const res: any = {
    status(code: number) {
      statusCode = code;
      return this;
    },
    json(payload: unknown) {
      sentBody = payload;
      return this;
    },
  };
  transportEncryptionMiddleware(req, res, () => {
    nextCalled = true;
  });
  return {
    req,
    res,
    get statusCode() {
      return statusCode;
    },
    get sentBody() {
      return sentBody;
    },
    nextCalled,
  };
}

// 1. Encrypted Flutter DioClient POST on /api/visitors/public/entry/redeem-code MUST decrypt body & encrypt response.
{
  const enc = doubleEncrypt(JSON.stringify({ code: 'V4JC2Y', buildingId: 'bldg-ho-1' }));
  const r = runTransportMw({
    path: '/api/visitors/public/entry/redeem-code',
    headers: { 'x-nb-enc': '2' },
    body: { v: 2, p: enc },
  });
  assert.equal(r.nextCalled, true, 'public visitor encrypted POST must proceed');
  assert.deepEqual(r.req.body, { code: 'V4JC2Y', buildingId: 'bldg-ho-1' });
  r.res.json({ success: true, data: { action: 'CHECKED_IN' } });
  assert.equal(isEncryptedEnvelope(r.sentBody), true, 'response to encrypted client must be encrypted');
  const clear = JSON.parse(doubleDecrypt((r.sentBody as any).p));
  assert.equal(clear.success, true);
  console.log('  ✓ encrypted Flutter POST /api/visitors/public/entry/redeem-code decrypted & re-encrypted');
}

// 2. Encrypted Flutter DioClient POST on /api/visitors/public/entry/check-in MUST decrypt body.
{
  const enc = doubleEncrypt(JSON.stringify({
    visitorName: 'RUDRA PATEL',
    phoneNumber: '8849723993',
    hostEmployeeId: 42,
    purpose: 'Meeting',
    buildingId: 'bldg-ho-1',
  }));
  const r = runTransportMw({
    path: '/api/visitors/public/entry/check-in',
    headers: { 'x-nb-enc': '2' },
    body: { v: 2, p: enc },
  });
  assert.equal(r.nextCalled, true);
  assert.equal(r.req.body.visitorName, 'RUDRA PATEL');
  assert.equal(r.req.body.buildingId, 'bldg-ho-1');
  console.log('  ✓ encrypted Flutter POST /api/visitors/public/entry/check-in decrypted');
}

// 3. Plain unencrypted JSON POST on /api/visitors/public/* is ALSO allowed without 400.
{
  const r = runTransportMw({
    path: '/api/visitors/public/entry/redeem-code',
    body: { code: 'V4JC2Y', buildingId: 'bldg-ho-1' },
  });
  assert.equal(r.nextCalled, true);
  assert.deepEqual(r.req.body, { code: 'V4JC2Y', buildingId: 'bldg-ho-1' });
  r.res.json({ success: true });
  assert.deepEqual(r.sentBody, { success: true });
  console.log('  ✓ plain unencrypted POST /api/visitors/public/entry/redeem-code allowed');
}

// 4. Non-public /api/visitors/* still requires transport encryption.
{
  const r = runTransportMw({
    path: '/api/visitors/check-in',
    body: { visitorName: 'Test' },
  });
  assert.equal(r.nextCalled, false);
  assert.equal(r.statusCode, 400);
  console.log('  ✓ private /api/visitors/check-in still enforces transport encryption');
}

console.log('All visitor public access tests passed.');
