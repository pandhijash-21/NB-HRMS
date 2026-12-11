import http2 from 'node:http2';
import jwt from 'jsonwebtoken';
import type { PushEndpointRow, PushSendPayload, PushSender, SendResult } from './types';

let cachedToken: { jwt: string; exp: number } | null = null;

function apnsConfigured(): boolean {
  return Boolean(
    process.env.APNS_KEY_P8?.trim() &&
      process.env.APNS_KEY_ID?.trim() &&
      process.env.APNS_TEAM_ID?.trim() &&
      process.env.APNS_BUNDLE_ID?.trim(),
  );
}

function getApnsJwt(): string | null {
  if (!apnsConfigured()) return null;
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && cachedToken.exp > now + 60) return cachedToken.jwt;

  const keyId = process.env.APNS_KEY_ID!.trim();
  const teamId = process.env.APNS_TEAM_ID!.trim();
  let key = process.env.APNS_KEY_P8!.trim();
  // Allow literal \n in env vars
  key = key.replace(/\\n/g, '\n');
  if (!key.includes('BEGIN PRIVATE KEY')) {
    key = `-----BEGIN PRIVATE KEY-----\n${key}\n-----END PRIVATE KEY-----`;
  }

  const token = jwt.sign({}, key, {
    algorithm: 'ES256',
    keyid: keyId,
    issuer: teamId,
    expiresIn: '50m',
  });
  cachedToken = { jwt: token, exp: now + 50 * 60 };
  return token;
}

function apnsHost(): string {
  const prod = process.env.APNS_PRODUCTION;
  const isProd = prod === 'true' || prod === '1';
  return isProd ? 'api.push.apple.com' : 'api.sandbox.push.apple.com';
}

function postApns(deviceToken: string, body: object): Promise<SendResult> {
  return new Promise((resolve) => {
    const token = getApnsJwt();
    const bundleId = process.env.APNS_BUNDLE_ID?.trim();
    if (!token || !bundleId) {
      resolve({ ok: true, skipped: true });
      return;
    }

    const host = apnsHost();
    const client = http2.connect(`https://${host}`);
    client.on('error', (err) => {
      resolve({ ok: false, error: err.message });
      try {
        client.close();
      } catch (_) {}
    });

    const req = client.request({
      ':method': 'POST',
      ':path': `/3/device/${deviceToken}`,
      authorization: `bearer ${token}`,
      'apns-topic': bundleId,
      'apns-push-type': 'alert',
      'apns-priority': '10',
      'content-type': 'application/json',
    });

    let status = 0;
    let responseBody = '';
    req.on('response', (headers) => {
      status = Number(headers[':status'] || 0);
    });
    req.setEncoding('utf8');
    req.on('data', (chunk) => {
      responseBody += chunk;
    });
    req.on('end', () => {
      try {
        client.close();
      } catch (_) {}
      if (status >= 200 && status < 300) {
        resolve({ ok: true });
        return;
      }
      let reason = responseBody;
      try {
        reason = JSON.parse(responseBody)?.reason || responseBody;
      } catch (_) {}
      const gone = status === 410 || /Unregistered|BadDeviceToken/i.test(String(reason));
      resolve({ ok: false, gone, error: `APNs ${status}: ${reason}` });
    });
    req.on('error', (err) => {
      try {
        client.close();
      } catch (_) {}
      resolve({ ok: false, error: err.message });
    });
    req.end(JSON.stringify(body));
  });
}

export const apnsSender: PushSender = {
  channel: 'apns',

  isConfigured: apnsConfigured,

  async send(endpoint: PushEndpointRow, payload: PushSendPayload): Promise<SendResult> {
    if (!apnsConfigured()) return { ok: true, skipped: true };
    const deviceToken = endpoint.endpoint.replace(/\s+/g, '');
    if (!/^[0-9a-fA-F]+$/.test(deviceToken)) {
      return { ok: false, error: 'invalid APNs device token' };
    }
    return postApns(deviceToken, {
      aps: {
        alert: { title: payload.title, body: payload.body },
        sound: 'default',
        'mutable-content': 1,
      },
      kind: payload.kind,
      path: payload.path,
      id: payload.id,
    });
  },
};
