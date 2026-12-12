/**
 * Visitor entry-code WhatsApp sender.
 *
 * Priority:
 * 1. WhatsApp Cloud API when WHATSAPP_CLOUD_* env vars are set
 * 2. Existing CRM BotBiz WhatsApp (sendDirect) when configured
 * 3. Safe no-op logging stub (never throws; schedules still succeed)
 *
 * To enable Cloud API set:
 *   WHATSAPP_CLOUD_TOKEN
 *   WHATSAPP_CLOUD_PHONE_NUMBER_ID
 *   WHATSAPP_CLOUD_API_VERSION (optional, default v21.0)
 */

export interface VisitorWhatsAppSendResult {
  success: boolean;
  provider: 'cloud' | 'botbiz' | 'stub';
  stubbed?: boolean;
  error?: string;
  messageId?: string;
}

export interface VisitorWhatsAppProvider {
  sendText(phoneE164OrLocal: string, message: string): Promise<VisitorWhatsAppSendResult>;
}

function toE164India(phone: string): string {
  const digits = phone.replace(/\D/g, '');
  const last10 = digits.slice(-10);
  return `91${last10}`;
}

class LoggingStubProvider implements VisitorWhatsAppProvider {
  async sendText(phone: string, message: string): Promise<VisitorWhatsAppSendResult> {
    const logFn = process.env.NODE_ENV === 'production' ? console.warn : console.info;
    logFn(
      `[VisitorWhatsApp:stub] WhatsApp not configured; would send to ${phone}: ${message.slice(0, 160)}${message.length > 160 ? '…' : ''}`,
    );
    return { success: true, provider: 'stub', stubbed: true };
  }
}

class CloudApiProvider implements VisitorWhatsAppProvider {
  constructor(
    private token: string,
    private phoneNumberId: string,
    private apiVersion: string,
  ) {}

  async sendText(phone: string, message: string): Promise<VisitorWhatsAppSendResult> {
    const to = toE164India(phone);
    const url = `https://graph.facebook.com/${this.apiVersion}/${this.phoneNumberId}/messages`;
    try {
      const res = await fetch(url, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${this.token}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          messaging_product: 'whatsapp',
          to,
          type: 'text',
          text: { preview_url: false, body: message },
        }),
      });
      const data: any = await res.json().catch(() => ({}));
      if (!res.ok) {
        const err =
          data?.error?.message ||
          data?.error?.error_user_msg ||
          `Cloud API HTTP ${res.status}`;
        console.warn(`[VisitorWhatsApp:cloud] Failed for ${to}: ${err}`);
        return { success: false, provider: 'cloud', error: err };
      }
      const messageId = data?.messages?.[0]?.id;
      return { success: true, provider: 'cloud', messageId };
    } catch (e: any) {
      const err = e?.message || 'Cloud API request failed';
      console.warn(`[VisitorWhatsApp:cloud] ${err}`);
      return { success: false, provider: 'cloud', error: err };
    }
  }
}

class BotBizAdapterProvider implements VisitorWhatsAppProvider {
  async sendText(phone: string, message: string): Promise<VisitorWhatsAppSendResult> {
    try {
      const { whatsappService } = require('../crm/whatsapp.service') as typeof import('../crm/whatsapp.service');
      const result = await whatsappService.sendDirect({
        phone,
        message,
        event: 'VISITOR_ENTRY_CODE',
        messageType: 'TEXT',
        scope: 'NB_DEVELOPER',
      });
      if (result.skipped) {
        return {
          success: true,
          provider: 'botbiz',
          stubbed: true,
          error: result.error || result.message,
        };
      }
      if (!result.success) {
        return { success: false, provider: 'botbiz', error: result.error || 'BotBiz send failed' };
      }
      return { success: true, provider: 'botbiz', messageId: result.data?.messageId };
    } catch (e: any) {
      return { success: false, provider: 'botbiz', error: e?.message || 'BotBiz adapter failed' };
    }
  }
}

function resolveProvider(): VisitorWhatsAppProvider {
  const token = (process.env.WHATSAPP_CLOUD_TOKEN || '').trim();
  const phoneId = (process.env.WHATSAPP_CLOUD_PHONE_NUMBER_ID || '').trim();
  const version = (process.env.WHATSAPP_CLOUD_API_VERSION || 'v21.0').trim();
  if (token && phoneId) {
    return new CloudApiProvider(token, phoneId, version);
  }

  // Prefer BotBiz when CRM WhatsApp looks configured via env (same keys CRM uses).
  const botbizKey =
    (process.env.WHATSAPP_API_KEY || process.env.BOTBIZ_API_TOKEN || '').trim();
  const botbizPhone =
    (process.env.WHATSAPP_SENDER_ID || process.env.BOTBIZ_PHONE_NUMBER_ID || '').trim();
  if (botbizKey && botbizPhone) {
    return new BotBizAdapterProvider();
  }

  // Still try BotBiz via DB-stored CRM config; adapter handles disabled/missing gracefully.
  // Fall through to stub only when VISITOR_WHATSAPP_FORCE_STUB=true.
  if (String(process.env.VISITOR_WHATSAPP_FORCE_STUB || '').toLowerCase() === 'true') {
    return new LoggingStubProvider();
  }

  // Attempt BotBiz first (may be configured in system_settings); if it fails at send time we report.
  // For environments with no CRM WhatsApp at all, wrap with stub fallback.
  return {
    async sendText(phone, message) {
      const botbiz = new BotBizAdapterProvider();
      const result = await botbiz.sendText(phone, message);
      if (result.success && !result.stubbed) return result;
      // If BotBiz disabled / missing credentials, fall back to stub so scheduling never hard-fails.
      if (
        result.error?.toLowerCase().includes('disabled') ||
        result.error?.toLowerCase().includes('not configured') ||
        result.error?.toLowerCase().includes('credentials') ||
        result.stubbed
      ) {
        const stub = new LoggingStubProvider();
        const stubbed = await stub.sendText(phone, message);
        return {
          ...stubbed,
          error: result.error ? `BotBiz unavailable (${result.error}); stubbed` : undefined,
        };
      }
      return result;
    },
  };
}

let cached: VisitorWhatsAppProvider | null = null;

export function getVisitorWhatsAppProvider(): VisitorWhatsAppProvider {
  if (!cached) cached = resolveProvider();
  return cached;
}

/** Test helper */
export function _setVisitorWhatsAppProviderForTests(provider: VisitorWhatsAppProvider | null) {
  cached = provider;
}

export async function sendVisitorEntryCodeWhatsApp(opts: {
  phone: string;
  visitorName: string;
  entryCode: string;
  expectedAt: Date;
  buildingName?: string | null;
}): Promise<VisitorWhatsAppSendResult> {
  const { formatInKolkata } = require('./visitorSchedule') as typeof import('./visitorSchedule');
  const when = formatInKolkata(opts.expectedAt);
  const place = opts.buildingName ? ` at ${opts.buildingName}` : '';
  const message =
    `NB Visitor Desk\n` +
    `Hi ${opts.visitorName}, your visit is scheduled for ${when}${place}.\n` +
    `Your entry code: *${opts.entryCode}*\n` +
    `At reception, scan the Self Check-IN poster QR and choose "I have a code", then enter this code.\n` +
    `Code is single-use and valid any time on your visit day (Asia/Kolkata).`;

  return getVisitorWhatsAppProvider().sendText(opts.phone, message);
}
