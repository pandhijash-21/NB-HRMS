export type NotifyChannel = 'inbox' | 'push' | 'email';

export type CatalogKey =
  | 'leave_approval'
  | 'leave_decision'
  | 'leave_absence'
  | 'support_lifecycle'
  | 'reimbursement_approval'
  | 'crm_lead'
  | 'announce'
  | 'profile_change'
  | 'visitor_host'
  | 'task_assigned'
  | 'purchase_request'
  | 'punch_reminder'
  | 'payment_due'
  | 'meet_invite'
  | 'tracking_location_unavailable';

/** Map runtime notification `kind` → catalog key. */
export function kindToCatalogKey(kind: string): CatalogKey | null {
  const k = String(kind || '').toLowerCase();
  if (k === 'leave' || k === 'wfh') {
    // generic leave kinds — treat as decision unless title hints approval
    return 'leave_decision';
  }
  if (k === 'lwp' || k === 'absence') return 'leave_absence';
  if (k === 'support') return 'support_lifecycle';
  if (k === 'reimbursement') return 'reimbursement_approval';
  if (k.startsWith('crm') || k === 'crm_lead') return 'crm_lead';
  if (k === 'announce' || k === 'broadcast') return 'announce';
  if (k === 'profile') return 'profile_change';
  if (k.startsWith('visitor')) return 'visitor_host';
  if (k === 'task' || k.startsWith('task_')) return 'task_assigned';
  if (k === 'purchase' || k.startsWith('purchase_')) return 'purchase_request';
  if (k === 'punch' || k.includes('punch')) return 'punch_reminder';
  if (k === 'payment' || k.includes('payment')) return 'payment_due';
  if (k === 'meet' || k === 'voice_call' || k === 'meet_call') return 'meet_invite';
  if (k.includes('location_unavailable') || k === 'tracking_location_unavailable') {
    return 'tracking_location_unavailable';
  }
  return null;
}

/** Map catalog / kind → RBAC module for recipient filtering. */
export function catalogRequiredModule(key: CatalogKey | null, fallbackKind?: string): string | null {
  switch (key) {
    case 'leave_approval':
    case 'leave_decision':
    case 'leave_absence':
      return 'LEAVE';
    case 'support_lifecycle':
      return 'SUPPORT';
    case 'reimbursement_approval':
      return 'REIMBURSEMENTS';
    case 'crm_lead':
    case 'payment_due':
      return 'CRM';
    case 'profile_change':
      return 'USER_MGMT';
    case 'task_assigned':
      return 'TASKS';
    case 'purchase_request':
      return 'PURCHASE';
    case 'punch_reminder':
      return 'ATTENDANCE';
    case 'meet_invite':
      return 'MEETINGS';
    case 'tracking_location_unavailable':
      return 'TRACKING';
    case 'visitor_host':
    case 'announce':
      return null;
    default:
      break;
  }
  // Fallback via pushKinds module mapping
  const k = String(fallbackKind || '').toLowerCase();
  if (k.startsWith('crm')) return 'CRM';
  if (k === 'leave' || k === 'wfh') return 'LEAVE';
  return null;
}
