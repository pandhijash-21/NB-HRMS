import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/realtime/app_event_bus.dart';
import '../../../../core/router/app_back_button.dart';
import '../../../../core/widgets/header_action_button.dart';
import '../../../auth/domain/permissions.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/org_repository.dart';
import '../../domain/org_models.dart';
import '../widgets/company_details_form.dart';

class InstitutesScreen extends StatefulWidget {
  const InstitutesScreen({super.key});

  @override
  State<InstitutesScreen> createState() => _InstitutesScreenState();
}

class _InstitutesScreenState extends State<InstitutesScreen> {
  bool _loading = false;
  String? _error;
  List<Institute> _institutes = [];
  StreamSubscription<ErpRealtimeEvent>? _sub;

  @override
  void initState() {
    super.initState();
    _loadInstitutes();
    _sub = AppEventBus.instance.on<ErpRealtimeEvent>().listen((event) {
      if (event.module == 'institutes' || event.module == 'organizations') {
        _loadInstitutes();
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _loadInstitutes() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await context.read<OrgRepository>().listInstitutes(includeInactive: true);
      if (mounted) {
        setState(() {
          _institutes = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthBloc>().state;
    final role = authState.user?.role ?? '';
    final hasAccess = Permissions.canManageUsers(authState.permissions, role) ||
        Permissions.canManageInstitutes(authState.permissions, role);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (!hasAccess) {
      return Scaffold(
        body: Center(
          child: Text(
            'You do not have access to Subsidiary Companies.',
            style: TextStyle(color: isDark ? Colors.white70 : Colors.black54),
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
          'Subsidiary Companies',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 20,
            color: isDark ? Colors.white : const Color(0xFF212F3D),
            letterSpacing: -0.5,
          ),
        ),
        leading: const AppBackButton(fallbackLocation: '/admin/configurations'),
        actions: [
          HeaderActionButton(
            tooltip: 'Refresh',
            label: 'Refresh',
            icon: const Icon(Icons.refresh_rounded, size: 18, color: Color(0xFFC5A059)),
            onPressed: _loadInstitutes,
          ),
          const SizedBox(width: 8),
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.add_business_rounded),
        label: const Text('Add Subsidiary Company'),
        backgroundColor: const Color(0xFFc2410c),
        foregroundColor: Colors.white,
      ),
      body: _buildBody(isDark),
    );
  }

  Widget _buildBody(bool isDark) {
    if (_loading && _institutes.isEmpty) {
      return const Center(child: CircularProgressIndicator(color: Color(0xFFC5A059)));
    }
    if (_error != null && _institutes.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Failed to load subsidiary companies\n$_error', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _loadInstitutes,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    if (_institutes.isEmpty) {
      return const Center(child: Text('No subsidiary companies configured yet.'));
    }

    final topLevel = _institutes.where((i) => !i.isBranchCompany).toList();
    final branchesByParent = <String, List<Institute>>{};
    final orphanBranches = <Institute>[];
    for (final inst in _institutes.where((i) => i.isBranchCompany)) {
      final pid = inst.parentInstituteId;
      if (pid != null && topLevel.any((p) => p.id == pid)) {
        branchesByParent.putIfAbsent(pid, () => []).add(inst);
      } else {
        orphanBranches.add(inst);
      }
    }
    final ordered = <Institute>[
      for (final p in topLevel) ...[
        p,
        ...?branchesByParent[p.id],
      ],
      ...orphanBranches,
    ];

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
      itemCount: ordered.length,
      itemBuilder: (context, index) => _instituteRow(ordered[index], isDark),
    );
  }

  Widget _instituteRow(
    Institute inst,
    bool isDark,
  ) {
    final parentLabel = inst.parentOrganization?.name;
    final branchParentLabel = inst.parentInstitute?.name;
    return Opacity(
      opacity: inst.isActive ? 1 : 0.5,
      child: Padding(
        padding: EdgeInsets.only(left: inst.isBranchCompany ? 24 : 0),
        child: Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 10),
          color: isDark ? const Color(0xFF1E1B18) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: isDark
                  ? const Color(0xFFC5A059).withValues(alpha: 0.15)
                  : const Color(0xFFCFD8DC),
              width: 1.5,
            ),
          ),
          child: InkWell(
            onTap: () => context.push('/admin/institutes/${inst.id}'),
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF2B2722) : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      inst.isBranchCompany ? Icons.account_tree_rounded : Icons.business_rounded,
                      color: isDark ? const Color(0xFFC5A059) : const Color(0xFF263238),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          inst.displayName,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: isDark ? Colors.white : const Color(0xFF212F3D),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            inst.code,
                            if (inst.isBranchCompany && branchParentLabel != null)
                              'Branch of $branchParentLabel'
                            else if (inst.isChildCompany && parentLabel != null)
                              'Child of $parentLabel',
                            if (inst.profile.city != null) inst.profile.city!,
                          ].join(' · '),
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? Colors.white54 : Colors.black54,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!inst.isBranchCompany && inst.isActive)
                    IconButton(
                      tooltip: 'Add Branch Company',
                      icon: const Icon(Icons.add_business_outlined, size: 20, color: Color(0xFF0D9488)),
                      onPressed: () => _openEditor(preselectedParentInstituteId: inst.id),
                    ),
                  IconButton(
                    tooltip: 'Edit',
                    icon: const Icon(Icons.edit_outlined, size: 20),
                    onPressed: () => _openEditor(existing: inst),
                  ),
                  Switch(
                    value: inst.isActive,
                    onChanged: (checked) => _toggleActive(inst.id, checked),
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    icon: Icon(Icons.delete_outline, color: Colors.red.shade400, size: 20),
                    onPressed: () => _confirmDelete(inst),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: isDark ? Colors.white24 : Colors.grey,
                    size: 22,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _toggleActive(
    String id,
    bool isActive,
  ) async {
    try {
      await context.read<OrgRepository>().updateInstitute(id, {'isActive': isActive});
      _loadInstitutes();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update institute: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _confirmDelete(
    Institute inst,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(inst.isBranchCompany ? 'Delete branch company?' : 'Delete institute?'),
        content: Text('Delete “${inst.displayName}”? If in use it will be deactivated.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await context.read<OrgRepository>().deleteInstitute(inst.id);
      _loadInstitutes();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Institute removed')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _openEditor({
    Institute? existing,
    String? preselectedParentInstituteId,
  }) async {
    final repo = context.read<OrgRepository>();
    List<Organization> orgs = const [];
    String? orgsError;
    try {
      orgs = await repo.listActiveOrganizations();
    } catch (e) {
      try {
        final all = await repo.listOrganizations();
        orgs = all.where((o) => o.isActive).toList();
      } catch (e2) {
        orgsError = '$e2';
      }
    }
    if (!mounted) return;

    final result = await showInstituteEditorDialog(
      context,
      existing: existing,
      organizations: orgs,
      organizationsError: orgsError,
      institutes: _institutes,
      preselectedParentInstituteId: preselectedParentInstituteId,
    );
    if (result == null || !mounted) return;

    try {
      if (existing == null) {
        await context.read<OrgRepository>().createInstitute(result.body);
      } else {
        await context.read<OrgRepository>().updateInstitute(existing.id, result.body);
      }
      _loadInstitutes();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(existing == null ? 'Institute created' : 'Institute updated'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
  }
}
