import 'dart:async';
import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/bloc/load_status.dart';
import '../../../../core/utils/name_utils.dart';
import '../../../../core/widgets/header_action_button.dart';
import '../../../../core/tour/models/tour_models.dart';
import '../../../../core/tour/widgets/tour_target.dart';
import '../../../../core/widgets/zoomable_photo.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../auth/domain/permissions.dart';
import '../../../profile/domain/profile_models.dart';
import '../../data/admin_repository.dart';
import '../../domain/admin_models.dart';
import '../../../org/presentation/org_providers.dart';
import '../../../lookups/presentation/lookup_providers.dart';
import '../../../rbac/presentation/rbac_providers.dart';
import '../bloc/admin_workforce_bloc.dart';
import '../../presentation/admin_notifier.dart';

class AdminEmployeesScreen extends StatelessWidget {
  const AdminEmployeesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<AdminWorkforceBloc>(
      create: (context) => AdminWorkforceBloc(
        adminRepository: context.read<AdminRepository>(),
      )..add(const AdminWorkforceLoadRequested()),
      child: const _AdminEmployeesView(),
    );
  }
}

class _AdminEmployeesView extends StatefulWidget {
  const _AdminEmployeesView();

  @override
  State<_AdminEmployeesView> createState() => _AdminEmployeesViewState();
}

class _AdminEmployeesViewState extends State<_AdminEmployeesView> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthBloc>().state;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (authState.status == AuthStatus.unknown) {
      return Scaffold(
        backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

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
              Text(
                'You do not have permission to view the workforce administration.',
                style: TextStyle(
                  color: isDark ? Colors.white54 : const Color(0xFF607D8B),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          'Workforce Directory',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 20,
            color: isDark ? Colors.white : const Color(0xFF212F3D),
            letterSpacing: -0.5,
          ),
        ),
        actions: [
          HeaderActionButton(
            tooltip: 'Refresh list',
            label: 'Refresh',
            icon: Icon(
              Icons.refresh_rounded,
              size: 18,
              color: isDark ? Colors.white.withValues(alpha: 0.8) : const Color(0xFF212F3D),
            ),
            onPressed: () => context
                .read<AdminWorkforceBloc>()
                .add(const AdminWorkforceRefreshRequested()),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16.0, left: 4.0),
            child: TourTarget(
              id: TourIds.step('hrms.workforce', 2),
              child: SizedBox(
              height: 38,
              child: FilledButton.icon(
                onPressed: () => _showAddEmployeeDialog(context),
                style: FilledButton.styleFrom(
                  backgroundColor: isDark ? const Color(0xFFC5A059) : const Color(0xFF263238),
                  foregroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Add Employee', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              ),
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
      body: TweenAnimationBuilder<double>(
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
        child: BlocConsumer<AdminWorkforceBloc, AdminWorkforceState>(
          listener: (context, state) {
            if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(state.errorMessage!),
                  backgroundColor: Colors.red,
                ),
              );
            }
          },
          builder: (context, state) {
            final list = state.employees;
            final total = state.total;

            return Column(
              children: [
                _buildFilterBar(context, state),
                Expanded(
                  child: Builder(
                    builder: (context) {
                      if (state.status == LoadStatus.loading && list.isEmpty) {
                        return const Center(
                          child: CircularProgressIndicator(color: Color(0xFFC5A059)),
                        );
                      }
                      if (state.status == LoadStatus.failure && list.isEmpty) {
                        return Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.error_outline_rounded, size: 48, color: Colors.red),
                              const SizedBox(height: 12),
                              Text(
                                'Failed to load employee list\n${state.errorMessage ?? ''}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 16),
                              FilledButton(
                                onPressed: () => context
                                    .read<AdminWorkforceBloc>()
                                    .add(const AdminWorkforceRefreshRequested()),
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        );
                      }

                      if (list.isEmpty) {
                        return Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.people_alt_rounded,
                                size: 64,
                                color: isDark ? Colors.white10 : Colors.black12,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'No employees found matching filters.',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: isDark
                                      ? Colors.white30
                                      : const Color(0xFF607D8B).withValues(alpha: 0.6),
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      return Column(
                        children: [
                          Expanded(
                            child: ListView.builder(
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                              itemCount: list.length,
                              itemBuilder: (context, index) {
                                final emp = list[index];
                                return KeyedSubtree(
                                  key: ValueKey('emp-card-${emp.id}'),
                                  child: _buildEmployeeCard(context, emp),
                                );
                              },
                            ),
                          ),
                          _buildPaginationControls(context, state, total),
                        ],
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildFilterBar(BuildContext context, AdminWorkforceState state) {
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
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search by name, code, or ID...',
                hintStyle: TextStyle(color: isDark ? Colors.white30 : const Color(0xFF607D8B).withValues(alpha: 0.6)),
                prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFFC5A059), size: 20),
                suffixIcon: state.search.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: Icon(
                          Icons.clear_rounded,
                          size: 18,
                          color: isDark ? Colors.white54 : const Color(0xFF607D8B),
                        ),
                        onPressed: () {
                          _searchController.clear();
                          context
                              .read<AdminWorkforceBloc>()
                              .add(const AdminWorkforceSearchChanged(''));
                        },
                      ),
                filled: true,
                fillColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.2) : const Color(0xFFCFD8DC),
                    width: 1,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.15) : const Color(0xFFCFD8DC),
                    width: 1,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(
                    color: Color(0xFFC5A059),
                    width: 1.5,
                  ),
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
              ),
              style: TextStyle(
                color: isDark ? Colors.white : const Color(0xFF212F3D),
                fontSize: 14,
              ),
              onChanged: (val) {
                context
                    .read<AdminWorkforceBloc>()
                    .add(AdminWorkforceSearchChanged(val.trim()));
              },
            ),
          ),
          const SizedBox(width: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 1),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.15) : const Color(0xFFCFD8DC),
                width: 1.2,
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: NbDropdownButton<String>(
                value: state.filterStatus.isEmpty ? 'ALL' : state.filterStatus,
                dropdownColor: isDark ? const Color(0xFF1E1B18) : Colors.white,
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF212F3D), 
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
                icon: const Icon(Icons.arrow_drop_down_rounded, color: Color(0xFFC5A059)),
                items: const [
                  DropdownMenuItem(value: 'ALL', child: Text('All Statuses')),
                  DropdownMenuItem(value: 'ACTIVE', child: Text('Active')),
                  DropdownMenuItem(value: 'ON_LEAVE', child: Text('On Leave')),
                  DropdownMenuItem(value: 'INACTIVE', child: Text('Inactive')),
                  DropdownMenuItem(value: 'RESIGNED', child: Text('Resigned')),
                  DropdownMenuItem(value: 'TERMINATED', child: Text('Terminated')),
                ],
                onChanged: (val) {
                  if (val != null) {
                    context
                        .read<AdminWorkforceBloc>()
                        .add(AdminWorkforceStatusChanged(val == 'ALL' ? '' : val));
                  }
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmployeeCard(BuildContext context, EmployeeProfile emp) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final statusColor = emp.isSystemAdminAccount
        ? const Color(0xFF4f46e5)
        : _getStatusColor(emp.status);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      color: isDark ? const Color(0xFF1E1B18) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.15) : const Color(0xFFCFD8DC),
          width: 1.5,
        ),
      ),
      child: InkWell(
        onTap: emp.isSystemAdminAccount
            ? () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'System Admin is a login account — manage it under Organisation → Users.',
                    ),
                  ),
                );
              }
            : () => context.push('/admin/employees/${emp.id}'),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.2) : const Color(0xFF263238).withValues(alpha: 0.15),
                    width: 1.5,
                  ),
                ),
                child: NbProfilePhoto(
                  url: emp.photoUrl,
                  name: emp.generalInfo?.fullName,
                  identity: 'emp-${emp.id}',
                  radius: 24,
                  backgroundColor: isDark ? const Color(0xFF2B2722) : const Color(0xFFECEFF1),
                  foregroundColor: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF263238),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      emp.generalInfo?.fullName ?? 'Unnamed Employee',
                      style: TextStyle(
                        fontWeight: FontWeight.w800, 
                        fontSize: 15, 
                        color: isDark ? Colors.white : const Color(0xFF212F3D),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${emp.generalInfo?.designation ?? "No Designation"}  ·  ${emp.generalInfo?.department ?? "No Dept"}',
                      style: TextStyle(
                        fontSize: 12, 
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white54 : const Color(0xFF607D8B),
                      ),
                    ),
                    if (emp.generalInfo?.employeeCode != null) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF2B2722) : const Color(0xFFECEFF1),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.15) : const Color(0xFFCFD8DC),
                            width: 1,
                          ),
                        ),
                        child: Text(
                          'Code: ${emp.generalInfo!.employeeCode}',
                          style: TextStyle(
                            fontSize: 10, 
                            color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF263238), 
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _buildPlatformChip(
                          context: context,
                          icon: Icons.phone_android_rounded,
                          label: 'App',
                          allowed: emp.allowApp,
                          isDark: isDark,
                          onToggle: () {
                            final newVal = !emp.allowApp;
                            context.read<AdminWorkforceBloc>().add(
                              AdminWorkforcePlatformAccessUpdated(
                                employeeId: emp.id,
                                allowApp: newVal,
                              ),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(newVal
                                    ? 'Mobile App access enabled for ${emp.generalInfo?.fullName ?? "employee"}'
                                    : 'Mobile App access disabled for ${emp.generalInfo?.fullName ?? "employee"}'),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          },
                        ),
                        _buildPlatformChip(
                          context: context,
                          icon: Icons.language_rounded,
                          label: 'Browser',
                          allowed: emp.allowBrowser,
                          isDark: isDark,
                          onToggle: () {
                            final newVal = !emp.allowBrowser;
                            context.read<AdminWorkforceBloc>().add(
                              AdminWorkforcePlatformAccessUpdated(
                                employeeId: emp.id,
                                allowBrowser: newVal,
                              ),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(newVal
                                    ? 'Browser access enabled for ${emp.generalInfo?.fullName ?? "employee"}'
                                    : 'Browser access disabled for ${emp.generalInfo?.fullName ?? "employee"}. Login from browser is now blocked.'),
                                duration: const Duration(seconds: 3),
                              ),
                            );
                          },
                        ),
                        _buildPlatformChip(
                          context: context,
                          icon: Icons.timer_outlined,
                          label: 'Browser after punch-in',
                          allowed: emp.allowBrowserAfterPunchIn,
                          isDark: isDark,
                          onToggle: () {
                            final newVal = !emp.allowBrowserAfterPunchIn;
                            context.read<AdminWorkforceBloc>().add(
                              AdminWorkforcePlatformAccessUpdated(
                                employeeId: emp.id,
                                allowBrowserAfterPunchIn: newVal,
                              ),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(newVal
                                    ? 'Browser login allowed after punch-in for ${emp.generalInfo?.fullName ?? "employee"}'
                                    : 'Browser login blocked while punched-in for ${emp.generalInfo?.fullName ?? "employee"}.'),
                                duration: const Duration(seconds: 3),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.12),
                      border: Border.all(color: statusColor, width: 1.2),
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: Text(
                      emp.isSystemAdminAccount ? 'SYSTEM ADMIN' : emp.status,
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: statusColor, letterSpacing: 0.5),
                    ),
                  ),
                  if (!emp.isSystemAdminAccount) ...[
                    const SizedBox(height: 10),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(
                            Icons.phonelink_setup_rounded,
                            color: Color(0xFFC5A059),
                            size: 19,
                          ),
                          onPressed: () => _showPlatformAccessDialog(context, emp),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          tooltip: 'Configure App & Browser login access',
                        ),
                        const SizedBox(width: 10),
                        IconButton(
                          icon: Icon(
                            emp.status.toUpperCase() == 'TERMINATED'
                                ? Icons.delete_forever_rounded
                                : Icons.person_off_outlined,
                            color: Colors.red,
                            size: 20,
                          ),
                          onPressed: () => _showConfirmDeleteDialog(context, emp),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          tooltip: emp.status.toUpperCase() == 'TERMINATED'
                              ? 'Permanently delete'
                              : 'Terminate employee',
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPaginationControls(BuildContext context, AdminWorkforceState state, int total) {
    final totalPages = (total / state.limit).ceil();
    final currentPage = state.page;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.12) : const Color(0xFFCFD8DC),
            width: 1.5,
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            'Showing ${state.page * state.limit + 1} - ${List.of([
              (state.page + 1) * state.limit,
              total
            ]).reduce((a, b) => a < b ? a : b)} of $total',
            style: TextStyle(
              fontSize: 12, 
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white54 : const Color(0xFF607D8B),
            ),
          ),
          Row(
            children: [
              IconButton(
                icon: Icon(
                  Icons.chevron_left_rounded,
                  color: currentPage > 0 
                      ? (isDark ? const Color(0xFFE2D6BE) : const Color(0xFF263238)) 
                      : Colors.grey.withValues(alpha: 0.4),
                ),
                onPressed: currentPage > 0
                    ? () => context
                        .read<AdminWorkforceBloc>()
                        .add(AdminWorkforcePageChanged(currentPage - 1))
                    : null,
              ),
              const SizedBox(width: 8),
              Text(
                'Page ${currentPage + 1} of ${totalPages == 0 ? 1 : totalPages}',
                style: TextStyle(
                  fontSize: 13, 
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white70 : const Color(0xFF263238),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                icon: Icon(
                  Icons.chevron_right_rounded,
                  color: currentPage < totalPages - 1
                      ? (isDark ? const Color(0xFFE2D6BE) : const Color(0xFF263238)) 
                      : Colors.grey.withValues(alpha: 0.4),
                ),
                onPressed: currentPage < totalPages - 1
                    ? () => context
                        .read<AdminWorkforceBloc>()
                        .add(AdminWorkforcePageChanged(currentPage + 1))
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Color _getStatusColor(String status) {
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
      case 'SYSTEM ADMIN':
      case 'SYSTEM_ADMIN':
        return const Color(0xFF4f46e5);
      default:
        return Colors.grey;
    }
  }

  Widget _buildPlatformChip({
    required BuildContext context,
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
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: border, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: fg),
              const SizedBox(width: 4),
              Text(
                '$label: ${allowed ? "Allowed" : "Disabled"}',
                style: TextStyle(
                  fontSize: 10.5,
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

  void _showPlatformAccessDialog(BuildContext context, EmployeeProfile emp) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    bool allowApp = emp.allowApp;
    bool allowBrowser = emp.allowBrowser;
    bool allowBrowserAfterPunchIn = emp.allowBrowserAfterPunchIn;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1B18) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.2) : const Color(0xFFCFD8DC),
              width: 1.5,
            ),
          ),
          title: Row(
            children: [
              const Icon(Icons.security_rounded, color: Color(0xFFC5A059), size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Platform Access Control',
                  style: TextStyle(
                    color: isDark ? Colors.white : const Color(0xFF212F3D),
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Control login platform permissions for ${emp.generalInfo?.fullName ?? "this employee"}:',
                style: TextStyle(
                  color: isDark ? Colors.white70 : const Color(0xFF607D8B),
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow App', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                subtitle: const Text('Permit login from official mobile apps (Android & iOS)', style: TextStyle(fontSize: 12)),
                value: allowApp,
                activeThumbColor: const Color(0xFFC5A059),
                onChanged: (v) => setLocal(() => allowApp = v),
              ),
              const Divider(height: 16),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow Browser', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                subtitle: const Text('Permit login from ANY web browser. If disabled, browser login will be blocked and prompt user to use App.', style: TextStyle(fontSize: 12)),
                value: allowBrowser,
                activeThumbColor: const Color(0xFFC5A059),
                onChanged: (v) => setLocal(() => allowBrowser = v),
              ),
              const Divider(height: 16),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow browser after punch in?', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                subtitle: const Text('If disabled, once punched in, and until punch out, sign-in from any web browser is strictly blocked during working hours.', style: TextStyle(fontSize: 12)),
                value: allowBrowserAfterPunchIn,
                activeThumbColor: const Color(0xFFC5A059),
                onChanged: (v) => setLocal(() => allowBrowserAfterPunchIn = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => ctx.pop(),
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF607D8B),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            FilledButton(
              onPressed: () {
                final messenger = ScaffoldMessenger.of(context);
                ctx.pop();
                context.read<AdminWorkforceBloc>().add(
                  AdminWorkforcePlatformAccessUpdated(
                    employeeId: emp.id,
                    allowApp: allowApp,
                    allowBrowser: allowBrowser,
                    allowBrowserAfterPunchIn: allowBrowserAfterPunchIn,
                  ),
                );
                messenger.showSnackBar(
                  SnackBar(
                    content: Text('Platform access permissions saved for ${emp.generalInfo?.fullName ?? "employee"}'),
                  ),
                );
              },
              style: FilledButton.styleFrom(
                backgroundColor: isDark ? const Color(0xFFC5A059) : const Color(0xFF263238),
                foregroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('Save Changes', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }

  bool isDark(BuildContext context) => Theme.of(context).brightness == Brightness.dark;

  void _showConfirmDeleteDialog(BuildContext context, EmployeeProfile emp) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isTerminated = emp.status.toUpperCase() == 'TERMINATED';
    final name = emp.generalInfo?.fullName ?? 'this employee';

    if (!isTerminated) {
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
            'Terminate Employee',
            style: TextStyle(
              color: isDark ? Colors.white : const Color(0xFF212F3D),
              fontWeight: FontWeight.w800,
            ),
          ),
          content: Text(
            'Mark $name as terminated? Their login will be deactivated. '
            'You can permanently erase all related data later by deleting again.',
            style: TextStyle(
              color: isDark ? Colors.white70 : const Color(0xFF607D8B),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => ctx.pop(),
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF607D8B),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            FilledButton(
              onPressed: () {
                final messenger = ScaffoldMessenger.of(context);
                ctx.pop();
                context.read<AdminWorkforceBloc>().add(
                      AdminWorkforceEmployeeDeleted(emp.id),
                    );
                messenger.showSnackBar(
                  const SnackBar(content: Text('Employee terminated')),
                );
              },
              style: FilledButton.styleFrom(
                backgroundColor: Colors.orange.shade800,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text('Terminate', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      );
      return;
    }

    var consented = false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1B18) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: Colors.red.withValues(alpha: 0.35),
              width: 1.5,
            ),
          ),
          title: Text(
            'Permanently Delete',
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
                'This will permanently erase $name and ALL related data from the database '
                '(profile, attendance, leave, salary, documents, login account). This cannot be undone.',
                style: TextStyle(
                  color: isDark ? Colors.white70 : const Color(0xFF607D8B),
                ),
              ),
              const SizedBox(height: 16),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: consented,
                activeColor: Colors.red,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  'I understand and consent to permanent deletion',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white : const Color(0xFF212F3D),
                  ),
                ),
                onChanged: (v) => setLocal(() => consented = v ?? false),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => ctx.pop(),
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF607D8B),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            FilledButton(
              onPressed: !consented
                  ? null
                  : () {
                      final messenger = ScaffoldMessenger.of(context);
                      ctx.pop();
                      context.read<AdminWorkforceBloc>().add(
                            AdminWorkforceEmployeeDeleted(emp.id, permanent: true),
                          );
                      messenger.showSnackBar(
                        const SnackBar(content: Text('Employee permanently deleted')),
                      );
                    },
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.red.withValues(alpha: 0.35),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text('Delete forever', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }

  void _showAddEmployeeDialog(BuildContext context) {
    final messenger = ScaffoldMessenger.of(context);
    showDialog(
      context: context,
      builder: (_) => _AddEmployeeDialog(bloc: context.read<AdminWorkforceBloc>()),
    ).then((created) {
      if (created is! ({EmployeeProfile profile, String? initialPassword})) return;
      _searchController.clear();
      final pwd = created.initialPassword;
      if (!mounted) return;
      if (pwd != null && pwd.isNotEmpty) {
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 12),
            content: Text(
              'Employee created. Temporary password (DOB): $pwd — they must change it on first login.',
            ),
          ),
        );
      }
    });
  }
}

// =============================================================================
// ADD EMPLOYEE DIALOG
// =============================================================================

class _AddEmployeeDialog extends ConsumerStatefulWidget {
  const _AddEmployeeDialog({required this.bloc});

  final AdminWorkforceBloc bloc;

  @override
  ConsumerState<_AddEmployeeDialog> createState() => _AddEmployeeDialogState();
}

class _AddEmployeeDialogState extends ConsumerState<_AddEmployeeDialog> {
  static const _fallbackCategories = ['PERMANENT', 'CONTRACT', 'INTERN', 'CONSULTANT'];

  final _formKey = GlobalKey<FormState>();
  final _fullNameCtrl = TextEditingController();
  final _personalEmailCtrl = TextEditingController();
  final _instEmailCtrl = TextEditingController();
  final _departmentCtrl = TextEditingController();
  final _employeeCodeCtrl = TextEditingController();
  final _abbreviationCtrl = TextEditingController();

  String? _organization;
  String? _instituteId;
  String? _designation;
  String? _roleId;
  String _category = 'PERMANENT';
  DateTime? _joiningDate;
  DateTime? _birthDate;
  String? _firstApproverUserId;
  String? _secondApproverUserId;
  String? _thirdApproverUserId;
  bool _allowApp = true;
  bool _allowBrowser = true;
  bool _allowBrowserAfterPunchIn = true;

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    _personalEmailCtrl.dispose();
    _instEmailCtrl.dispose();
    _departmentCtrl.dispose();
    _employeeCodeCtrl.dispose();
    _abbreviationCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final institutesAsync = ref.watch(activeInstitutesProvider);
    final designationsAsync = ref.watch(jobDesignationsProvider);
    final rolesAsync = ref.watch(allRolesProvider);
    final namesAsync = ref.watch(employeeNamesProvider);
    final orgsAsync = ref.watch(activeOrganizationsProvider);
    final catLookups = ref.watch(activeLookupsByCategoryProvider('EMPLOYEE_CATEGORY'));
    final institutes = institutesAsync.asData?.value ?? const [];
    final designations = designationsAsync.asData?.value ?? const [];
    final roles = rolesAsync.asData?.value ?? const [];
    final names = namesAsync.asData?.value ?? const [];
    final orgItems = (orgsAsync.asData?.value ?? const [])
        .map((o) => o.name)
        .where((n) => n.trim().isNotEmpty)
        .toList();
    final categories = (catLookups.asData?.value ?? const [])
        .map((o) => o.code)
        .toList();
    final categoryItems = categories.isNotEmpty ? categories : _fallbackCategories;
    final organizationValue =
        (_organization != null && orgItems.contains(_organization))
            ? _organization
            : null;

    return AlertDialog(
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
            'Onboard New Employee',
            style: TextStyle(
              color: isDark ? Colors.white : const Color(0xFF212F3D),
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Establish a new employee record. Login password defaults to birth date (DDMMYYYY).',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? Colors.white60 : const Color(0xFF607D8B),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              _buildDialogField('Full Name', _fullNameCtrl, required: true, hint: 'e.g. Dr. Rajesh Kumar', onChanged: (v) {
                setState(() => _abbreviationCtrl.text = generateAbbreviation(v));
              }),
              _buildDialogField('Employee Code', _employeeCodeCtrl, required: true, hint: 'e.g. GU1234'),
              _buildReadOnlyDialogField(
                'Abbreviation',
                _abbreviationCtrl.text.isEmpty ? '—' : _abbreviationCtrl.text,
                helper: 'Auto-generated from name (e.g. Jash Pandhi → JP)',
              ),
              _buildDialogField(
                'Personal Email (Gmail)',
                _personalEmailCtrl,
                isEmail: true,
                hint: 'yourname@gmail.com',
                helper: 'Required if official email is empty. Must be Gmail.',
              ),
              _buildDialogField(
                'Official Email',
                _instEmailCtrl,
                isEmail: true,
                hint: 'firstname.lastname@companyname.com',
                helper: 'Required if personal email is empty.',
              ),
              _buildDropdown(
                isDark: isDark,
                label: 'Role',
                value: _roleId,
                helper: 'RBAC role for permissions. Leave empty for default EMPLOYEE.',
                infoTooltip: 'What is a role?',
                onInfo: () => _showWorkforceFieldInfo(
                  context,
                  title: 'Role',
                  body:
                      'A role controls what this person can open and do in the system.\n\n'
                      'Unique roles are assigned separately when someone needs extra permissions.\n'
                      'Designation roles are created from a job designation, so employees with that designation get those permissions automatically.\n\n'
                      'Leave Role empty to use the default EMPLOYEE role.',
                ),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Default (EMPLOYEE)')),
                  ...roles.map(
                    (r) => DropdownMenuItem<String?>(value: r.id, child: Text(r.name)),
                  ),
                ],
                onChanged: (v) => setState(() => _roleId = v),
              ),
              _buildDropdown(
                isDark: isDark,
                label: 'Organization *',
                value: organizationValue,
                helper: orgItems.isEmpty
                    ? 'Nothing in Configurations → Organizations. Add one there first.'
                    : null,
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Select organization...'),
                  ),
                  ...orgItems.map(
                    (org) => DropdownMenuItem<String?>(value: org, child: Text(org)),
                  ),
                ],
                onChanged: (v) => setState(() => _organization = v),
                validator: (v) =>
                    (v == null || v.isEmpty) ? 'Organization is required' : null,
              ),
              _buildDropdown(
                isDark: isDark,
                label: 'Subsidiary Company *',
                value: _instituteId,
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Select subsidiary company...')),
                  ...institutes.map(
                    (inst) => DropdownMenuItem<String?>(value: inst.id, child: Text(inst.displayName)),
                  ),
                ],
                onChanged: (v) => setState(() => _instituteId = v),
                validator: (v) => v == null ? 'Subsidiary Company is required' : null,
              ),
              _buildDropdown(
                isDark: isDark,
                label: 'Designation *',
                value: _designation,
                infoTooltip: 'What is a designation?',
                onInfo: () => _showWorkforceFieldInfo(
                  context,
                  title: 'Designation',
                  body:
                      'A designation is the employee’s job title, such as Professor or Clerk.\n\n'
                      'Each designation has a matching designation role for permissions. Choose the job title here; manage the titles under Configurations → Designations.',
                ),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Select designation...')),
                  ...designations.map(
                    (d) => DropdownMenuItem<String?>(value: d.name, child: Text(d.name)),
                  ),
                ],
                onChanged: (v) => setState(() => _designation = v),
                validator: (v) => v == null || v.isEmpty ? 'Designation is required' : null,
              ),
              _buildDialogField('Department', _departmentCtrl, required: true, hint: 'e.g. Comp. Science'),
              _buildDropdown(
                isDark: isDark,
                label: 'Engagement Category *',
                value: categoryItems.contains(_category) ? _category : categoryItems.first,
                items: categoryItems
                    .map((c) => DropdownMenuItem<String?>(
                          value: c,
                          child: Text(c.replaceAll('_', ' ')),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _category = v);
                },
              ),
              _buildDateRow(isDark),
              _buildBirthDateRow(isDark),
              _buildApproverDropdown(isDark, '1st Reporting', _firstApproverUserId, names, (v) {
                setState(() => _firstApproverUserId = v);
              }),
              _buildApproverDropdown(isDark, '2nd Reporting', _secondApproverUserId, names, (v) {
                setState(() => _secondApproverUserId = v);
              }),
              _buildApproverDropdown(isDark, '3rd Reporting', _thirdApproverUserId, names, (v) {
                setState(() => _thirdApproverUserId = v);
              }),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF2B2722) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.2) : const Color(0xFFCFD8DC),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Platform Login Access', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    const SizedBox(height: 4),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Allow Mobile App', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      subtitle: const Text('Allow login from mobile applications', style: TextStyle(fontSize: 11)),
                      value: _allowApp,
                      activeThumbColor: const Color(0xFFC5A059),
                      onChanged: (v) => setState(() => _allowApp = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Allow Web Browser', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      subtitle: const Text('Allow login from web browsers (Chrome, Safari, etc.)', style: TextStyle(fontSize: 11)),
                      value: _allowBrowser,
                      activeThumbColor: const Color(0xFFC5A059),
                      onChanged: (v) => setState(() => _allowBrowser = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Allow browser after punch in?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      subtitle: const Text('If disabled, blocks browser login while on duty after punch-in', style: TextStyle(fontSize: 11)),
                      value: _allowBrowserAfterPunchIn,
                      activeThumbColor: const Color(0xFFC5A059),
                      onChanged: (v) => setState(() => _allowBrowserAfterPunchIn = v),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => context.pop(),
          child: Text(
            'Cancel',
            style: TextStyle(
              color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF607D8B),
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        FilledButton(
          onPressed: _submit,
          style: FilledButton.styleFrom(
            backgroundColor: isDark ? const Color(0xFFC5A059) : const Color(0xFF263238),
            foregroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: const Text('Finalize Records', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
      ],
    );
  }

  Widget _buildDateRow(bool isDark) {
    final label = _joiningDate == null
        ? 'Appointment Date *'
        : 'Appointment Date *: ${_formatDate(_joiningDate!)}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white70 : const Color(0xFF212F3D),
              ),
            ),
          ),
          TextButton.icon(
            onPressed: _pickJoiningDate,
            icon: const Icon(Icons.calendar_today_rounded, size: 14),
            label: const Text('Select Date'),
          ),
        ],
      ),
    );
  }

  Widget _buildBirthDateRow(bool isDark) {
    final label = _birthDate == null
        ? 'Birth Date * (login password)'
        : 'Birth Date *: ${_formatDate(_birthDate!)} → ${_dobPassword(_birthDate!)}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white70 : const Color(0xFF212F3D),
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _pickBirthDate,
                icon: const Icon(Icons.cake_outlined, size: 14),
                label: const Text('Select DOB'),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 0, top: 2),
            child: Text(
              'Temporary password is DDMMYYYY from this date (e.g. 15 Mar 1998 → 15031998).',
              style: TextStyle(
                fontSize: 11,
                color: isDark ? Colors.white38 : const Color(0xFF607D8B),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _dobPassword(DateTime d) {
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    final yyyy = d.year.toString();
    return '$dd$mm$yyyy';
  }

  String _ymd(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  Widget _buildDropdown({
    required bool isDark,
    required String label,
    required String? value,
    required List<DropdownMenuItem<String?>> items,
    required ValueChanged<String?> onChanged,
    String? helper,
    String? Function(String?)? validator,
    String? infoTooltip,
    VoidCallback? onInfo,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: NbDropdownButtonFormField<String?>(
                  initialValue: value,
                  dropdownColor: isDark ? const Color(0xFF1E1B18) : Colors.white,
                  style: TextStyle(
                    color: isDark ? Colors.white : const Color(0xFF212F3D),
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    labelText: label,
                    border: const OutlineInputBorder(),
                  ),
                  items: items,
                  onChanged: onChanged,
                  validator: validator,
                ),
              ),
              if (onInfo != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 2),
                  child: IconButton(
                    tooltip: infoTooltip ?? 'More info',
                    onPressed: onInfo,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.info_outline_rounded,
                      size: 20,
                      color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF5C4818),
                    ),
                  ),
                ),
            ],
          ),
          if (helper != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4),
              child: Text(
                helper,
                style: TextStyle(fontSize: 11, color: isDark ? Colors.white38 : const Color(0xFF607D8B)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildApproverDropdown(
    bool isDark,
    String label,
    String? value,
    List<EmployeeNameOption> names,
    ValueChanged<String?> onChanged,
  ) {
    return _buildDropdown(
      isDark: isDark,
      label: label,
      value: value,
      items: [
        const DropdownMenuItem<String?>(
          value: null,
          child: Text('NULL (bypass this layer)'),
        ),
        ...names.map(
          (item) => DropdownMenuItem<String?>(
            value: item.userId,
            child: Text(item.displayLabel),
          ),
        ),
      ],
      onChanged: onChanged,
    );
  }

  Future<void> _pickJoiningDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _joiningDate ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() => _joiningDate = picked);
    }
  }

  Future<void> _pickBirthDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(1995, 1, 1),
      firstDate: DateTime(1940),
      lastDate: DateTime.now(),
      helpText: 'Select birth date (becomes login password)',
    );
    if (picked != null) {
      setState(() => _birthDate = picked);
    }
  }

  Future<void> _submit() async {
    if (_joiningDate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Appointment date is required'), backgroundColor: Colors.red),
      );
      return;
    }
    if (_birthDate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Birth date is required (sets the login password)'), backgroundColor: Colors.red),
      );
      return;
    }
    if (_organization == null || _organization!.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Organization is required. Add one in Configurations first.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (_instituteId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Subsidiary Company is required'), backgroundColor: Colors.red),
      );
      return;
    }
    if (_designation == null || _designation!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Designation is required'), backgroundColor: Colors.red),
      );
      return;
    }
    final personalEmail = _personalEmailCtrl.text.trim();
    final institutionalEmail = _instEmailCtrl.text.trim();
    if (personalEmail.isEmpty && institutionalEmail.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Provide a personal email or an official email'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    final data = {
      'fullName': _fullNameCtrl.text.trim(),
      'personalEmail': personalEmail.isEmpty ? null : personalEmail,
      'institutionalEmail': institutionalEmail.isEmpty ? null : institutionalEmail,
      'employeeCode': _employeeCodeCtrl.text.trim(),
      'abbreviation': generateAbbreviation(_fullNameCtrl.text.trim()),
      'organization': _organization!.trim(),
      'designation': _designation,
      'department': _departmentCtrl.text.trim(),
      'instituteId': _instituteId,
      'employeeCategory': _category,
      'joiningDate': _joiningDate!.toIso8601String(),
      'birthDate': _ymd(_birthDate!),
      'roleId': _roleId,
      'firstApproverUserId': _firstApproverUserId,
      'secondApproverUserId': _secondApproverUserId,
      'thirdApproverUserId': _thirdApproverUserId,
      'allowApp': _allowApp,
      'allowBrowser': _allowBrowser,
      'allowBrowserAfterPunchIn': _allowBrowserAfterPunchIn,
    };

    final messenger = ScaffoldMessenger.of(context);
    try {
      final completer =
          Completer<({EmployeeProfile profile, String? initialPassword})>();
      widget.bloc.add(
        AdminWorkforceEmployeeCreated(data: data, completer: completer),
      );
      final created = await completer.future;
      if (mounted) context.pop(created);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Onboarding failed: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Widget _buildReadOnlyDialogField(String label, String value, {String? helper}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InputDecorator(
            decoration: InputDecoration(
              labelText: label,
              border: const OutlineInputBorder(),
              filled: true,
              fillColor: isDark ? Theme.of(context).colorScheme.surfaceContainerHighest : Colors.grey.shade100,
            ),
            child: Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white70 : Colors.black87,
              ),
            ),
          ),
          if (helper != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4),
              child: Text(helper, style: const TextStyle(fontSize: 11, color: Color(0xFF607D8B))),
            ),
        ],
      ),
    );
  }

  Widget _buildDialogField(
    String label,
    TextEditingController ctrl, {
    bool required = false,
    bool isEmail = false,
    String? hint,
    String? helper,
    ValueChanged<String>? onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextFormField(
            controller: ctrl,
            onChanged: onChanged,
            decoration: InputDecoration(
              labelText: required ? '$label *' : label,
              hintText: hint,
              labelStyle: const TextStyle(fontWeight: FontWeight.w600),
              border: const OutlineInputBorder(),
            ),
            validator: (v) {
              if (required && (v == null || v.trim().isEmpty)) {
                return '$label is required';
              }
              if (isEmail && v != null && v.trim().isNotEmpty) {
                final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
                if (!emailRegex.hasMatch(v.trim())) {
                  return 'Enter a valid email address';
                }
                if (label.toLowerCase().contains('gmail') &&
                    !v.trim().toLowerCase().endsWith('@gmail.com')) {
                  return 'Personal email must be a Gmail address';
                }
              }
              return null;
            },
          ),
          if (helper != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4),
              child: Text(helper, style: const TextStyle(fontSize: 11, color: Color(0xFF607D8B))),
            ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  void _showWorkforceFieldInfo(
    BuildContext context, {
    required String title,
    required String body,
  }) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }
}
