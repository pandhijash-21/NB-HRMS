import assert from 'node:assert/strict';
import { webPushSender } from '../../modules/push/senders/webPush.sender';
import { apnsSender } from '../../modules/push/senders/apns.sender';
import { ntfySender } from '../../modules/push/senders/ntfy.sender';

async function main() {
  console.log('--- Push senders safe no-op tests ---');

  delete process.env.VAPID_PUBLIC_KEY;
  delete process.env.VAPID_PRIVATE_KEY;
  delete process.env.APNS_KEY_P8;
  delete process.env.APNS_KEY_ID;
  delete process.env.APNS_TEAM_ID;
  delete process.env.APNS_BUNDLE_ID;
  delete process.env.NTFY_BASE_URL;
  delete process.env.NTFY_PUBLIC_URL;
  delete process.env.NTFY_TOKEN;

  assert.equal(webPushSender.isConfigured(), false);
  assert.equal(apnsSender.isConfigured(), false);
  assert.equal(ntfySender.isConfigured(), false);

  // Base URL alone is not enough — auth token required.
  process.env.NTFY_BASE_URL = 'http://ntfy';
  assert.equal(ntfySender.isConfigured(), false);
  process.env.NTFY_TOKEN = 'tk_test';
  assert.equal(ntfySender.isConfigured(), true);
  delete process.env.NTFY_BASE_URL;
  delete process.env.NTFY_TOKEN;

  const dummy = {
    id: 'ep1',
    userId: 'u1',
    channel: 'web_push',
    endpoint: 'https://example.com/push',
    p256dh: 'x',
    auth: 'y',
    platform: 'web',
  };

  const payload = { title: 't', body: 'b', kind: 'announce', path: '/notifications' };

  const web = await webPushSender.send(dummy, payload);
  assert.equal(web.skipped, true);
  assert.equal(web.ok, true);

  const apns = await apnsSender.send({ ...dummy, channel: 'apns', endpoint: 'abc123' }, payload);
  assert.equal(apns.skipped, true);

  const ntfy = await ntfySender.send({ ...dummy, channel: 'ntfy', endpoint: 'topic' }, payload);
  assert.equal(ntfy.skipped, true);

  console.log('All push sender no-op tests passed.');
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
