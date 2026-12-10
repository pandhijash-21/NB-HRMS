import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/bloc/load_status.dart';
import '../../../../core/router/app_back_button.dart';
import '../../../../core/widgets/header_action_button.dart';
import '../../../auth/domain/permissions.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../domain/rbac_models.dart';
import '../bloc/admin_role_detail_bloc.dart';
import '../widgets/permission_matrix_panel.dart';

class AdminRoleDetailScreen extends StatefulWidget {
  const AdminRoleDetailScreen({super.key, required this.roleId});

  final String roleId;

  @override
  State<AdminRoleDetailScreen> createState() => _AdminRoleDetailScreenState();
}

class _AdminRoleDetailScreenState extends State<AdminRoleDetailScreen> {
  @override
  void initState() {
    super.initState();
    final bloc = context.read<AdminRoleDetailBloc>();
    if (bloc.state.status == LoadStatus.initial ||
        bloc.state.role?.id != widget.roleId) {
      bloc.add(RoleDetailLoadRequested(widget.roleId));
    }
  }

  Future<void> _showAddModuleDialog() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final keyController = TextEditingController();
    final nameController = TextEditingController();
    final descController = TextEditingController();
    String selectedCategory = 'HRMS';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E1B18) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: isDark
                  ? const Color(0xFFC5A059).withValues(alpha: 0.2)
                  : const Color(0xFFCFD8DC),
              width: 1.5,
            ),
          ),
          title: Text(
            'Register System Module',
            style: TextStyle(
              color: isDark ? Colors.white : const Color(0xFF212F3D),
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: keyController,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9_]')),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Module Key *',
                      hintText: 'e.g. LOGISTICS_FLEET',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: 'Module Name *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: selectedCategory,
                    dropdownColor:
                        isDark ? const Color(0xFF1E1B18) : Colors.white,
                    decoration: const InputDecoration(
                      labelText: 'Category',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'HRMS', child: Text('HRMS')),
                      DropdownMenuItem(value: 'CRM', child: Text('CRM')),
                      DropdownMenuItem(value: 'ERP', child: Text('ERP')),
                      DropdownMenuItem(
                        value: 'COLLABORATION',
                        child: Text('Collaboration'),
                      ),
                      DropdownMenuItem(value: 'SYSTEM', child: Text('SYSTEM')),
                    ],
                    onChanged: (v) =>
                        setLocal(() => selectedCategory = v ?? 'HRMS'),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: descController,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Description (Optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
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
              child: const Text('Register'),
            ),
          ],
        ),
      ),
    );

    if (ok != true || !mounted) return;

    final key = keyController.text.trim().toUpperCase().replaceAll(' ', '_');
    final name = nameController.text.trim();
    final desc = descController.text.trim();

    if (key.isEmpty || name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Module Key and Module Name are required.')),
      );
      return;
    }

    context.read<AdminRoleDetailBloc>().add(CustomModuleCreated(
          roleId: widget.roleId,
          data: {
            'key': key,
            'name': name,
            'category': selectedCategory,
            'description': desc.isNotEmpty ? desc : null,
          },
        ));
  }

  Future<void> _patchRole(
    String moduleKey,
    Map<String, dynamic> data,
    String roleName,
  ) async {
    context.read<AdminRoleDetailBloc>().add(RolePermissionPatched(
          roleId: widget.roleId,
          moduleKey: moduleKey,
          data: data,
        ));
    // Always refresh live session permissions so nav / gates update without reload.
    // Slight delay lets the role patch commit + cache invalidate first.
    Future<void>.delayed(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      context.read<AuthBloc>().add(const AuthPermissionsRefreshRequested());
    });
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthBloc>().state;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (!Permissions.canManageRoles(authState.permissions)) {
      return Scaffold(
        backgroundColor:
            isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
        body: const Center(
          child: Text(
            'Role management permission required.',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      );
    }

    final detailState = context.watch<AdminRoleDetailBloc>().state;

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          'Permission Matrix',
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
            tooltip: 'Refresh Matrix',
            label: 'Refresh',
            icon: Icon(
              Icons.refresh_rounded,
              size: 18,
              color: isDark
                  ? Colors.white.withValues(alpha: 0.8)
                  : const Color(0xFF212F3D),
            ),
            onPressed: () {
              context
                  .read<AdminRoleDetailBloc>()
                  .add(RoleDetailLoadRequested(widget.roleId));
            },
          ),
          const SizedBox(width: 4),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: SizedBox(
              height: 38,
              child: FilledButton.icon(
                onPressed: _showAddModuleDialog,
                style: FilledButton.styleFrom(
                  backgroundColor: isDark
                      ? const Color(0xFFC5A059)
                      : const Color(0xFF263238),
                  foregroundColor:
                      isDark ? const Color(0xFF1A1816) : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                icon: const Icon(Icons.add_box_outlined, size: 16),
                label: const Text(
                  'Add Module',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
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
      body: BlocListener<AdminRoleDetailBloc, AdminRoleDetailState>(
        listenWhen: (prev, curr) =>
            prev.actionMessage != curr.actionMessage ||
            prev.errorMessage != curr.errorMessage,
        listener: (context, state) {
          if (state.actionMessage != null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(state.actionMessage!)),
            );
          } else if (state.errorMessage != null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  state.errorMessage!.replaceFirst('Exception: ', ''),
                ),
              ),
            );
          }
        },
        child: Builder(
          builder: (context) {
            if (detailState.status == LoadStatus.loading &&
                detailState.role == null) {
              return const Center(
                child: CircularProgressIndicator(color: Color(0xFFC5A059)),
              );
            }
            if (detailState.status == LoadStatus.failure &&
                detailState.role == null) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded,
                        size: 48, color: Colors.red),
                    const SizedBox(height: 12),
                    Text(
                      'Failed to load role: ${detailState.errorMessage ?? "Unknown"}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => context
                          .read<AdminRoleDetailBloc>()
                          .add(RoleDetailLoadRequested(widget.roleId)),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              );
            }

            final role = detailState.role;
            if (role == null) {
              return const Center(child: Text('Role not found'));
            }

            final isSuperAdminRole = Permissions.isSuperAdmin(role.name);
            final catalog = _catalogForViewer(
              detailState.catalog,
              authState,
            );

            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _RoleHeader(role: role),
                  const SizedBox(height: 16),
                  PermissionMatrixPanel.role(
                    catalog: catalog,
                    roleFlags: detailState.permissionsByKey,
                    readOnly: isSuperAdminRole,
                    readOnlyMessage: isSuperAdminRole
                        ? 'Superadmin holds permanent full access across all modules.'
                        : null,
                    onRolePatch: (moduleKey, patch) =>
                        _patchRole(moduleKey, patch, role.name),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  PermissionCatalogTree _catalogForViewer(
    PermissionCatalogTree catalog,
    AuthState auth,
  ) {
    if (Permissions.isAdmin(auth.user?.role)) return catalog;

    PermissionCatalogNode? filterNode(PermissionCatalogNode n) {
      final allowed =
          Permissions.hasPermission(auth.permissions, n.key, 'READ');
      final kids = n.children
          .map(filterNode)
          .whereType<PermissionCatalogNode>()
          .toList();
      if (!allowed && kids.isEmpty) return null;
      return PermissionCatalogNode(
        key: n.key,
        name: n.name,
        description: n.description,
        category: n.category,
        parentKey: n.parentKey,
        isFeature: n.isFeature,
        sortOrder: n.sortOrder,
        children: kids,
      );
    }

    return PermissionCatalogTree(
      categories: catalog.categories
          .map((c) {
            final modules = c.modules
                .map(filterNode)
                .whereType<PermissionCatalogNode>()
                .toList();
            return PermissionCatalogCategory(
              category: c.category,
              modules: modules,
            );
          })
          .where((c) => c.modules.isNotEmpty)
          .toList(),
    );
  }
}

class _RoleHeader extends StatelessWidget {
  const _RoleHeader({required this.role});

  final RoleSummary role;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final title = role.positionName ?? role.name;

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
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                    color: isDark ? Colors.white : const Color(0xFF212F3D),
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFFC5A059).withValues(alpha: 0.12)
                      : const Color(0xFFF0F4F8),
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Text(
                  role.name,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: isDark
                        ? const Color(0xFFE2D6BE)
                        : const Color(0xFF263238),
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
          if (role.description != null && role.description!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              role.description!,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.white60 : const Color(0xFF607D8B),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            '${role.userCount} user${role.userCount == 1 ? '' : 's'} · '
            'Read · Write · Approve · Delete · Export · Assign · Config',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white38 : const Color(0xFF90A4AE),
            ),
          ),
        ],
      ),
    );
  }
}
