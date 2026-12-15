/**
 * Shared personalization & default template helpers for Visitor Desk
 * WhatsApp & Email notifications (global defaults + per-building overrides).
 */

export interface VisitorMessageTemplates {
  whatsappCheckInEnabled: boolean;
  whatsappCheckInTemplate: string;
  whatsappScheduleEnabled: boolean;
  whatsappScheduleTemplate: string;
  emailCheckInEnabled: boolean;
  emailCheckInSubject: string;
  emailCheckInBody: string;
  emailScheduleEnabled: boolean;
  emailScheduleSubject: string;
  emailScheduleBody: string;
}

export interface VisitorMessageTemplateVars {
  visitorName?: string | null;
  phone?: string | null;
  email?: string | null;
  visitorType?: string | null;
  companyName?: string | null;
  clientName?: string | null;
  buildingName?: string | null;
  gateName?: string | null;
  buildingAddress?: string | null;
  hostName?: string | null;
  handledByName?: string | null;
  purpose?: string | null;
  passNumber?: string | null;
  entryCode?: string | null;
  scheduledTime?: string | null;
  checkInTime?: string | null;
}

export const VISITOR_TEMPLATE_PLACEHOLDERS: Array<{ token: string; description: string }> = [
  { token: '{{visitorName}}', description: 'Visitor full name' },
  { token: '{{phone}}', description: 'Visitor mobile number' },
  { token: '{{visitorType}}', description: 'Visitor type (CP, CA, DSA, Visitor...)' },
  { token: '{{companyName}}', description: 'Company / firm name' },
  { token: '{{clientName}}', description: 'Client name (for CP/CA/DSA Customer)' },
  { token: '{{buildingName}}', description: 'Building / site name' },
  { token: '{{gateName}}', description: 'Gate / reception desk' },
  { token: '{{buildingAddress}}', description: 'Building address' },
  { token: '{{hostName}}', description: 'To Meet (primary host)' },
  { token: '{{handledByName}}', description: 'Handled by sales person' },
  { token: '{{purpose}}', description: 'Purpose of visit' },
  { token: '{{passNumber}}', description: 'Visitor pass number' },
  { token: '{{entryCode}}', description: '6-character scheduled entry code' },
  { token: '{{scheduledTime}}', description: 'Scheduled date & time (IST)' },
  { token: '{{checkInTime}}', description: 'Check-in time (IST)' },
];

export const DEFAULT_VISITOR_MESSAGE_TEMPLATES: VisitorMessageTemplates = {
  whatsappCheckInEnabled: true,
  whatsappCheckInTemplate:
    'Welcome to *{{buildingName}}*, {{visitorName}}!\n' +
    'You are checked in at {{gateName}} to meet *{{hostName}}* ({{purpose}}).\n' +
    'Pass No: *{{passNumber}}*\n' +
    'We wish you a pleasant visit with NB Since 1946.',
  whatsappScheduleEnabled: true,
  whatsappScheduleTemplate:
    '*NB Visitor Desk — Visit Scheduled*\n' +
    'Hi {{visitorName}}, your visit at *{{buildingName}}* with *{{hostName}}* is scheduled for {{scheduledTime}}.\n' +
    'Your Express Entry Code: *{{entryCode}}*\n' +
    'At reception ({{gateName}}), scan the Self Check-IN QR and choose "I have a code".\n' +
    'Note: Early check-in opens 1 hour before your scheduled time and remains valid for the rest of the day (IST).',
  emailCheckInEnabled: true,
  emailCheckInSubject: 'Welcome to {{buildingName}} — Your Visitor Pass ({{passNumber}})',
  emailCheckInBody:
    'Warm welcome, {{visitorName}}! Your check-in at {{buildingName}} ({{gateName}}) is confirmed. {{hostName}} has been notified of your arrival.',
  emailScheduleEnabled: true,
  emailScheduleSubject: 'Scheduled Visit & Entry Code {{entryCode}} — {{buildingName}}',
  emailScheduleBody:
    'Hi {{visitorName}}, your upcoming visit to {{buildingName}} is confirmed. Present the 6-character Express Entry Code below at {{gateName}} (early check-in opens 1 hour before your slot).',
};

export function normalizeVisitorMessageTemplates(raw: unknown): VisitorMessageTemplates {
  const src = raw && typeof raw === 'object' ? (raw as Record<string, unknown>) : {};
  const strOr = (val: unknown, fallback: string) =>
    typeof val === 'string' && val.trim().length > 0 ? val : fallback;
  const boolOr = (val: unknown, fallback: boolean) =>
    typeof val === 'boolean' ? val : fallback;

  return {
    whatsappCheckInEnabled: boolOr(
      src.whatsappCheckInEnabled,
      DEFAULT_VISITOR_MESSAGE_TEMPLATES.whatsappCheckInEnabled,
    ),
    whatsappCheckInTemplate: strOr(
      src.whatsappCheckInTemplate,
      DEFAULT_VISITOR_MESSAGE_TEMPLATES.whatsappCheckInTemplate,
    ),
    whatsappScheduleEnabled: boolOr(
      src.whatsappScheduleEnabled,
      DEFAULT_VISITOR_MESSAGE_TEMPLATES.whatsappScheduleEnabled,
    ),
    whatsappScheduleTemplate: strOr(
      src.whatsappScheduleTemplate,
      DEFAULT_VISITOR_MESSAGE_TEMPLATES.whatsappScheduleTemplate,
    ),
    emailCheckInEnabled: boolOr(
      src.emailCheckInEnabled,
      DEFAULT_VISITOR_MESSAGE_TEMPLATES.emailCheckInEnabled,
    ),
    emailCheckInSubject: strOr(
      src.emailCheckInSubject,
      DEFAULT_VISITOR_MESSAGE_TEMPLATES.emailCheckInSubject,
    ),
    emailCheckInBody: strOr(
      src.emailCheckInBody,
      DEFAULT_VISITOR_MESSAGE_TEMPLATES.emailCheckInBody,
    ),
    emailScheduleEnabled: boolOr(
      src.emailScheduleEnabled,
      DEFAULT_VISITOR_MESSAGE_TEMPLATES.emailScheduleEnabled,
    ),
    emailScheduleSubject: strOr(
      src.emailScheduleSubject,
      DEFAULT_VISITOR_MESSAGE_TEMPLATES.emailScheduleSubject,
    ),
    emailScheduleBody: strOr(
      src.emailScheduleBody,
      DEFAULT_VISITOR_MESSAGE_TEMPLATES.emailScheduleBody,
    ),
  };
}

export function renderVisitorTemplate(
  template: string,
  vars: VisitorMessageTemplateVars,
): string {
  const map: Record<string, string> = {
    visitorName: String(vars.visitorName || 'Guest').trim(),
    phone: String(vars.phone || '').trim(),
    email: String(vars.email || '').trim(),
    visitorType: String(vars.visitorType || 'Visitor').trim(),
    companyName: String(vars.companyName || '').trim(),
    clientName: String(vars.clientName || '').trim(),
    buildingName: String(vars.buildingName || 'NB Since 1946').trim(),
    gateName: String(vars.gateName || 'Reception').trim(),
    buildingAddress: String(vars.buildingAddress || '').trim(),
    hostName: String(vars.hostName || 'our team').trim(),
    handledByName: String(vars.handledByName || vars.hostName || 'our team').trim(),
    purpose: String(vars.purpose || 'Visit').trim(),
    passNumber: String(vars.passNumber || '').trim(),
    entryCode: String(vars.entryCode || '').trim(),
    scheduledTime: String(vars.scheduledTime || '').trim(),
    checkInTime: String(vars.checkInTime || '').trim(),
  };

  return template.replace(/\{\{\s*([a-zA-Z0-9_]+)\s*\}\}/g, (_match, key: string) => {
    return Object.prototype.hasOwnProperty.call(map, key) ? map[key] : '';
  });
}
