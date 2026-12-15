import nodemailer from 'nodemailer';
import { env } from '../../config/env';
import { nbEmailInlineAttachments } from '../../utils/mailer';
import {
  DEFAULT_VISITOR_MESSAGE_TEMPLATES,
  renderVisitorTemplate,
  VisitorMessageTemplateVars,
} from './visitorTemplates';

let _transporter: ReturnType<typeof nodemailer.createTransport> | null = null;

function getTransporter() {
  if (_transporter) return _transporter;
  if (!env.SMTP_HOST || !env.SMTP_USER || !env.SMTP_PASS) {
    return null;
  }
  _transporter = nodemailer.createTransport({
    host: env.SMTP_HOST,
    port: env.SMTP_PORT,
    secure: env.SMTP_SECURE ?? false,
    auth: {
      user: env.SMTP_USER,
      pass: env.SMTP_PASS.replace(/\s+/g, ''),
    },
  });
  return _transporter;
}

function escapeHtml(raw: string): string {
  return String(raw || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

export interface VisitorEmailSendResult {
  success: boolean;
  skipped?: boolean;
  error?: string;
}

function detailRow(label: string, value: string): string {
  if (!value.trim()) return '';
  return `
    <tr>
      <td style="padding:10px 14px;border-bottom:1px solid #ece7dc;font-size:12px;font-weight:700;letter-spacing:0.4px;text-transform:uppercase;color:#78716c;width:38%;vertical-align:top;">${escapeHtml(label)}</td>
      <td style="padding:10px 14px;border-bottom:1px solid #ece7dc;font-size:14px;font-weight:600;color:#1c1917;vertical-align:top;">${escapeHtml(value)}</td>
    </tr>
  `;
}

/**
 * Layout 1 (Check-In Welcome): Warm Obsidian & Gold Digital Visitor Pass.
 */
export function buildCheckInWelcomeEmailHtml(opts: {
  introText: string;
  vars: VisitorMessageTemplateVars;
}): string {
  const v = opts.vars;
  const building = v.buildingName || 'NB Since 1946';
  const gate = v.gateName || 'Reception';
  const pass = v.passNumber || 'ACTIVE';
  const introHtml = escapeHtml(opts.introText).replace(/\n/g, '<br/>');

  return `<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head>
<body style="margin:0;padding:0;background:#f5f2eb;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#1c1917;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="background:#f5f2eb;padding:24px 12px;">
    <tr>
      <td align="center">
        <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="max-width:600px;background:#ffffff;border-radius:18px;overflow:hidden;border:1px solid #e7e0d0;box-shadow:0 12px 32px rgba(28,25,23,0.08);">
          <!-- Header with Official NB Logo -->
          <tr>
            <td style="background:linear-gradient(135deg,#11100E 0%,#262018 100%);padding:20px 26px;border-bottom:1px solid rgba(197,160,89,0.4);">
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0">
                <tr>
                  <td style="vertical-align:middle;">
                    <table role="presentation" cellspacing="0" cellpadding="0">
                      <tr>
                        <td style="padding-right:12px;vertical-align:middle;">
                          <img src="cid:nb-logo" alt="NB" height="42" style="display:block;height:42px;width:auto;border-radius:8px;border:1px solid rgba(197,160,89,0.45);" />
                        </td>
                        <td style="vertical-align:middle;">
                          <div style="font-size:11px;font-weight:700;letter-spacing:1.4px;text-transform:uppercase;color:#d4b475;">NB INFRA PROJECTS LTD. · SINCE 1946</div>
                          <h1 style="margin:3px 0 0;font-size:21px;line-height:1.25;font-weight:800;color:#ffffff;">Welcome to ${escapeHtml(building)}</h1>
                        </td>
                      </tr>
                    </table>
                  </td>
                  <td align="right" style="vertical-align:middle;">
                    <span style="display:inline-block;padding:6px 12px;border-radius:999px;background:#10b981;color:#ffffff;font-size:11px;font-weight:800;letter-spacing:0.6px;">CHECKED IN</span>
                  </td>
                </tr>
              </table>
            </td>
          </tr>
          <!-- Architectural Construction Hero Banner -->
          <tr>
            <td style="padding:0;background:#141416;border-bottom:3px solid #c5a059;">
              <img src="cid:nb-construction-hero" alt="NB Infra Projects" style="display:block;width:100%;max-height:165px;object-fit:cover;border:0;" />
            </td>
          </tr>

          <!-- Personalized Greeting -->
          <tr>
            <td style="padding:24px 28px 16px;">
              <p style="margin:0 0 16px;font-size:15px;line-height:1.65;color:#292524;">${introHtml}</p>
              <!-- Digital Pass Pill -->
              <div style="background:#fbf8f1;border:1px dashed #c5a059;border-radius:12px;padding:14px 18px;text-align:center;">
                <div style="font-size:11px;font-weight:700;letter-spacing:1.2px;text-transform:uppercase;color:#9a7b3c;">DIGITAL VISITOR PASS</div>
                <div style="margin-top:4px;font-size:20px;font-weight:800;letter-spacing:1px;color:#181512;">${escapeHtml(pass)}</div>
              </div>
            </td>
          </tr>

          <!-- Visit Summary Card -->
          <tr>
            <td style="padding:8px 28px 26px;">
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="border:1px solid #ece7dc;border-radius:12px;overflow:hidden;background:#ffffff;">
                ${detailRow('Visitor Name', v.visitorName || 'Guest')}
                ${detailRow('Visitor Type', v.visitorType || 'Visitor')}
                ${detailRow('To Meet (Host)', v.hostName || 'Reception')}
                ${detailRow('Purpose', v.purpose || 'Visit')}
                ${detailRow('Location & Gate', `${building} · ${gate}`)}
                ${detailRow('Check-In Time', v.checkInTime || '')}
              </table>
            </td>
          </tr>

          <!-- Footer -->
          <tr>
            <td style="background:#faf7f0;padding:16px 28px;border-top:1px solid #ece7dc;text-align:center;">
              <div style="font-size:12px;color:#78716c;">We wish you a pleasant experience at <strong>${escapeHtml(building)}</strong>.</div>
              ${v.buildingAddress ? `<div style="margin-top:4px;font-size:11px;color:#a8a29e;">${escapeHtml(v.buildingAddress)}</div>` : ''}
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>`;
}

/**
 * Layout 2 (Scheduled Visit + Entry Code): Deep Navy-Slate VIP Express Ticket.
 */
export function buildScheduledVisitEmailHtml(opts: {
  introText: string;
  vars: VisitorMessageTemplateVars;
}): string {
  const v = opts.vars;
  const building = v.buildingName || 'NB Since 1946';
  const gate = v.gateName || 'Reception';
  const code = v.entryCode || '------';
  const introHtml = escapeHtml(opts.introText).replace(/\n/g, '<br/>');

  return `<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head>
<body style="margin:0;padding:0;background:#eef2f6;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#0f172a;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="background:#eef2f6;padding:24px 12px;">
    <tr>
      <td align="center">
        <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="max-width:600px;background:#ffffff;border-radius:18px;overflow:hidden;border:1px solid #cbd5e1;box-shadow:0 12px 32px rgba(15,23,42,0.09);">
          <!-- Header with Official NB Logo -->
          <tr>
            <td style="background:linear-gradient(135deg,#0f172a 0%,#1e293b 100%);padding:20px 26px;border-bottom:1px solid rgba(197,160,89,0.4);">
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0">
                <tr>
                  <td style="vertical-align:middle;">
                    <table role="presentation" cellspacing="0" cellpadding="0">
                      <tr>
                        <td style="padding-right:12px;vertical-align:middle;">
                          <img src="cid:nb-logo" alt="NB" height="42" style="display:block;height:42px;width:auto;border-radius:8px;border:1px solid rgba(197,160,89,0.5);" />
                        </td>
                        <td style="vertical-align:middle;">
                          <div style="font-size:11px;font-weight:700;letter-spacing:1.4px;text-transform:uppercase;color:#facc15;">EXPRESS VISIT INVITATION · SINCE 1946</div>
                          <h1 style="margin:3px 0 0;font-size:21px;line-height:1.25;font-weight:800;color:#ffffff;">Your Visit to ${escapeHtml(building)}</h1>
                          <div style="font-size:12.5px;color:#cbd5e1;margin-top:2px;">Scheduled for ${escapeHtml(v.scheduledTime || 'Today (IST)')}</div>
                        </td>
                      </tr>
                    </table>
                  </td>
                </tr>
              </table>
            </td>
          </tr>
          <!-- Architectural Construction Hero Banner -->
          <tr>
            <td style="padding:0;background:#141416;border-bottom:4px solid #c5a059;">
              <img src="cid:nb-construction-hero" alt="NB Infra Projects" style="display:block;width:100%;max-height:165px;object-fit:cover;border:0;" />
            </td>
          </tr>

          <!-- Intro + Express Entry Code Ticket -->
          <tr>
            <td style="padding:24px 28px 16px;">
              <p style="margin:0 0 18px;font-size:15px;line-height:1.65;color:#334155;">${introHtml}</p>
              <div style="background:linear-gradient(135deg,#0f172a 0%,#1e293b 100%);border:2px solid #c5a059;border-radius:14px;padding:20px;text-align:center;">
                <div style="font-size:11px;font-weight:700;letter-spacing:1.6px;text-transform:uppercase;color:#e2c685;">6-CHARACTER EXPRESS ENTRY CODE</div>
                <div style="margin:10px 0 8px;font-size:32px;font-weight:900;letter-spacing:6px;color:#ffffff;font-family:'Courier New',Courier,monospace;">${escapeHtml(code)}</div>
                <div style="display:inline-block;padding:5px 12px;border-radius:999px;background:rgba(197,160,89,0.2);color:#fde68a;font-size:11.5px;font-weight:600;">
                  Early check-in opens 1 hour before slot · Valid all day (IST)
                </div>
              </div>
            </td>
          </tr>

          <!-- Schedule Details -->
          <tr>
            <td style="padding:8px 28px 20px;">
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="border:1px solid #e2e8f0;border-radius:12px;overflow:hidden;background:#f8fafc;">
                ${detailRow('Visitor Name', v.visitorName || 'Guest')}
                ${detailRow('Scheduled Time', v.scheduledTime || '')}
                ${detailRow('Host (To Meet)', v.hostName || 'Our Team')}
                ${detailRow('Building & Gate', `${building} · ${gate}`)}
                ${detailRow('Address', v.buildingAddress || '')}
                ${detailRow('Purpose', v.purpose || 'Scheduled Visit')}
              </table>
            </td>
          </tr>

          <!-- How to Check In -->
          <tr>
            <td style="padding:0 28px 24px;">
              <div style="background:#f8fafc;border-left:4px solid #c5a059;border-radius:6px;padding:12px 14px;font-size:13px;line-height:1.55;color:#475569;">
                <strong>At Reception (${escapeHtml(gate)}):</strong> Scan the Self Check-IN poster QR, choose <em>"I have a code"</em>, and enter <strong>${escapeHtml(code)}</strong> for instant check-in.
              </div>
            </td>
          </tr>

          <!-- Footer -->
          <tr>
            <td style="background:#f1f5f9;padding:14px 28px;border-top:1px solid #e2e8f0;text-align:center;font-size:12px;color:#64748b;">
              NB Since 1946 · Front Desk Visitor System
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>`;
}

export async function sendVisitorCheckInWelcomeEmail(opts: {
  to?: string | null;
  subjectTemplate?: string | null;
  bodyTemplate?: string | null;
  vars: VisitorMessageTemplateVars;
}): Promise<VisitorEmailSendResult> {
  const email = String(opts.to || '').trim();
  if (!email || !email.includes('@')) {
    return { success: false, skipped: true, error: 'No visitor email provided' };
  }
  const transporter = getTransporter();
  if (!transporter) {
    return { success: false, skipped: true, error: 'SMTP not configured' };
  }
  const subject = renderVisitorTemplate(
    opts.subjectTemplate?.trim() || DEFAULT_VISITOR_MESSAGE_TEMPLATES.emailCheckInSubject,
    opts.vars,
  );
  const introText = renderVisitorTemplate(
    opts.bodyTemplate?.trim() || DEFAULT_VISITOR_MESSAGE_TEMPLATES.emailCheckInBody,
    opts.vars,
  );
  const html = buildCheckInWelcomeEmailHtml({ introText, vars: opts.vars });
  try {
    await transporter.sendMail({
      from: env.SMTP_FROM || env.SMTP_USER,
      to: email,
      subject,
      text: introText,
      html,
      attachments: nbEmailInlineAttachments(),
    });
    return { success: true };
  } catch (e: any) {
    console.warn(`[VisitorEmail:checkIn] Failed for ${email}:`, e?.message || e);
    return { success: false, error: e?.message || 'Failed to send check-in email' };
  }
}

export async function sendVisitorScheduleEmail(opts: {
  to?: string | null;
  subjectTemplate?: string | null;
  bodyTemplate?: string | null;
  vars: VisitorMessageTemplateVars;
}): Promise<VisitorEmailSendResult> {
  const email = String(opts.to || '').trim();
  if (!email || !email.includes('@')) {
    return { success: false, skipped: true, error: 'No visitor email provided' };
  }
  const transporter = getTransporter();
  if (!transporter) {
    return { success: false, skipped: true, error: 'SMTP not configured' };
  }
  const subject = renderVisitorTemplate(
    opts.subjectTemplate?.trim() || DEFAULT_VISITOR_MESSAGE_TEMPLATES.emailScheduleSubject,
    opts.vars,
  );
  const introText = renderVisitorTemplate(
    opts.bodyTemplate?.trim() || DEFAULT_VISITOR_MESSAGE_TEMPLATES.emailScheduleBody,
    opts.vars,
  );
  const html = buildScheduledVisitEmailHtml({ introText, vars: opts.vars });
  try {
    await transporter.sendMail({
      from: env.SMTP_FROM || env.SMTP_USER,
      to: email,
      subject,
      text: `${introText}\nEntry Code: ${opts.vars.entryCode || ''}\nScheduled: ${opts.vars.scheduledTime || ''}`,
      html,
      attachments: nbEmailInlineAttachments(),
    });
    return { success: true };
  } catch (e: any) {
    console.warn(`[VisitorEmail:schedule] Failed for ${email}:`, e?.message || e);
    return { success: false, error: e?.message || 'Failed to send scheduled visit email' };
  }
}
