export type PushChannel = 'web_push' | 'apns' | 'ntfy' | 'unifiedpush';

export type PushSendPayload = {
  title: string;
  body: string;
  kind: string;
  path?: string;
  /** Optional correlation id for client dedupe */
  id?: string;
};

export type PushEndpointRow = {
  id: string;
  userId: string;
  channel: string;
  endpoint: string;
  p256dh: string | null;
  auth: string | null;
  platform: string | null;
};

export type SendResult = {
  ok: boolean;
  /** Endpoint should be revoked (gone / unregistered) */
  gone?: boolean;
  skipped?: boolean;
  error?: string;
};

export interface PushSender {
  readonly channel: PushChannel;
  isConfigured(): boolean;
  send(endpoint: PushEndpointRow, payload: PushSendPayload): Promise<SendResult>;
}
