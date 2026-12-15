import * as fs from 'fs';
import * as path from 'path';
import nodemailer from 'nodemailer';
import { env } from '../config/env';

const BIRTHDAY_LOGO_CID = 'nb-logo@nb-crm';

function resolveNbLogoPath(): string | null {
  const candidates = [
    path.resolve(process.cwd(), 'assets/nb-logo.png'),
    path.resolve(__dirname, '../../assets/nb-logo.png'),
    path.resolve(__dirname, '../../../assets/nb-logo.png'),
    path.resolve(process.cwd(), 'frontend/public/nb-logo.png'),
    path.resolve(process.cwd(), '../frontend/public/nb-logo.png'),
    path.resolve(process.cwd(), 'nb_crm_flutter/assets/images/nb-logo.png'),
    path.resolve(process.cwd(), '../nb_crm_flutter/assets/images/nb-logo.png'),
  ];
  for (const p of candidates) {
    try {
      if (fs.existsSync(p)) return p;
    } catch {
      /* ignore */
    }
  }
  return null;
}

/** Gmail-style signature block used on birthday wishes. */
function birthdaySignatureHtml(): string {
  const logoPath = resolveNbLogoPath();
  const logoHtml = logoPath
    ? `<img src="cid:${BIRTHDAY_LOGO_CID}" alt="NB" width="96" height="48" style="display:block;margin-top:10px;border:0;outline:none;text-decoration:none;max-width:96px;height:auto;" />`
    : `<div style="margin-top:10px;font-family:Georgia,serif;font-size:18px;font-weight:700;color:#1E3A5F;">NB</div>`;
  return `
    <table role="presentation" cellpadding="0" cellspacing="0" border="0" style="margin-top:28px;border-collapse:collapse;">
      <tr>
        <td style="padding:0;border-top:1px solid #e2e8f0;padding-top:18px;">
          <p style="margin:0 0 2px;font-family:Arial,Helvetica,sans-serif;font-size:13px;color:#64748b;line-height:1.4;">Best regards from</p>
          <p style="margin:0;font-family:Arial,Helvetica,sans-serif;font-size:15px;font-weight:700;color:#0f172a;line-height:1.35;">Rahul Prajapati</p>
          <p style="margin:2px 0 0;font-family:Arial,Helvetica,sans-serif;font-size:13px;color:#475569;line-height:1.35;">Chairman</p>
          ${logoHtml}
        </td>
      </tr>
    </table>
  `;
}

function createTransport() {
  if (!env.SMTP_HOST || !env.SMTP_USER || !env.SMTP_PASS) {
    return null;
  }
  return nodemailer.createTransport({
    host:   env.SMTP_HOST,
    port:   env.SMTP_PORT,
    secure: env.SMTP_SECURE ?? false,
    auth: {
      user: env.SMTP_USER,
      // Gmail app passwords are often pasted with spaces — strip them.
      pass: env.SMTP_PASS.replace(/\s+/g, ''),
    },
  });
}

// Lazily created so startup doesn't fail when SMTP is not configured
let _transporter: ReturnType<typeof nodemailer.createTransport> | null = null;
let _finserveTransporter: ReturnType<typeof nodemailer.createTransport> | null = null;

function getTransporter() {
  if (!_transporter) _transporter = createTransport();
  return _transporter;
}

function createFinserveTransport() {
  const host = env.FINSERVE_SMTP_HOST || env.SMTP_HOST;
  const user = env.FINSERVE_SMTP_USER || env.SMTP_USER;
  const pass = env.FINSERVE_SMTP_PASS || env.SMTP_PASS;
  const port = env.FINSERVE_SMTP_PORT || env.SMTP_PORT;
  const secure = env.FINSERVE_SMTP_SECURE ?? env.SMTP_SECURE ?? false;

  if (!host || !user || !pass) {
    return null;
  }
  return nodemailer.createTransport({
    host,
    port,
    secure,
    auth: {
      user,
      pass: pass.replace(/\s+/g, ''),
    },
  });
}

function getFinserveTransporter() {
  if (!_finserveTransporter) _finserveTransporter = createFinserveTransport();
  return _finserveTransporter;
}

export interface DynamicEmailSlide {
  title: string;
  body: string;
  imageUrl?: string | null;
  ctaLabel?: string | null;
  ctaUrl?: string | null;
}

export interface BrandedEmailShellOptions {
  badge?: string;
  title: string;
  subtitle?: string;
  bodyHtml: string;
  bannerImageUrl?: string | null;
  slides?: DynamicEmailSlide[];
  ctaLabel?: string | null;
  ctaUrl?: string | null;
  accentColor?: string;
  footerNote?: string;
}

/** Resolve inline CID attachments for NB logo & construction hero graphic. */
export function nbEmailInlineAttachments(): Array<{
  filename: string;
  path: string;
  cid: string;
}> {
  const candidates = (rel: string) => [
    path.resolve(__dirname, '../../assets', rel),
    path.resolve(process.cwd(), 'assets', rel),
    path.resolve(process.cwd(), 'src/assets', rel),
  ];
  const findFirst = (rel: string) => candidates(rel).find((p) => fs.existsSync(p));
  const out: Array<{ filename: string; path: string; cid: string }> = [];
  const logoPath = findFirst('nb-logo.png');
  if (logoPath) {
    out.push({ filename: 'nb-logo.png', path: logoPath, cid: 'nb-logo' });
  }
  const heroPath = findFirst('nb-construction-hero.png');
  if (heroPath) {
    out.push({ filename: 'nb-construction-hero.png', path: heroPath, cid: 'nb-construction-hero' });
  }
  return out;
}

/** Luxury-branded responsive HTML email shell for NB Infra Projects LTD. */
export function renderBrandedEmailShell(opts: BrandedEmailShellOptions): string {
  const accent = opts.accentColor && /^#[0-9A-Fa-f]{6}$/.test(opts.accentColor)
    ? opts.accentColor
    : '#C5A059';
  const badge = opts.badge ? escapeHtml(opts.badge) : 'NB INFRA PROJECTS LTD.';
  const heroSrc = opts.bannerImageUrl ? escapeHtml(opts.bannerImageUrl) : 'cid:nb-construction-hero';
  const bannerHtml = `<div style="margin:0;border-bottom:2px solid ${accent};background:#141416;">
    <img src="${heroSrc}" alt="NB Infra Projects Architecture" style="display:block;width:100%;max-height:200px;object-fit:cover;border:0;" />
  </div>`;
  const slidesHtml =
    opts.slides && opts.slides.length
      ? `<div style="margin:24px 0 8px;">
           ${opts.slides
             .map(
               (s, idx) => `
               <div style="background:#ffffff;border:1px solid #e2e8f0;border-left:4px solid ${accent};border-radius:10px;padding:16px;margin-bottom:12px;">
                 ${
                   s.imageUrl
                     ? `<img src="${escapeHtml(s.imageUrl)}" alt="" style="display:block;width:100%;max-height:150px;object-fit:cover;border-radius:8px;margin-bottom:12px;border:0;" />`
                     : ''
                 }
                 <div style="font-size:11px;font-weight:700;letter-spacing:0.8px;text-transform:uppercase;color:${accent};margin-bottom:4px;">Highlight ${idx + 1}</div>
                 <div style="font-size:16px;font-weight:700;color:#0f172a;margin-bottom:6px;">${escapeHtml(s.title)}</div>
                 <div style="font-size:14px;color:#475569;line-height:1.55;">${toHtmlBlock(s.body)}</div>
                 ${
                   s.ctaLabel && s.ctaUrl
                     ? `<div style="margin-top:10px;"><a href="${escapeHtml(s.ctaUrl)}" style="font-size:13px;font-weight:600;color:#1d3459;text-decoration:none;">${escapeHtml(s.ctaLabel)} &rarr;</a></div>`
                     : ''
                 }
               </div>`,
             )
             .join('')}
         </div>`
      : '';
  const ctaHtml =
    opts.ctaLabel && opts.ctaUrl
      ? `<div style="margin:26px 0 6px;text-align:center;">
           <a href="${escapeHtml(opts.ctaUrl)}" style="display:inline-block;background:linear-gradient(135deg,#1A1A1C 0%,#2d2a26 100%);color:${accent};font-weight:700;font-size:14px;padding:13px 28px;border-radius:10px;text-decoration:none;border:1px solid ${accent};letter-spacing:0.4px;">
             ${escapeHtml(opts.ctaLabel)}
           </a>
         </div>`
      : '';

  return `
  <!DOCTYPE html>
  <html>
  <body style="margin:0;padding:0;background:#f1f5f9;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Arial,sans-serif;">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f1f5f9;padding:28px 12px;">
      <tr>
        <td align="center">
          <table role="presentation" width="620" cellpadding="0" cellspacing="0" style="max-width:620px;width:100%;background:#ffffff;border-radius:18px;overflow:hidden;box-shadow:0 16px 40px rgba(15,23,42,0.12);border:1px solid #e5dfd3;">
            <!-- Luxury Brand Bar with Official NB Logo -->
            <tr>
              <td style="background:linear-gradient(135deg,#11100E 0%,#231E17 100%);padding:20px 28px;border-bottom:1px solid rgba(197,160,89,0.35);">
                <table role="presentation" width="100%" cellpadding="0" cellspacing="0">
                  <tr>
                    <td style="vertical-align:middle;">
                      <table role="presentation" cellpadding="0" cellspacing="0">
                        <tr>
                          <td style="padding-right:12px;vertical-align:middle;">
                            <img src="cid:nb-logo" alt="NB" height="42" style="display:block;height:42px;width:auto;border-radius:8px;border:1px solid rgba(197,160,89,0.45);" />
                          </td>
                          <td style="vertical-align:middle;">
                            <div style="font-size:13px;font-weight:800;letter-spacing:1.2px;color:#ffffff;text-transform:uppercase;">NB INFRA PROJECTS LTD.</div>
                            <div style="font-size:10.5px;font-weight:600;letter-spacing:1.4px;color:${accent};text-transform:uppercase;margin-top:2px;">BUILDING TRUST SINCE 1946</div>
                          </td>
                        </tr>
                      </table>
                    </td>
                    <td align="right" style="vertical-align:middle;">
                      <span style="display:inline-block;padding:5px 11px;border-radius:999px;background:rgba(197,160,89,0.16);border:1px solid rgba(197,160,89,0.5);color:${accent};font-size:10.5px;font-weight:700;letter-spacing:0.9px;text-transform:uppercase;">${badge}</span>
                    </td>
                  </tr>
                </table>
              </td>
            </tr>
            <!-- Architectural Construction Hero Graphic -->
            <tr>
              <td style="padding:0;">${bannerHtml}</td>
            </tr>
            <!-- Headline Band -->
            <tr>
              <td style="background:#181613;padding:22px 28px;border-bottom:3px solid ${accent};">
                <h1 style="margin:0;color:#ffffff;font-size:23px;line-height:1.28;font-weight:800;letter-spacing:-0.2px;">${escapeHtml(opts.title)}</h1>
                ${
                  opts.subtitle
                    ? `<p style="margin:8px 0 0;color:#d6d3d1;font-size:14px;line-height:1.5;">${escapeHtml(opts.subtitle)}</p>`
                    : ''
                }
              </td>
            </tr>
            <tr>
              <td style="padding:26px 28px;background:#faf8f4;color:#1e293b;font-size:15px;line-height:1.65;">
                <div style="background:#ffffff;border:1px solid #e7e0d0;border-top:3px solid ${accent};border-radius:12px;padding:22px;box-shadow:0 4px 14px rgba(28,25,23,0.04);">
                  ${opts.bodyHtml}
                </div>
                ${slidesHtml}
                ${ctaHtml}
              </td>
            </tr>
            <tr>
              <td style="padding:18px 30px;background:#ffffff;border-top:1px solid #e2e8f0;text-align:center;">
                <p style="margin:0;font-size:12px;color:#64748b;">
                  ${escapeHtml(opts.footerNote || 'NB Infra Projects LTD. · Real Estate & Financial Services')}
                </p>
                <p style="margin:4px 0 0;font-size:11px;color:#94a3b8;">
                  Automated notification from NB CRM & HRMS Platform
                </p>
              </td>
            </tr>
          </table>
        </td>
      </tr>
    </table>
  </body>
  </html>`;
}

export async function sendDynamicCampaignEmail(opts: {
  to: string[];
  subject: string;
  badge?: string;
  title: string;
  subtitle?: string;
  body: string;
  bannerImageUrl?: string | null;
  slides?: DynamicEmailSlide[];
  ctaLabel?: string | null;
  ctaUrl?: string | null;
  accentColor?: string;
}) {
  const t = getTransporter();
  if (!t || opts.to.length === 0) return { sent: 0, skipped: true };
  const unique = [...new Set(opts.to.filter(Boolean))];
  if (unique.length === 0) return { sent: 0, skipped: true };
  const html = renderBrandedEmailShell({
    badge: opts.badge,
    title: opts.title,
    subtitle: opts.subtitle,
    bodyHtml: `<div style="color:#1e293b;font-size:15px;line-height:1.65;">${toHtmlBlock(opts.body)}</div>`,
    bannerImageUrl: opts.bannerImageUrl,
    slides: opts.slides,
    ctaLabel: opts.ctaLabel,
    ctaUrl: opts.ctaUrl,
    accentColor: opts.accentColor,
  });
  await t.sendMail({
    from: `"NB Infra Projects LTD." <${env.SMTP_FROM ?? env.SMTP_USER}>`,
    bcc: unique.join(', '),
    subject: opts.subject,
    html,
    attachments: nbEmailInlineAttachments(),
  });
  return { sent: unique.length, skipped: false };
}

/**
 * Gmail-style direct email with explicit To / CC / BCC support and optional branded shell.
 */
export async function sendDirectGmailEmail(opts: {
  to: string[];
  cc?: string[];
  bcc?: string[];
  subject: string;
  body: string;
  senderName?: string;
  useBrandedShell?: boolean;
}) {
  const t = getTransporter();
  const clean = (arr?: string[]) =>
    [...new Set((arr || []).map((e) => e.trim().toLowerCase()).filter((e) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e)))];
  const toList = clean(opts.to);
  const ccList = clean(opts.cc);
  const bccList = clean(opts.bcc);

  if (!t || (toList.length === 0 && ccList.length === 0 && bccList.length === 0)) {
    return { sent: 0, skipped: true };
  }

  const fromLabel = opts.senderName?.trim() || 'NB Infra Projects LTD.';
  const html = opts.useBrandedShell
    ? renderBrandedEmailShell({
        badge: 'NB DIRECT MAIL',
        title: opts.subject,
        bodyHtml: `<div style="color:#1e293b;font-size:15px;line-height:1.65;">${toHtmlBlock(opts.body)}</div>`,
      })
    : `<!DOCTYPE html>
<html><body style="margin:0;padding:16px;font-family:Arial,Helvetica,sans-serif;color:#202124;font-size:14px;line-height:1.6;background:#ffffff;">
  <div style="max-width:680px;">
    ${toHtmlBlock(opts.body)}
    <div style="margin-top:24px;padding-top:12px;border-top:1px solid #e5e7eb;font-size:12px;color:#5f6368;">
      Sent by ${escapeHtml(fromLabel)} via NB HRMS Mail
    </div>
  </div>
</body></html>`;

  await t.sendMail({
    from: `"${fromLabel}" <${env.SMTP_FROM ?? env.SMTP_USER}>`,
    ...(toList.length > 0 ? { to: toList.join(', ') } : {}),
    ...(ccList.length > 0 ? { cc: ccList.join(', ') } : {}),
    ...(bccList.length > 0 ? { bcc: bccList.join(', ') } : {}),
    subject: opts.subject,
    text: opts.body,
    html,
    ...(opts.useBrandedShell ? { attachments: nbEmailInlineAttachments() } : {}),
  });

  return { sent: toList.length + ccList.length + bccList.length, skipped: false };
}

export async function sendAccountCreatedEmail(
  to: string,
  employeeId: number,
  tempPassword: string
) {
  const t = getTransporter();
  if (!t || !to) return; // SMTP not configured or no email address — skip silently

  await t.sendMail({
    from:    `"NB Infra Projects LTD." <${env.SMTP_FROM ?? env.SMTP_USER}>`,
    to,
    subject: 'Your HRMS Account Has Been Created',
    html: renderBrandedEmailShell({
      badge: 'Account Onboarding',
      title: 'Welcome to NB HRMS & CRM',
      subtitle: 'Your employee account is ready. Use your credentials below to sign in.',
      bodyHtml: `
        <p style="margin:0 0 14px;">Your account has been created by your administrator.</p>
        <div style="background:#f8fafc;border:1px solid #e2e8f0;border-radius:10px;padding:16px;margin:12px 0;">
          <p style="margin:0 0 8px;"><strong>Employee ID:</strong> ${employeeId}</p>
          <p style="margin:0;"><strong>Temporary Password:</strong> <code style="background:#1A1A1C;color:#C4A46A;padding:3px 8px;border-radius:6px;">${escapeHtml(tempPassword)}</code></p>
        </div>
        <p style="margin:12px 0 0;font-size:13px;color:#64748b;">You will be required to change your password on first login.</p>
      `,
      ctaLabel: 'Open NB CRM Portal',
      ctaUrl: env.FRONTEND_URL,
    }),
  });
}

export async function sendPasswordResetEmail(
  to: string,
  employeeId: number,
  tempPassword: string
) {
  const t = getTransporter();
  if (!t || !to) return;

  await t.sendMail({
    from:    `"NB Infra Projects LTD." <${env.SMTP_FROM ?? env.SMTP_USER}>`,
    to,
    subject: 'Your HRMS Password Has Been Reset',
    html: renderBrandedEmailShell({
      badge: 'Security Notice',
      title: 'Password Reset',
      subtitle: 'Your password was reset by an administrator.',
      bodyHtml: `
        <div style="background:#f8fafc;border:1px solid #e2e8f0;border-radius:10px;padding:16px;margin:8px 0;">
          <p style="margin:0 0 8px;"><strong>Employee ID:</strong> ${employeeId}</p>
          <p style="margin:0;"><strong>Temporary Password:</strong> <code style="background:#1A1A1C;color:#C4A46A;padding:3px 8px;border-radius:6px;">${escapeHtml(tempPassword)}</code></p>
        </div>
        <p style="margin:12px 0 0;font-size:13px;color:#64748b;">Please log in and change your password immediately.</p>
      `,
      ctaLabel: 'Sign In Now',
      ctaUrl: env.FRONTEND_URL,
    }),
  });
}

/** Returns false when SMTP is not configured. */
export function isSmtpConfigured(): boolean {
  return !!(env.SMTP_HOST && env.SMTP_USER && env.SMTP_PASS);
}

function escapeHtml(value: string) {
  return value
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
}

function toHtmlBlock(value: string) {
  return escapeHtml(value).replace(/\n/g, '<br/>');
}

export async function sendMeetingSummaryEmail(opts: {
  to: string[];
  title: string;
  code: string;
  when: string;
  agenda: string | null;
  summary: string;
  conversation?: string | null;
  joinUrl: string;
}) {
  const t = getTransporter();
  if (!t || opts.to.length === 0) return;
  const unique = [...new Set(opts.to.filter(Boolean))];
  if (unique.length === 0) return;
  const conversation = (opts.conversation || '').trim();
  const conversationHtml = conversation
    ? conversation
        .split('\n')
        .map((line) => {
          const match = line.match(/^\[([^\]]+)\]\s+([^:]+):\s*(.*)$/);
          if (!match) return `<p style="margin:0 0 10px;line-height:1.45;">${escapeHtml(line)}</p>`;
          return `<p style="margin:0 0 12px;line-height:1.45;"><span style="color:#64748b;font-size:12px;">${escapeHtml(match[1])}</span><br/><strong>${escapeHtml(match[2])}</strong> — ${escapeHtml(match[3])}</p>`;
        })
        .join('')
    : '';
  await t.sendMail({
    from: `"NB CRM Meetings" <${env.SMTP_FROM ?? env.SMTP_USER}>`,
    to: unique.join(', '),
    subject: `Meeting summary: ${opts.title}`,
    html: `
      <div style="font-family: Arial, sans-serif; max-width: 640px; margin: 0 auto;">
        <div style="background:#1d3459;color:#fff;padding:20px 24px;">
          <h1 style="margin:0;font-size:20px;">${escapeHtml(opts.title)}</h1>
          <p style="margin:8px 0 0;opacity:.9">Code ${escapeHtml(opts.code)} · ${escapeHtml(opts.when)}</p>
        </div>
        <div style="padding:24px;background:#f8fafc;color:#1e293b;">
          ${opts.agenda ? `<p><strong>Agenda:</strong> ${escapeHtml(opts.agenda)}</p>` : ''}
          <h2 style="font-size:16px;margin:0 0 8px;">AI summary</h2>
          <div style="background:#fff;border:1px solid #e2e8f0;border-radius:8px;padding:16px;line-height:1.5;">
            ${toHtmlBlock(opts.summary)}
          </div>
          ${
            conversation
              ? `<h2 style="font-size:16px;margin:24px 0 8px;">Conversation (person &amp; time)</h2>
          <div style="background:#fff;border:1px solid #e2e8f0;border-radius:8px;padding:16px;">
            ${conversationHtml}
          </div>`
              : ''
          }
          <p style="margin-top:20px;font-size:13px;color:#64748b;">
            Replay / details: <a href="${opts.joinUrl}">${opts.joinUrl}</a>
          </p>
        </div>
      </div>
    `,
  });
}

export async function sendMeetingInviteEmail(opts: {
  to: string[];
  title: string;
  code: string;
  when: string;
  agenda: string | null;
  hostName: string;
  joinUrl: string;
}) {
  const t = getTransporter();
  if (!t || opts.to.length === 0) return;
  const unique = [...new Set(opts.to.filter(Boolean))];
  if (unique.length === 0) return;
  await t.sendMail({
    from: `"NB CRM Meetings" <${env.SMTP_FROM ?? env.SMTP_USER}>`,
    to: unique.join(', '),
    subject: `Meeting invite: ${opts.title}`,
    html: `
      <div style="font-family: Arial, sans-serif; max-width: 640px; margin: 0 auto;">
        <div style="background:#2563eb;color:#fff;padding:20px 24px;">
          <h1 style="margin:0;font-size:20px;">You're invited</h1>
          <p style="margin:8px 0 0;opacity:.9">${opts.title}</p>
        </div>
        <div style="padding:24px;background:#f8fafc;color:#1e293b;">
          <p><strong>Host:</strong> ${opts.hostName}</p>
          <p><strong>When:</strong> ${opts.when}</p>
          <p><strong>Code:</strong> ${opts.code}</p>
          ${opts.agenda ? `<p><strong>Agenda:</strong> ${opts.agenda}</p>` : ''}
          <p style="margin-top:20px;">
            <a href="${opts.joinUrl}" style="background:#2563eb;color:#fff;padding:10px 16px;border-radius:8px;text-decoration:none;">Join meeting</a>
          </p>
        </div>
      </div>
    `,
  });
}

export async function sendOtpEmail(
  to: string,
  otp: string,
  opts?: { subject?: string; heading?: string; purpose?: string },
): Promise<void> {
  const t = getTransporter();
  if (!t) {
    const err = new Error(
      'SMTP is not configured. Set SMTP_HOST, SMTP_USER, and SMTP_PASS in backend/.env',
    ) as Error & { status?: number };
    err.status = 503;
    throw err;
  }
  if (!to) return;

  const heading = opts?.heading || 'NB INFRA PROJECTS LTD';
  const purpose = opts?.purpose || 'Email verification';
  const subject = opts?.subject || 'Email verification code';

  await t.sendMail({
    from: `"NB CRM" <${env.SMTP_FROM ?? env.SMTP_USER}>`,
    to,
    subject,
    html: `
      <div style="font-family: Arial, sans-serif; max-width: 600px; margin: 0 auto; padding: 20px;">
        <div style="background: #1d3459; padding: 24px; text-align: center;">
          <h1 style="color: white; margin: 0; font-size: 22px;">${escapeHtml(heading)}</h1>
          <p style="color: rgba(255,255,255,0.85); margin: 8px 0 0;">${escapeHtml(purpose)}</p>
        </div>
        <div style="padding: 28px; background: #f8fafc;">
          <p style="font-size: 16px; color: #333;">Your one-time password (OTP) is:</p>
          <div style="background: white; border: 2px dashed #1d3459; border-radius: 8px; padding: 20px; text-align: center; margin: 20px 0;">
            <span style="font-size: 36px; font-weight: bold; color: #1d3459; letter-spacing: 8px;">${otp}</span>
          </div>
          <p style="font-size: 14px; color: #666;">Valid for <strong>5 minutes</strong>. Do not share this code.</p>
          <p style="font-size: 12px; color: #999; margin-top: 20px;">If you did not request this, ignore this email.</p>
        </div>
      </div>
    `,
  });
}

export async function sendFinserveClientOtpEmail(to: string, clientName: string, otp: string): Promise<void> {
  const t = getFinserveTransporter() || getTransporter();
  if (!t) {
    console.log(`[SMTP SIMULATED - DEV] Client Portal OTP for ${clientName} (${to}): ${otp}`);
    return;
  }
  if (!to) return;

  const sender = env.FINSERVE_SMTP_FROM || env.FINSERVE_SMTP_USER || env.SMTP_FROM || env.SMTP_USER;
  await t.sendMail({
    from: `"NB Capital" <${sender}>`,
    to,
    subject: `Your NB Capital Verification OTP: ${otp}`,
    html: `
      <div style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; max-width: 600px; margin: 0 auto; padding: 20px;">
        <div style="background: linear-gradient(135deg, #0F172A 0%, #1E293B 100%); padding: 30px; text-align: center; border-radius: 12px 12px 0 0;">
          <h1 style="color: #F59E0B; margin: 0; font-size: 24px; font-weight: 700; letter-spacing: 1px;">NB CAPITAL</h1>
          <p style="color: rgba(255,255,255,0.85); margin: 8px 0 0; font-size: 14px;">Secure Client Document & Application Portal</p>
        </div>
        <div style="padding: 32px; background: #ffffff; border: 1px solid #E2E8F0; border-top: none; border-radius: 0 0 12px 12px;">
          <p style="font-size: 15px; color: #1E293B; margin-top: 0;">Dear <strong>${escapeHtml(clientName || 'Valued Client')}</strong>,</p>
          <p style="font-size: 14px; color: #475569; line-height: 1.6;">
            We received a request to access your loan application details and upload pending documents. Please use the one-time verification code below:
          </p>
          <div style="background: #F8FAFC; border: 2px dashed #CBD5E1; border-radius: 10px; padding: 22px; text-align: center; margin: 26px 0;">
            <span style="font-size: 38px; font-weight: 800; color: #0F172A; letter-spacing: 10px; font-family: monospace;">${otp}</span>
          </div>
          <p style="font-size: 13px; color: #64748B; margin-bottom: 4px;">⏰ This code is valid for <strong>10 minutes</strong>. For your security, do not share this OTP with anyone.</p>
          <hr style="border: none; border-top: 1px solid #E2E8F0; margin: 26px 0 18px 0;" />
          <p style="font-size: 12px; color: #94A3B8; margin: 0; text-align: center;">NB Capital • Financial Services & Loan Advisory</p>
        </div>
      </div>
    `,
  });
}

export async function sendContactUsEmail(params: {
  name: string;
  email: string;
  phone?: string;
  subject?: string;
  message: string;
  ip?: string;
}): Promise<boolean> {
  const targetEmail = 'it.nbdeveloper@gmail.com';
  const t = getTransporter();
  const cleanSubject = (params.subject || '').trim() || 'New Inquiry via Contact Us';

  if (!t) {
    console.log(`[SMTP SIMULATED - DEV] Contact Us message to ${targetEmail}:`, params);
    return true;
  }

  const sender = env.SMTP_FROM || env.SMTP_USER;
  await t.sendMail({
    from: `"NB Infra Projects LTD. - Contact Desk" <${sender}>`,
    to: targetEmail,
    replyTo: params.email,
    subject: `[Contact Us] ${cleanSubject} - ${params.name}`,
    html: `
      <div style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; max-width: 600px; margin: 0 auto; padding: 20px;">
        <div style="background: linear-gradient(135deg, #0F172A 0%, #1E293B 100%); padding: 26px; text-align: center; border-radius: 12px 12px 0 0;">
          <h1 style="color: #F59E0B; margin: 0; font-size: 22px; font-weight: 700; letter-spacing: 0.5px;">NB INFRA PROJECTS LTD.</h1>
          <p style="color: rgba(255,255,255,0.85); margin: 6px 0 0; font-size: 13px;">New Contact Us Form Submission</p>
        </div>
        <div style="padding: 28px; background: #ffffff; border: 1px solid #E2E8F0; border-top: none; border-radius: 0 0 12px 12px;">
          <table style="width: 100%; border-collapse: collapse; font-size: 14px;">
            <tr>
              <td style="padding: 8px 0; color: #64748B; width: 130px; font-weight: 600;">Name:</td>
              <td style="padding: 8px 0; color: #0F172A; font-weight: 700;">${escapeHtml(params.name)}</td>
            </tr>
            <tr>
              <td style="padding: 8px 0; color: #64748B; font-weight: 600;">Email:</td>
              <td style="padding: 8px 0; color: #0F172A;"><a href="mailto:${escapeHtml(params.email)}" style="color: #2563EB; text-decoration: none;">${escapeHtml(params.email)}</a></td>
            </tr>
            <tr>
              <td style="padding: 8px 0; color: #64748B; font-weight: 600;">Phone:</td>
              <td style="padding: 8px 0; color: #0F172A;">${escapeHtml(params.phone || 'Not provided')}</td>
            </tr>
            <tr>
              <td style="padding: 8px 0; color: #64748B; font-weight: 600;">Subject:</td>
              <td style="padding: 8px 0; color: #0F172A; font-weight: 600;">${escapeHtml(cleanSubject)}</td>
            </tr>
            ${params.ip ? `<tr><td style="padding: 8px 0; color: #64748B; font-weight: 600;">Client IP:</td><td style="padding: 8px 0; color: #64748B;">${escapeHtml(params.ip)}</td></tr>` : ''}
          </table>

          <div style="margin-top: 20px; padding: 16px; background: #F8FAFC; border-left: 4px solid #F59E0B; border-radius: 6px;">
            <p style="margin: 0 0 6px 0; font-size: 12px; font-weight: 700; text-transform: uppercase; color: #64748B; letter-spacing: 0.5px;">Message:</p>
            <p style="margin: 0; font-size: 14px; line-height: 1.6; color: #1E293B; white-space: pre-wrap;">${escapeHtml(params.message)}</p>
          </div>

          <hr style="border: none; border-top: 1px solid #E2E8F0; margin: 24px 0 16px 0;" />
          <p style="font-size: 11px; color: #94A3B8; margin: 0; text-align: center;">
            This email was sent from the public Contact Us form at NB Infra Projects LTD. portal.
          </p>
        </div>
      </div>
    `,
  });
  return true;
}

export interface SupportTicketEmailParams {
  ticketId: string;
  ticketNo: string;
  title: string;
  description: string;
  raisedByName: string;
  raisedByCode?: string | null;
  department?: string | null;
  designation?: string | null;
  createdAt?: Date;
  status: string;
  etaAt?: Date | null;
  remarks?: string | null;
  photoUrl?: string | null;
}

export async function sendSupportTicketNotificationEmail(params: {
  to: string | string[];
  isHandler: boolean;
  action: 'CREATED' | 'IN_REVIEW' | 'RESOLVED' | 'CONFIRMED' | 'DENIED' | 'FORCE_CLOSED';
  ticket: SupportTicketEmailParams;
}): Promise<boolean> {
  const recipients = (Array.isArray(params.to) ? params.to : [params.to])
    .map((e) => (e || '').trim())
    .filter((e) => e.length > 3 && e.includes('@'));

  if (recipients.length === 0) return false;

  const t = getTransporter();
  const ticket = params.ticket;
  const baseUrl = (env.FRONTEND_URL || 'http://localhost:3000').replace(/\/+$/, '');
  const ticketUrl = `${baseUrl}/support/${ticket.ticketId}`;

  // Subject and Badge determination
  let subject = '';
  let badgeText = ticket.status;
  let badgeColor = '#2563EB'; // Blue
  let headerMessage = '';

  switch (params.action) {
    case 'CREATED':
      badgeText = 'OPEN';
      badgeColor = '#2563EB';
      if (params.isHandler) {
        subject = `[IT Support] New Ticket #${ticket.ticketNo}: ${ticket.title}`;
        headerMessage = 'A new IT Support ticket has been raised and assigned to your queue.';
      } else {
        subject = `[IT Support] Ticket Received: #${ticket.ticketNo} - ${ticket.title}`;
        headerMessage = 'Your support ticket has been received by the IT helpdesk. Our team is reviewing it.';
      }
      break;

    case 'IN_REVIEW':
      badgeText = 'IN REVIEW';
      badgeColor = '#D97706';
      subject = `[IT Support] Ticket #${ticket.ticketNo} In Review`;
      headerMessage = 'IT Support has initiated review of your ticket and scheduled an estimated resolution time.';
      break;

    case 'RESOLVED':
      badgeText = 'RESOLVED';
      badgeColor = '#059669';
      subject = `[IT Support] Ticket #${ticket.ticketNo} Resolved — Please Confirm`;
      headerMessage = 'IT Support has resolved your issue. Please test and confirm resolution in the app.';
      break;

    case 'CONFIRMED':
      badgeText = 'CLOSED';
      badgeColor = '#475569';
      subject = `[IT Support] Ticket #${ticket.ticketNo} Closed (Confirmed)`;
      headerMessage = 'The employee confirmed the resolution and the ticket is now formally closed.';
      break;

    case 'DENIED':
      badgeText = 'REOPENED';
      badgeColor = '#DC2626';
      subject = `[IT Support] Ticket #${ticket.ticketNo} Denied by User`;
      headerMessage = 'The employee indicated the issue persists and sent the ticket back for further IT review.';
      break;

    case 'FORCE_CLOSED':
      badgeText = 'FORCE CLOSED';
      badgeColor = '#475569';
      subject = `[IT Support] Ticket #${ticket.ticketNo} Closed by IT`;
      headerMessage = 'Your ticket was force closed by the IT administration team.';
      break;
  }

  if (!t) {
    console.log(`[SMTP SIMULATED - DEV] Support ticket email (${params.action}) to ${recipients.join(', ')}:`, {
      subject,
      ticketNo: ticket.ticketNo,
      ticketUrl,
    });
    return true;
  }

  const sender = env.SMTP_FROM || env.SMTP_USER;
  const etaFormatted = ticket.etaAt
    ? new Date(ticket.etaAt).toLocaleString('en-IN', {
        timeZone: 'Asia/Kolkata',
        dateStyle: 'medium',
        timeStyle: 'short',
      })
    : null;

  const html = `
    <div style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; max-width: 620px; margin: 0 auto; padding: 20px; color: #1E293B;">
      <div style="background: linear-gradient(135deg, #0F172A 0%, #1E293B 100%); padding: 24px 28px; text-align: left; border-radius: 12px 12px 0 0;">
        <div style="display: flex; justify-content: space-between; align-items: center;">
          <h1 style="color: #F59E0B; margin: 0; font-size: 20px; font-weight: 700; letter-spacing: 0.5px;">NB INFRA PROJECTS LTD.</h1>
        </div>
        <div style="margin-top: 10px;">
          <span style="display: inline-block; padding: 4px 10px; font-size: 11px; font-weight: 700; color: #ffffff; background-color: ${badgeColor}; border-radius: 9999px; text-transform: uppercase; letter-spacing: 0.5px;">
            ${badgeText}
          </span>
          <span style="color: #94A3B8; font-size: 13px; margin-left: 10px; font-weight: 600;">#${escapeHtml(ticket.ticketNo)}</span>
        </div>
      </div>

      <div style="padding: 26px 28px; background: #ffffff; border: 1px solid #E2E8F0; border-top: none; border-radius: 0 0 12px 12px;">
        <p style="margin: 0 0 18px 0; font-size: 14px; line-height: 1.5; color: #334155;">
          ${escapeHtml(headerMessage)}
        </p>

        <table style="width: 100%; border-collapse: collapse; margin-bottom: 20px; font-size: 13px;">
          <tr>
            <td style="padding: 7px 0; color: #64748B; width: 130px; font-weight: 600;">Title:</td>
            <td style="padding: 7px 0; color: #0F172A; font-weight: 700;">${escapeHtml(ticket.title)}</td>
          </tr>
          <tr>
            <td style="padding: 7px 0; color: #64748B; font-weight: 600;">Raised By:</td>
            <td style="padding: 7px 0; color: #0F172A; font-weight: 600;">
              ${escapeHtml(ticket.raisedByName)}${ticket.raisedByCode ? ` (${escapeHtml(ticket.raisedByCode)})` : ''}
            </td>
          </tr>
          ${ticket.department ? `
          <tr>
            <td style="padding: 7px 0; color: #64748B; font-weight: 600;">Department:</td>
            <td style="padding: 7px 0; color: #0F172A;">${escapeHtml(ticket.department)}</td>
          </tr>` : ''}
          ${etaFormatted ? `
          <tr>
            <td style="padding: 7px 0; color: #D97706; font-weight: 600;">ETA for Resolution:</td>
            <td style="padding: 7px 0; color: #D97706; font-weight: 700;">${escapeHtml(etaFormatted)}</td>
          </tr>` : ''}
        </table>

        <div style="margin: 16px 0; padding: 14px 16px; background: #F8FAFC; border-left: 4px solid #F59E0B; border-radius: 6px;">
          <p style="margin: 0 0 4px 0; font-size: 11px; font-weight: 700; text-transform: uppercase; color: #64748B; letter-spacing: 0.5px;">Ticket Description:</p>
          <p style="margin: 0; font-size: 13px; line-height: 1.6; color: #1E293B; white-space: pre-wrap;">${escapeHtml(ticket.description)}</p>
        </div>

        ${ticket.remarks ? `
        <div style="margin: 16px 0; padding: 14px 16px; background: #FEF3C7; border-left: 4px solid #D97706; border-radius: 6px;">
          <p style="margin: 0 0 4px 0; font-size: 11px; font-weight: 700; text-transform: uppercase; color: #92400E; letter-spacing: 0.5px;">Latest Remarks / Notes:</p>
          <p style="margin: 0; font-size: 13px; line-height: 1.6; color: #78350F; white-space: pre-wrap;">${escapeHtml(ticket.remarks)}</p>
        </div>` : ''}

        ${ticket.photoUrl ? `
        <p style="font-size: 12px; margin: 12px 0; color: #64748B;">
          📎 Attachment: <a href="${escapeHtml(ticket.photoUrl)}" target="_blank" style="color: #2563EB; text-decoration: underline;">View attached screenshot/photo</a>
        </p>` : ''}

        <div style="margin: 26px 0 10px 0; text-align: center;">
          <a href="${ticketUrl}" target="_blank" style="display: inline-block; padding: 12px 28px; background-color: #0F172A; color: #F59E0B; text-decoration: none; font-size: 14px; font-weight: 700; border-radius: 8px; letter-spacing: 0.3px; box-shadow: 0 2px 4px rgba(0,0,0,0.1);">
            View Ticket in HRMS &rarr;
          </a>
        </div>

        <hr style="border: none; border-top: 1px solid #E2E8F0; margin: 24px 0 14px 0;" />
        <p style="font-size: 11px; color: #94A3B8; margin: 0; text-align: center;">
          This is an automated notification from NB Infra Projects LTD. IT Helpdesk.
        </p>
      </div>
    </div>
  `;

  try {
    await t.sendMail({
      from: `"NB Infra Projects LTD. - IT Support" <${sender}>`,
      to: recipients.join(', '),
      subject,
      html,
    });
    return true;
  } catch (err) {
    console.error('[SUPPORT EMAIL ERROR]', err);
    return false;
  }
}

export async function sendVendorQuotationInviteEmail(
  to: string,
  opts: { prNumber: string; link: string; projectName?: string | null },
): Promise<void> {
  const t = getTransporter();
  if (!t) {
    console.log(`[SMTP SIMULATED - DEV] Vendor quote invite ${opts.prNumber} → ${to}: ${opts.link}`);
    return;
  }
  if (!to) return;
  await t.sendMail({
    from: `"NB CRM" <${env.SMTP_FROM ?? env.SMTP_USER}>`,
    to,
    subject: `Quotation request ${opts.prNumber} — submit your rates`,
    html: `
      <div style="font-family: Arial, sans-serif; max-width: 600px; margin: 0 auto; padding: 20px;">
        <div style="background: #1e3a5f; padding: 24px; text-align: center;">
          <h1 style="color: white; margin: 0; font-size: 20px;">Quotation request</h1>
          <p style="color: rgba(255,255,255,0.85); margin: 8px 0 0;">${escapeHtml(opts.prNumber)}</p>
        </div>
        <div style="padding: 24px; background: #f8fafc;">
          <p style="color:#333;">You are invited to submit a quotation${opts.projectName ? ` for <strong>${escapeHtml(opts.projectName)}</strong>` : ''}.</p>
          <p style="color:#555; font-size: 14px;">Open the secure link, verify your email with OTP, then enter your rates.</p>
          <p style="margin-top:20px; text-align:center;">
            <a href="${escapeHtml(opts.link)}" style="background:#1e3a5f;color:#fff;padding:12px 20px;border-radius:8px;text-decoration:none;font-weight:700;">Open quotation form</a>
          </p>
          <p style="font-size:12px;color:#888;margin-top:20px;word-break:break-all;">Or copy: ${escapeHtml(opts.link)}</p>
        </div>
      </div>
    `,
  });
}

export async function sendBirthdayWishEmail(
  to: string,
  opts: { name: string; age?: number | null },
): Promise<void> {
  const t = getTransporter();
  if (!t) {
    console.log(`[SMTP SIMULATED - DEV] Birthday wish → ${to} name=${opts.name}`);
    return;
  }
  if (!to) return;
  const ageLine =
    opts.age != null
      ? `<p style="margin:0 0 12px;font-size:15px;color:#334155;line-height:1.5;">Wishing you a wonderful year ahead as you turn <strong>${opts.age}</strong>!</p>`
      : `<p style="margin:0 0 12px;font-size:15px;color:#334155;line-height:1.5;">Wishing you a wonderful year ahead!</p>`;

  const logoPath = resolveNbLogoPath();
  const attachments = logoPath
    ? [
        {
          filename: 'nb-logo.png',
          path: logoPath,
          cid: BIRTHDAY_LOGO_CID,
          contentDisposition: 'inline' as const,
          contentType: 'image/png',
        },
      ]
    : undefined;

  await t.sendMail({
    from: `"Rahul Prajapati | NB" <${env.SMTP_FROM ?? env.SMTP_USER}>`,
    to,
    subject: `Happy Birthday, ${opts.name}! 🎂`,
    html: `
      <div style="font-family: Arial, Helvetica, sans-serif; max-width: 560px; margin: 0 auto; padding: 20px;">
        <div style="background: linear-gradient(135deg, #0f766e, #1e3a5f); padding: 28px; text-align: center; border-radius: 12px 12px 0 0;">
          <div style="font-size: 40px; line-height: 1;">🎉</div>
          <h1 style="color: white; margin: 12px 0 0; font-size: 24px;">Happy Birthday!</h1>
        </div>
        <div style="padding: 28px 24px 24px; background: #ffffff; border: 1px solid #e2e8f0; border-top: 0; border-radius: 0 0 12px 12px;">
          <p style="margin:0 0 14px;font-size:16px;color:#0f172a;">Dear <strong>${escapeHtml(opts.name)}</strong>,</p>
          <p style="margin:0 0 12px;font-size:15px;color:#334155;line-height:1.55;">The entire NB family wishes you a very Happy Birthday. May your day be filled with joy, good health, and success.</p>
          ${ageLine}
          ${birthdaySignatureHtml()}
        </div>
      </div>
    `,
    attachments,
  });
}

export async function sendVendorQuotationConfirmationEmail(
  to: string,
  opts: {
    prNumber: string;
    quotationNo: string;
    vendorName: string;
    finalAmount: number;
    lines: Array<{ itemName: string; qty: number; rate: number; amount: number }>;
  },
): Promise<void> {
  const t = getTransporter();
  if (!t) {
    console.log(
      `[SMTP SIMULATED - DEV] Quote confirmation ${opts.quotationNo} → ${to} final=${opts.finalAmount}`,
    );
    return;
  }
  if (!to) return;
  const rows = opts.lines
    .map(
      (l) =>
        `<tr>
          <td style="padding:6px;border-bottom:1px solid #e2e8f0;">${escapeHtml(l.itemName)}</td>
          <td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;">${l.qty}</td>
          <td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;">${l.rate}</td>
          <td style="padding:6px;border-bottom:1px solid #e2e8f0;text-align:right;">${l.amount}</td>
        </tr>`,
    )
    .join('');
  await t.sendMail({
    from: `"NB CRM" <${env.SMTP_FROM ?? env.SMTP_USER}>`,
    to,
    subject: `Quotation ${opts.quotationNo} received — ${opts.prNumber}`,
    html: `
      <div style="font-family: Arial, sans-serif; max-width: 640px; margin: 0 auto; padding: 20px;">
        <div style="background: #0f766e; padding: 20px; text-align: center;">
          <h1 style="color: white; margin: 0; font-size: 20px;">Quotation received</h1>
        </div>
        <div style="padding: 24px; background: #f8fafc;">
          <p>Dear <strong>${escapeHtml(opts.vendorName)}</strong>,</p>
          <p>We received your quotation <strong>${escapeHtml(opts.quotationNo)}</strong> for <strong>${escapeHtml(opts.prNumber)}</strong>.</p>
          <table style="width:100%;border-collapse:collapse;margin:16px 0;background:#fff;">
            <thead>
              <tr style="background:#e2e8f0;">
                <th style="padding:6px;text-align:left;">Item</th>
                <th style="padding:6px;text-align:right;">Qty</th>
                <th style="padding:6px;text-align:right;">Rate</th>
                <th style="padding:6px;text-align:right;">Amount</th>
              </tr>
            </thead>
            <tbody>${rows}</tbody>
          </table>
          <p style="font-size:16px;font-weight:700;">Final amount: ₹ ${opts.finalAmount.toFixed(2)}</p>
          <p style="font-size:13px;color:#666;">Our team will review your quotation on the comparison sheet. You will be contacted if selected.</p>
        </div>
      </div>
    `,
  });
}
