import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/router/app_back_button.dart';
import '../../../../core/widgets/header_action_button.dart';
import '../../../auth/domain/permissions.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/rbac_repository.dart';
import '../../domain/rbac_models.dart';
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
  bool _loading = true;
  String? _error;
  PermissionCatalogTree? _catalog;
  UserPermissionMatrix? _matrix;
  bool _resetting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final repo = context.read<RbacRepository>();
    try {
      final results = await Future.wait([
        repo.getPermissionCatalog(),
        repo.getUserPermissions(widget.userId),
      ]);
      if (!mounted) return;
      setState(() {
        _catalog = results[0] as PermissionCatalogTree;
        _matrix = results[1] as UserPermissionMatrix;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _patch(String moduleKey, Map<String, dynamic> data) async {
    final repo = context.read<RbacRepository>();
    final updated = await repo.patchUserPermission(
      widget.userId,
      moduleKey,
      data,
    );
    if (!mounted) return;
    setState(() => _matrix = updated);

    // Refresh live session so gates update immediately (no full page reload).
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

    setState(() => _resetting = true);
    try {
      final updated =
          await context.read<RbacRepository>().resetUserPermissions(widget.userId);
      if (!mounted) return;
      setState(() {
        _matrix = updated;
        _resetting = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Employee overrides reset to role defaults.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _resetting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleName = widget.displayName ??
        _matrix?.roleName ??
        'Employee';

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
            onPressed: _resetting ? () {} : _reset,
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
            onPressed: _load,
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
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFC5A059)),
            )
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _error!.replaceFirst('Exception: ', ''),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _load,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              : SingleChildScrollView(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _EmployeeHeader(
                        name: titleName,
                        roleName: _matrix?.roleName,
                        overrideCount: _matrix?.overrides.length ?? 0,
                      ),
                      const SizedBox(height: 16),
                      if (_catalog != null && _matrix != null)
                        PermissionMatrixPanel.employee(
                          catalog: _catalog!,
                          roleBaseline: _matrix!.rolePermissions,
                          overridesByKey: _matrix!.overridesByKey,
                          employeeViewScope: _matrix!.employeeViewScope,
                          roleScope: _matrix!.roleScope,
                          onEmployeePatch: _patch,
                        ),
                    ],
                  ),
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
