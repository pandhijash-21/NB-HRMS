import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_route_history.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/tour/models/tour_models.dart';
import '../../../../core/tour/widgets/tour_target.dart';
import '../../../../core/widgets/zoomable_photo.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../profile_notifier.dart';
import '../widgets/profile_tabs.dart';
import '../../domain/profile_models.dart';
import '../../../auth/domain/permissions.dart';
import '../widgets/employee_attendance_tab.dart';
import '../widgets/edit_experience_tab.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  final int? employeeId;

  const ProfileScreen({super.key, this.employeeId});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen>
    with SingleTickerProviderStateMixin {
  TabController? _tabController;
  int _tabCount = 0;

  void _syncTabController(int count) {
    if (_tabController != null && _tabCount == count) return;
    _tabController?.dispose();
    _tabController = TabController(length: count, vsync: this);
    _tabCount = count;
  }

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      final auth = ref.read(authNotifierProvider);
      final empId = widget.employeeId ?? auth.user?.employeeId;
      if (empId == null) return;
      final current = ref.read(activeProfileEmployeeIdProvider);
      if (current != empId) {
        ref.read(activeProfileEmployeeIdProvider.notifier).set(empId);
      } else {
        ref.read(profileProvider.notifier).refresh();
      }
    });
  }

  @override
  void dispose() {
    _tabController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authNotifierProvider);
    final empId = widget.employeeId ?? authState.user?.employeeId;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (empId == null) {
      return _buildAdminProfileScreen(context, authState.user, isDark);
    }
    final profileAsyncVal = ref.watch(profileProvider);

    final role = authState.user?.role;
    final perms = authState.permissions;
    final canWriteAnyProfileTab =
        Permissions.canWriteProfileGeneral(perms, role) ||
        Permissions.canWriteProfilePersonal(perms, role) ||
        Permissions.canWriteProfileAddress(perms, role) ||
        Permissions.canWriteProfileOther(perms, role) ||
        Permissions.canWriteProfileFamily(perms, role) ||
        Permissions.hasPermission(perms, 'EDUCATION', 'WRITE') ||
        Permissions.hasPermission(perms, 'EXPERIENCE', 'WRITE') ||
        Permissions.hasPermission(perms, 'DOCUMENTS', 'WRITE') ||
        Permissions.hasPermission(perms, 'BANK_DETAILS', 'WRITE') ||
        Permissions.hasPermission(perms, 'SALARY', 'WRITE') ||
        Permissions.hasPermission(perms, 'PERSONAL_INFO', 'WRITE');
    final isOwnProfile = authState.user?.employeeId == empId;
    final canEdit = canWriteAnyProfileTab && (isOwnProfile || Permissions.hasPermission(perms, 'PERSONAL_INFO', 'WRITE'));

    final canManageLetters =
        Permissions.canManageLetters(
          authState.permissions,
          authState.user?.role,
        ) &&
        !isOwnProfile;

    final canManageAttendanceSettings =
        Permissions.canManageEmployeeAttendance(
          authState.permissions,
          authState.user?.role,
        );

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF121212)
          : const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          'Employee Profile',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 20,
            color: isDark ? Colors.white : const Color(0xFF212F3D),
            letterSpacing: -0.5,
          ),
        ),
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_rounded,
            color: isDark
                ? Colors.white.withValues(alpha: 0.8)
                : const Color(0xFF212F3D),
          ),
          tooltip: 'Back',
          onPressed: () => tryAppGoBack(context, fallback: '/home'),
        ),
        actions: [
          if (canEdit)
            Padding(
              padding: const EdgeInsets.only(right: 8.0),
              child: TourTarget(
                id: TourIds.step('hrms.profile', 3),
                child: Builder(
                  builder: (context) {
                    final isPhone = MediaQuery.sizeOf(context).width < 600;
                    void onEdit() {
                      context.push(
                        widget.employeeId != null
                            ? '/profile/edit?employeeId=$empId'
                            : '/profile/edit',
                      );
                    }

                    if (isPhone) {
                      return IconButton(
                        tooltip: 'Edit Profile',
                        onPressed: onEdit,
                        icon: Icon(
                          Icons.edit_outlined,
                          color: isDark
                              ? const Color(0xFFE2D6BE)
                              : const Color(0xFF263238),
                        ),
                      );
                    }
                    return OutlinedButton.icon(
                      onPressed: onEdit,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: isDark
                            ? const Color(0xFFE2D6BE)
                            : const Color(0xFF263238),
                        side: BorderSide(
                          color: isDark
                              ? const Color(0xFFC5A059).withValues(alpha: 0.4)
                              : const Color(0xFF263238).withValues(alpha: 0.5),
                          width: 1.2,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text(
                        'Edit Profile',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1.5),
          child: Container(
            color: isDark
                ? const Color(0xFFC5A059).withValues(alpha: 0.15)
                : const Color(0xFFCFD8DC),
            height: 1.5,
          ),
        ),
      ),
      body: profileAsyncVal.when(
        data: (profile) => TweenAnimationBuilder<double>(
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeOutCubic,
          tween: Tween(begin: 0.0, end: 1.0),
          builder: (context, animValue, child) {
            return Transform.translate(
              offset: Offset(0.0, 30.0 * (1.0 - animValue)),
              child: Opacity(opacity: animValue, child: child),
            );
          },
          child: Builder(
            builder: (context) {
              final canReadGeneral = Permissions.canReadProfileGeneral(
                authState.permissions, authState.user?.role);
              final canReadPersonal = Permissions.canReadProfilePersonal(
                authState.permissions, authState.user?.role);
              final canReadAddress = Permissions.canReadProfileAddress(
                authState.permissions, authState.user?.role);
              final canReadOther = Permissions.canReadProfileOther(
                authState.permissions, authState.user?.role);
              final canReadFamily = Permissions.canReadProfileFamily(
                authState.permissions, authState.user?.role);
              final canReadBank = Permissions.isAdmin(authState.user?.role) ||
                  Permissions.canReadBank(authState.permissions, authState.user?.role);
              final canReadAcademic = Permissions.isAdmin(authState.user?.role) ||
                  Permissions.canReadEducation(authState.permissions, authState.user?.role);
              final canReadExperience = Permissions.isAdmin(authState.user?.role) ||
                  Permissions.canReadExperience(authState.permissions, authState.user?.role);
              final canReadSalary = isOwnProfile ||
                  Permissions.isAdmin(authState.user?.role) ||
                  Permissions.canReadSalary(authState.permissions);
              final canReadDocs = Permissions.isAdmin(authState.user?.role) ||
                  Permissions.canReadDocuments(authState.permissions);
              final canReadAttendanceTab = Permissions.canReadProfileAttendance(
                authState.permissions, authState.user?.role);

              final tabItems = <(String, Widget)>[
                if (canReadGeneral)
                  ('General', GeneralViewTab(profile: profile)),
                if (canReadPersonal)
                  ('Personal', PersonalViewTab(profile: profile)),
                if (canReadAddress)
                  ('Address', AddressViewTab(profile: profile)),
                if (canReadOther)
                  ('Other', OtherViewTab(profile: profile)),
                if (canReadFamily)
                  ('Family', FamilyViewTab(profile: profile)),
                if (canReadAcademic)
                  ('Academic', AcademicViewTab(profile: profile)),
                if (canReadExperience)
                  ('Experience', EditExperienceTab(employeeId: profile.id, canEdit: false)),
                if (canReadDocs)
                  ('Documents', DocumentsViewTab(profile: profile, canManageLetters: canManageLetters)),
                if (canReadBank)
                  ('Bank', BankViewTab(profile: profile)),
                if (canReadSalary)
                  ('Salary', SalaryViewTab(profile: profile)),
                if (canReadAttendanceTab)
                  ('Attendance', EmployeeAttendanceTab(employeeId: profile.id, canManageSettings: canManageAttendanceSettings)),
              ];
              if (tabItems.isEmpty) {
                return const Center(
                  child: Text('No profile tabs are enabled for your role.'),
                );
              }
              _syncTabController(tabItems.length);
              final tabController = _tabController!;

              return Column(
                children: [
                  _buildProfileHeader(context, profile, isDark),
                  TourTarget(
                    id: TourIds.step('hrms.profile', 2),
                    child: _buildTabBar(context, isDark, tabItems, tabController),
                  ),
                  Expanded(
                    child: TabBarView(
                      controller: tabController,
                      children: tabItems.map((item) => item.$2).toList(),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        loading: () => Center(
          child: CircularProgressIndicator(
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
        error: (err, stack) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: AppColors.error),
              const SizedBox(height: 12),
              Text(
                'Failed to load profile details\n$err',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => ref.read(profileProvider.notifier).refresh(),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProfileHeader(
    BuildContext context,
    EmployeeProfile profile,
    bool isDark,
  ) {
    final statusColor = _getStatusColor(profile.status, context);
    final isPhone = MediaQuery.sizeOf(context).width < 600;
    final avatarRadius = isPhone ? 32.0 : 40.0;

    final statusChip = Container(
      padding: EdgeInsets.symmetric(
        horizontal: isPhone ? 8 : 12,
        vertical: isPhone ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: statusColor.withValues(alpha: 0.12),
        border: Border.all(color: statusColor, width: 1.2),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Text(
        profile.status.toUpperCase(),
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: statusColor,
          letterSpacing: 1,
        ),
      ),
    );

    return Container(
      decoration: BoxDecoration(
        gradient: isDark
            ? const LinearGradient(
                colors: [
                  Color(0xFF1A1816), // Premium cocoa
                  Color(0xFF2B2722), // Warm bronze
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : const LinearGradient(
                colors: [
                  Color(0xFFECEFF1), // Premium light platinum
                  Color(0xFFDFE6E9), // Cool steel
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
        border: Border(
          bottom: BorderSide(
            color: isDark
                ? const Color(0xFFC5A059).withValues(alpha: 0.18)
                : const Color(0xFFCFD8DC),
            width: 1.5,
          ),
        ),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: isPhone ? 16 : 24,
        vertical: isPhone ? 16 : 28,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: isDark
                    ? const Color(0xFFC5A059).withValues(alpha: 0.4)
                    : const Color(0xFF263238).withValues(alpha: 0.2),
                width: isPhone ? 2 : 3,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: NbProfilePhoto(
              url: profile.photoUrl,
              name: profile.generalInfo?.fullName,
              identity: 'profile-${profile.id}',
              radius: avatarRadius,
              backgroundColor: isDark ? const Color(0xFF2B2722) : Colors.white,
              foregroundColor: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF263238),
            ),
          ),
          SizedBox(width: isPhone ? 14 : 24),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isPhone) ...[
                  Text(
                    profile.generalInfo?.fullName ?? 'Unnamed Employee',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: isDark
                          ? Colors.white
                          : const Color(0xFF212F3D),
                      letterSpacing: -0.3,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  statusChip,
                ] else
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          profile.generalInfo?.fullName ?? 'Unnamed Employee',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF212F3D),
                            letterSpacing: -0.3,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 12),
                      statusChip,
                    ],
                  ),
                const SizedBox(height: 6),
                Text(
                  profile.generalInfo?.designation.toUpperCase() ??
                      'NO DESIGNATION ASSIGNED',
                  style: TextStyle(
                    fontSize: isPhone ? 11 : 12,
                    color: isDark
                        ? const Color(0xFFD4C3A3)
                        : const Color(0xFF607D8B),
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  profile.generalInfo?.department ?? 'No Department Assigned',
                  style: TextStyle(
                    fontSize: isPhone ? 13 : 14,
                    fontWeight: FontWeight.w500,
                    color: isDark
                        ? Colors.white70
                        : const Color(0xFF263238).withValues(alpha: 0.7),
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(
                      Icons.calendar_today_rounded,
                      size: 13,
                      color: isDark
                          ? Colors.white38
                          : const Color(0xFF607D8B).withValues(alpha: 0.8),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        profile.generalInfo != null
                            ? 'Joined ${_formatDate(profile.generalInfo!.joiningDate)}'
                            : 'No Joining Date',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: isDark
                              ? Colors.white54
                              : const Color(0xFF607D8B),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar(
    BuildContext context,
    bool isDark,
    List<(String, Widget)> tabItems,
    TabController tabController,
  ) {
    return Container(
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark
                ? const Color(0xFFC5A059).withValues(alpha: 0.12)
                : const Color(0xFFCFD8DC),
            width: 1.5,
          ),
        ),
      ),
      child: TabBar(
        controller: tabController,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        indicatorColor: isDark ? const Color(0xFFC5A059) : Colors.black,
        indicatorWeight: 3,
        labelColor: isDark ? const Color(0xFFE2D6BE) : Colors.black,
        labelPadding: EdgeInsets.symmetric(
          horizontal: MediaQuery.sizeOf(context).width < 600 ? 12 : 16,
        ),
        labelStyle: const TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 13,
          letterSpacing: 0.3,
        ),
        unselectedLabelColor: isDark ? Colors.white70 : const Color(0xFF607D8B),
        unselectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.w500,
          fontSize: 13,
        ),
        tabs: tabItems.map((item) => Tab(text: item.$1)).toList(),
      ),
    );
  }

  Color _getStatusColor(String status, BuildContext context) {
    switch (status.toUpperCase()) {
      case 'ACTIVE':
        return Colors.green;
      case 'ON_LEAVE':
        return Colors.orange;
      case 'INACTIVE':
      case 'RESIGNED':
      case 'RETIRED':
        return Colors.grey;
      case 'TERMINATED':
        return Colors.red;
      default:
        return Theme.of(context).colorScheme.primary;
    }
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  Widget _buildAdminProfileScreen(BuildContext context, dynamic user, bool isDark) {
    const goldColor = Color(0xFFC5A059);
    final cardBg = isDark ? const Color(0xFF1E1B18) : Colors.white;
    final borderColor = isDark ? goldColor.withValues(alpha: 0.2) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF1E293B);
    final textSecondary = isDark ? Colors.white70 : const Color(0xFF64748B);

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          'Administrator Profile',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 20,
            color: textPrimary,
            letterSpacing: -0.5,
          ),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Container(
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: borderColor),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.05),
                    blurRadius: 20,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 46,
                    backgroundColor: goldColor.withValues(alpha: 0.15),
                    child: const Icon(Icons.admin_panel_settings_rounded, size: 48, color: goldColor),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    user?.name ?? user?.username ?? 'System Administrator',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: textPrimary),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    decoration: BoxDecoration(
                      color: goldColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: goldColor.withValues(alpha: 0.3)),
                    ),
                    child: Text(
                      (user?.role ?? 'ADMIN').toUpperCase(),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: goldColor),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Divider(color: borderColor, height: 1),
                  const SizedBox(height: 20),
                  _buildAdminInfoRow('Account Username', user?.username ?? 'admin', textSecondary, textPrimary),
                  const SizedBox(height: 12),
                  _buildAdminInfoRow('Organization / Tenant', user?.subOrganization ?? 'All Organizations (System)', textSecondary, textPrimary),
                  const SizedBox(height: 12),
                  _buildAdminInfoRow('Workforce View Scope', user?.employeeViewScope ?? 'UNIVERSITY (Full)', textSecondary, textPrimary),
                  const SizedBox(height: 12),
                  _buildAdminInfoRow('Account Type', 'Dedicated Administrative Principal', textSecondary, textPrimary),
                  const SizedBox(height: 28),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.center,
                    children: [
                      ElevatedButton.icon(
                        onPressed: () => context.go('/admin/dashboard'),
                        icon: const Icon(Icons.dashboard_rounded, size: 16),
                        label: const Text('Admin Dashboard'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: goldColor,
                          foregroundColor: const Color(0xFF1A1816),
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => context.go('/admin/employees'),
                        icon: const Icon(Icons.people_rounded, size: 16),
                        label: const Text('Manage Workforce'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: textPrimary,
                          side: BorderSide(color: borderColor),
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAdminInfoRow(String label, String value, Color labelColor, Color valueColor) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 13, color: labelColor, fontWeight: FontWeight.w500)),
        Text(value, style: TextStyle(fontSize: 13, color: valueColor, fontWeight: FontWeight.w700)),
      ],
    );
  }
}
