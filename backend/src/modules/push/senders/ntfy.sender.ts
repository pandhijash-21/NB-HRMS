import type { PushEndpointRow, PushSendPayload, PushSender, SendResult } from './types';

function ntfyBase(): string | null {
  const base = process.env.NTFY_BASE_URL?.trim();
  return base ? base.replace(/\/+$/, '') : null;
}

export function ntfyPublicBase(): string | null {
  const pub = process.env.NTFY_PUBLIC_URL?.trim();
  if (pub) return pub.replace(/\/+$/, '');
  // Fall back to base when it is already a public https URL
  const base = ntfyBase();
  if (base && /^https:\/\//i.test(base)) return base;
  return null;
}

function ntfyConfigured(): boolean {
  // Auth is required in production — token must be present.
  return Boolean(ntfyBase() && process.env.NTFY_TOKEN?.trim());
}

export function getNtfyToken(): string | null {
  const token = process.env.NTFY_TOKEN?.trim();
  return token || null;
}

async function postNtfy(topicOrUrl: string, payload: PushSendPayload): Promise<SendResult> {
  const base = ntfyBase();
  if (!base) return { ok: true, skipped: true };

  let url: string;
  if (/^https?:\/\//i.test(topicOrUrl)) {
    url = topicOrUrl;
  } else {
    url = `${base}/${encodeURIComponent(topicOrUrl.replace(/^\/+/, ''))}`;
  }

  const headers: Record<string, string> = {
    Title: payload.title.slice(0, 250),
    Priority: 'high',
    Tags: 'bell',
    'Content-Type': 'text/plain; charset=utf-8',
  };
  if (payload.path) {
    headers.Click = payload.path.startsWith('http')
      ? payload.path
      : `nbhrms://${payload.path.replace(/^\//, '')}`;
    headers.Actions = `view, Open, ${headers.Click}`;
  }
  const token = process.env.NTFY_TOKEN?.trim();
  if (token) headers.Authorization = `Bearer ${token}`;

  try {
    const res = await fetch(url, {
      method: 'POST',
      headers,
      body: payload.body,
    });
    if (res.ok) return { ok: true };
    if (res.status === 404 || res.status === 401 || res.status === 403) {
      return { ok: false, gone: res.status === 404, error: `ntfy ${res.status}` };
    }
    return { ok: false, error: `ntfy ${res.status}` };
  } catch (err) {
    return { ok: false, error: err instanceof Error ? err.message : String(err) };
  }
}

export const ntfySender: PushSender = {
  channel: 'ntfy',

  isConfigured: ntfyConfigured,

  async send(endpoint: PushEndpointRow, payload: PushSendPayload): Promise<SendResult> {
    if (!ntfyConfigured()) return { ok: true, skipped: true };
    return postNtfy(endpoint.endpoint, payload);
  },
};

/** UnifiedPush endpoints are HTTP URLs that accept the same POST shape as ntfy-style push. */
export const unifiedPushSender: PushSender = {
  channel: 'unifiedpush',

  isConfigured: ntfyConfigured,

  async send(endpoint: PushEndpointRow, payload: PushSendPayload): Promise<SendResult> {
    // Prefer posting directly to the distributor endpoint URL.
    if (!/^https?:\/\//i.test(endpoint.endpoint) && !ntfyConfigured()) {
      return { ok: true, skipped: true };
    }
    try {
      const res = await fetch(endpoint.endpoint, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          title: payload.title,
          message: payload.body,
          kind: payload.kind,
          path: payload.path,
          id: payload.id,
        }),
      });
      if (res.ok || res.status === 202) return { ok: true };
      if (res.status === 404 || res.status === 410) {
        return { ok: false, gone: true, error: `UP ${res.status}` };
      }
      // Fall back to ntfy topic post if distributor rejected and NTFY is configured
      if (ntfyConfigured() && !/^https?:\/\//i.test(endpoint.endpoint)) {
        return postNtfy(endpoint.endpoint, payload);
      }
      return { ok: false, error: `UP ${res.status}` };
    } catch (err) {
      return { ok: false, error: err instanceof Error ? err.message : String(err) };
    }
  },
};
