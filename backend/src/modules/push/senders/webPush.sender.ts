import type { PushEndpointRow, PushSendPayload, PushSender, SendResult } from './types';

type WebPushModule = {
  setVapidDetails: (subject: string, publicKey: string, privateKey: string) => void;
  sendNotification: (
    subscription: { endpoint: string; keys: { p256dh: string; auth: string } },
    payload: string,
    options?: { TTL?: number; urgency?: string },
  ) => Promise<unknown>;
};

let webPush: WebPushModule | null = null;
let vapidReady = false;

function loadWebPush(): WebPushModule | null {
  if (webPush) return webPush;
  try {
    // Optional dependency — safe no-op when package or keys missing.
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    webPush = require('web-push') as WebPushModule;
    return webPush;
  } catch {
    return null;
  }
}

function ensureVapid(): boolean {
  if (vapidReady) return true;
  const pub = process.env.VAPID_PUBLIC_KEY?.trim();
  const priv = process.env.VAPID_PRIVATE_KEY?.trim();
  const subject = process.env.VAPID_SUBJECT?.trim() || 'mailto:admin@nbsince1946.com';
  if (!pub || !priv) return false;
  const mod = loadWebPush();
  if (!mod) return false;
  try {
    mod.setVapidDetails(subject, pub, priv);
    vapidReady = true;
    return true;
  } catch (err) {
    console.warn('[web-push] VAPID setup failed:', err);
    return false;
  }
}

export const webPushSender: PushSender = {
  channel: 'web_push',

  isConfigured() {
    return Boolean(
      process.env.VAPID_PUBLIC_KEY?.trim() &&
        process.env.VAPID_PRIVATE_KEY?.trim() &&
        loadWebPush(),
    );
  },

  async send(endpoint: PushEndpointRow, payload: PushSendPayload): Promise<SendResult> {
    if (!ensureVapid()) {
      return { ok: true, skipped: true };
    }
    const mod = loadWebPush();
    if (!mod || !endpoint.p256dh || !endpoint.auth) {
      return { ok: false, error: 'missing subscription keys' };
    }
    try {
      await mod.sendNotification(
        {
          endpoint: endpoint.endpoint,
          keys: { p256dh: endpoint.p256dh, auth: endpoint.auth },
        },
        JSON.stringify({
          title: payload.title,
          body: payload.body,
          kind: payload.kind,
          path: payload.path,
          id: payload.id,
        }),
        { TTL: 60 * 60 * 12, urgency: 'high' },
      );
      return { ok: true };
    } catch (err: unknown) {
      const statusCode = (err as { statusCode?: number })?.statusCode;
      if (statusCode === 404 || statusCode === 410) {
        return { ok: false, gone: true, error: `gone ${statusCode}` };
      }
      return { ok: false, error: err instanceof Error ? err.message : String(err) };
    }
  },
};

export function getVapidPublicKey(): string | null {
  const key = process.env.VAPID_PUBLIC_KEY?.trim();
  return key || null;
}
