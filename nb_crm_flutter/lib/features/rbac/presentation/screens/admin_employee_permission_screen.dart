import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/bloc/load_status.dart';
import '../../../../core/router/app_back_button.dart';
import '../../../../core/widgets/header_action_button.dart';
import '../../../auth/domain/permissions.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../bloc/admin_employee_permission_bloc.dart';
import '../widgets/permission_matrix_panel.dart';

/// Full employee permission matrix (role baseline + ALLOW/DENY/INHERIT overrides).
class AdminEmployeePermissionScreen extends StatefulWidget {
  const AdminEmployeePermissionScreen({
    super.key,
    required this.userId,
    this.displayName,
  });

  final String userId;
  final String? displayName;

  @override
  State<AdminEmployeePermissionScreen> createState() =>
      _AdminEmployeePermissionScreenState();
}

class _AdminEmployeePermissionScreenState
    extends State<AdminEmployeePermissionScreen> {
  @override
  void initState() {
    super.initState();
    context
        .read<AdminEmployeePermissionBloc>()
        .add(EmployeePermissionLoadRequested(widget.userId));
  }

  Future<void> _patch(String moduleKey, Map<String, dynamic> data) async {
    context.read<AdminEmployeePermissionBloc>().add(
          EmployeePermissionPatched(
            userId: widget.userId,
            moduleKey: moduleKey,
            data: data,
          ),
        );
    Future<void>.delayed(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      context.read<AuthBloc>().add(const AuthPermissionsRefreshRequested());
    });
  }

  Future<void> _reset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset overrides?'),
        content: const Text(
          'This removes all per-employee permission overrides. '
          'The user will inherit their role matrix only.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFC5A059),
              foregroundColor: const Color(0xFF1A1816),
            ),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    context
        .read<AdminEmployeePermissionBloc>()
        .add(EmployeePermissionResetRequested(widget.userId));
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (!Permissions.canManageRoles(auth.permissions, auth.user?.role) &&
        !Permissions.canManageUsers(auth.permissions, auth.user?.role)) {
      return Scaffold(
        backgroundColor:
            isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
        body: const Center(
          child: Text(
            'Permission required to edit employee matrix.',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      );
    }

    return BlocListener<AdminEmployeePermissionBloc, AdminEmployeePermissionState>(
      listenWhen: (prev, curr) =>
          prev.actionMessage != curr.actionMessage ||
          prev.errorMessage != curr.errorMessage,
      listener: (context, state) {
        final message = state.errorMessage ?? state.actionMessage;
        if (message == null || message.trim().isEmpty) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message.replaceFirst('Exception: ', '')),
            backgroundColor: state.errorMessage != null ? Colors.red : null,
          ),
        );
      },
      child: BlocBuilder<AdminEmployeePermissionBloc, AdminEmployeePermissionState>(
        builder: (context, permState) {
          final titleName = widget.displayName ??
              permState.matrix?.roleName ??
              'Employee';
          return Scaffold(
            backgroundColor:
                isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
            appBar: AppBar(
              backgroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
              elevation: 0,
              scrolledUnderElevation: 0,
              title: Text(
                'Employee Permissions',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 20,
                  color: isDark ? Colors.white : const Color(0xFF212F3D),
                  letterSpacing: -0.5,
                ),
              ),
              leading: const AppBackButton(fallbackLocation: '/admin/roles'),
              actions: [
                HeaderActionButton(
                  tooltip: 'Reset overrides',
                  label: 'Reset',
                  icon: Icon(
                    Icons.restart_alt_rounded,
                    size: 18,
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.8)
                        : const Color(0xFF212F3D),
                  ),
                  onPressed: permState.isActing ? () {} : _reset,
                ),
                const SizedBox(width: 4),
                HeaderActionButton(
                  tooltip: 'Refresh',
                  label: 'Refresh',
                  icon: Icon(
                    Icons.refresh_rounded,
                    size: 18,
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.8)
                        : const Color(0xFF212F3D),
                  ),
                  onPressed: () => context
                      .read<AdminEmployeePermissionBloc>()
                      .add(EmployeePermissionLoadRequested(widget.userId)),
                ),
                const SizedBox(width: 12),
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
            body: permState.status == LoadStatus.loading && permState.matrix == null
                ? const Center(
                    child: CircularProgressIndicator(color: Color(0xFFC5A059)),
                  )
                : permState.status == LoadStatus.failure && permState.matrix == null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              (permState.errorMessage ?? 'Failed to load')
                                  .replaceFirst('Exception: ', ''),
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () => context
                                  .read<AdminEmployeePermissionBloc>()
                                  .add(EmployeePermissionLoadRequested(widget.userId)),
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      )
                    : (permState.catalog != null && permState.matrix != null)
                        ? PermissionMatrixPanel.employee(
                            leading: _EmployeeHeader(
                              name: titleName,
                              roleName: permState.matrix?.roleName,
                              overrideCount:
                                  permState.matrix?.overrides.length ?? 0,
                            ),
                            catalog: permState.catalog!,
                            roleBaseline: permState.matrix!.rolePermissions,
                            overridesByKey: permState.matrix!.overridesByKey,
                            employeeViewScope:
                                permState.matrix!.employeeViewScope,
                            roleScope: permState.matrix!.roleScope,
                            onEmployeePatch: _patch,
                          )
                        : const SizedBox.shrink(),
          );
        },
      ),
    );
  }
}

class _EmployeeHeader extends StatelessWidget {
  const _EmployeeHeader({
    required this.name,
    this.roleName,
    this.overrideCount = 0,
  });

  final String name;
  final String? roleName;
  final int overrideCount;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark
              ? const Color(0xFFC5A059).withValues(alpha: 0.15)
              : const Color(0xFFCFD8DC),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 18,
              color: isDark ? Colors.white : const Color(0xFF212F3D),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (roleName != null && roleName!.isNotEmpty)
                _chip('Role · $roleName', isDark, gold: true),
              _chip(
                overrideCount == 0
                    ? 'No overrides (pure role)'
                    : '$overrideCount module override${overrideCount == 1 ? '' : 's'}',
                isDark,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(String text, bool isDark, {bool gold = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: gold
            ? const Color(0xFFC5A059).withValues(alpha: 0.14)
            : (isDark ? Colors.white10 : const Color(0xFFF0F4F8)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: gold
              ? (isDark ? const Color(0xFFE2D6BE) : const Color(0xFF5C4818))
              : (isDark ? Colors.white70 : const Color(0xFF455A64)),
        ),
      ),
    );
  }
}
