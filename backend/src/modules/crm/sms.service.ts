import { prisma, isIsolatedTenantContext } from '../../config/prisma';
import { env } from '../../config/env';
import nodemailer from 'nodemailer';

export type SmsAlertLevel = 'OK' | 'WARNING' | 'CRITICAL' | 'EXHAUSTED';

export interface CrmSmsConfig {
  enabled: boolean;
  provider: 'msg91';
  hasAuthKey: boolean;
  authKeyMasked: string;
  senderId: string;
  route: string;
  defaultTemplateId: string;
  entryCodeTemplateId: string;
  eventTemplates: Record<string, string>;
  limit: number;
  used: number;
  remaining: number;
  percentUsed: number;
  alertLevel: SmsAlertLevel;
  alertThresholdPercent: number;
  alertEmails: string;
  lastAlertedTier: string;
}

export interface CrmSmsUsageSummary {
  limit: number;
  used: number;
  remaining: number;
  percentUsed: number;
  alertLevel: SmsAlertLevel;
  alertThresholdPercent: number;
  sentToday: number;
  sentThisMonth: number;
}

export interface CrmSmsLogItem {
  id: string;
  phone: string;
  event: string;
  leadId?: string;
  templateId?: string;
  message: string;
  provider: 'msg91' | 'stub';
  requestId?: string;
  status: 'SENT' | 'FAILED' | 'SKIPPED';
  error?: string;
  timestamp: string;
}

function keyPrefix(scope?: string): string {
  return scope === 'NB_FINSERVE' ? 'finserve_' : '';
}

function maskSecret(val?: string): string {
  const s = String(val || '').trim();
  if (!s) return '';
  if (s.length <= 6) return '***';
  return `${s.slice(0, 3)}***${s.slice(-3)}`;
}

export function normalizeIndianMobile91(phone: string): string {
  const digits = String(phone || '').replace(/\D/g, '');
  if (digits.length < 10) return '';
  return `91${digits.slice(-10)}`;
}

export function computeSmsAlertLevel(percentUsed: number, thresholdPercent: number): SmsAlertLevel {
  if (percentUsed >= 100) return 'EXHAUSTED';
  if (percentUsed >= 90) return 'CRITICAL';
  if (percentUsed >= thresholdPercent) return 'WARNING';
  return 'OK';
}

export function computeSmsSegments(message: string): number {
  const len = String(message || '').trim().length;
  if (len <= 0) return 1;
  return Math.max(1, Math.ceil(len / 160));
}

let _smsMailTransport: ReturnType<typeof nodemailer.createTransport> | null = null;
function getSmsMailTransport() {
  if (!env.SMTP_HOST || !env.SMTP_USER || !env.SMTP_PASS) return null;
  if (!_smsMailTransport) {
    _smsMailTransport = nodemailer.createTransport({
      host: env.SMTP_HOST,
      port: env.SMTP_PORT,
      secure: env.SMTP_SECURE ?? false,
      auth: { user: env.SMTP_USER, pass: env.SMTP_PASS },
    });
  }
  return _smsMailTransport;
}

export class SmsService {
  private async getSettingsMap(keys: string[]): Promise<Record<string, string>> {
    const rows = await prisma.crmSetting.findMany({
      where: { key: { in: keys } },
      select: { key: true, value: true },
    });
    const out: Record<string, string> = {};
    for (const r of rows) out[r.key] = r.value;
    return out;
  }

  private async upsertSettings(entries: Array<[string, string]>, updatedBy?: string) {
    for (const [key, value] of entries) {
      await prisma.crmSetting.upsert({
        where: { key },
        update: { value, updatedBy: updatedBy || null },
        create: { key, value, updatedBy: updatedBy || null },
      });
    }
  }

  async getRawConfig(scope = 'NB_DEVELOPER'): Promise<{
    enabled: boolean;
    authKey: string;
    senderId: string;
    route: string;
    defaultTemplateId: string;
    entryCodeTemplateId: string;
    eventTemplates: Record<string, string>;
    limit: number;
    used: number;
    alertThresholdPercent: number;
    alertEmails: string;
    lastAlertedTier: string;
  }> {
    const p = keyPrefix(scope);
    const keys = [
      `${p}sms_enabled`,
      `${p}msg91_auth_key`,
      `${p}msg91_sender_id`,
      `${p}msg91_route`,
      `${p}msg91_default_template_id`,
      `${p}msg91_entry_code_template_id`,
      `${p}sms_event_templates`,
      `${p}sms_limit`,
      `${p}sms_used_count`,
      `${p}sms_alert_threshold_percent`,
      `${p}sms_alert_emails`,
      `${p}sms_last_alerted_tier`,
    ];
    const map = await this.getSettingsMap(keys).catch(() => ({} as Record<string, string>));
    const isolated = isIsolatedTenantContext();
    const authKey = (map[`${p}msg91_auth_key`] || (isolated ? '' : env.MSG91_AUTH_KEY) || '').trim();
    const enabledRaw = map[`${p}sms_enabled`];
    const enabled =
      enabledRaw !== undefined ? enabledRaw === 'true' : Boolean(authKey);
    let eventTemplates: Record<string, string> = {};
    try {
      const parsed = JSON.parse(map[`${p}sms_event_templates`] || '{}');
      if (parsed && typeof parsed === 'object') eventTemplates = parsed;
    } catch (_) {}

    const limit = Math.max(0, parseInt(map[`${p}sms_limit`] || '0', 10) || 0);
    const used = Math.max(0, parseInt(map[`${p}sms_used_count`] || '0', 10) || 0);
    const alertThresholdPercent = Math.min(
      99,
      Math.max(10, parseInt(map[`${p}sms_alert_threshold_percent`] || '80', 10) || 80),
    );

    return {
      enabled,
      authKey,
      senderId: (map[`${p}msg91_sender_id`] || (isolated ? '' : env.MSG91_SENDER_ID) || (isolated ? '' : 'NBCRIS')).trim(),
      route: (map[`${p}msg91_route`] || (isolated ? '' : env.MSG91_ROUTE) || '4').trim(),
      defaultTemplateId: (
        map[`${p}msg91_default_template_id`] ||
        (isolated ? '' : env.MSG91_DEFAULT_TEMPLATE_ID) ||
        ''
      ).trim(),
      entryCodeTemplateId: (
        map[`${p}msg91_entry_code_template_id`] ||
        (isolated ? '' : env.MSG91_ENTRY_CODE_TEMPLATE_ID) ||
        ''
      ).trim(),
      eventTemplates,
      limit,
      used,
      alertThresholdPercent,
      alertEmails: (map[`${p}sms_alert_emails`] || '').trim(),
      lastAlertedTier: (map[`${p}sms_last_alerted_tier`] || '').trim(),
    };
  }

  async getConfig(scope = 'NB_DEVELOPER'): Promise<CrmSmsConfig> {
    const raw = await this.getRawConfig(scope);
    const remaining = raw.limit > 0 ? Math.max(0, raw.limit - raw.used) : 0;
    const percentUsed = raw.limit > 0 ? Math.min(100, Math.round((raw.used / raw.limit) * 100)) : 0;
    const alertLevel = raw.limit > 0 ? computeSmsAlertLevel(percentUsed, raw.alertThresholdPercent) : 'OK';
    return {
      enabled: raw.enabled,
      provider: 'msg91',
      hasAuthKey: Boolean(raw.authKey),
      authKeyMasked: maskSecret(raw.authKey),
      senderId: raw.senderId,
      route: raw.route,
      defaultTemplateId: raw.defaultTemplateId,
      entryCodeTemplateId: raw.entryCodeTemplateId,
      eventTemplates: raw.eventTemplates,
      limit: raw.limit,
      used: raw.used,
      remaining,
      percentUsed,
      alertLevel,
      alertThresholdPercent: raw.alertThresholdPercent,
      alertEmails: raw.alertEmails,
      lastAlertedTier: raw.lastAlertedTier,
    };
  }

  async getUsageSummary(scope = 'NB_DEVELOPER'): Promise<CrmSmsUsageSummary> {
    const [cfg, logs] = await Promise.all([this.getConfig(scope), this.getLogs(scope)]);
    const now = new Date();
    const todayPrefix = now.toISOString().slice(0, 10);
    const monthPrefix = now.toISOString().slice(0, 7);
    let sentToday = 0;
    let sentThisMonth = 0;
    for (const l of logs) {
      if (l.status !== 'SENT') continue;
      if (l.timestamp.startsWith(todayPrefix)) sentToday++;
      if (l.timestamp.startsWith(monthPrefix)) sentThisMonth++;
    }
    return {
      limit: cfg.limit,
      used: cfg.used,
      remaining: cfg.remaining,
      percentUsed: cfg.percentUsed,
      alertLevel: cfg.alertLevel,
      alertThresholdPercent: cfg.alertThresholdPercent,
      sentToday,
      sentThisMonth,
    };
  }

  async updateConfig(
    dto: {
      enabled?: boolean;
      authKey?: string;
      senderId?: string;
      route?: string;
      defaultTemplateId?: string;
      entryCodeTemplateId?: string;
      eventTemplates?: Record<string, string>;
      limit?: number;
      used?: number;
      alertThresholdPercent?: number;
      alertEmails?: string;
    },
    scope = 'NB_DEVELOPER',
    updatedBy?: string,
  ): Promise<CrmSmsConfig> {
    const p = keyPrefix(scope);
    const entries: Array<[string, string]> = [];
    if (dto.enabled !== undefined) entries.push([`${p}sms_enabled`, String(Boolean(dto.enabled))]);
    if (dto.authKey !== undefined && !dto.authKey.includes('***')) {
      entries.push([`${p}msg91_auth_key`, dto.authKey.trim()]);
    }
    if (dto.senderId !== undefined) entries.push([`${p}msg91_sender_id`, dto.senderId.trim()]);
    if (dto.route !== undefined) entries.push([`${p}msg91_route`, dto.route.trim() || '4']);
    if (dto.defaultTemplateId !== undefined) {
      entries.push([`${p}msg91_default_template_id`, dto.defaultTemplateId.trim()]);
    }
    if (dto.entryCodeTemplateId !== undefined) {
      entries.push([`${p}msg91_entry_code_template_id`, dto.entryCodeTemplateId.trim()]);
    }
    if (dto.eventTemplates !== undefined) {
      entries.push([`${p}sms_event_templates`, JSON.stringify(dto.eventTemplates)]);
    }
    if (dto.limit !== undefined && Number.isFinite(Number(dto.limit))) {
      entries.push([`${p}sms_limit`, String(Math.max(0, Math.trunc(Number(dto.limit))))]);
    }
    if (dto.used !== undefined && Number.isFinite(Number(dto.used))) {
      entries.push([`${p}sms_used_count`, String(Math.max(0, Math.trunc(Number(dto.used))))]);
    }
    if (dto.alertThresholdPercent !== undefined && Number.isFinite(Number(dto.alertThresholdPercent))) {
      const clamped = Math.min(99, Math.max(10, Math.trunc(Number(dto.alertThresholdPercent))));
      entries.push([`${p}sms_alert_threshold_percent`, String(clamped)]);
    }
    if (dto.alertEmails !== undefined) {
      entries.push([`${p}sms_alert_emails`, dto.alertEmails.trim()]);
    }
    if (entries.length) {
      await this.upsertSettings(entries, updatedBy);
    }

    // Reset alert tier if usage is now below threshold (e.g. after recharge or reset)
    const refreshed = await this.getConfig(scope);
    if (refreshed.alertLevel === 'OK' && refreshed.lastAlertedTier) {
      await this.upsertSettings([[`${p}sms_last_alerted_tier`, '']], updatedBy);
    }

    return this.getConfig(scope);
  }

  async isConfigured(scope = 'NB_DEVELOPER'): Promise<boolean> {
    const raw = await this.getRawConfig(scope);
    return raw.enabled && Boolean(raw.authKey);
  }

  async getLogs(scope = 'NB_DEVELOPER'): Promise<CrmSmsLogItem[]> {
    const p = keyPrefix(scope);
    const map = await this.getSettingsMap([`${p}sms_logs`]).catch(() => ({} as Record<string, string>));
    try {
      const parsed = JSON.parse(map[`${p}sms_logs`] || '[]');
      return Array.isArray(parsed) ? parsed : [];
    } catch {
      return [];
    }
  }

  private async appendLog(item: Omit<CrmSmsLogItem, 'id' | 'timestamp'>, scope = 'NB_DEVELOPER') {
    const p = keyPrefix(scope);
    try {
      const prev = await this.getLogs(scope);
      const next: CrmSmsLogItem[] = [
        {
          id: `${Date.now()}_${Math.random().toString(36).slice(2, 7)}`,
          timestamp: new Date().toISOString(),
          ...item,
        },
        ...prev,
      ].slice(0, 100);
      await this.upsertSettings([[`${p}sms_logs`, JSON.stringify(next)]]);
    } catch (_) {}
  }

  async sendSms(params: {
    phone: string;
    message: string;
    event?: string;
    leadId?: string;
    templateId?: string;
    variables?: Record<string, string>;
    scope?: string;
  }): Promise<{
    success: boolean;
    provider: 'msg91' | 'stub';
    requestId?: string;
    error?: string;
    skipped?: boolean;
  }> {
    const scope = params.scope || 'NB_DEVELOPER';
    const event = params.event || 'MANUAL';
    const mobile91 = normalizeIndianMobile91(params.phone);
    const text = String(params.message || '').trim();

    if (!mobile91) {
      const error = 'Invalid or missing recipient phone number';
      await this.appendLog({ phone: params.phone, event, leadId: params.leadId, message: text, provider: 'msg91', status: 'FAILED', error }, scope);
      return { success: false, provider: 'msg91', error };
    }

    const cfg = await this.getRawConfig(scope);
    if (!cfg.enabled || !cfg.authKey) {
      console.info(`[SMS:stub] MSG91 not configured; would send ${event} to ${mobile91}: ${text.slice(0, 140)}`);
      await this.appendLog({ phone: mobile91, event, leadId: params.leadId, message: text, provider: 'stub', status: 'SKIPPED' }, scope);
      return { success: true, provider: 'stub', skipped: true };
    }

    const resolvedTemplateId = (
      params.templateId ||
      (event === 'VISITOR_ENTRY_CODE' ? cfg.entryCodeTemplateId : '') ||
      cfg.eventTemplates[event] ||
      cfg.defaultTemplateId ||
      ''
    ).trim();

    try {
      let res: Response;
      let data: any = {};

      if (resolvedTemplateId) {
        // MSG91 Flow API v5 (DLT-registered template)
        const vars: Record<string, string> = { ...(params.variables || {}) };
        if (text && !vars.message) vars.message = text;
        res = await fetch('https://control.msg91.com/api/v5/flow/', {
          method: 'POST',
          headers: {
            authkey: cfg.authKey,
            'Content-Type': 'application/json',
            Accept: 'application/json',
          },
          body: JSON.stringify({
            template_id: resolvedTemplateId,
            short_url: '0',
            recipients: [
              {
                mobiles: mobile91,
                ...vars,
              },
            ],
          }),
        });
        data = await res.json().catch(() => ({}));
      } else {
        // MSG91 Direct Transactional SMS v2
        res = await fetch('https://api.msg91.com/api/v2/sendsms', {
          method: 'POST',
          headers: {
            authkey: cfg.authKey,
            'Content-Type': 'application/json',
            Accept: 'application/json',
          },
          body: JSON.stringify({
            sender: cfg.senderId || 'NBCRIS',
            route: cfg.route || '4',
            country: '91',
            sms: [
              {
                message: text,
                to: [mobile91.slice(-10)],
              },
            ],
          }),
        });
        data = await res.json().catch(() => ({}));
      }

      const isErr = !res.ok || String(data?.type || '').toLowerCase() === 'error';
      if (isErr) {
        const error = data?.message || data?.error || `MSG91 HTTP ${res.status}`;
        await this.appendLog(
          { phone: mobile91, event, leadId: params.leadId, templateId: resolvedTemplateId || undefined, message: text, provider: 'msg91', status: 'FAILED', error },
          scope,
        );
        return { success: false, provider: 'msg91', error };
      }

      const requestId = data?.request_id || data?.message || undefined;
      await this.appendLog(
        { phone: mobile91, event, leadId: params.leadId, templateId: resolvedTemplateId || undefined, message: text, provider: 'msg91', requestId: typeof requestId === 'string' ? requestId : undefined, status: 'SENT' },
        scope,
      );
      void this.recordUsageAndAlert(computeSmsSegments(text), scope);
      return { success: true, provider: 'msg91', requestId: typeof requestId === 'string' ? requestId : undefined };
    } catch (e: any) {
      const error = e?.message || 'MSG91 request failed';
      await this.appendLog(
        { phone: mobile91, event, leadId: params.leadId, templateId: resolvedTemplateId || undefined, message: text, provider: 'msg91', status: 'FAILED', error },
        scope,
      );
      return { success: false, provider: 'msg91', error };
    }
  }

  async recordUsageAndAlert(segments: number, scope = 'NB_DEVELOPER'): Promise<void> {
    const p = keyPrefix(scope);
    try {
      const raw = await this.getRawConfig(scope);
      const nextUsed = raw.used + Math.max(1, segments);
      await this.upsertSettings([[`${p}sms_used_count`, String(nextUsed)]]);

      if (raw.limit <= 0) return;
      const percentUsed = Math.min(100, Math.round((nextUsed / raw.limit) * 100));
      const remaining = Math.max(0, raw.limit - nextUsed);
      const level = computeSmsAlertLevel(percentUsed, raw.alertThresholdPercent);
      if (level === 'OK' || level === raw.lastAlertedTier) return;

      await this.upsertSettings([[`${p}sms_last_alerted_tier`, level]]);
      const orgLabel = scope === 'NB_FINSERVE' ? 'NB Capital' : 'NB Infra Projects LTD.';
      const title =
        level === 'EXHAUSTED'
          ? `SMS Limit Reached (100% used) — ${orgLabel}`
          : `SMS Usage Alert (${percentUsed}% used) — ${orgLabel}`;
      const body = `${nextUsed} / ${raw.limit} SMS segments used (${remaining} remaining). Please recharge MSG91.`;

      // 1. In-App Push / Notification to active Admins
      const adminUsers = await prisma.user.findMany({
        where: {
          isActive: true,
          deletedAt: null,
          role: {
            name: {
              in: ['ADMIN', 'SUPER_ADMIN', 'SUPERADMIN', 'SYSTEM_ADMIN', 'SYSTEM ADMIN', 'IT_ADMIN', 'ITADMIN', 'COMPANY_ADMIN'],
            },
          },
        },
        select: {
          id: true,
          employee: {
            select: {
              addresses: { select: { instituteEmail: true, personalEmail: true } },
            },
          },
        },
      });
      const adminIds = adminUsers.map((u) => u.id);
      if (adminIds.length) {
        try {
          const { notifyUsers } = await import('../push/notifyUsers');
          await notifyUsers({
            userIds: adminIds,
            title,
            body,
            kind: 'crm_sms_quota',
            path: '/crm/settings',
            id: `sms-quota:${scope}:${level}:${nextUsed}`,
            catalogKey: 'crm_lead',
            skipPermissionFilter: true,
          });
        } catch (_) {}
      }

      // 2. Email Alert to configured alertEmails or active Admin emails
      const configuredEmails = raw.alertEmails
        .split(/[,;\s]+/)
        .map((e) => e.trim())
        .filter((e) => e.includes('@'));
      const fallbackAdminEmails = adminUsers
        .flatMap((u) =>
          (u.employee?.addresses || []).flatMap((a) => [a.instituteEmail, a.personalEmail]),
        )
        .map((e) => String(e || '').trim())
        .filter((e) => e.includes('@'));
      const recipients = [...new Set(configuredEmails.length ? configuredEmails : fallbackAdminEmails)];
      const transport = getSmsMailTransport();
      if (transport && recipients.length) {
        await transport.sendMail({
          from: env.SMTP_FROM || env.SMTP_USER,
          to: recipients.join(', '),
          subject: `[NB CRM] ${title}`,
          text: `${body}\n\nManage SMS limit and recharge status in CRM Settings.`,
        });
      }
    } catch (err) {
      console.warn('[SmsService] recordUsageAndAlert failed:', err);
    }
  }
}

export const smsService = new SmsService();
