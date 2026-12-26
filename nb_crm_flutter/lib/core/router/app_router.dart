import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../logging/app_logger.dart';
import '../network/app_config.dart';
import '../network/dio_client.dart';
import '../services/widget_sync_service.dart';
import '../widgets/access_denied_screen.dart';
import 'app_navigation.dart';
import 'app_navigation_service.dart';
import 'go_router_refresh_stream.dart';
import '../../features/auth/presentation/bloc/auth_bloc.dart';
import '../../features/auth/domain/permissions.dart';
import '../../features/auth/presentation/change_password_screen.dart';
import '../../features/auth/presentation/forgot_password_screen.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/superadmin_login_screen.dart';
import '../../features/auth/presentation/verify_emails_screen.dart';
import '../../features/public/presentation/screens/privacy_policy_screen.dart';
import '../../features/public/presentation/screens/terms_of_service_screen.dart';
import '../../features/public/presentation/screens/contact_us_screen.dart';
import '../../features/erp/presentation/screens/vendor_quotation_portal_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/profile/presentation/screens/profile_screen.dart';
import '../../features/profile/presentation/screens/profile_edit_screen.dart';
import '../../features/admin/presentation/screens/admin_employees_screen.dart';
import '../../features/admin/presentation/screens/admin_employee_detail_screen.dart';
import '../../features/admin/presentation/screens/admin_approvals_screen.dart';
import '../../features/admin/presentation/screens/admin_dashboard_screen.dart';
import '../../features/admin/presentation/screens/admin_storage_screen.dart';
import '../../features/admin/presentation/screens/admin_live_tracking_screen.dart';
import '../../features/admin/presentation/screens/admin_employee_live_tracking_screen.dart';
import '../../features/tracking_hub/presentation/screens/tracking_hub_screen.dart';
import '../../features/tracking/presentation/screens/autostart_onboarding_screen.dart';

import '../../features/tracking_hub/presentation/screens/trip_detail_hub_screen.dart';
import '../../features/tracking_hub/presentation/screens/tracking_hub_employee_detail_screen.dart';
import '../../features/admin/presentation/screens/admin_trips_screen.dart';
import '../../features/admin/presentation/screens/admin_trip_replay_screen.dart';
import '../../features/admin/presentation/screens/admin_audit_stub_screen.dart';
import '../../features/admin/presentation/screens/admin_login_logs_screen.dart';
import '../../features/admin/presentation/bloc/admin_login_logs_bloc.dart';
import '../../features/admin/presentation/screens/admin_notification_settings_screen.dart';
import '../../features/notifications/presentation/notifications_screen.dart';
import '../../features/org/presentation/screens/institutes_screen.dart';
import '../../features/org/presentation/screens/institute_detail_screen.dart';
import '../../features/org/presentation/screens/organizations_screen.dart';
import '../../features/org/presentation/screens/designations_screen.dart';
import '../../features/lookups/presentation/screens/configurations_hub_screen.dart';
import '../../features/lookups/presentation/screens/lookup_category_screen.dart';
import '../../features/letters/presentation/screens/admin_letters_screen.dart';
import '../../features/tasks/presentation/screens/tasks_hub_screen.dart';
import '../../features/support/presentation/screens/support_hub_screen.dart';
import '../../features/support/presentation/screens/support_raise_screen.dart';
import '../../features/support/presentation/screens/support_detail_screen.dart';
import '../../features/support/presentation/screens/support_handlers_screen.dart';
import '../../features/support/presentation/screens/remote_operator_screen.dart';
import '../../features/leave/presentation/screens/leave_hub_screen.dart';
import '../../features/leave/presentation/screens/leave_apply_screen.dart';
import '../../features/leave/presentation/screens/leave_history_screen.dart';
import '../../features/leave/presentation/screens/leave_approvals_screen.dart';
import '../../features/leave/presentation/screens/leave_approvals_history_screen.dart';
import '../../features/leave/presentation/screens/admin_leaves_screen.dart';
import '../../features/leave/presentation/screens/admin_leaves_pending_screen.dart';
import '../../features/leave/presentation/screens/admin_leaves_settings_screen.dart';
import '../../features/leave/presentation/screens/admin_leaves_holidays_screen.dart';
import '../../features/reimbursements/presentation/screens/reimbursements_hub_screen.dart';
import '../../features/reimbursements/presentation/screens/reimbursement_apply_screen.dart';
import '../../features/reimbursements/presentation/screens/reimbursement_types_admin_screen.dart';
import '../../features/recruitment/presentation/screens/recruitment_hub_screen.dart';
import '../../features/recruitment/presentation/screens/candidate_detail_screen.dart';
import '../../features/repository/presentation/screens/repository_hub_screen.dart';
import '../../features/attendance/presentation/screens/attendance_screen.dart';
import '../../features/attendance/presentation/screens/admin_attendance_screen.dart';
import '../../features/attendance/presentation/screens/admin_attendance_report_screen.dart';
import '../../features/attendance/presentation/screens/admin_employee_attendance_history_screen.dart';
import '../../features/attendance/presentation/screens/device_attendance_screen.dart';
import '../../features/attendance/presentation/screens/admin_locations_screen.dart';
import '../../features/salary/presentation/screens/admin_salary_commissions_screen.dart';
import '../../features/salary/presentation/screens/admin_salary_commission_detail_screen.dart';
import '../../features/salary/presentation/screens/admin_salary_structures_screen.dart';
import '../../features/salary/presentation/screens/admin_salary_structure_detail_screen.dart';
import '../../features/salary/presentation/screens/admin_salary_entry_screen.dart';
import '../../features/salary/presentation/screens/admin_salary_records_screen.dart';
import '../../features/salary/presentation/screens/admin_salary_slip_screen.dart';
import '../../features/salary/presentation/screens/admin_payroll_month_screen.dart';
import '../../features/salary/presentation/screens/employee_salary_slip_screen.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../features/rbac/data/rbac_repository.dart';
import '../../features/rbac/presentation/bloc/admin_users_bloc.dart';
import '../../features/rbac/presentation/bloc/admin_roles_bloc.dart';
import '../../features/rbac/presentation/bloc/admin_role_detail_bloc.dart';
import '../../features/rbac/presentation/bloc/admin_employee_permission_bloc.dart';
import '../../features/org/presentation/bloc/designations_bloc.dart';
import '../../features/org/data/org_repository.dart';
import '../../features/rbac/presentation/screens/admin_users_screen.dart';
import '../../features/rbac/presentation/screens/admin_roles_screen.dart';
import '../../features/rbac/presentation/screens/admin_role_detail_screen.dart';
import '../../features/rbac/presentation/screens/admin_employee_permission_screen.dart';
import '../../features/org_tree/presentation/screens/employee_tree_screen.dart';
import '../../features/visitors/presentation/screens/visitor_desk_screen.dart';
import '../../features/visitors/presentation/screens/public_visitor_entry_screen.dart';
import '../../features/business_diary/presentation/screens/business_diary_screen.dart';
import '../../features/erp/presentation/screens/erp_home_screen.dart';
import '../../features/erp/presentation/screens/erp_configurations_screen.dart';
import '../../features/erp/presentation/screens/payment_terms_config_screen.dart';
import '../../features/erp/presentation/screens/pricing_formulas_config_screen.dart';
import '../../features/erp/presentation/screens/projects_list_screen.dart';
import '../../features/erp/presentation/screens/project_form_screen.dart';
import '../../features/erp/presentation/screens/project_structure_screen.dart';
import '../../features/erp/presentation/screens/tower_form_screen.dart';
import '../../features/erp/presentation/screens/tower_units_screen.dart';
import '../../features/erp/presentation/screens/unit_form_screen.dart';
import '../../features/erp/presentation/screens/work_orders_list_screen.dart';
import '../../features/erp/presentation/screens/work_order_detail_screen.dart';
import '../../features/erp/presentation/screens/work_order_form_screen.dart';
import '../../features/erp/presentation/screens/activities_config_screen.dart';
import '../../features/erp/presentation/screens/contractors_config_screen.dart';
import '../../features/erp/presentation/screens/contractor_form_screen.dart';
import '../../features/erp/presentation/screens/boq_list_screen.dart';
import '../../features/erp/presentation/screens/boq_form_screen.dart';
import '../../features/erp/presentation/screens/store_config_screen.dart';
import '../../features/erp/presentation/screens/store_masters_config_screen.dart';
import '../../features/erp/presentation/screens/materials_config_screen.dart';
import '../../features/erp/presentation/screens/inventory_config_screen.dart';
import '../../features/erp/presentation/screens/purchase_home_screen.dart';
import '../../features/erp/presentation/screens/direct_purchase_order_screen.dart';
import '../../features/erp/presentation/screens/purchase_quotation_screen.dart';
import '../../features/erp/presentation/screens/purchase_request_form_screen.dart';
import '../../features/erp/presentation/screens/labour_config_screen.dart';
import '../../features/erp/presentation/screens/tender_list_screen.dart';
import '../../features/erp/presentation/screens/tender_form_screen.dart';
import '../../features/erp/presentation/screens/tender_applications_screen.dart';
import '../../features/erp/presentation/screens/tender_application_form_screen.dart';
import '../../features/erp/presentation/screens/dpr_list_screen.dart';
import '../../features/erp/presentation/screens/dpr_form_screen.dart';
import '../../features/erp/presentation/screens/dpr_detail_screen.dart';
import '../../features/collaboration/presentation/screens/chat_hub_screen.dart';
import '../../features/collaboration/presentation/screens/meet_hub_screen.dart';
import '../../features/collaboration/presentation/screens/meet_list_screen.dart';
import '../../features/collaboration/presentation/screens/meet_schedule_screen.dart';
import '../../features/collaboration/presentation/screens/meet_invite_people_screen.dart';
import '../../features/collaboration/presentation/screens/meet_room_screen.dart';
import '../../features/collaboration/presentation/meet_helpers.dart';
import '../../features/collaboration/presentation/screens/meet_recording_screen.dart';
import '../../features/crm/data/crm_repository.dart';
import '../../features/crm/presentation/screens/crm_dashboard_screen.dart';
import '../../features/crm/presentation/screens/crm_pre_sales_screen.dart';
import '../../features/crm/presentation/screens/crm_headers_screen.dart';
import '../../features/crm/presentation/screens/crm_post_sales_screen.dart';
import '../../features/crm/presentation/screens/crm_settings_screen.dart';
import '../../features/crm/presentation/screens/crm_bin_screen.dart';
import '../../features/crm/domain/crm_models.dart';
import '../../features/crm/presentation/screens/crm_lead_mine_screen.dart';
import '../../features/crm/presentation/screens/crm_lead_detail_screen.dart';
import '../../features/crm/presentation/screens/crm_visitor_desk_screen.dart';
import '../../features/crm/presentation/screens/crm_sales_screen.dart';
import '../../features/crm/presentation/screens/crm_virtual_building_screen.dart';
import '../../features/crm/presentation/screens/crm_partners_screen.dart';
import '../../features/crm/presentation/screens/crm_ops_health_screen.dart';
import '../../features/platform/presentation/screens/platform_console_screen.dart';
import '../../features/tour/presentation/software_tour_hub_screen.dart';
import '../../features/earth/presentation/screens/earth_hub_screen.dart';
import '../../features/earth/presentation/screens/earth_dashboard_screen.dart';
import '../../features/earth/data/earth_repository.dart';
import '../widgets/responsive_shell.dart';

GoRouter createAppRouter(AuthBloc authBloc) {
  final refresh = GoRouterRefreshStream(authBloc.stream);

  // Fresh per router instance — avoids ShellRoute GlobalKey collisions on
  // hot reload (go_router keys navigators with GlobalObjectKey(hashCode)).
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'rootNav');
  final shellNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'shellNav');

  // Bump when route table changes so hot-restart rebuilds GoRouter cleanly.
  const routerRevision = 24;

  String resolveInitialLocation() {
    if (kIsWeb) {
      final base = Uri.base.toString().toLowerCase();
      final path = Uri.base.path;
      final fragment = Uri.base.fragment;
      if (base.contains('superadmin')) {
        return '/superadmin/login';
      }
      if (fragment.isNotEmpty && fragment != '/') {
        return fragment.startsWith('/') ? fragment : '/$fragment';
      }
      if (path.isNotEmpty && path != '/' && path != '/index.html') {
        return path;
      }
    }
    return '/login';
  }

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: resolveInitialLocation(),
    refreshListenable: refresh,
    debugLogDiagnostics: kDebugMode,
    observers: [AppGoRouterObserver()],
    redirect: (context, state) {
      // Touch revision so analyzer/tree-shaking keep the constant.
      assert(routerRevision >= 1);
      final auth = authBloc.state;
      final loc = state.matchedLocation;

      if (auth.status == AuthStatus.unknown) {
        // Hold current location while restoring session — do not bounce to login.
        return null;
      }

      final loggingIn = loc == '/login';
      final isSuperAdminLogin = loc == '/superadmin/login';
      final isSuperAdminPath = loc == '/superadmin' || loc.startsWith('/superadmin/');
      final changingPassword = loc == '/change-password';
      final forgettingPassword = loc == '/forgot-password';
      final verifyingEmails = loc == '/verify-emails';
      final trackingSetup = loc == '/tracking/setup';
      final guestMeet = loc.startsWith('/meet/guest') || loc.startsWith('/meet/r/');
      final isClientPortal = loc.startsWith('/client-portal') || state.uri.path.startsWith('/client-portal');
      final isVendorQuotePortal =
          loc.startsWith('/vendor-quote') || state.uri.path.startsWith('/vendor-quote');
      final isPrivacyPolicy = loc == '/privacypolicy' || state.uri.path == '/privacypolicy';
      final isTermsOfService = loc == '/termsofservice' || state.uri.path == '/termsofservice' || loc == '/terms' || state.uri.path == '/terms';
      final isContactUs = loc == '/contactus' || state.uri.path == '/contactus';
      final isVisitorPublic = loc.startsWith('/visitor-entry') ||
          state.uri.path.startsWith('/visitor-entry');
      final authenticated = auth.isAuthenticated;
      final isSuperAdmin = Permissions.isSuperAdmin(auth.user?.role);
      final isPlatformPath = loc.startsWith('/platform');

      if (authenticated && !isSuperAdmin) {
        final pendingWidget = WidgetSyncService.consumePendingLaunchUri();
        if (pendingWidget != null) {
          final action = pendingWidget.queryParameters['action'] ?? 'punch';
          return '/attendance?action=$action&source=widget';
        }
      }

      String? next;
      if (!authenticated) {
        if (kIsWeb) {
          final base = Uri.base.toString().toLowerCase();
          final path = Uri.base.path.toLowerCase();
          final fragment = Uri.base.fragment.toLowerCase();
          final hasSuperadminUrl = base.contains('superadmin') || path.contains('superadmin') || fragment.contains('superadmin');
          if (hasSuperadminUrl && (loc == '/login' || loc == '/' || loc.isEmpty)) {
            return '/superadmin/login';
          }
        }
        if (loc == '/superadmin') {
          next = '/superadmin/login';
        } else if (isSuperAdminLogin) {
          next = null;
        } else {
          next = (loggingIn ||
                  forgettingPassword ||
                  guestMeet ||
                  isClientPortal ||
                  isVendorQuotePortal ||
                  isPrivacyPolicy ||
                  isTermsOfService ||
                  isContactUs ||
                  isVisitorPublic)
              ? null
              : '/login';
        }
      } else if (isVisitorPublic) {
        // Public visitor scanner/pass must work even when a CRM session exists
        // (desk tablet logged in, first-login gate, superadmin cookie, etc.).
        next = null;
      } else if (isSuperAdmin) {
        // SaaS Platform Superadmin is dedicated strictly to the platform console
        if (!isPlatformPath) {
          next = '/platform';
        }
      } else if (auth.isFirstLogin) {
        next = changingPassword ? null : '/change-password';
      } else if (auth.needsEmailVerification) {
        next = verifyingEmails ? null : '/verify-emails';
      } else if (auth.needsEmergencyContact) {
        // Own profile edit only — block browsing until emergency contact exists.
        final onOwnProfileEdit = loc == '/profile/edit' &&
            (state.uri.queryParameters['employeeId'] == null ||
                state.uri.queryParameters['employeeId'] ==
                    '${auth.user?.employeeId ?? ''}');
        final onHome = loc == '/home';
        next = (onOwnProfileEdit || onHome) ? null : '/home';
      } else {
        // Client company users and employees cannot access platform console or superadmin portal
        if (isPlatformPath || isSuperAdminPath) {
          next = '/home';
        } else if (changingPassword || verifyingEmails || loggingIn) {
          next = '/home';
        } else if (trackingSetup ||
            isPrivacyPolicy ||
            isTermsOfService ||
            isContactUs ||
            isVendorQuotePortal ||
            isVisitorPublic ||
            loc.startsWith('/access-denied')) {
          next = null; // allow full-screen tracking setup, public pages, vendor quote portal, access denied
        } else {
          // Suite access: company license ∩ user permission matrix
          final enabled = auth.user?.enabledModules ?? const ['HRMS', 'CRM', 'ERP'];
          final perms = auth.permissions;
          final role = auth.user?.role;
          final accessible = Permissions.accessibleSuites(perms, enabled, role);
          final isErp = loc.startsWith('/erp');
          final isCrm = loc.startsWith('/crm');
          final isHrms = loc == '/home' ||
              loc.startsWith('/admin') ||
              loc.startsWith('/leave') ||
              loc.startsWith('/attendance') ||
              loc.startsWith('/salary') ||
              loc.startsWith('/reimbursements') ||
              loc.startsWith('/recruitment') ||
              loc.startsWith('/letters') ||
              loc.startsWith('/lookups') ||
              loc.startsWith('/frontdesk');

          final defaultRoute = accessible.contains('HRMS')
              ? '/home'
              : (accessible.contains('ERP')
                  ? '/erp/home'
                  : (accessible.contains('CRM') ? '/crm/dashboard' : '/home'));

          if (isErp && !accessible.contains('ERP')) {
            next = defaultRoute;
          } else if (isCrm && !accessible.contains('CRM')) {
            next = defaultRoute;
          } else if (isHrms && !accessible.contains('HRMS')) {
            next = defaultRoute;
          } else {
            // Granular RBAC feature gating per role matrix
            final isChat = loc == '/chat' || loc.startsWith('/chat/');
            final isMeet = (loc == '/meet' || loc.startsWith('/meet/')) && !guestMeet;
            final isTasks = loc == '/tasks' || loc.startsWith('/tasks/');
            final isSupport = loc == '/support' || loc.startsWith('/support/');
            final isOrgTree = loc == '/org-tree' || loc.startsWith('/org-tree/');
            final isLeave = loc == '/leave' ||
                loc.startsWith('/leave/') ||
                loc.startsWith('/approvals') ||
                loc.startsWith('/admin/leaves');
            final isAttendanceReport = loc == '/admin/attendance/report' ||
                loc.startsWith('/admin/attendance/report/');
            final isAttendance = loc == '/attendance' ||
                loc.startsWith('/attendance/') ||
                loc.startsWith('/admin/attendance');
            final isPayroll = loc == '/admin/salary/payroll' ||
                loc.startsWith('/admin/salary/payroll/');
            final isSalary = !isPayroll &&
                (loc.startsWith('/salary') || loc.startsWith('/admin/salary'));
            final isWorkforce = loc.startsWith('/admin/employees');

            final canLeave = Permissions.canReadLeave(perms, role) ||
                Permissions.canWriteLeave(perms, role) ||
                Permissions.canApproveLeave(perms) ||
                Permissions.canAdminLeave(perms, role ?? '', auth.user?.employeeViewScope);
            final canAttendance = Permissions.canReadAttendance(perms, role) ||
                Permissions.canWriteAttendance(perms, role);
            final canWorkforce = Permissions.canViewWorkforce(perms, auth.user?.employeeViewScope, role);
            final canSalary = Permissions.canReadSalary(perms, role);
            final canPayroll = Permissions.canReadPayroll(perms, role);

            if (isChat && !Permissions.canReadChat(perms, role)) {
              next = defaultRoute;
            } else if (isMeet && !Permissions.canReadMeetings(perms, role)) {
              next = defaultRoute;
            } else if (isTasks && !Permissions.canReadTasks(perms, role)) {
              next = defaultRoute;
            } else if (isSupport && !Permissions.canReadSupport(perms, role)) {
              next = defaultRoute;
            } else if (isOrgTree && !Permissions.canReadOrgTree(perms, role)) {
              next = defaultRoute;
            } else if (isLeave && !canLeave) {
              next = defaultRoute;
            } else if (isAttendanceReport &&
                !Permissions.canViewAttendanceReport(
                  perms,
                  role,
                  companyAdminGranted: auth.user?.companyAdminGranted ?? false,
                )) {
              next = defaultRoute;
            } else if (isAttendance && !isAttendanceReport && !canAttendance) {
              next = defaultRoute;
            } else if (isWorkforce && !canWorkforce) {
              next = defaultRoute;
            } else if (isPayroll && !canPayroll) {
              next = defaultRoute;
            } else if (isSalary && !canSalary) {
              next = defaultRoute;
            } else if (loc.startsWith('/access-denied')) {
              next = null;
            } else if (loc.startsWith('/erp/projects') && !Permissions.canReadProjects(perms, role)) {
              next = '/access-denied?module=Projects';
            } else if (loc.startsWith('/erp/work-orders') && !Permissions.canReadWorkOrders(perms, role)) {
              next = '/access-denied?module=Work%20Orders';
            } else if (loc.startsWith('/erp/boq') && !Permissions.canReadBoq(perms, role)) {
              next = '/access-denied?module=BOQ';
            } else if (loc.startsWith('/erp/store') && !Permissions.canReadStore(perms, role)) {
              next = '/access-denied?module=Store';
            } else if (loc.startsWith('/erp/materials') && !Permissions.canReadStore(perms, role)) {
              next = '/access-denied?module=Materials';
            } else if (loc.startsWith('/erp/purchase') && !Permissions.canReadPurchase(perms, role)) {
              next = '/access-denied?module=Purchase';
            } else if ((loc.startsWith('/erp/tenders') || loc.startsWith('/erp/tender-applications')) &&
                !Permissions.canReadTenders(perms, role) &&
                !Permissions.canReadTenderApplications(perms, role)) {
              next = '/access-denied?module=Tenders';
            } else if (loc.startsWith('/erp/dpr') && !Permissions.canReadDpr(perms, role)) {
              next = '/access-denied?module=DPR';
            } else if (loc.startsWith('/erp/configurations/vendors') &&
                !Permissions.canReadContractors(perms, role)) {
              next = '/access-denied?module=Vendors';
            } else if (loc.startsWith('/erp/configurations') &&
                !Permissions.canReadErpConfig(perms, role)) {
              next = '/access-denied?module=ERP%20Configurations';
            } else if (loc.startsWith('/crm/visitor-desk') &&
                !Permissions.canReadCrmVisitorDesk(perms, role, auth.user?.subOrganization)) {
              next = '/access-denied?module=CRM%20Visitor%20Desk';
            } else if (loc.startsWith('/frontdesk') &&
                !Permissions.canReadVisitorDesk(perms, role)) {
              next = '/access-denied?module=Front%20Desk';
            } else if (loc.startsWith('/business-diary') &&
                !Permissions.canAccessBusinessDiary(perms, role)) {
              next = '/access-denied?module=Business%20Diary';
            } else if (loc.startsWith('/crm/dashboard') && !Permissions.canReadCrmDashboard(perms, role)) {
              next = Permissions.canReadCrmPreSales(perms, role) ? '/crm/pre-sales' : defaultRoute;
            } else if (loc.startsWith('/crm/pre-sales/headers') && !Permissions.canReadCrmHeaders(perms, role)) {
              next = '/access-denied?module=CRM%20Headers';
            } else if (loc.startsWith('/crm/pre-sales') && !Permissions.canReadCrmPreSales(perms, role)) {
              next = Permissions.canReadCrmDashboard(perms, role) ? '/crm/dashboard' : defaultRoute;
            } else if (loc.startsWith('/crm/sales') && !Permissions.canReadCrmSales(perms, role)) {
              next = '/access-denied?module=CRM%20Sales';
            } else if (loc.startsWith('/crm/partners') &&
                !Permissions.canReadCrmPartners(perms, role)) {
              next = '/access-denied?module=Partners';
            } else if (loc.startsWith('/crm/virtual-building') &&
                (!Permissions.canReadCrmSales(perms, role) && !Permissions.canReadCrmVisitorDesk(perms, role))) {
              next = '/access-denied?module=Virtual%20Building';
            } else if (loc.startsWith('/crm/post-sales') && !Permissions.canReadCrmPostSales(perms, role)) {
              next = '/access-denied?module=Post%20Sales';
            } else if (loc.startsWith('/crm/bin') && !Permissions.canReadCrmBin(perms, role)) {
              next = '/access-denied?module=CRM%20Bin';
            } else if (loc.startsWith('/crm/settings') && !Permissions.canReadCrmSettings(perms, role)) {
              next = '/access-denied?module=CRM%20Settings';
            } else if (loc.startsWith('/crm/lead-mine')) {
              final r = (role ?? '').toUpperCase().replaceAll(RegExp(r'[\s_-]+'), '');
              final adminOk = Permissions.isAdmin(role) ||
                  const ['ADMIN', 'SUPERADMIN', 'SYSTEMADMIN', 'ITADMIN'].contains(r);
              if (!adminOk) next = '/access-denied?module=Lead%20Mine';
            } else if (loc.startsWith('/crm/ops-health')) {
              final r = (role ?? '').toUpperCase().replaceAll(RegExp(r'[\s_-]+'), '');
              final opsOk = Permissions.isAdmin(role) ||
                  const ['ADMIN', 'SUPERADMIN', 'SYSTEMADMIN', 'ITADMIN'].contains(r);
              if (!opsOk) next = '/access-denied?module=Ops%20Health';
            } else if (loc.startsWith('/admin/earth') && !Permissions.canReadGoogleEarth(perms, role)) {
              next = '/access-denied?module=NB%20Earth';
            } else if (loc.startsWith('/admin/roles') && !Permissions.canManageRoles(perms, role)) {
              next = '/access-denied?module=Roles';
            } else if (loc.startsWith('/admin/users') && !Permissions.canManageUsers(perms, role)) {
              next = '/access-denied?module=Users';
            } else if (loc.startsWith('/admin/configurations/notifications') &&
                !Permissions.canManageNotificationAdmin(perms, role)) {
              next = '/access-denied?module=Notification%20Admin';
            } else if (loc.startsWith('/repository') && !Permissions.canReadRepository(perms, role)) {
              next = '/access-denied?module=Repository';
            } else if (loc.startsWith('/recruitment') && !Permissions.canReadRecruitment(perms, role)) {
              next = '/access-denied?module=Recruitment';
            } else if (loc.startsWith('/reimbursements') && !Permissions.canReadReimbursements(perms, role)) {
              next = '/access-denied?module=Reimbursements';
            }
          }
        }
      }

      if (next != null) {
        AppLogger.router.i('redirect $loc → $next');
      }
      return next;
    },
    routes: [
      GoRoute(path: '/', redirect: (context, state) => '/login'),
      GoRoute(
        path: '/access-denied',
        builder: (context, state) => AccessDeniedScreen(
          moduleName: state.uri.queryParameters['module'],
          message: state.uri.queryParameters['message'],
        ),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/forgot-password',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(path: '/superadmin', redirect: (context, state) => '/superadmin/login'),
      GoRoute(
        path: '/superadmin/login',
        builder: (context, state) => const SuperadminLoginScreen(),
      ),
      GoRoute(
        path: '/change-password',
        builder: (context, state) => const ChangePasswordScreen(),
      ),
      GoRoute(
        path: '/verify-emails',
        builder: (context, state) => const VerifyEmailsScreen(),
      ),
      GoRoute(
        path: '/tracking/setup',
        builder: (context, state) => const AutostartOnboardingScreen(),
      ),
      GoRoute(
        path: '/privacypolicy',
        builder: (context, state) => const PrivacyPolicyScreen(),
      ),
      GoRoute(
        path: '/termsofservice',
        builder: (context, state) => const TermsOfServiceScreen(),
      ),
      GoRoute(
        path: '/terms',
        redirect: (context, state) => '/termsofservice',
      ),
      GoRoute(
        path: '/contactus',
        builder: (context, state) => const ContactUsScreen(),
      ),
      // Building-specific only — bare /visitor-entry is not a valid poster URL.
      GoRoute(
        path: '/visitor-entry',
        builder: (context, state) => const PublicVisitorEntryScreen(buildingId: ''),
      ),
      GoRoute(
        path: '/visitor-entry/:buildingId',
        builder: (context, state) => PublicVisitorEntryScreen(
          buildingId: state.pathParameters['buildingId'] ?? '',
        ),
      ),
      GoRoute(
        path: '/support/:id/remote',
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? '';
          final extra = state.extra as Map<String, dynamic>?;
          return RemoteOperatorScreen(
            ticketId: id,
            sessionId: extra?['sessionId']?.toString() ??
                state.uri.queryParameters['sessionId'] ??
                '',
            roomName: extra?['roomName']?.toString() ??
                state.uri.queryParameters['roomName'] ??
                'remote-$id',
            token: extra?['token']?.toString() ??
                state.uri.queryParameters['token'],
            livekitUrl: extra?['livekitUrl']?.toString() ??
                state.uri.queryParameters['livekitUrl'],
          );
        },
      ),
      GoRoute(
        path: '/meet/recording/:id',
        builder: (context, state) => MeetRecordingScreen(
          meetingId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        path: '/meet/r/:code',
        builder: (context, state) {
          final flags = meetRouteFlags(state.uri);
          return MeetRoomScreen(
            code: sanitizeMeetCode(state.pathParameters['code']),
            voiceOnly: flags.voice,
            autoJoin: flags.auto,
          );
        },
      ),
      GoRoute(
        path: '/meet/guest/:code',
        builder: (context, state) {
          final flags = meetRouteFlags(state.uri);
          return MeetRoomScreen(
            code: sanitizeMeetCode(state.pathParameters['code']),
            asGuest: true,
            voiceOnly: flags.voice,
            autoJoin: flags.auto,
          );
        },
      ),
      GoRoute(
        path: '/client-portal',
        builder: (context, state) {
          final token = state.uri.queryParameters['token'] ?? '';
          if (kIsWeb) {
            final origin = AppConfig.apiBaseUrl.replaceAll(RegExp(r'/api/?$'), '');
            final portalUrl = origin.contains('localhost')
                ? '$origin/client-portal?token=$token'
                : '/api/client-portal?token=$token';
            launchUrl(Uri.parse(portalUrl), webOnlyWindowName: '_self');
          }
          return const Scaffold(
            backgroundColor: Color(0xFF0B1120),
            body: Center(
              child: CircularProgressIndicator(color: Color(0xFFF59E0B)),
            ),
          );
        },
      ),
      GoRoute(
        path: '/vendor-quote/:token',
        builder: (context, state) {
          final token = state.pathParameters['token'] ?? '';
          return VendorQuotationPortalScreen(token: token);
        },
      ),
      ShellRoute(
        navigatorKey: shellNavigatorKey,
        // pageBuilder (without state.pageKey) avoids Duplicate GlobalKey int
        // assertions that ShellRoute.builder can trigger on hot reload/push.
        pageBuilder: (context, state, child) {
          return NoTransitionPage<void>(
            child: ResponsiveShell(child: child),
          );
        },
        routes: [
          GoRoute(
            path: '/platform',
            builder: (context, state) {
              final tab = int.tryParse(state.uri.queryParameters['tab'] ?? '') ?? 0;
              return PlatformConsoleScreen(
                key: ValueKey('platform_console_screen_$tab'),
                initialTab: tab,
              );
            },
          ),
          GoRoute(
            path: '/home',
            builder: (context, state) => const HomeScreen(),
          ),
          GoRoute(
            path: '/software-tour',
            builder: (context, state) => const SoftwareTourHubScreen(),
          ),
          GoRoute(
            path: '/notifications',
            builder: (context, state) => const NotificationsScreen(),
          ),
          GoRoute(
            path: '/crm',
            redirect: (context, state) => '/crm/dashboard',
          ),
          GoRoute(
            path: '/crm/dashboard',
            builder: (context, state) => const CrmDashboardScreen(),
          ),
          GoRoute(
            path: '/crm/pre-sales',
            builder: (context, state) => CrmPreSalesScreen(
              focusLeadId: state.uri.queryParameters['leadId'],
              initialScope: state.uri.queryParameters['scope'],
              initialTabIndex: int.tryParse(state.uri.queryParameters['tab'] ?? ''),
              initialStatusFilter: state.uri.queryParameters['status'],
              initialFlowFilter: state.uri.queryParameters['flow'],
              initialCallStatus: state.uri.queryParameters['callStatus'],
            ),
          ),
          GoRoute(
            path: '/crm/pre-sales/headers',
            builder: (context, state) => const CrmHeadersScreen(),
          ),
          GoRoute(
            path: '/crm/headers',
            redirect: (context, state) => '/crm/pre-sales/headers',
          ),
          GoRoute(
            path: '/crm/presales',
            redirect: (context, state) => '/crm/pre-sales',
          ),
          GoRoute(
            path: '/crm/partners',
            builder: (context, state) => const CrmPartnersScreen(),
          ),
          GoRoute(
            path: '/crm/sales',
            builder: (context, state) => const CrmSalesScreen(),
          ),
          GoRoute(
            path: '/crm/virtual-building',
            redirect: (context, state) {
              if (CrmRepository.crmScopeNotifier.value == 'NB_FINSERVE') {
                return '/crm/pre-sales';
              }
              return null;
            },
            builder: (context, state) => const CrmVirtualBuildingScreen(),
          ),
          GoRoute(
            path: '/crm/post-sales',
            builder: (context, state) => const CrmPostSalesScreen(),
          ),
          GoRoute(
            path: '/crm/postsales',
            redirect: (context, state) => '/crm/post-sales',
          ),
          GoRoute(
            path: '/crm/bin',
            builder: (context, state) => const CrmBinScreen(),
          ),
          GoRoute(
            path: '/crm/lead-mine',
            builder: (context, state) => const CrmLeadMineScreen(),
          ),
          GoRoute(
            path: '/crm/lead-mine/:id',
            builder: (context, state) {
              final id = state.pathParameters['id'] ?? '';
              final extra = state.extra is CrmLead ? state.extra as CrmLead : null;
              return CrmLeadDetailScreen(leadId: id, initialLead: extra);
            },
          ),
          GoRoute(
            path: '/crm/settings',
            builder: (context, state) => const CrmSettingsScreen(),
          ),
          GoRoute(
            path: '/crm/ops-health',
            builder: (context, state) => const CrmOpsHealthScreen(),
          ),
          GoRoute(
            path: '/crm/visitor-desk',
            redirect: (context, state) {
              if (CrmRepository.crmScopeNotifier.value == 'NB_FINSERVE') {
                return '/crm/pre-sales';
              }
              return null;
            },
            builder: (context, state) => const CrmVisitorDeskScreen(),
          ),
          GoRoute(
            path: '/frontdesk/visitors',
            builder: (context, state) => const VisitorDeskScreen(),
          ),
          GoRoute(
            path: '/business-diary',
            builder: (context, state) {
              final id = state.uri.queryParameters['id'];
              return BusinessDiaryScreen(initialEntryId: id);
            },
          ),
          GoRoute(
            path: '/org-tree',
            builder: (context, state) => const EmployeeTreeScreen(),
          ),
          GoRoute(
            path: '/tasks',
            builder: (context, state) => const TasksHubScreen(),
          ),
          GoRoute(
            path: '/support',
            builder: (context, state) => const SupportHubScreen(),
          ),
          GoRoute(
            path: '/support/new',
            builder: (context, state) => const SupportRaiseScreen(),
          ),
          GoRoute(
            path: '/support/handlers',
            builder: (context, state) => const SupportHandlersScreen(),
          ),
          GoRoute(
            path: '/support/:id',
            builder: (context, state) {
              final id = state.pathParameters['id'] ?? '';
              if (id.isEmpty || id == 'new' || id == 'handlers') {
                return const Scaffold(body: Center(child: Text('Invalid ticket')));
              }
              return SupportDetailScreen(ticketId: id);
            },
          ),
          GoRoute(
            path: '/erp/home',
            builder: (context, state) => const ErpHomeScreen(),
          ),
          GoRoute(
            path: '/erp/projects',
            builder: (context, state) => const ProjectsListScreen(),
          ),
          GoRoute(
            path: '/erp/projects/new',
            builder: (context, state) => const ProjectFormScreen(),
          ),
          GoRoute(
            path: '/erp/projects/:id',
            builder: (context, state) {
              final id = state.pathParameters['id'];
              if (id == null || id.isEmpty) {
                return const Scaffold(body: Center(child: Text('Invalid project')));
              }
              return ProjectFormScreen(projectId: id);
            },
          ),
          GoRoute(
            path: '/erp/structure/:projectId',
            builder: (context, state) {
              return ProjectStructureScreen(
                projectId: state.pathParameters['projectId'] ?? '',
              );
            },
            routes: [
              GoRoute(
                path: 'towers/new',
                builder: (context, state) {
                  return TowerFormScreen(
                    projectId: state.pathParameters['projectId'] ?? '',
                  );
                },
              ),
              GoRoute(
                path: 'towers/:towerId/units/:unitId',
                builder: (context, state) {
                  return UnitFormScreen(
                    projectId: state.pathParameters['projectId'] ?? '',
                    towerId: state.pathParameters['towerId'] ?? '',
                    unitId: state.pathParameters['unitId'] ?? '',
                  );
                },
              ),
              GoRoute(
                path: 'towers/:towerId/units',
                builder: (context, state) {
                  return TowerUnitsScreen(
                    projectId: state.pathParameters['projectId'] ?? '',
                    towerId: state.pathParameters['towerId'] ?? '',
                  );
                },
              ),
              GoRoute(
                path: 'towers/:towerId',
                builder: (context, state) {
                  return TowerFormScreen(
                    projectId: state.pathParameters['projectId'] ?? '',
                    towerId: state.pathParameters['towerId'],
                  );
                },
              ),
            ],
          ),
          GoRoute(
            path: '/erp/configurations',
            builder: (context, state) => const ErpConfigurationsScreen(),
          ),
          GoRoute(
            path: '/erp/configurations/payment-terms',
            builder: (context, state) => const PaymentTermsConfigScreen(),
          ),
          GoRoute(
            path: '/erp/configurations/pricing-formulas',
            builder: (context, state) => const PricingFormulasConfigScreen(),
          ),
          GoRoute(
            path: '/erp/configurations/activities',
            builder: (context, state) => const ActivitiesConfigScreen(),
          ),
          GoRoute(
            path: '/erp/configurations/vendors',
            builder: (context, state) => const ContractorsConfigScreen(),
          ),
          GoRoute(
            path: '/erp/configurations/vendors/new',
            builder: (context, state) => const ContractorFormScreen(),
          ),
          GoRoute(
            path: '/erp/configurations/vendors/:id/edit',
            builder: (context, state) {
              final id = state.pathParameters['id'] ?? '';
              return ContractorFormScreen(id: id);
            },
          ),
          // Legacy redirects
          GoRoute(
            path: '/erp/configurations/contractors',
            redirect: (context, state) => '/erp/configurations/vendors',
          ),
          GoRoute(
            path: '/erp/configurations/contractors/new',
            redirect: (context, state) => '/erp/configurations/vendors/new',
          ),
          GoRoute(
            path: '/erp/configurations/contractors/:id/edit',
            redirect: (context, state) {
              final id = state.pathParameters['id'] ?? '';
              return '/erp/configurations/vendors/$id/edit';
            },
          ),
          GoRoute(
            path: '/erp/configurations/lookups/:category',
            builder: (context, state) {
              final category = state.pathParameters['category'] ?? '';
              return LookupCategoryScreen(
                category: category,
                fallbackLocation: '/erp/configurations',
              );
            },
          ),
          GoRoute(
            path: '/erp/work-orders',
            builder: (context, state) => const WorkOrdersListScreen(),
          ),
          GoRoute(
            path: '/erp/work-orders/new',
            builder: (context, state) => const WorkOrderFormScreen(),
          ),
          GoRoute(
            path: '/erp/work-orders/:id/edit',
            builder: (context, state) {
              final id = state.pathParameters['id'] ?? '';
              return WorkOrderFormScreen(id: id);
            },
          ),
          GoRoute(
            path: '/erp/work-orders/:id',
            builder: (context, state) {
              final id = state.pathParameters['id'] ?? '';
              return WorkOrderDetailScreen(id: id);
            },
          ),
          GoRoute(
            path: '/erp/boq',
            builder: (context, state) => const BoqListScreen(),
          ),
          GoRoute(
            path: '/erp/boq/new',
            builder: (context, state) => const BoqFormScreen(),
          ),
          GoRoute(
            path: '/erp/boq/:id/edit',
            builder: (context, state) {
              final id = state.pathParameters['id'] ?? '';
              return BoqFormScreen(id: id);
            },
          ),
          GoRoute(
            path: '/erp/tenders',
            builder: (context, state) => const TenderListScreen(),
          ),
          GoRoute(
            path: '/erp/tenders/new',
            builder: (context, state) => const TenderFormScreen(),
          ),
          GoRoute(
            path: '/erp/tenders/:id/edit',
            builder: (context, state) {
              final id = state.pathParameters['id'] ?? '';
              return TenderFormScreen(id: id);
            },
          ),
          GoRoute(
            path: '/erp/tender-applications',
            builder: (context, state) => const TenderApplicationsScreen(),
          ),
          GoRoute(
            path: '/erp/tender-applications/new',
            builder: (context, state) => const TenderApplicationFormScreen(),
          ),
          GoRoute(
            path: '/erp/dpr',
            builder: (context, state) => const DprListScreen(),
          ),
          GoRoute(
            path: '/erp/dpr/new',
            builder: (context, state) => const DprFormScreen(),
          ),
          GoRoute(
            path: '/erp/dpr/:id/edit',
            builder: (context, state) {
              final id = state.pathParameters['id'] ?? '';
              return DprFormScreen(dprId: id);
            },
          ),
          GoRoute(
            path: '/erp/dpr/:id',
            builder: (context, state) {
              final id = state.pathParameters['id'] ?? '';
              return DprDetailScreen(id: id);
            },
          ),
          GoRoute(
            path: '/erp/store',
            builder: (context, state) => const StoreConfigScreen(),
          ),
          GoRoute(
            path: '/erp/materials',
            builder: (context, state) => const MaterialsConfigScreen(),
          ),
          GoRoute(
            path: '/erp/store/purchase-requests',
            builder: (context, state) => const PurchaseRequestListScreen(),
          ),
          GoRoute(
            path: '/erp/store/purchase-requests/new',
            builder: (context, state) => const PurchaseRequestFormScreen(),
          ),
          GoRoute(
            path: '/erp/store/purchase-requests/:id',
            builder: (context, state) {
              final id = state.pathParameters['id'] ?? '';
              return PurchaseRequestFormScreen(id: id);
            },
          ),
          GoRoute(
            path: '/erp/purchase',
            builder: (context, state) => const PurchaseHomeScreen(),
          ),
          GoRoute(
            path: '/erp/purchase/direct-po',
            builder: (context, state) => const DirectPurchaseOrderScreen(),
          ),
          GoRoute(
            path: '/erp/purchase/requests/:id/quotations',
            builder: (context, state) {
              final id = state.pathParameters['id'] ?? '';
              return PurchaseQuotationScreen(purchaseRequestId: id);
            },
          ),
          GoRoute(
            path: '/erp/configurations/inventory',
            builder: (context, state) => const InventoryConfigScreen(),
          ),
          GoRoute(
            path: '/erp/configurations/store',
            builder: (context, state) => const StoreConfigScreen(),
          ),
          GoRoute(
            path: '/erp/configurations/materials',
            builder: (context, state) => const MaterialsConfigScreen(),
          ),
          GoRoute(
            path: '/erp/configurations/machines',
            builder: (context, state) => const StoreConfigScreen(initialTab: 1),
          ),
          GoRoute(
            path: '/erp/configurations/labour',
            builder: (context, state) => const LabourConfigScreen(),
          ),
          GoRoute(
            path: '/erp/configurations/stores',
            builder: (context, state) => const StoreMastersConfigScreen(),
          ),
          GoRoute(
            path: '/chat',
            builder: (context, state) => const ChatHubScreen(),
          ),
          GoRoute(
            path: '/meet/invite-people',
            builder: (context, state) {
              final extra = state.extra;
              if (extra is MeetInviteResult) {
                return MeetInvitePeopleScreen(
                  initialSelected: extra.ids,
                  initialPeople: extra.people,
                );
              }
              return const MeetInvitePeopleScreen();
            },
          ),
          GoRoute(
            path: '/meet/schedule/:id',
            builder: (context, state) => MeetScheduleScreen(
              meetingId: state.pathParameters['id'],
            ),
          ),
          GoRoute(
            path: '/meet/schedule',
            builder: (context, state) => const MeetScheduleScreen(),
          ),
          GoRoute(
            path: '/meet/scheduled',
            builder: (context, state) => const MeetListScreen(kind: MeetListKind.scheduled),
          ),
          GoRoute(
            path: '/meet/past',
            builder: (context, state) => const MeetListScreen(kind: MeetListKind.past),
          ),
          GoRoute(
            path: '/meet/org',
            builder: (context, state) => const MeetListScreen(kind: MeetListKind.org),
          ),
          GoRoute(
            path: '/meet',
            builder: (context, state) => const MeetHubScreen(),
          ),
          GoRoute(
            path: '/leave',
            builder: (context, state) => const LeaveHubScreen(),
          ),
          GoRoute(
            path: '/leave/apply',
            builder: (context, state) => const LeaveApplyScreen(),
          ),
          GoRoute(
            path: '/leave/history',
            builder: (context, state) => const LeaveHistoryScreen(),
          ),
          GoRoute(
            path: '/reimbursements',
            builder: (context, state) => const ReimbursementsHubScreen(),
          ),
          GoRoute(
            path: '/reimbursements/apply',
            builder: (context, state) => const ReimbursementApplyScreen(),
          ),
          GoRoute(
            path: '/reimbursements/apply-on-behalf',
            builder: (context, state) => const ReimbursementApplyScreen(onBehalf: true),
          ),
          GoRoute(
            path: '/reimbursements/types',
            builder: (context, state) => const ReimbursementTypesAdminScreen(),
          ),
          GoRoute(
            path: '/reimbursements/admin',
            builder: (context, state) => const ReimbursementsAdminScreen(),
          ),
          GoRoute(
            path: '/recruitment',
            builder: (context, state) => const RecruitmentHubScreen(),
          ),
          GoRoute(
            path: '/repository',
            builder: (context, state) => const RepositoryHubScreen(),
          ),
          GoRoute(
            path: '/recruitment/candidates/:id',
            builder: (context, state) => CandidateDetailScreen(
              candidateId: state.pathParameters['id'] ?? '',
            ),
          ),
          GoRoute(
            path: '/approvals',
            builder: (context, state) => const LeaveApprovalsScreen(),
          ),
          GoRoute(
            path: '/approvals/history',
            builder: (context, state) => const LeaveApprovalsHistoryScreen(),
          ),
          GoRoute(
            path: '/admin/leaves',
            builder: (context, state) => const AdminLeavesScreen(),
          ),
          GoRoute(
            path: '/admin/leaves/pending',
            builder: (context, state) => const AdminLeavesPendingScreen(),
          ),
          GoRoute(
            path: '/admin/leaves/settings',
            builder: (context, state) => const AdminLeavesSettingsScreen(),
          ),
          GoRoute(
            path: '/admin/leaves/holidays',
            builder: (context, state) => const AdminLeavesHolidaysScreen(),
          ),
          GoRoute(
            path: '/attendance',
            builder: (context, state) {
              final action = state.uri.queryParameters['action'];
              return AttendanceScreen(initialAction: action);
            },
          ),
          GoRoute(
            path: '/admin/attendance',
            builder: (context, state) => const AdminAttendanceScreen(),
          ),
          GoRoute(
            path: '/admin/attendance/report',
            builder: (context, state) => const AdminAttendanceReportScreen(),
          ),
          GoRoute(
            path: '/admin/attendance/device',
            builder: (context, state) => const DeviceAttendanceScreen(),
          ),
          GoRoute(
            path: '/admin/attendance/locations',
            builder: (context, state) => const AdminLocationsScreen(),
          ),
          GoRoute(
            path: '/admin/attendance/employee/:employeeId',
            builder: (context, state) {
              final id =
                  int.tryParse(state.pathParameters['employeeId'] ?? '') ?? 0;
              return AdminEmployeeAttendanceHistoryScreen(employeeId: id);
            },
          ),
          GoRoute(
            path: '/profile',
            builder: (context, state) {
              final idStr = state.uri.queryParameters['employeeId'];
              final id = idStr != null ? int.tryParse(idStr) : null;
              return ProfileScreen(employeeId: id);
            },
          ),
          GoRoute(
            path: '/profile/edit',
            builder: (context, state) {
              final idStr = state.uri.queryParameters['employeeId'];
              final id = idStr != null ? int.tryParse(idStr) : null;
              return ProfileEditScreen(employeeId: id);
            },
          ),
          GoRoute(
            path: '/profile/salary-slip/:recordId',
            builder: (context, state) {
              final recordId = state.pathParameters['recordId'] ?? '';
              final employeeId =
                  int.tryParse(state.uri.queryParameters['employeeId'] ?? '') ??
                  0;
              if (recordId.isEmpty || employeeId == 0) {
                return const Scaffold(
                  body: Center(child: Text('Invalid slip request')),
                );
              }
              return EmployeeSalarySlipScreen(
                recordId: recordId,
                employeeId: employeeId,
              );
            },
          ),
          GoRoute(
            path: '/admin/dashboard',
            builder: (context, state) => const AdminDashboardScreen(),
          ),
          GoRoute(
            path: '/admin/earth/dashboard',
            builder: (context, state) => EarthDashboardScreen(
              repository: context.read<EarthRepository>(),
            ),
          ),
          GoRoute(
            path: '/admin/earth',
            builder: (context, state) => const EarthHubScreen(),
          ),
          GoRoute(
            path: '/admin/configurations',
            builder: (context, state) => const ConfigurationsHubScreen(),
          ),
          GoRoute(
            path: '/admin/configurations/organizations',
            builder: (context, state) => const OrganizationsScreen(),
          ),
          GoRoute(
            path: '/admin/configurations/letters',
            builder: (context, state) => const AdminLettersConfigScreen(),
          ),
          GoRoute(
            path: '/admin/configurations/notifications',
            builder: (context, state) => const AdminNotificationSettingsScreen(),
          ),
          GoRoute(
            path: '/admin/storage',
            builder: (context, state) => const AdminStorageScreen(),
          ),
          GoRoute(
            path: '/admin/configurations/lookups/:category',
            builder: (context, state) {
              final category = state.pathParameters['category'] ?? '';
              return LookupCategoryScreen(category: category);
            },
          ),
          // Keep legacy path working (redirect-style alias)
          GoRoute(
            path: '/admin/organizations',
            redirect: (context, state) => '/admin/configurations/organizations',
          ),
          GoRoute(
            path: '/admin/institutes',
            builder: (context, state) => const InstitutesScreen(),
          ),
          GoRoute(
            path: '/admin/institutes/:id',
            builder: (context, state) {
              final id = state.pathParameters['id'];
              if (id == null || id.isEmpty) {
                return const Scaffold(
                  body: Center(child: Text('Invalid Subsidiary Company ID')),
                );
              }
              return InstituteDetailScreen(instituteId: id);
            },
          ),
          GoRoute(
            path: '/admin/designations',
            builder: (context, state) => BlocProvider(
              create: (context) => DesignationsBloc(
                orgRepository: context.read<OrgRepository>(),
              ),
              child: const DesignationsScreen(),
            ),
          ),
          GoRoute(
            path: '/admin/employees',
            builder: (context, state) => const AdminEmployeesScreen(),
          ),
          GoRoute(
            path: '/admin/employees/:id',
            builder: (context, state) {
              final idStr = state.pathParameters['id'];
              final id = idStr != null ? int.tryParse(idStr) : null;
              if (id == null) {
                return const Scaffold(
                  body: Center(child: Text('Invalid Employee ID')),
                );
              }
              return AdminEmployeeDetailScreen(employeeId: id);
            },
          ),
          GoRoute(
            path: '/admin/approvals',
            builder: (context, state) => const AdminApprovalsScreen(),
          ),
          GoRoute(
            path: '/admin/live-tracking',
            builder: (context, state) => const AdminLiveTrackingScreen(),
          ),
          GoRoute(
            path: '/admin/live-tracking/employee/:employeeId',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['employeeId'] ?? '');
              if (id == null) {
                return const Scaffold(
                  body: Center(child: Text('Invalid Employee ID')),
                );
              }
              return AdminEmployeeLiveTrackingScreen(employeeId: id);
            },
          ),
          GoRoute(
            path: '/admin/tracking-hub',
            builder: (context, state) => TrackingHubScreen(
              initialDate: state.uri.queryParameters['date'],
              initialEmployeeId: state.uri.queryParameters['employeeId'],
            ),
          ),
          GoRoute(
            path: '/admin/tracking-hub/employee/:employeeId',
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['employeeId'] ?? '');
              if (id == null) {
                return const Scaffold(
                  body: Center(child: Text('Invalid Employee ID')),
                );
              }
              return TrackingHubEmployeeDetailScreen(
                employeeId: id,
                date: state.uri.queryParameters['date'],
              );
            },
          ),
          GoRoute(
            path: '/admin/tracking-hub/trip/:id',
            builder: (context, state) {
              final id = state.pathParameters['id'];
              if (id == null || id.isEmpty) {
                return const Scaffold(
                  body: Center(child: Text('Invalid Trip ID')),
                );
              }
              return TripDetailHubScreen(tripId: id);
            },
          ),
          GoRoute(
            path: '/admin/trips',
            builder: (context, state) => const AdminTripsScreen(),
          ),
          GoRoute(
            path: '/admin/trips/:id',
            builder: (context, state) {
              final id = state.pathParameters['id'];
              if (id == null || id.isEmpty) {
                return const Scaffold(
                  body: Center(child: Text('Invalid Trip ID')),
                );
              }
              return AdminTripReplayScreen(tripId: id);
            },
          ),
          GoRoute(
            path: '/admin/audit',
            builder: (context, state) => const AdminAuditStubScreen(),
          ),
          GoRoute(
            path: '/admin/login-logs',
            builder: (context, state) => BlocProvider(
              create: (context) => AdminLoginLogsBloc(
                dio: context.read<DioClient>(),
              ),
              child: const AdminLoginLogsScreen(),
            ),
          ),
          GoRoute(
            path: '/admin/users',
            builder: (context, state) => BlocProvider(
              create: (context) => AdminUsersBloc(
                rbacRepository: context.read<RbacRepository>(),
              ),
              child: const AdminUsersScreen(),
            ),
          ),
          GoRoute(
            path: '/admin/roles',
            builder: (context, state) => BlocProvider(
              create: (context) => AdminRolesBloc(
                rbacRepository: context.read<RbacRepository>(),
              ),
              child: const AdminRolesScreen(),
            ),
          ),
          GoRoute(
            path: '/admin/roles/employees/:userId',
            builder: (context, state) {
              final userId = state.pathParameters['userId'];
              if (userId == null || userId.isEmpty) {
                return const Scaffold(
                  body: Center(child: Text('Invalid User ID')),
                );
              }
              final name = state.uri.queryParameters['name'];
              return BlocProvider(
                create: (context) => AdminEmployeePermissionBloc(
                  rbacRepository: context.read<RbacRepository>(),
                ),
                child: AdminEmployeePermissionScreen(
                  userId: userId,
                  displayName: name,
                ),
              );
            },
          ),
          GoRoute(
            path: '/admin/roles/:id',
            builder: (context, state) {
              final id = state.pathParameters['id'];
              if (id == null || id.isEmpty) {
                return const Scaffold(
                  body: Center(child: Text('Invalid Role ID')),
                );
              }
              return BlocProvider(
                create: (context) => AdminRoleDetailBloc(
                  rbacRepository: context.read<RbacRepository>(),
                ),
                child: AdminRoleDetailScreen(roleId: id),
              );
            },
          ),
          GoRoute(
            path: '/admin/salary/commissions',
            builder: (context, state) => const AdminSalaryCommissionsScreen(),
          ),
          GoRoute(
            path: '/admin/salary/commissions/:id',
            builder: (context, state) {
              final id = state.pathParameters['id'];
              if (id == null || id.isEmpty) {
                return const Scaffold(
                  body: Center(child: Text('Invalid commission ID')),
                );
              }
              return AdminSalaryCommissionDetailScreen(commissionId: id);
            },
          ),
          GoRoute(
            path: '/admin/salary/structures',
            builder: (context, state) => const AdminSalaryStructuresScreen(),
          ),
          GoRoute(
            path: '/admin/salary/structures/:designationId/:commission',
            builder: (context, state) {
              final designationId = state.pathParameters['designationId'];
              final commission = state.pathParameters['commission'];
              if (designationId == null || commission == null) {
                return const Scaffold(
                  body: Center(child: Text('Invalid structure route')),
                );
              }
              return AdminSalaryStructureDetailScreen(
                designationId: designationId,
                commission: commission,
                templateId: state.uri.queryParameters['templateId'],
              );
            },
          ),
          GoRoute(
            path: '/admin/salary/entry',
            builder: (context, state) => const AdminSalaryEntryScreen(),
          ),
          GoRoute(
            path: '/admin/salary/payroll',
            builder: (context, state) => const AdminPayrollMonthScreen(),
          ),
          GoRoute(
            path: '/admin/salary/records',
            builder: (context, state) => const AdminSalaryRecordsScreen(),
          ),
          GoRoute(
            path: '/admin/salary/records/:id/slip',
            builder: (context, state) {
              final id = state.pathParameters['id'];
              if (id == null || id.isEmpty) {
                return const Scaffold(
                  body: Center(child: Text('Invalid record ID')),
                );
              }
              return AdminSalarySlipScreen(recordId: id);
            },
          ),
        ],
      ),
    ],
  );

  AppNavigationService.attach(router, rootNavigatorKey);
  return router;
}
