import assert from 'node:assert/strict';

console.log('--- Push endpoint register validation tests ---');

// Pure validation mirror of pushEndpoints.service rules (no DB).
function validateRegister(input: {
  channel: string;
  endpoint: string;
  p256dh?: string | null;
  auth?: string | null;
}) {
  const allowed = new Set(['web_push', 'apns', 'ntfy', 'unifiedpush']);
  const channel = String(input.channel || '').trim().toLowerCase();
  if (!allowed.has(channel)) throw new Error(`Unsupported push channel: ${input.channel}`);
  const endpoint = String(input.endpoint || '').trim();
  if (endpoint.length < 8) throw new Error('endpoint is required');
  if (channel === 'web_push' && (!input.p256dh || !input.auth)) {
    throw new Error('web_push requires p256dh and auth keys');
  }
  return { channel, endpoint };
}

assert.throws(() => validateRegister({ channel: 'fcm', endpoint: '12345678' }), /Unsupported/);
assert.throws(() => validateRegister({ channel: 'web_push', endpoint: 'short' }), /endpoint/);
assert.throws(
  () => validateRegister({ channel: 'web_push', endpoint: 'https://push.example/sub' }),
  /p256dh/,
);
const ok = validateRegister({
  channel: 'web_push',
  endpoint: 'https://push.example/sub',
  p256dh: 'a',
  auth: 'b',
});
assert.equal(ok.channel, 'web_push');

const apns = validateRegister({ channel: 'apns', endpoint: 'deadbeefcafebabe' });
assert.equal(apns.channel, 'apns');

console.log('All push endpoint registry tests passed.');
