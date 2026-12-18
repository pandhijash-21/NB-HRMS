import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_back_button.dart';
import '../../../../core/widgets/zoomable_photo.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../auth/domain/permissions.dart';
import '../../presentation/admin_notifier.dart';
import '../../../profile/presentation/profile_notifier.dart';
import '../../../profile/presentation/widgets/profile_tabs.dart';
import '../../../profile/domain/profile_models.dart';
import '../../domain/admin_models.dart';
import '../../../profile/presentation/widgets/employee_attendance_tab.dart';
import '../../../org/presentation/org_providers.dart';
import '../../../org/domain/org_models.dart';
import '../../presentation/widgets/hr_employment_change_actions.dart';

class AdminEmployeeDetailScreen extends ConsumerStatefulWidget {
  final int employeeId;

  const AdminEmployeeDetailScreen({super.key, required this.employeeId});

  @override
  ConsumerState<AdminEmployeeDetailScreen> createState() => _AdminEmployeeDetailScreenState();
}

class _AdminEmployeeDetailScreenState extends ConsumerState<AdminEmployeeDetailScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final List<String> _tabs = [
    'General',
    'Personal',
    'Address',
    'Other',
    'Family',
    'Academic',
    'Experience',
    'Documents',
    'Bank',
    'Salary',
    'Attendance',
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabs.length, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(activeProfileEmployeeIdProvider.notifier).set(widget.employeeId);
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthBloc>().state;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Synchronize active profile employee ID if it doesn't match
    final currentActiveId = ref.watch(activeProfileEmployeeIdProvider);
    if (currentActiveId != widget.employeeId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(activeProfileEmployeeIdProvider.notifier).set(widget.employeeId);
        }
      });
    }

    if (authState.status == AuthStatus.unknown) {
      return Scaffold(
        backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    // Same session as Workforce list / sidebar (AuthBloc), not Riverpod AuthNotifier.
    final hasAccess = Permissions.isAdmin(authState.user?.role) ||
        Permissions.canViewWorkforce(
          authState.permissions,
          authState.user?.employeeViewScope,
          authState.user?.role,
        );

    if (!hasAccess) {
      return Scaffold(
        backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.gpp_bad_rounded, size: 64, color: Colors.red),
              const SizedBox(height: 16),
              Text(
                'Access Denied',
                style: TextStyle(
                  fontSize: 20, 
                  fontWeight: FontWeight.w800, 
                  color: isDark ? Colors.white : const Color(0xFF212F3D),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'You do not have permission to view the workforce administration.',
                style: TextStyle(color: Colors.grey, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      );
    }

    final profileAsyncVal = ref.watch(employeeProfileByIdProvider(widget.employeeId));
    final assignmentsAsync = ref.watch(employeeAssignmentsProvider(widget.employeeId));
    ref.watch(activeInstitutesProvider);
    ref.watch(jobDesignationsProvider);
    final canManageAttendanceSettings =
        Permissions.canManageEmployeeAttendance(
          authState.permissions,
          authState.user?.role,
        );

    final canManageLetters =
        Permissions.canManageLetters(authState.permissions, authState.user?.role);

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          'Employee HR File',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 20,
            color: isDark ? Colors.white : const Color(0xFF212F3D),
            letterSpacing: -0.5,
          ),
        ),
        leading: const AppBackButton(fallbackLocation: '/admin/employees'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16.0),
            child: SizedBox(
              height: 38,
              child: OutlinedButton.icon(
                onPressed: () => context.push('/profile/edit?employeeId=${widget.employeeId}'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF263238),
                  side: BorderSide(
                    color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.4) : const Color(0xFF263238).withValues(alpha: 0.5),
                    width: 1.2,
                  ),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                icon: const Icon(Icons.edit_outlined, size: 16, color: Color(0xFFC5A059)),
                label: const Text('Edit Profile (Admin)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1.5),
          child: Container(
            color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.15) : const Color(0xFFCFD8DC),
            height: 1.5,
          ),
        ),
      ),
      body: profileAsyncVal.when(
        data: (profile) => TweenAnimationBuilder<double>(
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeOutCubic,
          tween: Tween(begin: 0.0, end: 1.0),
          builder: (context, value, child) {
            return Transform.translate(
              offset: Offset(0.0, 30.0 * (1.0 - value)),
              child: Opacity(
                opacity: value,
                child: child,
              ),
            );
          },
          child: Column(
            children: [
              _buildProfileSummaryHeader(profile),
              _buildAssignmentSection(context, assignmentsAsync),
              _buildTabBar(),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    GeneralViewTab(profile: profile),
                    PersonalViewTab(profile: profile),
                    AddressViewTab(profile: profile),
                    OtherViewTab(profile: profile),
                    FamilyViewTab(profile: profile),
                    AcademicViewTab(profile: profile),
                    const ExperienceViewTab(),
                    DocumentsViewTab(
                      profile: profile,
                      canManageLetters: canManageLetters,
                    ),
                    BankViewTab(profile: profile),
                    SalaryViewTab(profile: profile),
                    EmployeeAttendanceTab(
                      employeeId: widget.employeeId,
                      canManageSettings: canManageAttendanceSettings,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        loading: () => const Center(child: CircularProgressIndicator(color: Color(0xFFC5A059))),
        error: (err, stack) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, size: 48, color: Colors.red),
              const SizedBox(height: 12),
              Text('Failed to load profile details\n$err', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => ref.invalidate(employeeProfileByIdProvider(widget.employeeId)),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProfileSummaryHeader(EmployeeProfile profile) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final statusColor = profile.status.toUpperCase() == 'ACTIVE' ? Colors.green : Colors.grey;
    final name = profile.generalInfo?.fullName ?? 'Unnamed Employee';
    final designation = profile.generalInfo?.designation ?? 'No Designation';
    final department = profile.generalInfo?.department ?? 'No Dept';

    Widget identityBlock({required bool compact}) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            maxLines: 2,
            softWrap: true,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 16 : 18,
              fontWeight: FontWeight.w800,
              height: 1.25,
              color: isDark ? Colors.white : const Color(0xFF212F3D),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$designation  ·  $department',
            maxLines: 2,
            softWrap: true,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              height: 1.3,
              color: isDark ? Colors.white54 : const Color(0xFF607D8B),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF2B2722) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFFC5A059).withValues(alpha: 0.15)
                        : const Color(0xFFCFD8DC),
                  ),
                ),
                child: Text(
                  'Code: ${profile.generalInfo?.employeeCode ?? "N/A"}',
                  style: TextStyle(
                    fontSize: 10,
                    color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF263238),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  border: Border.all(color: statusColor, width: 1.2),
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Text(
                  profile.status,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: statusColor,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    }

    final accessCard = Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2B2722) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.2) : const Color(0xFFCFD8DC),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.security_rounded, size: 14, color: Color(0xFFC5A059)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Platform Login Access',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: isDark ? Colors.white70 : const Color(0xFF212F3D),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _buildAccessChip(
                icon: Icons.phone_android_rounded,
                label: 'App',
                allowed: profile.allowApp,
                isDark: isDark,
                onToggle: () => _updatePlatformAccess(profile.id, allowApp: !profile.allowApp),
              ),
              _buildAccessChip(
                icon: Icons.language_rounded,
                label: 'Browser',
                allowed: profile.allowBrowser,
                isDark: isDark,
                onToggle: () => _updatePlatformAccess(profile.id, allowBrowser: !profile.allowBrowser),
              ),
              _buildAccessChip(
                icon: Icons.timer_outlined,
                label: 'Browser After Punch-In',
                allowed: profile.allowBrowserAfterPunchIn,
                isDark: isDark,
                onToggle: () => _updatePlatformAccess(
                  profile.id,
                  allowBrowserAfterPunchIn: !profile.allowBrowserAfterPunchIn,
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.12) : const Color(0xFFCFD8DC),
            width: 1.5,
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 720;
          final avatar = Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: isDark
                    ? const Color(0xFFC5A059).withValues(alpha: 0.2)
                    : const Color(0xFF263238).withValues(alpha: 0.15),
                width: 1.5,
              ),
            ),
            child: NbProfilePhoto(
              url: profile.photoUrl,
              name: name,
              identity: 'emp-${profile.id}',
              radius: 28,
              backgroundColor: isDark ? const Color(0xFF2B2722) : const Color(0xFFECEFF1),
              foregroundColor: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF263238),
            ),
          );

          if (narrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    avatar,
                    const SizedBox(width: 14),
                    Expanded(child: identityBlock(compact: true)),
                  ],
                ),
                const SizedBox(height: 14),
                accessCard,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              avatar,
              const SizedBox(width: 18),
              Expanded(child: identityBlock(compact: false)),
              const SizedBox(width: 16),
              Flexible(
                flex: 0,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360, minWidth: 220),
                  child: accessCard,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAccessChip({
    required IconData icon,
    required String label,
    required bool allowed,
    required bool isDark,
    required VoidCallback onToggle,
  }) {
    final activeBg = isDark ? const Color(0xFF1E3A2F) : const Color(0xFFE8F5E9);
    final activeBorder = isDark ? const Color(0xFF4CAF50) : const Color(0xFF81C784);
    final activeText = isDark ? const Color(0xFFA5D6A7) : const Color(0xFF2E7D32);

    final inactiveBg = isDark ? const Color(0xFF332020) : const Color(0xFFFFEBEE);
    final inactiveBorder = isDark ? const Color(0xFFE57373) : const Color(0xFFEF9A9A);
    final inactiveText = isDark ? const Color(0xFFEF9A9A) : const Color(0xFFC62828);

    final bg = allowed ? activeBg : inactiveBg;
    final border = allowed ? activeBorder : inactiveBorder;
    final fg = allowed ? activeText : inactiveText;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: border, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: fg),
              const SizedBox(width: 5),
              Text(
                '$label: ${allowed ? "Allowed" : "Disabled"}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _updatePlatformAccess(
    int employeeId, {
    bool? allowApp,
    bool? allowBrowser,
    bool? allowBrowserAfterPunchIn,
  }) async {
    try {
      final repo = ref.read(adminRepositoryProvider);
      await repo.updatePlatformAccess(
        employeeId,
        allowApp: allowApp,
        allowBrowser: allowBrowser,
        allowBrowserAfterPunchIn: allowBrowserAfterPunchIn,
      );
      ref.invalidate(employeeProfileByIdProvider(employeeId));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(allowBrowserAfterPunchIn != null
              ? (allowBrowserAfterPunchIn
                  ? 'Browser access after punch-in allowed'
                  : 'Browser access after punch-in disabled (Blocked while on duty)')
              : (allowBrowser != null
                  ? (allowBrowser
                      ? 'Browser access enabled'
                      : 'Browser access disabled (Login from browser blocked)')
                  : (allowApp! ? 'Mobile App access enabled' : 'Mobile App access disabled'))),
          duration: const Duration(seconds: 3),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update platform access: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Widget _buildAssignmentSection(BuildContext context, AsyncValue<List<EmployeeAssignment>> assignmentsAsync) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isAdmin = isAdminRole(context.watch<AuthBloc>().state.user?.role);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.all(16),
      color: isDark ? const Color(0xFF1E1B18) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.15) : const Color(0xFFCFD8DC),
          width: 1.5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.timeline_rounded, color: Color(0xFFC5A059), size: 20),
                    const SizedBox(width: 8),
                    Text(
                      'Employment Assignments & History',
                      style: TextStyle(
                        fontWeight: FontWeight.w800, 
                        fontSize: 14, 
                        color: isDark ? Colors.white : const Color(0xFF212F3D),
                      ),
                    ),
                  ],
                ),
                TextButton.icon(
                  onPressed: () => _showAllLogsDialog(context, assignmentsAsync),
                  style: TextButton.styleFrom(foregroundColor: const Color(0xFFC5A059)),
                  icon: const Icon(Icons.history_rounded, size: 14),
                  label: const Text('View All Logs', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            assignmentsAsync.when(
              data: (list) {
                if (list.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8.0),
                    child: Text(
                      'No employment assignment logs found.', 
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey),
                    ),
                  );
                }
                // Sort by effectiveFrom desc to show latest first
                final sorted = List<EmployeeAssignment>.from(list)
                  ..sort((a, b) => b.effectiveFrom.compareTo(a.effectiveFrom));
                final current = sorted.first;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border(
                          left: const BorderSide(color: Colors.green, width: 4),
                          top: BorderSide(color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.1) : const Color(0xFFCFD8DC)),
                          right: BorderSide(color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.1) : const Color(0xFFCFD8DC)),
                          bottom: BorderSide(color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.1) : const Color(0xFFCFD8DC)),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle_rounded, color: Colors.green, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Current: ${current.designation}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800, 
                                    fontSize: 13, 
                                    color: isDark ? Colors.white : const Color(0xFF212F3D),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Builder(
                                  builder: (context) {
                                    final institutes =
                                        ref.watch(activeInstitutesProvider).asData?.value ??
                                            const <Institute>[];
                                    final profile = ref
                                        .watch(employeeProfileByIdProvider(widget.employeeId))
                                        .asData?.value;
                                    final label = _liveInstituteLabel(
                                      assignment: current,
                                      institutes: institutes,
                                      profileInstituteId: profile?.generalInfo?.instituteId,
                                      profileInstituteName: profile?.generalInfo?.instituteName,
                                      preferProfile: true,
                                    );
                                    return Text(
                                      'Institute: $label  ·  From: ${_formatDate(current.effectiveFrom)}',
                                      style: TextStyle(
                                        fontSize: 11, 
                                        fontWeight: FontWeight.w600,
                                        color: isDark ? Colors.white30 : const Color(0xFF607D8B),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      child: Row(
                        children: [
                          _buildActionButton(context, 'Assign Position', () => _showPositionDialog(context)),
                          if (isAdmin) ...[
                            const SizedBox(width: 10),
                            _buildActionButton(context, 'Transfer Institute', () => _showTransferDialog(context)),
                            const SizedBox(width: 10),
                            _buildActionButton(context, 'Upgrade Designation', () => _showUpgradeDialog(context)),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
              },
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(8.0),
                  child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFC5A059))),
                ),
              ),
              error: (err, _) => Text('Error loading history: $err', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButton(BuildContext context, String label, VoidCallback onTap) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SizedBox(
      height: 34,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF263238),
          side: BorderSide(
            color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.4) : const Color(0xFFCFD8DC),
            width: 1.2,
          ),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          padding: const EdgeInsets.symmetric(horizontal: 14),
        ),
        child: Text(
          label, 
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
        ),
      ),
    );
  }

  Widget _buildTabBar() {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.12) : const Color(0xFFCFD8DC),
            width: 1.5,
          ),
        ),
      ),
      alignment: Alignment.centerLeft,
      child: TabBar(
        controller: _tabController,
        isScrollable: true,
        indicatorColor: isDark ? const Color(0xFFC5A059) : Colors.black,
        indicatorSize: TabBarIndicatorSize.tab,
        labelColor: isDark ? const Color(0xFFC5A059) : Colors.black,
        unselectedLabelColor: isDark ? Colors.white70 : const Color(0xFF607D8B),
        labelStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
        unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        tabs: _tabs.map((tab) => Tab(text: tab)).toList(),
      ),
    );
  }

  void _showAllLogsDialog(BuildContext context, AsyncValue<List<EmployeeAssignment>> assignmentsAsync) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      builder: (ctx) => DefaultTabController(
        length: 2,
        child: AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1B18) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.2) : const Color(0xFFCFD8DC),
              width: 1.5,
            ),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'All Logs',
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF212F3D),
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              TabBar(
                labelColor: isDark ? const Color(0xFFC5A059) : Colors.black,
                unselectedLabelColor: isDark ? Colors.white54 : const Color(0xFF607D8B),
                indicatorColor: const Color(0xFFC5A059),
                tabs: const [
                  Tab(text: 'Profile changes'),
                  Tab(text: 'Assignments'),
                ],
              ),
            ],
          ),
          content: SizedBox(
            width: 420,
            height: 380,
            child: TabBarView(
              children: [
                FutureBuilder<List<EmployeeAuditLogEntry>>(
                  future: ref.read(adminRepositoryProvider).listAuditLogs(widget.employeeId),
                  builder: (context, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator(color: Color(0xFFC5A059)));
                    }
                    if (snap.hasError) {
                      return Text('Error: ${snap.error}', style: const TextStyle(color: Colors.red));
                    }
                    final logs = (snap.data ?? const <EmployeeAuditLogEntry>[])
                        .where((l) => !l.isNoiseField)
                        .toList();
                    if (logs.isEmpty) {
                      return const Center(
                        child: Text(
                          'No profile change logs yet.',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      );
                    }
                    return ListView.separated(
                      itemCount: logs.length,
                      separatorBuilder: (_, __) => Divider(
                        height: 1,
                        color: isDark
                            ? const Color(0xFFC5A059).withValues(alpha: 0.12)
                            : Colors.black.withValues(alpha: 0.06),
                      ),
                      itemBuilder: (context, i) {
                        final log = logs[i];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: Text(
                            log.summary,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              color: isDark ? Colors.white : const Color(0xFF212F3D),
                            ),
                          ),
                          subtitle: Text(
                            [
                              if (log.changedByName != null && log.changedByName!.isNotEmpty)
                                'By ${log.changedByName}',
                              _formatDate(log.changedAt),
                              if (log.fieldName == 'photoUrl')
                                'photo'
                              else if (log.newValue != null && log.newValue!.isNotEmpty)
                                '→ ${log.newValue!.length > 40 ? '${log.newValue!.substring(0, 40)}…' : log.newValue}',
                            ].where((e) => e.isNotEmpty).join(' · '),
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark ? Colors.white60 : const Color(0xFF607D8B),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
                // Reuse assignment timeline content via nested dialog builder
                Builder(
                  builder: (context) {
                    // Inline assignment list (same as history dialog)
                    return assignmentsAsync.when(
                      data: (list) {
                        if (list.isEmpty) {
                          return const Center(
                            child: Text('No assignment logs.', style: TextStyle(fontWeight: FontWeight.w600)),
                          );
                        }
                        final sorted = List<EmployeeAssignment>.from(list)
                          ..sort((a, b) => b.effectiveFrom.compareTo(a.effectiveFrom));
                        return ListView.builder(
                          itemCount: sorted.length,
                          itemBuilder: (ctx, i) {
                            final log = sorted[i];
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: Text(
                                assignmentEventLabel(log, i + 1 < sorted.length ? sorted[i + 1] : null),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                  color: isDark ? Colors.white : const Color(0xFF212F3D),
                                ),
                              ),
                              subtitle: Text(
                                '${log.designation} · ${_formatDate(log.effectiveFrom)}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark ? Colors.white60 : const Color(0xFF607D8B),
                                ),
                              ),
                            );
                          },
                        );
                      },
                      loading: () => const Center(child: CircularProgressIndicator(color: Color(0xFFC5A059))),
                      error: (err, _) => Text('Error: $err', style: const TextStyle(color: Colors.red)),
                    );
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                ref.invalidate(employeeAuditLogsProvider(widget.employeeId));
                Navigator.pop(ctx);
              },
              child: Text(
                'Close',
                style: TextStyle(
                  color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF607D8B),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Position Mapping Dialog
  void _showPositionDialog(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ctrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E1B18) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.2) : const Color(0xFFCFD8DC),
            width: 1.5,
          ),
        ),
        title: Text(
          'Map Position Designation',
          style: TextStyle(
            color: isDark ? Colors.white : const Color(0xFF212F3D),
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter the Position Designation UUID (or leave blank to remove mapping):', 
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: isDark ? Colors.white70 : const Color(0xFF607D8B)),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                labelText: 'Position Designation UUID',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Cancel',
              style: TextStyle(
                color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF607D8B),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          FilledButton(
            onPressed: () async {
              final uuid = ctrl.text.trim();
              Navigator.pop(ctx);
              try {
                await ref.read(adminRepositoryProvider).assignPosition(
                      widget.employeeId,
                      uuid.isEmpty ? null : uuid,
                    );
                ref.invalidate(employeeAssignmentsProvider(widget.employeeId));
                await _refreshProfileAfterHrAction();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Position updated successfully')));
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red));
                }
              }
            },
            style: FilledButton.styleFrom(
              backgroundColor: isDark ? const Color(0xFFC5A059) : const Color(0xFF263238),
              foregroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Assign Position', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  // Transfer Dialog
  void _showTransferDialog(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final institutes = ref.read(activeInstitutesProvider).asData?.value ?? const <Institute>[];
    final profile = ref.read(profileProvider).asData?.value;
    final currentId = profile?.generalInfo?.instituteId;
    String? selectedId = institutes.any((i) => i.id == currentId) ? currentId : null;
    final reasonCtrl = TextEditingController();
    DateTime effectiveFrom = DateTime.now();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1B18) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.2) : const Color(0xFFCFD8DC),
              width: 1.5,
            ),
          ),
          title: Text(
            'Institute Transfer',
            style: TextStyle(
              color: isDark ? Colors.white : const Color(0xFF212F3D),
              fontWeight: FontWeight.w800,
            ),
          ),
          scrollable: true,
          content: Column(
            children: [
              Builder(
                builder: (context) {
                  final rawSub = profile?.generalInfo?.subOrganization?.trim();
                  final isValidSub = rawSub != null && rawSub.isNotEmpty && !RegExp(r'^\d{4}$').hasMatch(rawSub);
                  final label = profile?.generalInfo?.instituteName ?? (isValidSub ? rawSub : null) ?? '—';
                  return Text(
                    'Current: $label',
                    style: TextStyle(fontSize: 12, color: isDark ? Colors.white60 : const Color(0xFF607D8B)),
                  );
                },
              ),
              const SizedBox(height: 12),
              NbDropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: selectedId,
                decoration: const InputDecoration(
                  labelText: 'Transfer to institute *',
                  border: OutlineInputBorder(),
                  helperText: 'From Configurations â†’ Institutes',
                ),
                items: [
                  for (final inst in institutes.where((i) => i.isActive))
                    DropdownMenuItem(value: inst.id, child: Text('${inst.displayName} (${inst.code})')),
                ],
                onChanged: (v) => setDialogState(() => selectedId = v),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Reason for Transfer',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Effective From: ${_formatDate(effectiveFrom)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white70 : const Color(0xFF212F3D),
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: effectiveFrom,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) {
                        setDialogState(() => effectiveFrom = picked);
                      }
                    },
                    style: TextButton.styleFrom(foregroundColor: const Color(0xFFC5A059)),
                    icon: const Icon(Icons.calendar_today_rounded, size: 14),
                    label: const Text('Select Date', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF607D8B),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            FilledButton(
              onPressed: () async {
                if (selectedId == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Select the destination institute')),
                  );
                  return;
                }
                Navigator.pop(ctx);
                try {
                  await ref.read(adminRepositoryProvider).instituteTransfer(widget.employeeId, {
                    'instituteId': selectedId,
                    'effectiveFrom': effectiveFrom.toIso8601String().split('T').first,
                    'reason': reasonCtrl.text.trim().isEmpty ? null : reasonCtrl.text.trim(),
                  });
                  ref.invalidate(employeeAssignmentsProvider(widget.employeeId));
                  await _refreshProfileAfterHrAction();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Institute transfer completed')));
                  }
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red));
                  }
                }
              },
              style: FilledButton.styleFrom(
                backgroundColor: isDark ? const Color(0xFFC5A059) : const Color(0xFF263238),
                foregroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('Transfer', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }

  // Designation Upgrade Dialog
  void _showUpgradeDialog(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final designations = (ref.read(jobDesignationsProvider).asData?.value ?? const <Designation>[])
        .where((d) => d.isActive && !d.isAlias)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final profile = ref.read(profileProvider).asData?.value;
    final currentName = profile?.generalInfo?.designation ?? '';
    String? selectedName;
    final reasonCtrl = TextEditingController();
    DateTime effectiveFrom = DateTime.now();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1B18) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.2) : const Color(0xFFCFD8DC),
              width: 1.5,
            ),
          ),
          title: Text(
            'Designation Upgrade',
            style: TextStyle(
              color: isDark ? Colors.white : const Color(0xFF212F3D),
              fontWeight: FontWeight.w800,
            ),
          ),
          scrollable: true,
          content: Column(
            children: [
              Text(
                'Current: ${currentName.isEmpty ? "â€”" : currentName}',
                style: TextStyle(fontSize: 12, color: isDark ? Colors.white60 : const Color(0xFF607D8B)),
              ),
              const SizedBox(height: 12),
              NbDropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: selectedName,
                decoration: const InputDecoration(
                  labelText: 'New designation *',
                  border: OutlineInputBorder(),
                  helperText: 'From Configurations â†’ Designations. Pick any other designation.',
                ),
                items: [
                  for (final d in designations)
                    DropdownMenuItem(
                      value: d.name,
                      child: Text(d.name == currentName ? '${d.name} (current)' : d.name),
                    ),
                ],
                onChanged: (v) => setDialogState(() => selectedName = v),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Reason for Upgrade',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Effective From: ${_formatDate(effectiveFrom)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white70 : const Color(0xFF212F3D),
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: effectiveFrom,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) {
                        setDialogState(() => effectiveFrom = picked);
                      }
                    },
                    style: TextButton.styleFrom(foregroundColor: const Color(0xFFC5A059)),
                    icon: const Icon(Icons.calendar_today_rounded, size: 14),
                    label: const Text('Select Date', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF607D8B),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            FilledButton(
              onPressed: () async {
                final name = selectedName?.trim() ?? '';
                if (name.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Select the new designation')),
                  );
                  return;
                }
                Navigator.pop(ctx);
                try {
                  await ref.read(adminRepositoryProvider).designationUpgrade(widget.employeeId, {
                    'newDesignation': name,
                    'effectiveFrom': effectiveFrom.toIso8601String().split('T').first,
                    'reason': reasonCtrl.text.trim().isEmpty ? null : reasonCtrl.text.trim(),
                  });
                  ref.invalidate(employeeAssignmentsProvider(widget.employeeId));
                  await _refreshProfileAfterHrAction();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Designation upgraded successfully')));
                  }
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red));
                  }
                }
              },
              style: FilledButton.styleFrom(
                backgroundColor: isDark ? const Color(0xFFC5A059) : const Color(0xFF263238),
                foregroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('Upgrade', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  /// Resolve institute from the live org list / employee assignment.
  /// Deleted institutes (e.g. GIT) must not be shown.
  String _liveInstituteLabel({
    required EmployeeAssignment assignment,
    required List<Institute> institutes,
    String? profileInstituteId,
    String? profileInstituteName,
    bool preferProfile = false,
  }) {
    Institute? byId(String? id) {
      if (id == null || id.isEmpty) return null;
      for (final i in institutes) {
        if (i.id == id) return i;
      }
      return null;
    }

    Institute? byCodeOrName(String? value) {
      final v = value?.trim();
      if (v == null || v.isEmpty || RegExp(r'^\d{4}$').hasMatch(v)) return null;
      final lower = v.toLowerCase();
      for (final i in institutes) {
        if (i.id == v ||
            i.code.toLowerCase() == lower ||
            i.name.toLowerCase() == lower) {
          return i;
        }
      }
      return null;
    }

    if (preferProfile) {
      final fromProfile = byId(profileInstituteId) ?? byCodeOrName(profileInstituteName);
      if (fromProfile != null) return fromProfile.name;
      final profileName = profileInstituteName?.trim();
      if (profileName != null && profileName.isNotEmpty) return profileName;
    }

    final live = byId(assignment.instituteId) ??
        byCodeOrName(assignment.instituteName) ??
        byCodeOrName(assignment.instituteCode) ??
        byCodeOrName(assignment.subOrganization) ??
        byId(profileInstituteId) ??
        byCodeOrName(profileInstituteName);
    if (live != null) return live.name;

    final apiName = assignment.instituteName?.trim();
    if (apiName != null && apiName.isNotEmpty && byCodeOrName(apiName) != null) {
      return apiName;
    }
    return '—';
  }

  Future<void> _refreshProfileAfterHrAction() async {
    await ref.read(profileProvider.notifier).refresh();
  }
}
