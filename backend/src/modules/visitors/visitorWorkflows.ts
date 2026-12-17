export type VisitorWorkflowMode =
  | 'DIRECT_CLIENT'
  | 'REGISTERED_CP'
  | 'UNREGISTERED_CP'
  | 'CP_CUSTOMER'
  | 'VENDOR_OTHER';

export type PartnerRoleType = 'CP' | 'CA' | 'DSA';

export interface VisitorTypeWorkflowConfig {
  code: string;
  label: string;
  isActive: boolean;
  sortOrder: number;
  workflowMode: VisitorWorkflowMode;
  partnerRole?: PartnerRoleType | null;
  requiresCompanyClient: boolean;
  requiresAssignedStaff: boolean;
  showHubCpPicker: boolean;
  showReferringCpPicker: boolean;
  isUnregisteredCp: boolean;
  autoDetectPartner: boolean;
  requiresCustomText: boolean;
  createsLeadOnCheckIn: boolean;
  syncsLeadToHub: boolean;
  allowsCpTransfer: boolean;
  showInPublicForm: boolean;
}

export const DEFAULT_VISITOR_WORKFLOWS: VisitorTypeWorkflowConfig[] = [
  {
    code: 'VISITOR',
    label: 'Visitor',
    isActive: true,
    sortOrder: 1,
    workflowMode: 'DIRECT_CLIENT',
    partnerRole: null,
    requiresCompanyClient: false,
    requiresAssignedStaff: false,
    showHubCpPicker: false,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    autoDetectPartner: false,
    requiresCustomText: false,
    createsLeadOnCheckIn: false,
    syncsLeadToHub: false,
    allowsCpTransfer: false,
    showInPublicForm: true,
  },
  {
    code: 'CP',
    label: 'CP',
    isActive: true,
    sortOrder: 2,
    workflowMode: 'REGISTERED_CP',
    partnerRole: 'CP',
    requiresCompanyClient: false,
    requiresAssignedStaff: false,
    showHubCpPicker: true,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    autoDetectPartner: true,
    requiresCustomText: false,
    createsLeadOnCheckIn: true,
    syncsLeadToHub: true,
    allowsCpTransfer: false,
    showInPublicForm: true,
  },
  {
    code: 'CA',
    label: 'CA',
    isActive: true,
    sortOrder: 3,
    workflowMode: 'REGISTERED_CP',
    partnerRole: 'CA',
    requiresCompanyClient: false,
    requiresAssignedStaff: false,
    showHubCpPicker: true,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    autoDetectPartner: true,
    requiresCustomText: false,
    createsLeadOnCheckIn: true,
    syncsLeadToHub: true,
    allowsCpTransfer: false,
    showInPublicForm: true,
  },
  {
    code: 'DSA',
    label: 'DSA',
    isActive: true,
    sortOrder: 4,
    workflowMode: 'REGISTERED_CP',
    partnerRole: 'DSA',
    requiresCompanyClient: false,
    requiresAssignedStaff: false,
    showHubCpPicker: true,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    autoDetectPartner: true,
    requiresCustomText: false,
    createsLeadOnCheckIn: true,
    syncsLeadToHub: true,
    allowsCpTransfer: false,
    showInPublicForm: true,
  },
  {
    code: 'CP_CUSTOMER',
    label: 'CP Customer',
    isActive: true,
    sortOrder: 5,
    workflowMode: 'CP_CUSTOMER',
    partnerRole: 'CP',
    requiresCompanyClient: false,
    requiresAssignedStaff: true,
    showHubCpPicker: false,
    showReferringCpPicker: true,
    isUnregisteredCp: false,
    autoDetectPartner: true,
    requiresCustomText: false,
    createsLeadOnCheckIn: true,
    syncsLeadToHub: true,
    allowsCpTransfer: true,
    showInPublicForm: true,
  },
  {
    code: 'CA_CUSTOMER',
    label: 'CA Customer',
    isActive: true,
    sortOrder: 6,
    workflowMode: 'CP_CUSTOMER',
    partnerRole: 'CA',
    requiresCompanyClient: false,
    requiresAssignedStaff: true,
    showHubCpPicker: false,
    showReferringCpPicker: true,
    isUnregisteredCp: false,
    autoDetectPartner: true,
    requiresCustomText: false,
    createsLeadOnCheckIn: true,
    syncsLeadToHub: true,
    allowsCpTransfer: true,
    showInPublicForm: true,
  },
  {
    code: 'DSA_CUSTOMER',
    label: 'DSA Customer',
    isActive: true,
    sortOrder: 7,
    workflowMode: 'CP_CUSTOMER',
    partnerRole: 'DSA',
    requiresCompanyClient: false,
    requiresAssignedStaff: true,
    showHubCpPicker: false,
    showReferringCpPicker: true,
    isUnregisteredCp: false,
    autoDetectPartner: true,
    requiresCustomText: false,
    createsLeadOnCheckIn: true,
    syncsLeadToHub: true,
    allowsCpTransfer: true,
    showInPublicForm: true,
  },
  {
    code: 'DIRECT_CLIENT',
    label: 'Direct Client',
    isActive: true,
    sortOrder: 8,
    workflowMode: 'DIRECT_CLIENT',
    partnerRole: null,
    requiresCompanyClient: false,
    requiresAssignedStaff: false,
    showHubCpPicker: false,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    autoDetectPartner: false,
    requiresCustomText: false,
    createsLeadOnCheckIn: false,
    syncsLeadToHub: false,
    allowsCpTransfer: false,
    showInPublicForm: true,
  },
  {
    code: 'OTHER',
    label: 'Other',
    isActive: true,
    sortOrder: 9,
    workflowMode: 'VENDOR_OTHER',
    partnerRole: null,
    requiresCompanyClient: false,
    requiresAssignedStaff: false,
    showHubCpPicker: false,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    autoDetectPartner: false,
    requiresCustomText: true,
    createsLeadOnCheckIn: false,
    syncsLeadToHub: false,
    allowsCpTransfer: false,
    showInPublicForm: true,
  },
  // Legacy backward-compatible aliases (inactive in dropdowns, retained for historical records)
  {
    code: 'CLIENT',
    label: 'Client / Customer',
    isActive: false,
    sortOrder: 101,
    workflowMode: 'DIRECT_CLIENT',
    partnerRole: null,
    requiresCompanyClient: false,
    requiresAssignedStaff: false,
    showHubCpPicker: false,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    autoDetectPartner: false,
    requiresCustomText: false,
    createsLeadOnCheckIn: false,
    syncsLeadToHub: false,
    allowsCpTransfer: false,
    showInPublicForm: false,
  },
  {
    code: 'CHANNEL_PARTNER',
    label: 'Channel Partner (Hub)',
    isActive: false,
    sortOrder: 102,
    workflowMode: 'REGISTERED_CP',
    partnerRole: 'CP',
    requiresCompanyClient: false,
    requiresAssignedStaff: false,
    showHubCpPicker: true,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    autoDetectPartner: true,
    requiresCustomText: false,
    createsLeadOnCheckIn: true,
    syncsLeadToHub: true,
    allowsCpTransfer: false,
    showInPublicForm: false,
  },
  {
    code: 'VISITOR_CP',
    label: 'Visitor CP (Unregistered)',
    isActive: true,
    sortOrder: 10,
    workflowMode: 'UNREGISTERED_CP',
    partnerRole: 'CP',
    requiresCompanyClient: true,
    requiresAssignedStaff: false,
    showHubCpPicker: false,
    showReferringCpPicker: false,
    isUnregisteredCp: true,
    autoDetectPartner: false,
    requiresCustomText: false,
    createsLeadOnCheckIn: false,
    syncsLeadToHub: false,
    allowsCpTransfer: false,
    showInPublicForm: true,
  },
  {
    code: 'VISITOR_CA',
    label: 'Visitor CA (Unregistered)',
    isActive: true,
    sortOrder: 11,
    workflowMode: 'UNREGISTERED_CP',
    partnerRole: 'CA',
    requiresCompanyClient: true,
    requiresAssignedStaff: false,
    showHubCpPicker: false,
    showReferringCpPicker: false,
    isUnregisteredCp: true,
    autoDetectPartner: false,
    requiresCustomText: false,
    createsLeadOnCheckIn: false,
    syncsLeadToHub: false,
    allowsCpTransfer: false,
    showInPublicForm: true,
  },
  {
    code: 'VISITOR_DSA',
    label: 'Visitor DSA (Unregistered)',
    isActive: true,
    sortOrder: 12,
    workflowMode: 'UNREGISTERED_CP',
    partnerRole: 'DSA',
    requiresCompanyClient: true,
    requiresAssignedStaff: false,
    showHubCpPicker: false,
    showReferringCpPicker: false,
    isUnregisteredCp: true,
    autoDetectPartner: false,
    requiresCustomText: false,
    createsLeadOnCheckIn: false,
    syncsLeadToHub: false,
    allowsCpTransfer: false,
    showInPublicForm: true,
  },
  {
    code: 'VENDOR',
    label: 'Vendor / Partner',
    isActive: false,
    sortOrder: 104,
    workflowMode: 'VENDOR_OTHER',
    partnerRole: null,
    requiresCompanyClient: false,
    requiresAssignedStaff: false,
    showHubCpPicker: false,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    autoDetectPartner: false,
    requiresCustomText: false,
    createsLeadOnCheckIn: false,
    syncsLeadToHub: false,
    allowsCpTransfer: false,
    showInPublicForm: false,
  },
  {
    code: 'GUEST',
    label: 'Personal Guest',
    isActive: false,
    sortOrder: 105,
    workflowMode: 'VENDOR_OTHER',
    partnerRole: null,
    requiresCompanyClient: false,
    requiresAssignedStaff: false,
    showHubCpPicker: false,
    showReferringCpPicker: false,
    isUnregisteredCp: false,
    autoDetectPartner: false,
    requiresCustomText: false,
    createsLeadOnCheckIn: false,
    syncsLeadToHub: false,
    allowsCpTransfer: false,
    showInPublicForm: false,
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

  const rawRole = String(raw?.partnerRole ?? def?.partnerRole ?? '').trim().toUpperCase();
  const partnerRole: PartnerRoleType | null =
    rawRole === 'CP' || rawRole === 'CA' || rawRole === 'DSA' ? rawRole : null;

  return {
    code,
    label: String(raw?.label || def?.label || code).trim(),
    isActive: typeof raw?.isActive === 'boolean' ? raw.isActive : (def?.isActive ?? true),
    sortOrder: Number.isFinite(Number(raw?.sortOrder)) ? Number(raw.sortOrder) : (def?.sortOrder ?? fallbackIndex + 1),
    workflowMode,
    partnerRole,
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
    autoDetectPartner:
      typeof raw?.autoDetectPartner === 'boolean'
        ? raw.autoDetectPartner
        : (def?.autoDetectPartner ?? false),
    requiresCustomText:
      typeof raw?.requiresCustomText === 'boolean'
        ? raw.requiresCustomText
        : (def?.requiresCustomText ?? false),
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

  const LEGACY_INACTIVE = new Set(['CLIENT', 'CHANNEL_PARTNER', 'VENDOR', 'GUEST']);
  if (Array.isArray(lookupRows)) {
    for (let i = 0; i < lookupRows.length; i++) {
      const r = lookupRows[i];
      const code = String(r.code || '').trim().toUpperCase();
      if (!code) continue;
      const existing = byCode.get(code);
      if (existing) {
        existing.label = r.label || existing.label;
        if (!LEGACY_INACTIVE.has(code)) {
          if (typeof r.isActive === 'boolean') existing.isActive = r.isActive;
          if (typeof r.sortOrder === 'number') existing.sortOrder = r.sortOrder;
        }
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
      partnerRole: null,
      requiresCompanyClient: false,
      requiresAssignedStaff: false,
      showHubCpPicker: false,
      showReferringCpPicker: false,
      isUnregisteredCp: false,
      autoDetectPartner: false,
      requiresCustomText: false,
      createsLeadOnCheckIn: false,
      syncsLeadToHub: false,
      allowsCpTransfer: false,
      showInPublicForm: true,
    }
  );
}
