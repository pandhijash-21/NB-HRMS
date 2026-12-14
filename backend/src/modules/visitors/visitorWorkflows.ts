export type VisitorWorkflowMode =
  | 'DIRECT_CLIENT'
  | 'REGISTERED_CP'
  | 'UNREGISTERED_CP'
  | 'CP_CUSTOMER'
  | 'VENDOR_OTHER';

export interface VisitorTypeWorkflowConfig {
  code: string;
  label: string;
  isActive: boolean;
  sortOrder: number;
  workflowMode: VisitorWorkflowMode;
  requiresCompanyClient: boolean;
  requiresAssignedStaff: boolean;
  showHubCpPicker: boolean;
  showReferringCpPicker: boolean;
  isUnregisteredCp: boolean;
  createsLeadOnCheckIn: boolean;
  syncsLeadToHub: boolean;
  allowsCpTransfer: boolean;
  showInPublicForm: boolean;
}

export const DEFAULT_VISITOR_WORKFLOWS: VisitorTypeWorkflowConfig[] = [
  {
    code: 'CLIENT',
    label: 'Client / Customer',
    isActive: true,
    sortOrder: 1,
    workflowMode: 'DIRECT_CLIENT',
    requiresCompanyClient: false,
    requiresAssignedStaff: false,
    showHubCpPicker: false,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    createsLeadOnCheckIn: false,
    syncsLeadToHub: false,
    allowsCpTransfer: false,
    showInPublicForm: true,
  },
  {
    code: 'CHANNEL_PARTNER',
    label: 'Channel Partner (Hub)',
    isActive: true,
    sortOrder: 2,
    workflowMode: 'REGISTERED_CP',
    requiresCompanyClient: true,
    requiresAssignedStaff: true,
    showHubCpPicker: true,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    createsLeadOnCheckIn: true,
    syncsLeadToHub: true,
    allowsCpTransfer: true,
    showInPublicForm: true,
  },
  {
    code: 'DSA',
    label: 'DSA',
    isActive: true,
    sortOrder: 3,
    workflowMode: 'VENDOR_OTHER',
    requiresCompanyClient: true,
    requiresAssignedStaff: false,
    showHubCpPicker: false,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    createsLeadOnCheckIn: false,
    syncsLeadToHub: false,
    allowsCpTransfer: false,
    showInPublicForm: true,
  },
  {
    code: 'VISITOR_CP',
    label: 'Visitor CP (Unregistered)',
    isActive: true,
    sortOrder: 4,
    workflowMode: 'UNREGISTERED_CP',
    requiresCompanyClient: true,
    requiresAssignedStaff: true,
    showHubCpPicker: false,
    showReferringCpPicker: false,
    isUnregisteredCp: true,
    createsLeadOnCheckIn: false,
    syncsLeadToHub: false,
    allowsCpTransfer: false,
    showInPublicForm: true,
  },
  {
    code: 'CP_CUSTOMER',
    label: 'CP Customer',
    isActive: true,
    sortOrder: 5,
    workflowMode: 'CP_CUSTOMER',
    requiresCompanyClient: false,
    requiresAssignedStaff: false,
    showHubCpPicker: false,
    showReferringCpPicker: true,
    isUnregisteredCp: false,
    createsLeadOnCheckIn: true,
    syncsLeadToHub: true,
    allowsCpTransfer: true,
    showInPublicForm: false,
  },
  {
    code: 'VENDOR',
    label: 'Vendor / Partner',
    isActive: true,
    sortOrder: 6,
    workflowMode: 'VENDOR_OTHER',
    requiresCompanyClient: false,
    requiresAssignedStaff: false,
    showHubCpPicker: false,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    createsLeadOnCheckIn: false,
    syncsLeadToHub: false,
    allowsCpTransfer: false,
    showInPublicForm: true,
  },
  {
    code: 'GUEST',
    label: 'Personal Guest',
    isActive: true,
    sortOrder: 7,
    workflowMode: 'VENDOR_OTHER',
    requiresCompanyClient: false,
    requiresAssignedStaff: false,
    showHubCpPicker: false,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    createsLeadOnCheckIn: false,
    syncsLeadToHub: false,
    allowsCpTransfer: false,
    showInPublicForm: true,
  },
  {
    code: 'OTHER',
    label: 'Other',
    isActive: true,
    sortOrder: 8,
    workflowMode: 'VENDOR_OTHER',
    requiresCompanyClient: false,
    requiresAssignedStaff: false,
    showHubCpPicker: false,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    createsLeadOnCheckIn: false,
    syncsLeadToHub: false,
    allowsCpTransfer: false,
    showInPublicForm: true,
  },
];

const VALID_MODES = new Set<VisitorWorkflowMode>([
  'DIRECT_CLIENT',
  'REGISTERED_CP',
  'UNREGISTERED_CP',
  'CP_CUSTOMER',
  'VENDOR_OTHER',
]);

export function normalizeWorkflowItem(raw: any, fallbackIndex = 0): VisitorTypeWorkflowConfig | null {
  const code = String(raw?.code || '')
    .trim()
    .toUpperCase()
    .replace(/\s+/g, '_');
  if (!code) return null;

  const def = DEFAULT_VISITOR_WORKFLOWS.find((d) => d.code === code);
  const rawMode = String(raw?.workflowMode || def?.workflowMode || 'VENDOR_OTHER').toUpperCase() as VisitorWorkflowMode;
  const workflowMode: VisitorWorkflowMode = VALID_MODES.has(rawMode) ? rawMode : 'VENDOR_OTHER';

  return {
    code,
    label: String(raw?.label || def?.label || code).trim(),
    isActive: raw?.isActive !== false,
    sortOrder: Number.isFinite(Number(raw?.sortOrder)) ? Number(raw.sortOrder) : (def?.sortOrder ?? fallbackIndex + 1),
    workflowMode,
    requiresCompanyClient:
      typeof raw?.requiresCompanyClient === 'boolean'
        ? raw.requiresCompanyClient
        : (def?.requiresCompanyClient ?? false),
    requiresAssignedStaff:
      typeof raw?.requiresAssignedStaff === 'boolean'
        ? raw.requiresAssignedStaff
        : (def?.requiresAssignedStaff ?? false),
    showHubCpPicker:
      typeof raw?.showHubCpPicker === 'boolean'
        ? raw.showHubCpPicker
        : (def?.showHubCpPicker ?? false),
    showReferringCpPicker:
      typeof raw?.showReferringCpPicker === 'boolean'
        ? raw.showReferringCpPicker
        : (def?.showReferringCpPicker ?? false),
    isUnregisteredCp:
      typeof raw?.isUnregisteredCp === 'boolean'
        ? raw.isUnregisteredCp
        : (def?.isUnregisteredCp ?? false),
    createsLeadOnCheckIn:
      typeof raw?.createsLeadOnCheckIn === 'boolean'
        ? raw.createsLeadOnCheckIn
        : (def?.createsLeadOnCheckIn ?? false),
    syncsLeadToHub:
      typeof raw?.syncsLeadToHub === 'boolean'
        ? raw.syncsLeadToHub
        : (def?.syncsLeadToHub ?? false),
    allowsCpTransfer:
      typeof raw?.allowsCpTransfer === 'boolean'
        ? raw.allowsCpTransfer
        : (def?.allowsCpTransfer ?? false),
    showInPublicForm:
      typeof raw?.showInPublicForm === 'boolean'
        ? raw.showInPublicForm
        : (def?.showInPublicForm ?? true),
  };
}

export function mergeVisitorWorkflows(
  storedWorkflows: unknown,
  lookupRows?: Array<{ code: string; label: string; isActive?: boolean; sortOrder?: number }>,
): VisitorTypeWorkflowConfig[] {
  const byCode = new Map<string, VisitorTypeWorkflowConfig>();

  for (const def of DEFAULT_VISITOR_WORKFLOWS) {
    byCode.set(def.code, { ...def });
  }

  if (Array.isArray(lookupRows)) {
    for (let i = 0; i < lookupRows.length; i++) {
      const r = lookupRows[i];
      const code = String(r.code || '').trim().toUpperCase();
      if (!code) continue;
      const existing = byCode.get(code);
      if (existing) {
        existing.label = r.label || existing.label;
        if (typeof r.isActive === 'boolean') existing.isActive = r.isActive;
        if (typeof r.sortOrder === 'number') existing.sortOrder = r.sortOrder;
      } else {
        const norm = normalizeWorkflowItem(r, i + 20);
        if (norm) byCode.set(norm.code, norm);
      }
    }
  }

  if (Array.isArray(storedWorkflows)) {
    for (let i = 0; i < storedWorkflows.length; i++) {
      const norm = normalizeWorkflowItem(storedWorkflows[i], i);
      if (norm) {
        byCode.set(norm.code, norm);
      }
    }
  }

  return Array.from(byCode.values()).sort((a, b) =>
    a.sortOrder !== b.sortOrder ? a.sortOrder - b.sortOrder : a.label.localeCompare(b.label),
  );
}

export function resolveWorkflowForType(
  workflows: VisitorTypeWorkflowConfig[],
  visitorType?: string | null,
): VisitorTypeWorkflowConfig {
  const code = String(visitorType || 'CLIENT').trim().toUpperCase();
  return (
    workflows.find((w) => w.code.toUpperCase() === code) ||
    DEFAULT_VISITOR_WORKFLOWS.find((w) => w.code === code) || {
      code,
      label: code,
      isActive: true,
      sortOrder: 99,
      workflowMode: 'VENDOR_OTHER',
      requiresCompanyClient: false,
      requiresAssignedStaff: false,
      showHubCpPicker: false,
      showReferringCpPicker: false,
      isUnregisteredCp: false,
      createsLeadOnCheckIn: false,
      syncsLeadToHub: false,
      allowsCpTransfer: false,
      showInPublicForm: true,
    }
  );
}
