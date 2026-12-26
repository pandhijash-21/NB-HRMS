// RBAC Permissions logic ported from Next.js `frontend/lib/auth/permissions.ts`.
typedef PermissionMap = Map<String, List<String>>;

class Permissions {
  Permissions._();

  static bool hasPermission(
    PermissionMap? perms,
    String module,
    String action,
  ) {
    if (perms == null) return false;
    return perms[module]?.contains(action) ?? false;
  }

  /// Fine-grained feature key with parent-module fallback (backward compatible).
  static bool hasFeatureOrParent(
    PermissionMap? perms,
    String feature,
    String parent,
    String action,
  ) {
    return hasPermission(perms, feature, action) ||
        hasPermission(perms, parent, action);
  }

  /// True if any of [features] or [parent] grants [action].
  static bool hasAnyFeatureOrParent(
    PermissionMap? perms,
    List<String> features,
    String parent,
    String action,
  ) {
    for (final f in features) {
      if (hasPermission(perms, f, action)) return true;
    }
    return hasPermission(perms, parent, action);
  }

  static bool canViewOwnWorkforce(
    PermissionMap? perms,
    String? employeeViewScope,
  ) {
    return employeeViewScope == 'SELF' && hasPermission(perms, 'PERSONAL_INFO', 'READ');
  }

  static bool canViewWorkforce(
    PermissionMap? perms,
    String? employeeViewScope, [
    String? role,
  ]) {
    // Company Admin / Superadmin always administer workforce. Org-matrix
    // PERSONAL_INFO can lag behind a fresh login JWT and must not 403 them.
    if (isAdmin(role)) return true;

    return employeeViewScope == 'INSTITUTE' ||
        employeeViewScope == 'UNIVERSITY';
  }

  static bool canEditOwnWorkforce(
    PermissionMap? perms,
    String? employeeViewScope,
  ) {
    return canViewOwnWorkforce(perms, employeeViewScope) &&
        hasPermission(perms, 'PERSONAL_INFO', 'WRITE');
  }

  static bool canEditWorkforce(
    PermissionMap? perms,
    String? employeeViewScope,
  ) {
    return canViewWorkforce(perms, employeeViewScope) &&
        hasPermission(perms, 'PERSONAL_INFO', 'WRITE');
  }

  /// Can open the admin portal (management modules - not employee self-service).
  static bool canAccessAdminPortal(
    PermissionMap? perms,
    String? employeeViewScope, [
    String? role,
  ]) {
    if (isSuperAdmin(role)) return true;
    if (perms == null || perms.isEmpty) {
      if (isSystemAdmin(role)) return false;
    }

    final hasManagementModule = hasPermission(perms, 'USER_MGMT', 'READ') ||
        hasPermission(perms, 'ROLE_MGMT', 'READ') ||
        hasPermission(perms, 'SALARY', 'READ') ||
        hasPermission(perms, 'PAYROLL', 'READ') ||
        hasPermission(perms, 'REPORTS', 'READ') ||
        hasPermission(perms, 'FIELD_MGMT', 'READ') ||
        hasPermission(perms, 'LEAVE', 'APPROVE') ||
        hasPermission(perms, 'GOOGLE_EARTH', 'READ');

    // Tenant System Admin: portal only when Superadmin granted a management module
    if (isSystemAdmin(role)) return hasManagementModule;

    if (canViewWorkforce(perms, employeeViewScope, role)) return true;
    if (perms == null || perms.isEmpty) return false;

    if (hasManagementModule) return true;

    // Self-service employees (Staff): personal/leave/attendance access uses the employee portal
    if (employeeViewScope == 'SELF' || employeeViewScope == 'NONE') {
      return false;
    }

    return hasPermission(perms, 'ATTENDANCE', 'READ') ||
        hasPermission(perms, 'LEAVE', 'WRITE') ||
        hasPermission(perms, 'PERSONAL_INFO', 'WRITE');
  }

  static bool canManageNotificationAdmin(PermissionMap? perms, [String? role]) {
    if (isAdmin(role)) return true;
    return hasPermission(perms, 'NOTIFICATION_ADMIN', 'READ') ||
        hasPermission(perms, 'NOTIFICATION_ADMIN', 'WRITE') ||
        hasFeatureOrParent(perms, 'NOTIFICATION_ADMIN', 'FIELD_MGMT', 'READ');
  }

  static bool canWriteNotificationAdmin(PermissionMap? perms, [String? role]) {
    if (isAdmin(role)) return true;
    return hasPermission(perms, 'NOTIFICATION_ADMIN', 'WRITE') ||
        hasFeatureOrParent(perms, 'NOTIFICATION_ADMIN', 'FIELD_MGMT', 'WRITE');
  }

  static bool canApproveLeave(PermissionMap? perms) {
    return hasFeatureOrParent(perms, 'LEAVE_APPROVE', 'LEAVE', 'APPROVE') ||
        hasFeatureOrParent(perms, 'LEAVE_APPROVE', 'LEAVE', 'WRITE');
  }

  static bool isSuperAdmin(String? role) {
    final r = (role ?? '').toUpperCase().replaceAll(RegExp(r'[\s_-]+'), '');
    return r == 'SUPERADMIN';
  }

  static bool isSystemAdmin(String? role) {
    final r = (role ?? '').toUpperCase().replaceAll(RegExp(r'[\s_-]+'), '');
    return r == 'SYSTEMADMIN' || r == 'SYSTEMADMINISTRATOR' || r == 'ADMIN';
  }

  static bool isItAdmin(String? role, [String? username]) {
    String compact(String? value) =>
        (value ?? '').toUpperCase().replaceAll(RegExp(r'[\s_-]+'), '');
    return compact(role) == 'ITADMIN' || compact(username) == 'ITADMIN';
  }

  static bool isAdmin(String? role) {
    return isSuperAdmin(role) || isSystemAdmin(role);
  }

  static bool canViewAdminLoginLogs(
    PermissionMap? perms,
    String? employeeViewScope, [
    String? role,
    String? username,
  ]) {
    if (isItAdmin(role, username) || isAdmin(role)) return true;
    return canAccessAdminPortal(perms, employeeViewScope, role);
  }

  static bool isEmployeeRole(String? role) {
    final r = (role ?? '').toUpperCase().replaceAll(RegExp(r'[\s_-]+'), '');
    return r == 'EMPLOYEE';
  }

  static bool isCoreSystemRole(String? role, {bool isSystem = false}) {
    return isSystem || isSuperAdmin(role) || isSystemAdmin(role) || isEmployeeRole(role);
  }

  static bool canCreateAdmins(String? role) {
    return isSuperAdmin(role);
  }

  /// Suite category for a module key (HRMS / CRM / ERP / COLLABORATION).
  static String suiteForModuleKey(String moduleKey) {
    final k = moduleKey.trim().toUpperCase();
    if (k.startsWith('COLLAB_') ||
        const ['CHAT', 'MEETINGS', 'TASKS', 'ORG_TREE', 'SUPPORT', 'COLLABORATION'].contains(k)) {
      return 'COLLABORATION';
    }
    if (k.startsWith('ERP_') ||
        const [
          'PROJECTS',
          'WORK_ORDERS',
          'BOQ',
          'STORE',
          'PURCHASE',
          'DPR',
          'TENDERS',
          'TENDER_APPLICATIONS',
          'CONTRACTORS',
          'ERP_CONFIGURATIONS',
        ].contains(k)) {
      return 'ERP';
    }
    if (k.startsWith('CRM_') ||
        k.startsWith('FIN_CRM_') ||
        k.startsWith('FIN_') ||
        const [
          'CRM',
          'CRM_PRE_SALES',
          'CRM_SALES',
          'CRM_VISITOR_DESK',
          'CRM_PARTNERS',
          'SALES',
          'CRM_POST_SALES',
          'CRM_HEADERS',
          'CRM_BIN',
          'CRM_SETTINGS',
          'CRM_DASHBOARD',
        ].contains(k)) {
      return 'CRM';
    }
    return 'HRMS';
  }

  /// True when the user may open the HRMS / CRM / ERP suite switcher entry.
  /// Requires at least one READ (or elevated) action on a module in that suite.
  static bool canAccessSuite(
    PermissionMap? perms,
    String suite, [
    String? role,
  ]) {
    if (isSuperAdmin(role)) return true;
    if (perms == null || perms.isEmpty) return false;
    final target = suite.trim().toUpperCase();
    for (final entry in perms.entries) {
      if (suiteForModuleKey(entry.key) != target) continue;
      final actions = entry.value;
      if (actions.any((a) =>
          a == 'READ' ||
          a == 'WRITE' ||
          a == 'APPROVE' ||
          a == 'DELETE' ||
          a == 'EXPORT' ||
          a == 'ASSIGN' ||
          a == 'CONFIG')) {
        return true;
      }
    }
    return false;
  }

  /// Suites the user can actually open (license ∩ permission matrix).
  static List<String> accessibleSuites(
    PermissionMap? perms,
    List<String> enabledModules, [
    String? role,
  ]) {
    final out = <String>[];
    for (final suite in const ['HRMS', 'CRM', 'ERP']) {
      if (!enabledModules.map((e) => e.toUpperCase()).contains(suite)) continue;
      if (!canAccessSuite(perms, suite, role)) continue;
      out.add(suite);
    }
    return out;
  }

  static bool canReadProjects(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'PROJECTS', 'READ');
  }

  static bool canReadGoogleEarth(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'GOOGLE_EARTH', 'READ');
  }

  static bool canWriteGoogleEarth(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'GOOGLE_EARTH', 'WRITE');
  }

  static bool canWriteProjects(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'PROJECTS', 'WRITE');
  }

  static bool canReadWorkOrders(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'WORK_ORDERS', 'READ');
  }

  static bool canWriteWorkOrders(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'WORK_ORDERS', 'WRITE');
  }

  static bool canApproveWorkOrders(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'WORK_ORDERS', 'APPROVE');
  }

  static bool canReadBank(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'BANK_DETAILS', 'READ');
  }

  static bool canWriteBank(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'BANK_DETAILS', 'WRITE');
  }

  static bool canReadEducation(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'EDUCATION', 'READ');
  }

  static bool canWriteEducation(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'EDUCATION', 'WRITE');
  }

  static bool canReadExperience(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'EXPERIENCE', 'READ');
  }

  static bool canWriteExperience(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'EXPERIENCE', 'WRITE');
  }

  static bool canReadDpr(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'DPR', 'READ');
  }

  static bool canWriteDpr(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'DPR', 'WRITE');
  }

  static bool canReadStore(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'STORE', 'READ');
  }

  static bool canWriteStore(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'STORE', 'WRITE');
  }

  static bool canReadPurchase(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasAnyFeatureOrParent(
      perms,
      const ['PURCHASE_PR', 'PURCHASE_PO', 'PURCHASE_QUOTATION', 'PURCHASE_CONFIG'],
      'PURCHASE',
      'READ',
    );
  }

  static bool canWritePurchase(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasAnyFeatureOrParent(
      perms,
      const ['PURCHASE_PR', 'PURCHASE_PO', 'PURCHASE_QUOTATION', 'PURCHASE_CONFIG'],
      'PURCHASE',
      'WRITE',
    );
  }

  static bool canReadBoq(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'BOQ', 'READ');
  }

  static bool canWriteBoq(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'BOQ', 'WRITE');
  }

  static bool canReadTenders(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'TENDERS', 'READ');
  }

  static bool canWriteTenders(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'TENDERS', 'WRITE');
  }

  static bool canReadContractors(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'CONTRACTORS', 'READ');
  }

  static bool canWriteContractors(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'CONTRACTORS', 'WRITE');
  }

  static bool canReadCrm(PermissionMap? perms, [String? role]) {
    if (isAdmin(role)) return true;
    return canAccessDeveloperCrm(perms, role) || canAccessFinserveCrm(perms, role);
  }

  static bool canAccessDeveloperCrm(PermissionMap? perms, [String? role]) {
    if (isAdmin(role)) return true;
    return hasPermission(perms, 'CRM', 'READ') ||
        hasPermission(perms, 'CRM_PRE_SALES', 'READ') ||
        hasPermission(perms, 'CRM_SALES', 'READ') ||
        hasPermission(perms, 'CRM_DASHBOARD', 'READ') ||
        hasPermission(perms, 'CRM_HEADERS', 'READ') ||
        hasPermission(perms, 'CRM_SETTINGS', 'READ') ||
        hasPermission(perms, 'CRM_BIN', 'READ') ||
        hasPermission(perms, 'CRM_VISITOR_DESK', 'READ') ||
        hasPermission(perms, 'CRM_PARTNERS', 'READ');
  }

  static bool isChannelPartnerRole([String? role]) {
    final r = role?.trim().toUpperCase() ?? '';
    return r == 'CP' || r == 'PARTNER' || r == 'CHANNEL_PARTNER';
  }

  static bool canReadCrmPartners(PermissionMap? perms, [String? role]) {
    if (isAdmin(role) || isChannelPartnerRole(role)) return true;
    return hasPermission(perms, 'CRM_PARTNERS', 'READ');
  }

  static bool canWriteCrmPartners(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'CRM_PARTNERS', 'WRITE');
  }

  static bool canAccessFinserveCrm(PermissionMap? perms, [String? role]) {
    if (isAdmin(role)) return true;
    return hasPermission(perms, 'FIN_CRM_PRE_SALES', 'READ') ||
        hasPermission(perms, 'FIN_CRM_SALES', 'READ') ||
        hasPermission(perms, 'FIN_CRM_DASHBOARD', 'READ') ||
        hasPermission(perms, 'FIN_CRM_HEADERS', 'READ') ||
        hasPermission(perms, 'FIN_CRM_SETTINGS', 'READ') ||
        hasPermission(perms, 'FIN_CRM_BIN', 'READ');
  }

  static bool canWriteCrm(PermissionMap? perms, [String? role, String? scope]) {
    if (isSuperAdmin(role)) return true;
    if (scope == 'NB_FINSERVE') {
      return hasPermission(perms, 'FIN_CRM_PRE_SALES', 'WRITE') ||
          hasPermission(perms, 'FIN_CRM_SALES', 'WRITE');
    }
    return hasPermission(perms, 'CRM', 'WRITE') ||
        hasPermission(perms, 'CRM_PRE_SALES', 'WRITE');
  }

  static bool canReadCrmDashboard(PermissionMap? perms, [String? role, String? scope]) {
    if (isAdmin(role)) return true;
    if (scope == 'NB_FINSERVE') {
      return hasPermission(perms, 'FIN_CRM_DASHBOARD', 'READ');
    }
    if (scope == 'NB_DEVELOPER') {
      return hasPermission(perms, 'CRM_DASHBOARD', 'READ');
    }
    return hasPermission(perms, 'CRM_DASHBOARD', 'READ') ||
        hasPermission(perms, 'FIN_CRM_DASHBOARD', 'READ');
  }

  static bool canReadCrmHeaders(PermissionMap? perms, [String? role, String? scope]) {
    if (isAdmin(role)) return true;
    if (scope == 'NB_FINSERVE') {
      return hasPermission(perms, 'FIN_CRM_HEADERS', 'READ');
    }
    if (scope == 'NB_DEVELOPER') {
      return hasPermission(perms, 'CRM_HEADERS', 'READ');
    }
    return hasPermission(perms, 'CRM_HEADERS', 'READ') ||
        hasPermission(perms, 'FIN_CRM_HEADERS', 'READ');
  }

  static bool canReadCrmSettings(PermissionMap? perms, [String? role, String? scope]) {
    if (isAdmin(role)) return true;
    if (scope == 'NB_FINSERVE') {
      return hasPermission(perms, 'FIN_CRM_SETTINGS', 'READ');
    }
    if (scope == 'NB_DEVELOPER') {
      return hasPermission(perms, 'CRM_SETTINGS', 'READ');
    }
    return hasPermission(perms, 'CRM_SETTINGS', 'READ') ||
        hasPermission(perms, 'FIN_CRM_SETTINGS', 'READ');
  }

  static bool canReadCrmBin(PermissionMap? perms, [String? role, String? scope]) {
    if (isAdmin(role)) return true;
    if (scope == 'NB_FINSERVE') {
      return hasPermission(perms, 'FIN_CRM_BIN', 'READ');
    }
    if (scope == 'NB_DEVELOPER') {
      return hasPermission(perms, 'CRM_BIN', 'READ');
    }
    return hasPermission(perms, 'CRM_BIN', 'READ') ||
        hasPermission(perms, 'FIN_CRM_BIN', 'READ');
  }

  static bool canManageUsers(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'USER_MGMT', 'READ');
  }

  static bool canManageRoles(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'ROLE_MGMT', 'READ');
  }

  static bool canManageInstitutes(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'FIELD_MGMT', 'READ');
  }

  static bool canReadLeave(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasAnyFeatureOrParent(
          perms,
          const ['LEAVE_APPLY', 'LEAVE_APPROVE', 'LEAVE_SETTINGS'],
          'LEAVE',
          'READ',
        ) ||
        hasPermission(perms, 'LEAVE', 'WRITE') ||
        hasPermission(perms, 'LEAVE', 'APPROVE');
  }

  static bool canWriteLeave(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasFeatureOrParent(perms, 'LEAVE_APPLY', 'LEAVE', 'WRITE');
  }

  static bool canAdminLeave(
    PermissionMap? perms,
    String role,
    String? employeeViewScope,
  ) {
    if (isSuperAdmin(role)) return true;
    if (hasFeatureOrParent(perms, 'LEAVE_SETTINGS', 'LEAVE', 'WRITE') ||
        hasFeatureOrParent(perms, 'LEAVE_SETTINGS', 'LEAVE', 'READ')) {
      final adminRole =
          const ['ADMIN', 'HR', 'HR_MANAGER'].contains(role.toUpperCase());
      if (adminRole) return true;
      return canAccessAdminPortal(perms, employeeViewScope, role);
    }
    return false;
  }

  static bool canReadAttendance(PermissionMap? perms, [String? role]) {
    if (isAdmin(role)) return true;
    return hasAnyFeatureOrParent(
      perms,
      const ['ATTENDANCE_PUNCH', 'ATTENDANCE_ADMIN', 'ATTENDANCE_LOCATIONS', 'ATTENDANCE_REPORTS'],
      'ATTENDANCE',
      'READ',
    );
  }

  /// Attendance Report tab: granted attendance permission, or admin designated by Superadmin.
  static bool canViewAttendanceReport(
    PermissionMap? perms,
    String? role, {
    bool companyAdminGranted = false,
  }) {
    if (companyAdminGranted || isAdmin(role)) return true;
    return hasFeatureOrParent(perms, 'ATTENDANCE_REPORTS', 'ATTENDANCE', 'READ') ||
        hasPermission(perms, 'ATTENDANCE_ADMIN', 'READ');
  }

  static bool canWriteAttendance(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasAnyFeatureOrParent(
      perms,
      const ['ATTENDANCE_PUNCH', 'ATTENDANCE_ADMIN', 'ATTENDANCE_LOCATIONS'],
      'ATTENDANCE',
      'WRITE',
    );
  }

  static bool canManageAttendanceLocations(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasAnyFeatureOrParent(
      perms,
      const ['ATTENDANCE_LOCATIONS', 'ATTENDANCE_ADMIN'],
      'ATTENDANCE',
      'WRITE',
    );
  }

  /// Admin/HR can set per-employee punch windows (matches backend PATCH guard).
  static bool canManageEmployeeAttendance(PermissionMap? perms, String? role) {
    final r = (role ?? '').toUpperCase();
    if (const ['ADMIN', 'HR', 'HR_MANAGER'].contains(r)) return true;
    return canWriteAttendance(perms);
  }

  static bool canAdminAttendance(PermissionMap? perms, String role) {
    return canReadAttendance(perms) &&
        const ['ADMIN', 'HR', 'HR_MANAGER'].contains(role.toUpperCase());
  }

  static bool canReadSalary(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    // Profile › Salary tab only — does not unlock Payroll nav.
    return hasPermission(perms, 'SALARY', 'READ');
  }

  static bool canWriteSalary(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'SALARY', 'WRITE');
  }

  static bool canReadDocuments(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'DOCUMENTS', 'READ');
  }

  static bool canWriteDocuments(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'DOCUMENTS', 'WRITE');
  }

  static bool canManageLetters(PermissionMap? perms, String? role) {
    final r = (role ?? '').toUpperCase();
    if (const ['ADMIN', 'HR', 'HR_MANAGER'].contains(r)) return true;
    return canWriteDocuments(perms);
  }

  static bool canReadReimbursements(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'REIMBURSEMENTS', 'READ') ||
        hasPermission(perms, 'REIMBURSEMENTS', 'WRITE');
  }

  static bool canWriteReimbursements(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'REIMBURSEMENTS', 'WRITE');
  }

  static bool canAdminReimbursements(PermissionMap? perms, String role) {
    if (isSuperAdmin(role) || isSystemAdmin(role)) return true;
    final r = role.toUpperCase().replaceAll(RegExp(r'[\s_-]+'), '');
    if (const ['ADMIN', 'HR', 'HRMANAGER'].contains(r)) return true;
    return hasPermission(perms, 'REIMBURSEMENTS', 'APPROVE') ||
        hasPermission(perms, 'REIMBURSEMENTS', 'WRITE');
  }

  static bool canReadRecruitment(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'RECRUITMENT', 'READ') ||
        hasPermission(perms, 'RECRUITMENT', 'WRITE');
  }

  static bool canWriteRecruitment(PermissionMap? perms, [String? role]) {
    final r = (role ?? '').toUpperCase();
    if (const ['ADMIN', 'HR', 'HR_MANAGER'].contains(r)) return true;
    return hasPermission(perms, 'RECRUITMENT', 'WRITE');
  }

  /// Company repository: Admin/HR can upload & remove; everyone can view.
  static bool canManageRepository(PermissionMap? perms, [String? role]) {
    final r = (role ?? '').toUpperCase();
    if (const ['ADMIN', 'HR', 'HR_MANAGER', 'SUPER_ADMIN'].contains(r)) return true;
    return canWriteDocuments(perms);
  }

  static bool canReadRepository(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'REPOSITORY', 'READ');
  }

  // ── COLLABORATION ────────────────────────────────────────────────────────
  static bool canReadChat(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'CHAT', 'READ');
  }

  static bool canWriteChat(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'CHAT', 'WRITE');
  }

  static bool canReadMeetings(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'MEETINGS', 'READ');
  }

  static bool canWriteMeetings(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'MEETINGS', 'WRITE');
  }

  static bool canReadTasks(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'TASKS', 'READ');
  }

  static bool canWriteTasks(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'TASKS', 'WRITE');
  }

  static bool canReadSupport(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isSystemAdmin(role)) return true;
    return hasPermission(perms, 'SUPPORT', 'READ');
  }

  static bool canWriteSupport(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isSystemAdmin(role)) return true;
    return hasPermission(perms, 'SUPPORT', 'WRITE');
  }

  /// IT queue / resolve / force-close (role-based; also check API capabilities for assignees)
  static bool canAdminSupport(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isSystemAdmin(role)) return true;
    final r = (role ?? '').toUpperCase().replaceAll(RegExp(r'[\s_-]+'), '');
    if (const ['ADMIN', 'HR', 'HRMANAGER'].contains(r)) return true;
    return hasPermission(perms, 'SUPPORT', 'APPROVE');
  }

  /// Admin configures which employees receive IT Support tickets.
  static bool canManageSupportHandlers(String? role, {bool companyAdminGranted = false}) {
    if (companyAdminGranted) return true;
    if (isSuperAdmin(role) || isSystemAdmin(role)) return true;
    final r = (role ?? '').toUpperCase().replaceAll(RegExp(r'[\s_-]+'), '');
    return r == 'ADMIN';
  }

  static bool canReadOrgTree(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'ORG_TREE', 'READ');
  }

  // ── CRM EXTENSIONS ─────────────────────────────────────────────────────────
  /// Pre-sales nav uses CRM_PRE_SALES; DB module key is historically `CRM`.
  static bool canReadCrmPreSales(PermissionMap? perms, [String? role, String? scope]) {
    if (isAdmin(role)) return true;
    if (scope == 'NB_FINSERVE') {
      return hasPermission(perms, 'FIN_CRM_PRE_SALES', 'READ');
    }
    if (scope == 'NB_DEVELOPER') {
      return hasPermission(perms, 'CRM_PRE_SALES', 'READ') ||
          hasPermission(perms, 'CRM', 'READ');
    }
    return hasPermission(perms, 'CRM_PRE_SALES', 'READ') ||
        hasPermission(perms, 'CRM', 'READ') ||
        hasPermission(perms, 'FIN_CRM_PRE_SALES', 'READ');
  }

  static bool canReadCrmSales(PermissionMap? perms, [String? role, String? scope]) {
    if (isAdmin(role)) return true;
    if (scope == 'NB_FINSERVE') {
      return hasPermission(perms, 'FIN_CRM_SALES', 'READ') ||
          hasPermission(perms, 'FIN_CRM_PRE_SALES', 'READ');
    }
    if (scope == 'NB_DEVELOPER') {
      return hasPermission(perms, 'CRM_SALES', 'READ') ||
          hasPermission(perms, 'CRM_PRE_SALES', 'READ') ||
          hasPermission(perms, 'CRM', 'READ');
    }
    return hasPermission(perms, 'CRM_SALES', 'READ') ||
        hasPermission(perms, 'CRM_PRE_SALES', 'READ') ||
        hasPermission(perms, 'CRM', 'READ') ||
        hasPermission(perms, 'FIN_CRM_SALES', 'READ') ||
        hasPermission(perms, 'FIN_CRM_PRE_SALES', 'READ');
  }

  static bool canWriteCrmSales(PermissionMap? perms, [String? role, String? scope]) {
    if (isAdmin(role)) return true;
    if (scope == 'NB_FINSERVE') {
      return hasPermission(perms, 'FIN_CRM_SALES', 'WRITE') ||
          hasPermission(perms, 'FIN_CRM_PRE_SALES', 'WRITE');
    }
    if (scope == 'NB_DEVELOPER') {
      return hasPermission(perms, 'CRM_SALES', 'WRITE') ||
          hasPermission(perms, 'CRM_PRE_SALES', 'WRITE') ||
          hasPermission(perms, 'CRM', 'WRITE');
    }
    return hasPermission(perms, 'CRM_SALES', 'WRITE') ||
        hasPermission(perms, 'CRM_PRE_SALES', 'WRITE') ||
        hasPermission(perms, 'CRM', 'WRITE') ||
        hasPermission(perms, 'FIN_CRM_SALES', 'WRITE') ||
        hasPermission(perms, 'FIN_CRM_PRE_SALES', 'WRITE');
  }

  static bool canReadCrmPostSales(PermissionMap? perms, [String? role, String? scope]) {
    if (isAdmin(role)) return true;
    if (scope == 'NB_FINSERVE') {
      return hasPermission(perms, 'FIN_CRM_POST_SALES', 'READ');
    }
    if (scope == 'NB_DEVELOPER') {
      return hasPermission(perms, 'CRM_POST_SALES', 'READ');
    }
    return hasPermission(perms, 'CRM_POST_SALES', 'READ') ||
        hasPermission(perms, 'FIN_CRM_POST_SALES', 'READ');
  }

  static bool canWriteCrmPreSales(PermissionMap? perms, [String? role, String? scope]) {
    if (isAdmin(role)) return true;
    if (scope == 'NB_FINSERVE') {
      return hasPermission(perms, 'FIN_CRM_PRE_SALES', 'WRITE');
    }
    if (scope == 'NB_DEVELOPER') {
      return hasPermission(perms, 'CRM_PRE_SALES', 'WRITE') ||
          hasPermission(perms, 'CRM', 'WRITE');
    }
    return hasPermission(perms, 'CRM_PRE_SALES', 'WRITE') ||
        hasPermission(perms, 'CRM', 'WRITE') ||
        hasPermission(perms, 'FIN_CRM_PRE_SALES', 'WRITE');
  }

  static bool canTransferLeads(PermissionMap? perms, [String? role]) {
    if (isAdmin(role)) return true;
    return hasFeatureOrParent(perms, 'CRM_LEAD_TRANSFER', 'CRM', 'READ') ||
        hasFeatureOrParent(perms, 'CRM_LEAD_TRANSFER', 'CRM', 'WRITE') ||
        hasPermission(perms, 'CRM_TRANSFER_LEADS', 'READ') ||
        hasPermission(perms, 'CRM_TRANSFER_LEADS', 'WRITE');
  }

  /// When CRM number masking is on, roles with this permission still see full phones.
  /// Admins always see full numbers. No parent CRM fallback — that would defeat masking.
  static bool canViewFullPhoneNumbers(PermissionMap? perms, [String? role]) {
    if (isAdmin(role)) return true;
    return hasPermission(perms, 'CRM_VIEW_PHONE_NUMBERS', 'READ') ||
        hasPermission(perms, 'CRM_VIEW_PHONE_NUMBERS', 'WRITE');
  }

  static bool canWriteCrmPostSales(PermissionMap? perms, [String? role, String? scope]) {
    if (isAdmin(role)) return true;
    if (scope == 'NB_FINSERVE') {
      return hasPermission(perms, 'FIN_CRM_POST_SALES', 'WRITE');
    }
    if (scope == 'NB_DEVELOPER') {
      return hasPermission(perms, 'CRM_POST_SALES', 'WRITE');
    }
    return hasPermission(perms, 'CRM_POST_SALES', 'WRITE') ||
        hasPermission(perms, 'FIN_CRM_POST_SALES', 'WRITE');
  }

  static const deskFeatureKeys = [
    'DESK_CHECKIN',
    'DESK_CHECKOUT',
    'DESK_PREREGISTER',
    'DESK_SCANNER',
    'DESK_SCANNER_LINK',
    'DESK_BUILDINGS',
    'DESK_CP_TRANSFER',
    'DESK_COURIER',
    'DESK_EVACUATION',
    'DESK_MEMBERS',
    'DESK_MANAGE',
  ];

  static bool canReadVisitorDesk(PermissionMap? perms, [String? role]) {
    if (isAdmin(role)) return true;
    // Matrix grant only — do not unlock from role-name heuristics (HR/ADMIN substrings).
    return hasAnyFeatureOrParent(perms, deskFeatureKeys, 'VISITOR_DESK', 'READ') ||
        hasPermission(perms, 'FRONT_DESK', 'READ') ||
        hasPermission(perms, 'VISITORS', 'READ') ||
        hasAnyFeatureOrParent(perms, deskFeatureKeys, 'VISITOR_DESK', 'WRITE');
  }

  static bool canWriteVisitorDesk(PermissionMap? perms, [String? role]) {
    if (isAdmin(role)) return true;
    return hasAnyFeatureOrParent(perms, deskFeatureKeys, 'VISITOR_DESK', 'WRITE') ||
        hasPermission(perms, 'FRONT_DESK', 'WRITE') ||
        hasPermission(perms, 'VISITORS', 'WRITE');
  }

  static bool canDeskFeature(
    PermissionMap? perms,
    String feature, [
    String action = 'WRITE',
    String? role,
  ]) {
    if (isAdmin(role)) return true;
    return hasFeatureOrParent(perms, feature, 'VISITOR_DESK', action);
  }

  static bool canDeskCheckIn(PermissionMap? perms, [String? role]) =>
      canDeskFeature(perms, 'DESK_CHECKIN', 'WRITE', role);

  static bool canDeskCheckOut(PermissionMap? perms, [String? role]) => false;

  static bool canDeskPreRegister(PermissionMap? perms, [String? role]) =>
      canDeskFeature(perms, 'DESK_PREREGISTER', 'WRITE', role);

  static bool canDeskManage(PermissionMap? perms, [String? role]) =>
      canDeskFeature(perms, 'DESK_MANAGE', 'WRITE', role) ||
      canDeskCheckIn(perms, role) ||
      canDeskPreRegister(perms, role);

  static bool canDeskScan(PermissionMap? perms, [String? role]) => false;

  static bool canDeskScannerLink(PermissionMap? perms, [String? role]) => false;

  static bool canDeskBuildings(PermissionMap? perms, [String? role]) =>
      canDeskFeature(perms, 'DESK_BUILDINGS', 'WRITE', role);

  static bool canDeskCpTransfer(PermissionMap? perms, [String? role]) =>
      canDeskFeature(perms, 'DESK_CP_TRANSFER', 'WRITE', role);

  static bool canDeskCourier(PermissionMap? perms, [String? role]) =>
      canDeskFeature(perms, 'DESK_COURIER', 'WRITE', role);

  /// Business Diary — signed-in staff may open (backend own-scopes); manage/view-all for reception/admin.
  static bool canAccessBusinessDiary(PermissionMap? perms, [String? role]) {
    if (isAdmin(role)) return true;
    // Soft client gate: any signed-in HRMS user can open; row scoping is enforced by API.
    return true;
  }

  static bool canManageBusinessDiary(PermissionMap? perms, [String? role]) {
    if (isAdmin(role)) return true;
    final r = (role ?? '').trim().toUpperCase();
    if (r == 'HR' || r == 'HR_HEAD' || r == 'HR_ADMIN' || r == 'HR_MANAGER') return true;
    return hasFeatureOrParent(perms, 'BUSINESS_DIARY_MANAGE', 'BUSINESS_DIARY', 'WRITE') ||
        hasFeatureOrParent(perms, 'BUSINESS_DIARY_VIEW_ALL', 'BUSINESS_DIARY', 'WRITE') ||
        hasFeatureOrParent(perms, 'DESK_MANAGE', 'VISITOR_DESK', 'WRITE');
  }

  static bool canViewAllBusinessDiary(PermissionMap? perms, [String? role]) {
    if (isAdmin(role)) return true;
    return hasFeatureOrParent(perms, 'BUSINESS_DIARY_VIEW_ALL', 'BUSINESS_DIARY', 'READ') ||
        canManageBusinessDiary(perms, role);
  }

  static bool canReadCrmVisitorDesk(PermissionMap? perms, [String? role, String? scope]) {
    // Visitor desk is purely for Real Estate / site visits and completely excluded from Finserve CRM
    if (scope == 'NB_FINSERVE') return false;
    if (isAdmin(role)) return true;
    if (scope == 'NB_DEVELOPER') {
      return hasPermission(perms, 'CRM_VISITOR_DESK', 'READ') ||
          hasPermission(perms, 'CRM_PRE_SALES', 'READ') ||
          hasPermission(perms, 'CRM_DASHBOARD', 'READ') ||
          hasPermission(perms, 'CRM', 'READ');
    }
    return hasPermission(perms, 'CRM_VISITOR_DESK', 'READ') ||
        hasPermission(perms, 'CRM_PRE_SALES', 'READ') ||
        hasPermission(perms, 'CRM_DASHBOARD', 'READ') ||
        hasPermission(perms, 'CRM', 'READ');
  }

  static bool canWriteCrmVisitorDesk(PermissionMap? perms, [String? role, String? scope]) {
    if (scope == 'NB_FINSERVE') return false;
    if (isAdmin(role)) return true;
    if (scope == 'NB_DEVELOPER') {
      return hasPermission(perms, 'CRM_VISITOR_DESK', 'WRITE') ||
          hasPermission(perms, 'CRM_PRE_SALES', 'WRITE') ||
          hasPermission(perms, 'CRM', 'WRITE');
    }
    return hasPermission(perms, 'CRM_VISITOR_DESK', 'WRITE') ||
        hasPermission(perms, 'CRM_PRE_SALES', 'WRITE') ||
        hasPermission(perms, 'CRM', 'WRITE');
  }

  static bool canReadTracking(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isSystemAdmin(role)) return true;
    return hasPermission(perms, 'TRACKING', 'READ');
  }

  static bool canWriteTracking(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isSystemAdmin(role)) return true;
    return hasPermission(perms, 'TRACKING', 'WRITE');
  }

  static bool canReadStorage(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isSystemAdmin(role)) return true;
    return hasPermission(perms, 'ADMIN_STORAGE', 'READ') ||
        hasPermission(perms, 'USER_MGMT', 'READ');
  }

  static bool canWriteStorage(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isSystemAdmin(role)) return true;
    return hasPermission(perms, 'ADMIN_STORAGE', 'WRITE') ||
        hasPermission(perms, 'USER_MGMT', 'WRITE');
  }

  static bool canReadAudit(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isSystemAdmin(role)) return true;
    return hasPermission(perms, 'AUDIT', 'READ');
  }

  // Profile tab-level access (HRMS › Profile dropdown in RBAC)
  static bool canReadProfileGeneral(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isAdmin(role)) return true;
    return hasPermission(perms, 'PERSONAL_INFO', 'READ') ||
        hasPermission(perms, 'PROFILE_GENERAL', 'READ');
  }

  static bool canWriteProfileGeneral(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isAdmin(role)) return true;
    return hasPermission(perms, 'PERSONAL_INFO', 'WRITE') ||
        hasPermission(perms, 'PROFILE_GENERAL', 'WRITE');
  }

  static bool canReadProfilePersonal(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isAdmin(role)) return true;
    return hasPermission(perms, 'PROFILE_PERSONAL', 'READ') ||
        hasPermission(perms, 'PERSONAL_INFO', 'READ');
  }

  static bool canWriteProfilePersonal(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isAdmin(role)) return true;
    return hasPermission(perms, 'PROFILE_PERSONAL', 'WRITE') ||
        hasPermission(perms, 'PERSONAL_INFO', 'WRITE');
  }

  static bool canReadProfileAddress(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isAdmin(role)) return true;
    return hasPermission(perms, 'PROFILE_ADDRESS', 'READ') ||
        hasPermission(perms, 'PERSONAL_INFO', 'READ');
  }

  static bool canWriteProfileAddress(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isAdmin(role)) return true;
    return hasPermission(perms, 'PROFILE_ADDRESS', 'WRITE') ||
        hasPermission(perms, 'PERSONAL_INFO', 'WRITE');
  }

  static bool canReadProfileOther(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isAdmin(role)) return true;
    return hasPermission(perms, 'PROFILE_OTHER', 'READ') ||
        hasPermission(perms, 'PERSONAL_INFO', 'READ');
  }

  static bool canWriteProfileOther(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isAdmin(role)) return true;
    return hasPermission(perms, 'PROFILE_OTHER', 'WRITE') ||
        hasPermission(perms, 'PERSONAL_INFO', 'WRITE');
  }

  static bool canReadProfileFamily(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isAdmin(role)) return true;
    return hasPermission(perms, 'PROFILE_FAMILY', 'READ') ||
        hasPermission(perms, 'PERSONAL_INFO', 'READ');
  }

  static bool canWriteProfileFamily(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isAdmin(role)) return true;
    return hasPermission(perms, 'PROFILE_FAMILY', 'WRITE') ||
        hasPermission(perms, 'PERSONAL_INFO', 'WRITE');
  }

  static bool canReadProfileAttendance(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isAdmin(role)) return true;
    return hasPermission(perms, 'ATTENDANCE', 'READ') ||
        hasPermission(perms, 'PROFILE_ATTENDANCE', 'READ');
  }

  /// True if the user may open the Profile sidebar at all.
  static bool canOpenProfile(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role) || isAdmin(role)) return true;
    return canReadProfileGeneral(perms, role) ||
        canReadProfilePersonal(perms, role) ||
        canReadProfileAddress(perms, role) ||
        canReadProfileOther(perms, role) ||
        canReadProfileFamily(perms, role) ||
        canReadEducation(perms, role) ||
        canReadExperience(perms, role) ||
        canReadDocuments(perms, role) ||
        canReadBank(perms, role) ||
        canReadSalary(perms, role) ||
        canReadProfileAttendance(perms, role);
  }

  // ── ERP EXTENSIONS ─────────────────────────────────────────────────────────
  static bool canReadTenderApplications(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'TENDER_APPLICATIONS', 'READ');
  }

  static bool canWriteTenderApplications(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'TENDER_APPLICATIONS', 'WRITE');
  }

  static bool canReadErpConfig(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'ERP_CONFIGURATIONS', 'READ');
  }

  static bool canWriteErpConfig(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'ERP_CONFIGURATIONS', 'WRITE');
  }

  static bool canApprovePurchase(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    return hasPermission(perms, 'PURCHASE', 'APPROVE') ||
        hasPermission(perms, 'PURCHASE', 'WRITE');
  }

  static bool canReadPayroll(PermissionMap? perms, [String? role]) {
    if (isSuperAdmin(role)) return true;
    // Payroll Processing module only — not Profile › Salary.
    return hasPermission(perms, 'PAYROLL', 'READ');
  }

  static String resolvePostLoginPath(
    PermissionMap? perms,
    String role,
    String? employeeViewScope,
  ) {
    if (canAccessAdminPortal(perms, employeeViewScope)) return '/admin/dashboard';
    if (canApproveLeave(perms)) return '/leave';
    if (canViewOwnWorkforce(perms, employeeViewScope)) return '/profile';

    if (const ['HOD', 'HOI', 'REGISTRAR', 'VC', 'HR', 'HR_MANAGER'].contains(role)) {
      return '/leave';
    }
    return '/home'; // Flutter fallback instead of /dashboard since dashboard links here/home.
  }

  static PermissionMap mapFromJson(Object? raw) {
    final map = <String, List<String>>{};
    if (raw is Map) {
      raw.forEach((key, value) {
        if (value is List) {
          map[key.toString()] = value.map((e) => e.toString()).toList();
        }
      });
    }
    return map;
  }

  static bool mapsEqual(PermissionMap a, PermissionMap b) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      final left = List<String>.from(a[key] ?? const [])..sort();
      final right = List<String>.from(b[key] ?? const [])..sort();
      if (left.length != right.length) return false;
      for (var i = 0; i < left.length; i++) {
        if (left[i] != right[i]) return false;
      }
    }
    return true;
  }
}
