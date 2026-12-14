/**
 * Canonical permission module catalog (hierarchy + sort).
 * Keys for existing modules must stay stable for role_permissions rows.
 */

export type CatalogModule = {
  key: string;
  name: string;
  category: 'HRMS' | 'CRM' | 'ERP' | 'COLLABORATION' | 'SYSTEM';
  description?: string;
  parentKey?: string | null;
  isFeature?: boolean;
  sortOrder?: number;
};

const f = (
  key: string,
  name: string,
  category: CatalogModule['category'],
  parentKey: string,
  sortOrder: number,
  description?: string,
): CatalogModule => ({
  key,
  name,
  category,
  parentKey,
  isFeature: true,
  sortOrder,
  ...(description ? { description } : {}),
});

const m = (
  key: string,
  name: string,
  category: CatalogModule['category'],
  sortOrder: number,
  description?: string,
): CatalogModule => ({
  key,
  name,
  category,
  parentKey: null,
  isFeature: false,
  sortOrder,
  ...(description ? { description } : {}),
});

export const MODULES: CatalogModule[] = [
  // ── HRMS · Profile / workforce ───────────────────────────────────────────
  m('PERSONAL_INFO', 'Profile › General & Workforce', 'HRMS', 10),
  f('PROFILE_GENERAL', 'Profile › General', 'HRMS', 'PERSONAL_INFO', 11),
  f('PROFILE_PERSONAL', 'Profile › Personal', 'HRMS', 'PERSONAL_INFO', 12),
  f('PROFILE_ADDRESS', 'Profile › Address', 'HRMS', 'PERSONAL_INFO', 13),
  f('PROFILE_OTHER', 'Profile › Other', 'HRMS', 'PERSONAL_INFO', 14),
  f('PROFILE_FAMILY', 'Profile › Family', 'HRMS', 'PERSONAL_INFO', 15),
  f('EDUCATION', 'Profile › Academic', 'HRMS', 'PERSONAL_INFO', 16),
  f('EXPERIENCE', 'Profile › Experience', 'HRMS', 'PERSONAL_INFO', 17),
  f('DOCUMENTS', 'Profile › Documents', 'HRMS', 'PERSONAL_INFO', 18),
  f('BANK_DETAILS', 'Profile › Bank', 'HRMS', 'PERSONAL_INFO', 19),
  f('SALARY', 'Profile › Salary', 'HRMS', 'PERSONAL_INFO', 20),
  f('PROFILE_ATTENDANCE', 'Profile › Attendance', 'HRMS', 'PERSONAL_INFO', 21),

  // ── HRMS · Leave ─────────────────────────────────────────────────────────
  m('LEAVE', 'Leave Management', 'HRMS', 30, 'Parent access for leave applications, approvals, and settings.'),
  f('LEAVE_APPLY', 'Leave › Apply', 'HRMS', 'LEAVE', 31, 'Submit leave / WFH applications for self.'),
  f('LEAVE_APPROVE', 'Leave › Approve', 'HRMS', 'LEAVE', 32, 'Recommend or approve leave applications in the workflow.'),
  f('LEAVE_SETTINGS', 'Leave › Settings', 'HRMS', 'LEAVE', 33, 'Configure leave types, credits, and admin leave settings.'),
  f('LEAVE_BALANCE_ADJUST', 'Leave › Balance Adjust', 'HRMS', 'LEAVE', 34, 'Manually adjust employee leave balances.'),

  // ── HRMS · Attendance ────────────────────────────────────────────────────
  m('ATTENDANCE', 'Attendance Management', 'HRMS', 40, 'Parent access for punching, admin attendance, and locations.'),
  f('ATTENDANCE_PUNCH', 'Attendance › Punch', 'HRMS', 'ATTENDANCE', 41, 'Punch in/out from the attendance module.'),
  f('ATTENDANCE_ADMIN', 'Attendance › Admin', 'HRMS', 'ATTENDANCE', 42, 'View and manage attendance records for others.'),
  f('ATTENDANCE_LOCATIONS', 'Attendance › Locations', 'HRMS', 'ATTENDANCE', 43, 'Create, archive, and restore geofenced attendance locations.'),
  f('ATTENDANCE_REPORTS', 'Attendance › Reports', 'HRMS', 'ATTENDANCE', 44, 'Export and view attendance reports.'),

  // ── HRMS · Other top-level ───────────────────────────────────────────────
  m('PAYROLL', 'Payroll Processing', 'HRMS', 50),
  m('REIMBURSEMENTS', 'Reimbursements', 'HRMS', 55),
  m('RECRUITMENT', 'Recruitment & ATS', 'HRMS', 60),
  m('REPORTS', 'Reports & Analytics', 'HRMS', 65),
  m('USER_MGMT', 'User Management', 'HRMS', 70),
  m('ROLE_MGMT', 'Roles & Permission Matrix', 'HRMS', 75),
  m('FIELD_MGMT', 'Configurations & Lookups', 'HRMS', 80),
  m('REPOSITORY', 'Company Repository', 'HRMS', 85),
  m('GOOGLE_EARTH', 'NB Earth', 'HRMS', 90),
  m('TRACKING', 'Live Tracking & Trips', 'HRMS', 95),
  m('ADMIN_STORAGE', 'Storage & Document Quotas', 'HRMS', 100),
  m('AUDIT', 'Audit Logs', 'HRMS', 105),

  // ── HRMS · Visitor Desk ──────────────────────────────────────────────────
  m('VISITOR_DESK', 'Front Desk · Visitors & Couriers', 'HRMS', 110, 'Parent access for the Front Desk Visitor Terminal (check-in, ledger, couriers).'),
  f('DESK_CHECKIN', 'Desk › Check-In', 'HRMS', 'VISITOR_DESK', 111, 'Create / complete visitor check-in from the desk.'),
  f('DESK_CHECKOUT', 'Desk › Check-Out (legacy)', 'HRMS', 'VISITOR_DESK', 112, 'Legacy permission. Checkout recording is retired; kept for RBAC compatibility only.'),
  f('DESK_PREREGISTER', 'Desk › Schedule Visitor', 'HRMS', 'VISITOR_DESK', 113, 'Schedule expected visits with date/time; generates an entry code and WhatsApp notification.'),
  f('DESK_SCANNER', 'Desk › Scanner (legacy)', 'HRMS', 'VISITOR_DESK', 114, 'Legacy permission. QR scanner is retired; kept for RBAC compatibility only.'),
  f('DESK_SCANNER_LINK', 'Desk › Scanner Link (legacy)', 'HRMS', 'VISITOR_DESK', 115, 'Legacy permission. Scanner links are retired; kept for RBAC compatibility only.'),
  f('DESK_BUILDINGS', 'Desk › Buildings', 'HRMS', 'VISITOR_DESK', 116, 'Manage visitor buildings, operators, and geofence links.'),
  f('DESK_CP_TRANSFER', 'Desk › CP Transfer', 'HRMS', 'VISITOR_DESK', 117, 'Transfer a CP customer to another Channel Partner from the desk.'),
  f('DESK_COURIER', 'Desk › Courier', 'HRMS', 'VISITOR_DESK', 118, 'Log and manage courier packages at the desk.'),
  f('DESK_EVACUATION', 'Desk › Evacuation (legacy)', 'HRMS', 'VISITOR_DESK', 119, 'Legacy permission. Evacuation roll-call is retired; kept for RBAC compatibility only.'),
  f('DESK_MEMBERS', 'Desk › Members', 'HRMS', 'VISITOR_DESK', 120, 'Set total members (and names) checking in with a visitor.'),
  f('DESK_MANAGE', 'Desk › Manage Visitors', 'HRMS', 'VISITOR_DESK', 121, 'Edit any visitor field, cancel/reschedule expected visits, and resend entry codes.'),

  // ── HRMS · Business Diary ────────────────────────────────────────────────
  m('BUSINESS_DIARY', 'Business Diary', 'HRMS', 125, 'Parent access for Business Diary inbox, records, and Excel import/export.'),
  f(
    'BUSINESS_DIARY_VIEW_ALL',
    'Business Diary › View All',
    'HRMS',
    'BUSINESS_DIARY',
    126,
    'View every Business Diary record (Admin / Reception). Without this, users only see assigned or self-created rows.',
  ),
  f(
    'BUSINESS_DIARY_MANAGE',
    'Business Diary › Manage',
    'HRMS',
    'BUSINESS_DIARY',
    127,
    'Create/edit/delete any record, share visitors into the diary, and run Excel import/export.',
  ),

  // ── ERP ──────────────────────────────────────────────────────────────────
  m('PROJECTS', 'Projects & Sites', 'ERP', 10),
  f('PROJECTS_TEAM', 'Projects › Team', 'ERP', 'PROJECTS', 11),
  f('PROJECTS_SITES', 'Projects › Sites', 'ERP', 'PROJECTS', 12),

  m('WORK_ORDERS', 'Work Orders', 'ERP', 20),
  f('WORK_ORDERS_APPROVE', 'Work Orders › Approve', 'ERP', 'WORK_ORDERS', 21),

  m('DPR', 'Daily Progress Reports (DPR)', 'ERP', 30),
  f('DPR_SUBMIT', 'DPR › Submit', 'ERP', 'DPR', 31),
  f('DPR_APPROVE', 'DPR › Approve', 'ERP', 'DPR', 32),

  m('STORE', 'Store & Inventory', 'ERP', 40),
  f('STORE_ISSUES', 'Store › Issues', 'ERP', 'STORE', 41),
  f('STORE_RECEIPTS', 'Store › Receipts', 'ERP', 'STORE', 42),

  m('BOQ', 'Bill of Quantities (BOQ)', 'ERP', 50),
  m('TENDERS', 'Tenders & Bidding', 'ERP', 60),
  f('TENDERS_BID', 'Tenders › Bid', 'ERP', 'TENDERS', 61),
  m('TENDER_APPLICATIONS', 'Tender Applications', 'ERP', 65),
  m('CONTRACTORS', 'Vendors', 'ERP', 70),

  m('PURCHASE', 'Purchase', 'ERP', 80),
  f('PURCHASE_PR', 'Purchase › PR', 'ERP', 'PURCHASE', 81),
  f('PURCHASE_PO', 'Purchase › PO', 'ERP', 'PURCHASE', 82),
  f('PURCHASE_QUOTATION', 'Purchase › Quotation', 'ERP', 'PURCHASE', 83),
  f('PURCHASE_CONFIG', 'Purchase › Config', 'ERP', 'PURCHASE', 84),

  m('ERP_CONFIGURATIONS', 'ERP Configurations', 'ERP', 90),
  f('ERP_MASTER_DATA', 'ERP › Master Data', 'ERP', 'ERP_CONFIGURATIONS', 91),
  f('ERP_LOOKUPS', 'ERP › Lookups', 'ERP', 'ERP_CONFIGURATIONS', 92),

  // ── Collaboration ────────────────────────────────────────────────────────
  m('TASKS', 'Tasks & Projects Hub', 'COLLABORATION', 10),
  f('TASKS_ASSIGN', 'Tasks › Assign', 'COLLABORATION', 'TASKS', 11),
  f('TASKS_ADMIN', 'Tasks › Admin', 'COLLABORATION', 'TASKS', 12),

  m('CHAT', 'Chat & Collaboration', 'COLLABORATION', 20),
  f('CHAT_GROUPS', 'Chat › Groups', 'COLLABORATION', 'CHAT', 21),
  f('CHAT_DIRECT', 'Chat › Direct', 'COLLABORATION', 'CHAT', 22),

  m('MEETINGS', 'Meetings & Video Calls', 'COLLABORATION', 30),
  f('MEETINGS_HOST', 'Meetings › Host', 'COLLABORATION', 'MEETINGS', 31),
  f('MEETINGS_SCHEDULE', 'Meetings › Schedule', 'COLLABORATION', 'MEETINGS', 32),

  m('ORG_TREE', 'Org Chart & Tree', 'COLLABORATION', 40),
  m('SUPPORT', 'IT Support Tickets', 'COLLABORATION', 50),
  f('SUPPORT_ASSIGN', 'Support › Assign', 'COLLABORATION', 'SUPPORT', 51),
  f('SUPPORT_ADMIN', 'Support › Admin', 'COLLABORATION', 'SUPPORT', 52),

  // ── CRM ──────────────────────────────────────────────────────────────────
  m('CRM', 'Pre-Sales & Leads', 'CRM', 10),
  f('CRM_PRE_SALES', 'Pre-Sales (Nav)', 'CRM', 'CRM', 11),
  f('CRM_DASHBOARD', 'Analytics Dashboard', 'CRM', 'CRM', 12),
  f('CRM_HEADERS', 'Pipeline Stages & Headers', 'CRM', 'CRM', 13),
  f('CRM_SALES', 'Sales Management', 'CRM', 'CRM', 14),
  f('CRM_VISITOR_DESK', 'Visitor Check-In Desk', 'CRM', 'CRM', 15),
  f('CRM_POST_SALES', 'Post-Sales & Bookings', 'CRM', 'CRM', 16),
  f('CRM_SETTINGS', 'Settings & Integrations', 'CRM', 'CRM', 17),
  f('CRM_BIN', 'Recycle Bin', 'CRM', 'CRM', 18),
  f('CRM_LEAD_TRANSFER', 'Allow Transfer Leads', 'CRM', 'CRM', 19),
  f('CRM_VIEW_PHONE_NUMBERS', 'Allow See Full Phone Numbers', 'CRM', 'CRM', 20),
  f('CRM_PARTNERS', 'NB Hub Partners', 'CRM', 'CRM', 21),
  f('CRM_COMMISSION_APPROVE', 'Approve Sales Commissions', 'CRM', 'CRM', 22, 'Optional override allowing non-HR/non-SystemAdmin roles to approve assigned salesperson deal commissions (disabled by default).'),

  // FIN CRM (NB Capital) — top-level suite siblings under CRM category
  m('FIN_CRM_PRE_SALES', 'NB Capital · Pre-Sales', 'CRM', 30),
  m('FIN_CRM_DASHBOARD', 'NB Capital · Dashboard', 'CRM', 31),
  m('FIN_CRM_HEADERS', 'NB Capital · Headers', 'CRM', 32),
  m('FIN_CRM_SALES', 'NB Capital · Sales', 'CRM', 33),
  m('FIN_CRM_POST_SALES', 'NB Capital · Post-Sales', 'CRM', 34),
  m('FIN_CRM_SETTINGS', 'NB Capital · Settings', 'CRM', 35),
  m('FIN_CRM_BIN', 'NB Capital · Recycle Bin', 'CRM', 36),
];

export const MODULE_KEYS = MODULES.map((mod) => mod.key);

export type CatalogTreeNode = CatalogModule & { children: CatalogTreeNode[] };

/** Group catalog into category → parent → feature tree for admin UI. */
export function buildCatalogTree(modules: CatalogModule[] = MODULES): {
  categories: Array<{ category: string; modules: CatalogTreeNode[] }>;
} {
  const byCategory = new Map<string, CatalogModule[]>();
  for (const mod of modules) {
    const list = byCategory.get(mod.category) ?? [];
    list.push(mod);
    byCategory.set(mod.category, list);
  }

  const categoryOrder = ['HRMS', 'CRM', 'ERP', 'COLLABORATION', 'SYSTEM'];
  const categories = [...byCategory.keys()].sort((a, b) => {
    const ia = categoryOrder.indexOf(a);
    const ib = categoryOrder.indexOf(b);
    return (ia < 0 ? 999 : ia) - (ib < 0 ? 999 : ib) || a.localeCompare(b);
  });

  return {
    categories: categories.map((category) => {
      const rows = (byCategory.get(category) ?? []).slice().sort(
        (a, b) => (a.sortOrder ?? 0) - (b.sortOrder ?? 0) || a.name.localeCompare(b.name),
      );
      const roots = rows.filter((r) => !r.parentKey && !r.isFeature);
      const features = rows.filter((r) => r.isFeature || r.parentKey);
      const childrenByParent = new Map<string, CatalogTreeNode[]>();
      for (const feat of features) {
        const parent = feat.parentKey ?? '';
        const node: CatalogTreeNode = { ...feat, children: [] };
        const list = childrenByParent.get(parent) ?? [];
        list.push(node);
        childrenByParent.set(parent, list);
      }
      const modulesTree: CatalogTreeNode[] = roots.map((root) => ({
        ...root,
        children: (childrenByParent.get(root.key) ?? []).sort(
          (a, b) => (a.sortOrder ?? 0) - (b.sortOrder ?? 0) || a.name.localeCompare(b.name),
        ),
      }));
      // Orphan features (parent missing) — attach at category root
      for (const [parentKey, kids] of childrenByParent) {
        if (!roots.some((r) => r.key === parentKey) && parentKey) {
          for (const kid of kids) modulesTree.push(kid);
        }
      }
      return { category, modules: modulesTree };
    }),
  };
}
