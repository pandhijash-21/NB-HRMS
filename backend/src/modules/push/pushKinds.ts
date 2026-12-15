/** Module keys used in NotificationPreference.modules JSON. */
export const PUSH_MODULES = [
  'leave',
  'support',
  'reimbursement',
  'crm',
  'announce',
  'visitor',
  'task',
  'purchase',
  'punch',
  'payment',
  'profile',
  'meet',
  'chat',
  'hr',
  'erp',
  'tracking',
] as const;

export type PushModule = (typeof PUSH_MODULES)[number];

/** Kinds that bypass quiet hours (urgent / time-sensitive). */
export const URGENT_PUSH_KINDS = new Set([
  'visitor',
  'visitor_checkin',
  'visitor_expected',
  'voice_call',
  'meet_call',
  'meet',
  'chat_message',
  /** Self-test from /api/push/test — must not be suppressed by quiet hours. */
  'push_test',
]);

/** Map notification `kind` → preference module key. */
export function kindToModule(kind: string): PushModule {
  const k = String(kind || '').toLowerCase();
  if (k === 'leave' || k === 'wfh' || k === 'lwp' || k === 'absence') return 'leave';
  if (k === 'support') return 'support';
  if (k === 'reimbursement') return 'reimbursement';
  if (k.startsWith('crm') || k === 'crm_lead') return 'crm';
  if (k === 'announce' || k === 'broadcast') return 'announce';
  if (k.startsWith('visitor')) return 'visitor';
  if (k === 'task' || k.startsWith('task_')) return 'task';
  if (k === 'purchase' || k.startsWith('purchase_')) return 'purchase';
  if (k === 'punch' || k === 'punch_reminder') return 'punch';
  if (k === 'payment' || k === 'payment_due') return 'payment';
  if (k === 'profile') return 'profile';
  if (k === 'meet' || k === 'voice_call' || k === 'meet_call') return 'meet';
  if (k === 'chat' || k.startsWith('chat_')) return 'chat';
  if (k === 'salary' || k.startsWith('salary_') || k === 'payslip' || k === 'letter' || k.startsWith('letter_') || k === 'recruitment' || k.startsWith('recruitment_')) return 'hr';
  if (k.startsWith('erp_') || k === 'boq' || k === 'work_order' || k === 'dpr' || k === 'tender') return 'erp';
  if (k.startsWith('tracking')) return 'tracking';
  return 'announce';
}

export const DEFAULT_MODULE_PREFS: Record<PushModule, boolean> = {
  leave: true,
  support: true,
  reimbursement: true,
  crm: true,
  announce: true,
  visitor: true,
  task: true,
  purchase: true,
  punch: true,
  payment: true,
  profile: true,
  meet: true,
  chat: true,
  hr: true,
  erp: true,
  tracking: true,
};

/** Lock-screen safe body for CRM (no phone / PII). */
export function sanitizeCrmPushBody(fullBody: string, kind: string): string {
  if (kindToModule(kind) !== 'crm') return fullBody;
  return 'A new lead requires your attention';
}
