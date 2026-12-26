import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/bloc/load_status.dart';
import '../../../../core/router/app_back_button.dart';
import '../../../../core/widgets/header_action_button.dart';
import '../../../../core/tour/models/tour_models.dart';
import '../../../../core/tour/widgets/tour_target.dart';
import '../../../auth/domain/permissions.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/rbac_repository.dart';
import '../../domain/rbac_models.dart';
import '../bloc/admin_roles_bloc.dart';
import '../../../../core/utils/title_case_label.dart';

class AdminRolesScreen extends StatefulWidget {
  const AdminRolesScreen({super.key});

  @override
  State<AdminRolesScreen> createState() => _AdminRolesScreenState();
}

class _AdminRolesScreenState extends State<AdminRolesScreen>
    with SingleTickerProviderStateMixin {
  final _searchController = TextEditingController();
  final _employeeSearchController = TextEditingController();
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        setState(() {});
        if (_tabController.index == 1 &&
            context.read<AdminRolesBloc>().state.employeesStatus ==
                LoadStatus.initial) {
          context
              .read<AdminRolesBloc>()
              .add(const AdminRoleEmployeesLoadRequested());
        }
      }
    });
    final bloc = context.read<AdminRolesBloc>();
    if (bloc.state.status == LoadStatus.initial) {
      bloc.add(const AdminRolesLoadRequested());
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _employeeSearchController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (!Permissions.canManageRoles(auth.permissions, auth.user?.role)) {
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
                'You do not have permission to manage roles.',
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

    final rolesState = context.watch<AdminRolesBloc>().state;
    final isSuperAdmin = Permissions.isSuperAdmin(auth.user?.role);
    final rawFiltered = rolesState.filteredRoles;
    final filtered = isSuperAdmin
        ? rawFiltered
        : rawFiltered.where((r) => !Permissions.isSuperAdmin(r.name)).toList();
    final onEmployeesTab = _tabController.index == 1;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          'Roles & Permissions',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 20,
            color: isDark ? Colors.white : const Color(0xFF212F3D),
            letterSpacing: -0.5,
          ),
        ),
        leading: const AppBackButton(),
        actions: [
          if (!onEmployeesTab)
            TourTarget(
              id: TourIds.step('hrms.roles', 2),
              child: HeaderActionButton(
                tooltip: 'Add new custom role',
                label: 'Add Role',
                icon: const Icon(
                  Icons.add_moderator_rounded,
                  size: 18,
                  color: Color(0xFFC5A059),
                ),
                onPressed: () {
                  _showCreateRoleDialog(rolesState.roles);
                },
              ),
            ),
          if (!onEmployeesTab) const SizedBox(width: 8),
          HeaderActionButton(
            tooltip: 'Refresh list',
            label: 'Refresh',
            icon: Icon(
              Icons.refresh_rounded,
              size: 18,
              color: isDark ? Colors.white.withValues(alpha: 0.8) : const Color(0xFF212F3D),
            ),
            onPressed: () {
              if (onEmployeesTab) {
                context
                    .read<AdminRolesBloc>()
                    .add(const AdminRoleEmployeesLoadRequested());
              } else {
                context.read<AdminRolesBloc>().add(const AdminRolesLoadRequested());
              }
            },
          ),
          const SizedBox(width: 8),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(52),
          child: Column(
            children: [
              TabBar(
                controller: _tabController,
                indicatorColor: const Color(0xFFC5A059),
                labelColor: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF5C4818),
                unselectedLabelColor:
                    isDark ? Colors.white54 : const Color(0xFF607D8B),
                labelStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                tabs: const [
                  Tab(text: 'Roles'),
                  Tab(text: 'Employees'),
                ],
              ),
              Container(
                color: isDark
                    ? const Color(0xFFC5A059).withValues(alpha: 0.15)
                    : const Color(0xFFCFD8DC),
                height: 1.5,
              ),
            ],
          ),
        ),
      ),
      body: BlocListener<AdminRolesBloc, AdminRolesState>(
        listenWhen: (prev, curr) =>
            prev.actionMessage != curr.actionMessage ||
            prev.errorMessage != curr.errorMessage,
        listener: (context, state) {
          if (state.actionMessage != null) {
            _snack(state.actionMessage!);
          } else if (state.errorMessage != null) {
            _snack(state.errorMessage!.replaceFirst('Exception: ', ''));
          }
        },
        child: TabBarView(
          controller: _tabController,
          children: [
            TweenAnimationBuilder<double>(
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
                  _buildSearchBar(context),
                  _buildInfoBanner(context),
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        if (rolesState.status == LoadStatus.loading && rolesState.roles.isEmpty) {
                          return const Center(
                            child: CircularProgressIndicator(color: Color(0xFFC5A059)),
                          );
                        }
                        if (rolesState.status == LoadStatus.failure && rolesState.roles.isEmpty) {
                          return Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.error_outline_rounded, size: 48, color: Colors.red),
                                const SizedBox(height: 12),
                                Text(
                                  'Failed to load roles: ${rolesState.errorMessage ?? "Unknown error"}',
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 16),
                                FilledButton(
                                  onPressed: () => context.read<AdminRolesBloc>().add(const AdminRolesLoadRequested()),
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          );
                        }
                        if (filtered.isEmpty) {
                          return Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.shield_outlined,
                                  size: 64,
                                  color: isDark ? Colors.white10 : Colors.black12,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  'No roles found.\nTap "+ Add Role" to create a custom role.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: isDark ? Colors.white30 : const Color(0xFF607D8B).withValues(alpha: 0.6),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                        return ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final role = filtered[index];
                            return _RoleCard(
                              role: role,
                              onMatrix: () => context.go('/admin/roles/${role.id}'),
                              onEdit: () => _showEditRoleDialog(role),
                              onDelete: () => _confirmDelete(role),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            _buildEmployeesTab(isDark),
          ],
        ),
      ),
    );
  }

  Widget _buildEmployeesTab(bool isDark) {
    final rolesState = context.watch<AdminRolesBloc>().state;
    final filtered = rolesState.filteredEmployees;

    return Column(
      children: [
        Container(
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
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          child: TextField(
            controller: _employeeSearchController,
            onChanged: (v) => context
                .read<AdminRolesBloc>()
                .add(AdminRoleEmployeesSearchChanged(v)),
            decoration: InputDecoration(
              hintText: 'Find employees…',
              hintStyle: TextStyle(
                color: isDark
                    ? Colors.white30
                    : const Color(0xFF607D8B).withValues(alpha: 0.6),
              ),
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: Color(0xFFC5A059),
                size: 20,
              ),
              filled: true,
              fillColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: isDark
                      ? const Color(0xFFC5A059).withValues(alpha: 0.2)
                      : const Color(0xFFCFD8DC),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: isDark
                      ? const Color(0xFFC5A059).withValues(alpha: 0.15)
                      : const Color(0xFFCFD8DC),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(
                  color: Color(0xFFC5A059),
                  width: 1.5,
                ),
              ),
              contentPadding:
                  const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
            ),
            style: TextStyle(
              color: isDark ? Colors.white : const Color(0xFF212F3D),
              fontSize: 14,
            ),
          ),
        ),
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(24, 16, 24, 10),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E1B18) : const Color(0xFFF0F4F8),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isDark
                  ? const Color(0xFFC5A059).withValues(alpha: 0.15)
                  : const Color(0xFFCFD8DC),
            ),
          ),
          child: Text(
            'Open any employee to edit their full permission matrix. '
            'Overrides cycle Inherit → Allow → Deny relative to their role.',
            style: TextStyle(
              color: isDark ? Colors.white70 : const Color(0xFF212F3D),
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
        ),
        Expanded(
          child: Builder(
            builder: (context) {
              if (rolesState.employeesStatus == LoadStatus.loading &&
                  rolesState.employees.isEmpty) {
                return const Center(
                  child: CircularProgressIndicator(color: Color(0xFFC5A059)),
                );
              }
              if (rolesState.employeesError != null &&
                  rolesState.employees.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        rolesState.employeesError!.replaceFirst('Exception: ', ''),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () => context
                            .read<AdminRolesBloc>()
                            .add(const AdminRoleEmployeesLoadRequested()),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                );
              }
              if (filtered.isEmpty) {
                return Center(
                  child: Text(
                    'No employees found.',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white38 : const Color(0xFF607D8B),
                    ),
                  ),
                );
              }
              return ListView.builder(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                itemCount: filtered.length,
                itemBuilder: (context, index) {
                  final user = filtered[index];
                  return _EmployeePermCard(
                    user: user,
                    onOpen: () {
                      final name = Uri.encodeComponent(user.displayName);
                      context.go(
                        '/admin/roles/employees/${user.id}?name=$name',
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSearchBar(BuildContext context) {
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
      child: TextField(
        controller: _searchController,
        onChanged: (v) => context.read<AdminRolesBloc>().add(AdminRolesFiltersChanged(search: v)),
        decoration: InputDecoration(
          hintText: 'Find roles...',
          hintStyle: TextStyle(color: isDark ? Colors.white30 : const Color(0xFF607D8B).withValues(alpha: 0.6)),
          prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFFC5A059), size: 20),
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
      ),
    );
  }

  Widget _buildInfoBanner(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor =
        isDark ? const Color(0xFFC5A059).withValues(alpha: 0.15) : const Color(0xFFCFD8DC);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(24, 16, 24, 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : const Color(0xFFF0F4F8),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ColoredBox(
              color: Color(0xFFC5A059),
              child: SizedBox(width: 4),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    const Icon(Icons.shield_rounded, color: Color(0xFFC5A059), size: 18),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Full RBAC Freedom: System Admins have full authority to manage all modules, create unique roles, and configure granular permissions across HRMS, CRM, and ERP. (Only Superadmin can create Admin accounts). Tap the i icon on a role to see whether it is unique or linked to a designation.',
                        style: TextStyle(
                          color: isDark ? Colors.white70 : const Color(0xFF212F3D),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCreateRoleDialog(List<RoleSummary> existingRoles) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String? cloneRoleId;
    String? submitError;
    var saving = false;
    final formKey = GlobalKey<FormState>();

    await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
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
              const Icon(Icons.add_moderator_rounded, color: Color(0xFFC5A059), size: 24),
              const SizedBox(width: 10),
              Text(
                'Create Custom Role',
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF212F3D),
                  fontWeight: FontWeight.w800,
                  fontSize: 18,
                ),
              ),
            ],
          ),
          content: Form(
            key: formKey,
            child: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Define a new role and optionally clone permission defaults from an existing role.',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white60 : const Color(0xFF607D8B),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: nameCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: 'Role Name',
                      hintText: 'e.g. Finance Lead, Store Incharge',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      filled: true,
                      fillColor: isDark ? const Color(0xFF2B2722) : const Color(0xFFF8FAFC),
                    ),
                    validator: (val) {
                      final v = titleCaseLabel(val);
                      if (v.isEmpty) return 'Role name is required';
                      final key = canonicalRoleKey(v);
                      if (['SUPERADMIN', 'SYSTEMADMIN', 'SYSTEMADMINISTRATOR', 'ADMIN'].contains(key)) {
                        return 'Reserved system administrator name';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: 'Role Description',
                      hintText: 'Brief description of duties and privileges',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      filled: true,
                      fillColor: isDark ? const Color(0xFF2B2722) : const Color(0xFFF8FAFC),
                    ),
                  ),
                  const SizedBox(height: 14),
                  NbDropdownButtonFormField<String?>(
                    initialValue: cloneRoleId,
                    decoration: InputDecoration(
                      labelText: 'Clone Permissions From (Optional)',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      filled: true,
                      fillColor: isDark ? const Color(0xFF2B2722) : const Color(0xFFF8FAFC),
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: null,
                        child: Text('Standard Defaults (Read on all modules)'),
                      ),
                      ...existingRoles.map(
                        (r) => DropdownMenuItem(
                          value: r.id,
                          child: Text('${r.name}${r.positionName != null ? ' (${r.positionName})' : ''}'),
                        ),
                      ),
                    ],
                    onChanged: saving ? null : (v) => setDialogState(() => cloneRoleId = v),
                  ),
                  if (submitError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      submitError!,
                      style: const TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx, false),
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF607D8B),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFC5A059),
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: saving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setDialogState(() {
                        saving = true;
                        submitError = null;
                      });
                      try {
                        await ctx.read<RbacRepository>().createRole({
                          'name': nameCtrl.text.trim(),
                          'description': descCtrl.text.trim().isEmpty
                              ? null
                              : descCtrl.text.trim(),
                          if (cloneRoleId != null) 'cloneRoleId': cloneRoleId,
                        });
                        if (ctx.mounted) Navigator.pop(ctx, true);
                        if (mounted) {
                          context
                              .read<AdminRolesBloc>()
                              .add(const AdminRolesLoadRequested());
                          _snack('Role created successfully');
                        }
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          submitError = e.toString().replaceFirst('Exception: ', '');
                        });
                      }
                    },
              child: Text(
                saving ? 'Creating…' : 'Create Role',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showEditRoleDialog(RoleSummary role) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final nameCtrl = TextEditingController(text: role.name);
    final descCtrl = TextEditingController(text: role.description ?? '');
    final formKey = GlobalKey<FormState>();
    final isSystemRole = Permissions.isCoreSystemRole(role.name, isSystem: role.isSystem);
    String? submitError;
    var saving = false;

    await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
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
            const Icon(Icons.edit_note_rounded, color: Color(0xFFC5A059), size: 24),
            const SizedBox(width: 10),
            Text(
              'Edit Role: ${role.name}',
              style: TextStyle(
                color: isDark ? Colors.white : const Color(0xFF212F3D),
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
          ],
        ),
        content: Form(
          key: formKey,
          child: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!isSystemRole) ...[
                  TextFormField(
                    controller: nameCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: 'Role Name',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      filled: true,
                      fillColor: isDark ? const Color(0xFF2B2722) : const Color(0xFFF8FAFC),
                    ),
                    validator: (val) {
                      final v = titleCaseLabel(val);
                      if (v.isEmpty) return 'Role name is required';
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                ],
                TextFormField(
                  controller: descCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: 'Role Description',
                    hintText: 'Description of duties and privileges',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    filled: true,
                    fillColor: isDark ? const Color(0xFF2B2722) : const Color(0xFFF8FAFC),
                  ),
                ),
                if (submitError != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    submitError!,
                    style: const TextStyle(
                      color: Colors.red,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(ctx, false),
            child: Text(
              'Cancel',
              style: TextStyle(
                color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF607D8B),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFC5A059),
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: saving
                ? null
                : () async {
                    if (!formKey.currentState!.validate()) return;
                    setDialogState(() {
                      saving = true;
                      submitError = null;
                    });
                    try {
                      await ctx.read<RbacRepository>().updateRole(role.id, {
                        if (!isSystemRole) 'name': nameCtrl.text.trim(),
                        'description':
                            descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim(),
                      });
                      if (ctx.mounted) Navigator.pop(ctx, true);
                      if (mounted) {
                        context
                            .read<AdminRolesBloc>()
                            .add(const AdminRolesLoadRequested());
                        _snack('Role updated successfully');
                      }
                    } catch (e) {
                      setDialogState(() {
                        saving = false;
                        submitError = e.toString().replaceFirst('Exception: ', '');
                      });
                    }
                  },
            child: Text(
              saving ? 'Saving…' : 'Save Changes',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Future<void> _confirmDelete(RoleSummary role) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ok = await showDialog<bool>(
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
          'Delete Role',
          style: TextStyle(
            color: isDark ? Colors.white : const Color(0xFF212F3D),
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          'Are you sure you want to delete the role ${role.name}?',
          style: TextStyle(
            color: isDark ? Colors.white70 : const Color(0xFF607D8B),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Cancel',
              style: TextStyle(
                color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF607D8B),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete Role', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );

    if (ok != true || !mounted) return;

    context.read<AdminRolesBloc>().add(AdminRoleDeleted(role.id));
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}

void _showRoleKindInfo(BuildContext context, bool isDesignationRole) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(isDesignationRole ? 'Designation role' : 'Unique role'),
      content: Text(
        isDesignationRole
            ? 'This role is created from a job designation. Employees with that designation get these permissions automatically.'
            : 'This is a unique role. It is not tied to a designation, so you can assign it separately when someone needs extra permissions.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Got it'),
        ),
      ],
    ),
  );
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.role,
    required this.onMatrix,
    required this.onEdit,
    required this.onDelete,
  });

  final RoleSummary role;
  final VoidCallback onMatrix;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final title = titleCaseLabel(role.positionName ?? role.name);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSuperAdmin = Permissions.isSuperAdmin(role.name);
    final isSystemAdmin = Permissions.isSystemAdmin(role.name);
    final isCoreSystem = Permissions.isCoreSystemRole(role.name, isSystem: role.isSystem);
    final isDesignationRole = (role.positionName ?? '').trim().isNotEmpty;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      color: isDark ? const Color(0xFF1E1B18) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isSuperAdmin
              ? const Color(0xFF9C27B0).withValues(alpha: 0.6)
              : isSystemAdmin
                  ? const Color(0xFFC5A059).withValues(alpha: 0.5)
                  : (isDark ? const Color(0xFFC5A059).withValues(alpha: 0.15) : const Color(0xFFCFD8DC)),
          width: isSuperAdmin || isSystemAdmin ? 2.0 : 1.5,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (isSuperAdmin) ...[
                        const Icon(Icons.workspace_premium_rounded, size: 20, color: Color(0xFFAB47BC)),
                        const SizedBox(width: 6),
                      ] else if (isSystemAdmin) ...[
                        const Icon(Icons.security_rounded, size: 20, color: Color(0xFFC5A059)),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: isDark ? Colors.white : const Color(0xFF212F3D),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: isSuperAdmin
                              ? const Color(0xFF4A148C).withValues(alpha: 0.25)
                              : (isDark ? const Color(0xFF2B2722) : const Color(0xFFF1F5F9)),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: isSuperAdmin
                                ? const Color(0xFFAB47BC)
                                : (isDark ? const Color(0xFFC5A059).withValues(alpha: 0.15) : const Color(0xFFCFD8DC)),
                            width: 1.2,
                          ),
                        ),
                        child: Text(
                          titleCaseLabel(role.name),
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            color: isSuperAdmin
                                ? const Color(0xFFCE93D8)
                                : (isDark ? const Color(0xFFE2D6BE) : const Color(0xFF263238)),
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      if (isSuperAdmin)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF7B1FA2).withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'SUPERADMIN · SUPREME',
                            style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900, color: Color(0xFFBA68C8)),
                          ),
                        )
                      else if (isSystemAdmin)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFC5A059).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'SYSTEM ADMIN',
                            style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900, color: Color(0xFFC5A059)),
                          ),
                        )
                      else if (isDesignationRole)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white10 : const Color(0xFFE0E0E0),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'DESIGNATION ROLE',
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w700,
                              color: isDark ? Colors.white70 : const Color(0xFF616161),
                            ),
                          ),
                        )
                      else
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF2E7D32).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'UNIQUE ROLE',
                            style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: Color(0xFF4CAF50)),
                          ),
                        ),
                      if (!isSuperAdmin && !isSystemAdmin)
                        IconButton(
                          tooltip: isDesignationRole
                              ? 'What is a designation role?'
                              : 'What is a unique role?',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                          onPressed: () => _showRoleKindInfo(context, isDesignationRole),
                          icon: Icon(
                            Icons.info_outline_rounded,
                            size: 18,
                            color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF5C4818),
                          ),
                        ),
                    ],
                  ),
                  if (role.description != null && role.description!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      role.description!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white54 : const Color(0xFF607D8B),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    '${role.userCount} users assigned',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isDark ? const Color(0xFFC5A059) : const Color(0xFF263238),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: onMatrix,
              icon: const Icon(Icons.tune_rounded, size: 16, color: Color(0xFFC5A059)),
              label: const Text('Matrix', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
              style: OutlinedButton.styleFrom(
                foregroundColor: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF212F3D),
                side: BorderSide(
                  color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.4) : const Color(0xFF263238).withValues(alpha: 0.5),
                  width: 1.2,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
            ),
            const SizedBox(width: 6),
            IconButton(
              tooltip: 'Edit Role',
              onPressed: onEdit,
              icon: Icon(
                Icons.edit_outlined,
                color: isDark ? Colors.white70 : const Color(0xFF607D8B),
                size: 20,
              ),
            ),
            if (!isCoreSystem) ...[
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Delete Role',
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded, color: Colors.red, size: 20),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmployeePermCard extends StatelessWidget {
  const _EmployeePermCard({
    required this.user,
    required this.onOpen,
  });

  final UserAccount user;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      color: isDark ? const Color(0xFF1E1B18) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark
              ? const Color(0xFFC5A059).withValues(alpha: 0.15)
              : const Color(0xFFCFD8DC),
          width: 1.5,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor:
                    const Color(0xFFC5A059).withValues(alpha: 0.18),
                child: Text(
                  user.displayName.isNotEmpty
                      ? user.displayName[0].toUpperCase()
                      : '?',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFC5A059),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.displayName,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: isDark ? Colors.white : const Color(0xFF212F3D),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${user.displaySubtitle} · ${user.role.name}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white54 : const Color(0xFF607D8B),
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: onOpen,
                icon: const Icon(Icons.tune_rounded, size: 16, color: Color(0xFFC5A059)),
                label: const Text(
                  'Matrix',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor:
                      isDark ? const Color(0xFFE2D6BE) : const Color(0xFF212F3D),
                  side: BorderSide(
                    color: isDark
                        ? const Color(0xFFC5A059).withValues(alpha: 0.4)
                        : const Color(0xFF263238).withValues(alpha: 0.5),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
