import 'dart:async';
import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/router/app_back_button.dart';
import '../../../../core/realtime/app_event_bus.dart';
import '../../../admin/presentation/admin_notifier.dart';
import '../../../auth/domain/permissions.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/purchase_repository.dart';
import '../../domain/purchase_models.dart';
import 'purchase_orders_register_tab.dart';

/// Purchase module hub: PR/CS approvers, pending approvals, approved PRs → quotations.
class PurchaseHomeScreen extends StatefulWidget {
  const PurchaseHomeScreen({super.key});

  @override
  State<PurchaseHomeScreen> createState() => _PurchaseHomeScreenState();
}

class _PurchaseHomeScreenState extends State<PurchaseHomeScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;
  ErpPurchaseSettings? _settings;
  List<ErpPurchaseRequest> _pending = [];
  List<ErpPurchaseRequest> _approved = [];
  List<ErpPurchaseRequest> _rejected = [];
  bool _loading = true;
  String? _error;
  String? _projectFilterId;
  String? _statusFilter; // null = All (respect tab); else PENDING|APPROVED|REJECTED
  DateTime? _dateFrom;
  DateTime? _dateTo;
  StreamSubscription<ErpRealtimeEvent>? _erpSub;
  final GlobalKey<PurchaseOrdersRegisterTabState> _poRegisterKey =
      GlobalKey<PurchaseOrdersRegisterTabState>();

  List<({String id, String name})> get _projectOptions {
    final map = <String, String>{};
    for (final pr in [..._pending, ..._approved, ..._rejected]) {
      final id = pr.projectId;
      if (id == null || id.isEmpty) continue;
      map.putIfAbsent(
        id,
        () => pr.projectName?.trim().isNotEmpty == true ? pr.projectName! : id,
      );
    }
    final list = map.entries.map((e) => (id: e.key, name: e.value)).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  bool get _hasActiveFilters =>
      (_projectFilterId != null && _projectFilterId!.isNotEmpty) ||
      _statusFilter != null ||
      _dateFrom != null ||
      _dateTo != null;

  List<ErpPurchaseRequest> _applyFilters(List<ErpPurchaseRequest> items) {
    var out = items;
    final id = _projectFilterId;
    if (id != null && id.isNotEmpty) {
      out = out.where((pr) => pr.projectId == id).toList();
    }
    if (_statusFilter != null && _statusFilter!.isNotEmpty) {
      out = out.where((pr) => pr.status.toUpperCase() == _statusFilter).toList();
    }
    if (_dateFrom != null) {
      final from = DateTime(_dateFrom!.year, _dateFrom!.month, _dateFrom!.day);
      out = out.where((pr) {
        final d = DateTime(pr.prDate.year, pr.prDate.month, pr.prDate.day);
        return !d.isBefore(from);
      }).toList();
    }
    if (_dateTo != null) {
      final to = DateTime(_dateTo!.year, _dateTo!.month, _dateTo!.day);
      out = out.where((pr) {
        final d = DateTime(pr.prDate.year, pr.prDate.month, pr.prDate.day);
        return !d.isAfter(to);
      }).toList();
    }
    return out;
  }

  Future<void> _pickFilterDate({required bool isFrom}) async {
    final initial = isFrom ? (_dateFrom ?? DateTime.now()) : (_dateTo ?? DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    setState(() {
      if (isFrom) {
        _dateFrom = picked;
        if (_dateTo != null && _dateTo!.isBefore(picked)) _dateTo = picked;
      } else {
        _dateTo = picked;
        if (_dateFrom != null && _dateFrom!.isAfter(picked)) _dateFrom = picked;
      }
    });
  }

  void _clearFilters() {
    setState(() {
      _projectFilterId = null;
      _statusFilter = null;
      _dateFrom = null;
      _dateTo = null;
    });
  }

  void _onStatusFilterChanged(String? v) {
    setState(() => _statusFilter = v);
    if (v == 'PENDING') {
      _tabs.animateTo(2);
    } else if (v == 'APPROVED') {
      _tabs.animateTo(3);
    } else if (v == 'REJECTED') {
      _tabs.animateTo(4);
    }
  }

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 5, vsync: this);
    _tabs.addListener(() {
      if (mounted) setState(() {});
    });
    _load();
    _erpSub = AppEventBus.instance.on<ErpRealtimeEvent>().listen((event) {
      if (event.module == 'purchase' || event.module == 'erp') {
        _silentReload();
        _poRegisterKey.currentState?.silentReload();
      }
    });
  }

  @override
  void dispose() {
    _erpSub?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _silentReload() async {
    try {
      final repo = context.read<PurchaseRepository>();
      final settings = await repo.getSettings();
      final pending = await repo.listRequests(status: 'PENDING');
      final approved = await repo.listRequests(status: 'APPROVED');
      final rejected = await repo.listRequests(status: 'REJECTED');
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _pending = pending;
        _approved = approved;
        _rejected = rejected;
      });
      await _poRegisterKey.currentState?.silentReload();
    } catch (_) {}
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = context.read<PurchaseRepository>();
      final settings = await repo.getSettings();
      final pending = await repo.listRequests(status: 'PENDING');
      final approved = await repo.listRequests(status: 'APPROVED');
      final rejected = await repo.listRequests(status: 'REJECTED');
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _pending = pending;
        _approved = approved;
        _rejected = rejected;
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

  Future<void> _savePrApprover(int? employeeId) async {
    try {
      final settings = await context.read<PurchaseRepository>().updateSettings(
            defaultApproverEmployeeId: employeeId,
            updatePrApprover: true,
          );
      if (!mounted) return;
      setState(() => _settings = settings);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('PR approver saved')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _saveCsApprover(int? employeeId) async {
    try {
      final settings = await context.read<PurchaseRepository>().updateSettings(
            csApproverEmployeeId: employeeId,
            updateCsApprover: true,
          );
      if (!mounted) return;
      setState(() => _settings = settings);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Comparison Sheet (PO) approver saved')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _savePriorityThresholds(int highDays, int medDays) async {
    try {
      final settings = await context.read<PurchaseRepository>().updateSettings(
            updatePriorityThresholds: true,
            priorityHighWithinDays: highDays,
            priorityMedWithinDays: medDays,
          );
      if (!mounted) return;
      setState(() => _settings = settings);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Auto priority thresholds saved')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _saveVendorPortal({bool? enabled, bool? autoEmail}) async {
    try {
      final settings = await context.read<PurchaseRepository>().updateSettings(
            vendorPortalEnabled: enabled,
            vendorPortalAutoEmail: autoEmail,
            updateVendorPortal: true,
          );
      if (!mounted) return;
      setState(() => _settings = settings);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _saveFinancialYear({
    required int month,
    required int day,
    required int docSequenceStart,
  }) async {
    try {
      final settings = await context.read<PurchaseRepository>().updateSettings(
            fyStartMonth: month,
            fyStartDay: day,
            docSequenceStart: docSequenceStart,
            updateFinancialYear: true,
          );
      if (!mounted) return;
      setState(() => _settings = settings);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Financial year / PR-PO numbering saved')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _editDefaultPoTerms() async {
    final current = _settings?.defaultPoTerms ?? const <String>[];
    final ctrl = TextEditingController(text: current.join('\n'));
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Default PO Terms & Conditions'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Copied onto new Purchase Orders when a Comparison Sheet is approved. One term per line.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                maxLines: 14,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                  labelText: 'Default Terms & Conditions',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    try {
      final terms = ctrl.text
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final settings = await context.read<PurchaseRepository>().updateSettings(
            defaultPoTerms: terms,
            updateDefaultPoTerms: true,
          );
      if (!mounted) return;
      setState(() => _settings = settings);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Default PO Terms & Conditions saved')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _approve(ErpPurchaseRequest pr) async {
    try {
      await context.read<PurchaseRepository>().approveRequest(pr.id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _reject(ErpPurchaseRequest pr) async {
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject Purchase Request'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(labelText: 'Reason', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Reject')),
        ],
      ),
    );
    if (reason == null || !mounted) return;
    try {
      await context.read<PurchaseRepository>().rejectRequest(pr.id, reason: reason.isEmpty ? null : reason);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _showRequestDetail(ErpPurchaseRequest pr) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final isPending = pr.status == 'PENDING';
        final isApproved = pr.status == 'APPROVED';
        return AlertDialog(
          title: Text('${pr.prNumber} · ${pr.status}'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (pr.requiredByDate != null)
                    Text('Required by: ${DateFormat('dd/MM/yyyy').format(pr.requiredByDate!)}'),
                  if (pr.priorityCode != null) Text('Priority: ${pr.priorityCode}'),
                  if (pr.projectName != null) Text('Project: ${pr.projectName}'),
                  if (pr.vendorName != null) Text('Agency: ${pr.vendorName}'),
                  if (pr.remarks != null && pr.remarks!.isNotEmpty) Text('Remarks: ${pr.remarks}'),
                  if (pr.rejectionReason != null && pr.rejectionReason!.isNotEmpty)
                    Text('Rejection reason: ${pr.rejectionReason}'),
                  const SizedBox(height: 12),
                  const Text('Lines', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  if (pr.lines.isEmpty)
                    const Text('No lines.')
                  else
                    ...pr.lines.map((line) {
                      final avail = line.qtyAvailable;
                      final unit = line.unitCode ?? '';
                      final remark = (line.remark ?? '').trim();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(line.itemName, style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text(
                              'Qty requested: ${line.qty}${unit.isNotEmpty ? ' $unit' : ''}',
                            ),
                            Text(
                              'Available now: ${avail == null ? '—' : avail}',
                              style: TextStyle(
                                color: Theme.of(ctx).colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (remark.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  'Remark: $remark',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: Theme.of(ctx).colorScheme.secondary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            if (isApproved)
              FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  context.push('/erp/purchase/requests/${pr.id}/quotations');
                },
                child: const Text('Quotations / CS'),
              ),
            if (isPending) ...[
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _reject(pr);
                },
                child: const Text('Reject'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _approve(pr);
                },
                child: const Text('Approve'),
              ),
            ],
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final auth = context.watch<AuthBloc>().state;
    final canDirectPo = Permissions.canApprovePurchase(auth.permissions, auth.user?.role);
    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: const Text('Purchase'),
        leading: const AppBackButton(fallbackLocation: '/erp/home'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              _load();
              _poRegisterKey.currentState?.reload();
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabs: const [
            Tab(text: 'Purchase Orders'),
            Tab(text: 'Settings'),
            Tab(text: 'PR Approvals'),
            Tab(text: 'Quotations / CS'),
            Tab(text: 'Rejected'),
          ],
        ),
      ),
      floatingActionButton: canDirectPo
          ? FloatingActionButton.extended(
              onPressed: () async {
                await context.push('/erp/purchase/direct-po');
                if (mounted) _load();
              },
              icon: const Icon(Icons.post_add),
              label: const Text('Direct PO'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : Column(
                  children: [
                    if (_tabs.index != 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: NbDropdownButtonFormField<String?>(
                                  value: _projectFilterId,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Project',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                  items: [
                                    const DropdownMenuItem<String?>(
                                      value: null,
                                      child: Text('All projects'),
                                    ),
                                    for (final p in _projectOptions)
                                      DropdownMenuItem<String?>(
                                        value: p.id,
                                        child: Text(p.name, overflow: TextOverflow.ellipsis),
                                      ),
                                  ],
                                  onChanged: (v) => setState(() => _projectFilterId = v),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: NbDropdownButtonFormField<String?>(
                                  value: _statusFilter,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Status',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                  items: const [
                                    DropdownMenuItem<String?>(
                                      value: null,
                                      child: Text('All statuses'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'PENDING',
                                      child: Text('Pending approval'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'APPROVED',
                                      child: Text('Approved'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'REJECTED',
                                      child: Text('Rejected'),
                                    ),
                                  ],
                                  onChanged: _onStatusFilterChanged,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: () => _pickFilterDate(isFrom: true),
                                  child: InputDecorator(
                                    decoration: const InputDecoration(
                                      labelText: 'From date',
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                    child: Text(
                                      _dateFrom == null
                                          ? 'Any'
                                          : DateFormat('dd/MM/yyyy').format(_dateFrom!),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: InkWell(
                                  onTap: () => _pickFilterDate(isFrom: false),
                                  child: InputDecorator(
                                    decoration: const InputDecoration(
                                      labelText: 'To date',
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                    child: Text(
                                      _dateTo == null
                                          ? 'Any'
                                          : DateFormat('dd/MM/yyyy').format(_dateTo!),
                                    ),
                                  ),
                                ),
                              ),
                              if (_hasActiveFilters) ...[
                                const SizedBox(width: 8),
                                IconButton(
                                  tooltip: 'Clear filters',
                                  onPressed: _clearFilters,
                                  icon: const Icon(Icons.filter_alt_off_outlined),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: TabBarView(
                        controller: _tabs,
                        children: [
                          PurchaseOrdersRegisterTab(key: _poRegisterKey),
                          _SettingsTab(
                            settings: _settings,
                            onSavePrApprover: _savePrApprover,
                            onSaveCsApprover: _saveCsApprover,
                            onEditDefaultPoTerms: _editDefaultPoTerms,
                            onSavePriorityThresholds: _savePriorityThresholds,
                            onSaveVendorPortal: _saveVendorPortal,
                            onSaveFinancialYear: _saveFinancialYear,
                          ),
                          _RequestList(
                            items: _applyFilters(_pending),
                            emptyLabel: 'No pending purchase requests.',
                            showStockInSubtitle: true,
                            onTap: _showRequestDetail,
                            trailingBuilder: (pr) => Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TextButton(onPressed: () => _reject(pr), child: const Text('Reject')),
                                FilledButton(onPressed: () => _approve(pr), child: const Text('Approve')),
                              ],
                            ),
                          ),
                          _RequestList(
                            items: _applyFilters(_approved),
                            emptyLabel: 'No approved purchase requests yet.',
                            onTap: _showRequestDetail,
                            trailingBuilder: (pr) => const Icon(Icons.chevron_right),
                          ),
                          _RequestList(
                            items: _applyFilters(_rejected),
                            emptyLabel: 'No rejected purchase requests.',
                            onTap: _showRequestDetail,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }
}

class _SettingsTab extends ConsumerWidget {
  const _SettingsTab({
    required this.settings,
    required this.onSavePrApprover,
    required this.onSaveCsApprover,
    required this.onEditDefaultPoTerms,
    required this.onSavePriorityThresholds,
    required this.onSaveVendorPortal,
    required this.onSaveFinancialYear,
  });

  final ErpPurchaseSettings? settings;
  final ValueChanged<int?> onSavePrApprover;
  final ValueChanged<int?> onSaveCsApprover;
  final VoidCallback onEditDefaultPoTerms;
  final void Function(int highDays, int medDays) onSavePriorityThresholds;
  final Future<void> Function({bool? enabled, bool? autoEmail}) onSaveVendorPortal;
  final Future<void> Function({
    required int month,
    required int day,
    required int docSequenceStart,
  }) onSaveFinancialYear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncNames = ref.watch(employeeNamesProvider);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Purchase Request Approver',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 8),
        const Text(
          'Approves Store purchase requests (PR submit → approve).',
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 12),
        asyncNames.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Text('Failed to load employees: $e'),
          data: (names) {
            final employees =
                names.where((n) => n.type == 'EMPLOYEE' && n.employeeId != null).toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NbDropdownButtonFormField<int>(
                  initialValue: settings?.defaultApproverEmployeeId,
                  decoration: const InputDecoration(
                    labelText: 'PR Approver',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<int>(value: null, child: Text('Select employee')),
                    ...employees.map(
                      (e) => DropdownMenuItem<int>(
                        value: e.employeeId,
                        child: Text(e.displayLabel),
                      ),
                    ),
                  ],
                  onChanged: onSavePrApprover,
                ),
                if (settings?.defaultApproverName != null) ...[
                  const SizedBox(height: 8),
                  Text('Current: ${settings!.defaultApproverName}',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
                const SizedBox(height: 28),
                const Text(
                  'Comparison Sheet / Final PO Approver',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Selects the winning agency quotation on the Comparison Sheet and creates the final Purchase Order. Can be a different person from the PR approver.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                NbDropdownButtonFormField<int>(
                  initialValue: settings?.csApproverEmployeeId,
                  decoration: const InputDecoration(
                    labelText: 'CS / PO Approver',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<int>(value: null, child: Text('Select employee')),
                    ...employees.map(
                      (e) => DropdownMenuItem<int>(
                        value: e.employeeId,
                        child: Text(e.displayLabel),
                      ),
                    ),
                  ],
                  onChanged: onSaveCsApprover,
                ),
                if (settings?.csApproverName != null) ...[
                  const SizedBox(height: 8),
                  Text('Current: ${settings!.csApproverName}',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
                const SizedBox(height: 28),
                const Text(
                  'Financial year & PR/PO number reset',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 8),
                const Text(
                  'PR/PO numbers use format ProjCode/PR|PO/0001/MM-YYYY-YY '
                  '(e.g. NBLT/PR/0001/12-2026-27). Sequence is per project and resets each FY.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Current financial year: ${settings?.financialYear ?? '—'}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text('FY code in numbers: ${settings?.financialYearCode ?? '—'}'),
                      const SizedBox(height: 4),
                      Text('PR/PO reset date (FY start): ${settings?.documentNumberResetDate ?? '—'}'),
                      const SizedBox(height: 4),
                      Text('Next reset: ${settings?.nextDocumentNumberResetDate ?? '—'}'),
                      const SizedBox(height: 4),
                      Text(
                        'Default start PR/PO from: ${(settings?.docSequenceStart ?? 1).toString().padLeft(4, '0')}',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _FinancialYearSection(
                  month: settings?.fyStartMonth ?? 4,
                  day: settings?.fyStartDay ?? 1,
                  docSequenceStart: settings?.docSequenceStart ?? 1,
                  onSave: onSaveFinancialYear,
                ),
                const SizedBox(height: 28),
                const Text(
                  'Per-project PR/PO start numbers',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Each project can start from a different number (e.g. Project A → 1001, Project B → 5001). '
                  'Sequence still resets each FY using that project’s start.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                const _ProjectSequenceStartsSection(),
                const SizedBox(height: 28),
                const Text(
                  'Default PO Terms & Conditions',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Applied to new Purchase Orders created from Comparison Sheet approval. You can still edit TnC on each PO before printing.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: onEditDefaultPoTerms,
                  icon: const Icon(Icons.article_outlined),
                  label: Text(
                    settings?.defaultPoTerms.isNotEmpty == true
                        ? 'Edit default TnC (${settings!.defaultPoTerms.length} lines)'
                        : 'Set default TnC',
                  ),
                ),
                const SizedBox(height: 28),
                _AutoPrioritySection(
                  highDays: settings?.priorityHighWithinDays ?? 3,
                  medDays: settings?.priorityMedWithinDays ?? 7,
                  onSave: onSavePriorityThresholds,
                ),
                const SizedBox(height: 28),
                const Text(
                  'Agency quotation portal',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Unique link per approved PR. After approval, add item remarks on Quotations, then share the link. Agencies see item/qty/remarks and submit a quotation.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enable agency portal links'),
                  value: settings?.vendorPortalEnabled ?? false,
                  onChanged: (v) => onSaveVendorPortal(enabled: v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Allow emailing invite links'),
                  subtitle: const Text('Use “Email agencies” on the Quotations screen'),
                  value: settings?.vendorPortalAutoEmail ?? false,
                  onChanged: (settings?.vendorPortalEnabled ?? false)
                      ? (v) => onSaveVendorPortal(autoEmail: v)
                      : null,
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _FinancialYearSection extends StatefulWidget {
  const _FinancialYearSection({
    required this.month,
    required this.day,
    required this.docSequenceStart,
    required this.onSave,
  });

  final int month;
  final int day;
  final int docSequenceStart;
  final Future<void> Function({
    required int month,
    required int day,
    required int docSequenceStart,
  }) onSave;

  @override
  State<_FinancialYearSection> createState() => _FinancialYearSectionState();
}

class _FinancialYearSectionState extends State<_FinancialYearSection> {
  late int _month;
  late int _day;
  late TextEditingController _startCtrl;

  @override
  void initState() {
    super.initState();
    _month = widget.month;
    _day = widget.day;
    _startCtrl = TextEditingController(text: widget.docSequenceStart.toString());
  }

  @override
  void didUpdateWidget(covariant _FinancialYearSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.month != widget.month) _month = widget.month;
    if (oldWidget.day != widget.day) _day = widget.day;
    if (oldWidget.docSequenceStart != widget.docSequenceStart) {
      _startCtrl.text = widget.docSequenceStart.toString();
    }
  }

  @override
  void dispose() {
    _startCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: NbDropdownButtonFormField<int>(
                value: _month,
                decoration: const InputDecoration(
                  labelText: 'FY start month',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (var m = 1; m <= 12; m++)
                    DropdownMenuItem(value: m, child: Text('$m')),
                ],
                onChanged: (v) => setState(() => _month = v ?? _month),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: NbDropdownButtonFormField<int>(
                value: _day,
                decoration: const InputDecoration(
                  labelText: 'FY start day',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (var d = 1; d <= 28; d++)
                    DropdownMenuItem(value: d, child: Text('$d')),
                ],
                onChanged: (v) => setState(() => _day = v ?? _day),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _startCtrl,
          decoration: const InputDecoration(
            labelText: 'Default start PR/PO number',
            hintText: '1 → 0001',
            helperText:
                'Used for new projects only. Set each project’s own start below (or on Project form).',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          keyboardType: TextInputType.number,
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: () {
              final start = int.tryParse(_startCtrl.text.trim()) ?? 1;
              widget.onSave(
                month: _month,
                day: _day,
                docSequenceStart: start < 1 ? 1 : start,
              );
            },
            child: const Text('Save FY & numbering'),
          ),
        ),
      ],
    );
  }
}

class _ProjectSequenceStartsSection extends StatefulWidget {
  const _ProjectSequenceStartsSection();

  @override
  State<_ProjectSequenceStartsSection> createState() =>
      _ProjectSequenceStartsSectionState();
}

class _ProjectSequenceStartsSectionState extends State<_ProjectSequenceStartsSection> {
  List<ErpProjectSequenceStart> _rows = const [];
  final Map<String, TextEditingController> _ctrls = {};
  bool _loading = true;
  String? _error;
  String? _savingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await context.read<PurchaseRepository>().listProjectSequenceStarts();
      if (!mounted) return;
      for (final c in _ctrls.values) {
        c.dispose();
      }
      _ctrls.clear();
      for (final r in rows) {
        _ctrls[r.id] = TextEditingController(text: r.docSequenceStart.toString());
      }
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _save(ErpProjectSequenceStart row) async {
    final ctrl = _ctrls[row.id];
    final n = int.tryParse(ctrl?.text.trim() ?? '') ?? 0;
    if (n < 1 || n > 9999) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Start number must be 1–9999')),
      );
      return;
    }
    setState(() => _savingId = row.id);
    try {
      final updated = await context.read<PurchaseRepository>().updateProjectSequenceStart(
            projectId: row.id,
            docSequenceStart: n,
          );
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final r in _rows)
            if (r.id == updated.id) updated else r,
        ];
        _ctrls[updated.id]?.text = updated.docSequenceStart.toString();
        _savingId = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved start for ${updated.name}')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingId = null);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (_error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          TextButton(onPressed: _load, child: const Text('Retry')),
        ],
      );
    }
    if (_rows.isEmpty) {
      return const Text('No active projects found.');
    }
    return Column(
      children: [
        for (final row in _rows) ...[
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(row.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if ((row.purchaseCode ?? '').isNotEmpty) row.purchaseCode!,
                            if (row.projectNo != null)
                              'ID ${row.projectNo.toString().padLeft(4, '0')}',
                          ].join(' · '),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _ctrls[row.id],
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Start from',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _savingId == row.id ? null : () => _save(row),
                    child: _savingId == row.id
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _AutoPrioritySection extends StatefulWidget {
  const _AutoPrioritySection({
    required this.highDays,
    required this.medDays,
    required this.onSave,
  });

  final int highDays;
  final int medDays;
  final void Function(int highDays, int medDays) onSave;

  @override
  State<_AutoPrioritySection> createState() => _AutoPrioritySectionState();
}

class _AutoPrioritySectionState extends State<_AutoPrioritySection> {
  late final TextEditingController _highCtrl;
  late final TextEditingController _medCtrl;

  @override
  void initState() {
    super.initState();
    _highCtrl = TextEditingController(text: '${widget.highDays}');
    _medCtrl = TextEditingController(text: '${widget.medDays}');
  }

  @override
  void didUpdateWidget(covariant _AutoPrioritySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.highDays != widget.highDays) {
      _highCtrl.text = '${widget.highDays}';
    }
    if (oldWidget.medDays != widget.medDays) {
      _medCtrl.text = '${widget.medDays}';
    }
  }

  @override
  void dispose() {
    _highCtrl.dispose();
    _medCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final high = int.tryParse(_highCtrl.text.trim());
    final med = int.tryParse(_medCtrl.text.trim());
    if (high == null || med == null || high < 0 || med < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter valid non-negative day counts')),
      );
      return;
    }
    widget.onSave(high, med);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Auto Priority',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 8),
        const Text(
          'Need-by ≤ High days → HIGH; ≤ Med days → MEDIUM; else LOW',
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _highCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'High within N days',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _medCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Med within N days',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: _submit,
            child: const Text('Save'),
          ),
        ),
      ],
    );
  }
}

class _RequestList extends StatelessWidget {
  const _RequestList({
    required this.items,
    required this.emptyLabel,
    this.trailingBuilder,
    this.onTap,
    this.showStockInSubtitle = false,
  });

  final List<ErpPurchaseRequest> items;
  final String emptyLabel;
  final Widget Function(ErpPurchaseRequest pr)? trailingBuilder;
  final ValueChanged<ErpPurchaseRequest>? onTap;
  final bool showStockInSubtitle;

  String _subtitle(ErpPurchaseRequest pr) {
    final parts = <String>[
      DateFormat('dd/MM/yyyy').format(pr.prDate),
      if (pr.projectName != null) pr.projectName!,
      if (pr.vendorName != null) pr.vendorName!,
      if (pr.requestedByName != null) 'By ${pr.requestedByName}',
      '${pr.lines.length} line(s)',
    ];
    if (showStockInSubtitle && pr.lines.isNotEmpty) {
      final stock = pr.lines
          .map((l) {
            final avail = l.qtyAvailable;
            return '${l.itemName}: Available now: ${avail == null ? '—' : avail}';
          })
          .join(' · ');
      parts.add(stock);
    }
    if (pr.rejectionReason != null && pr.rejectionReason!.isNotEmpty) {
      parts.add('Reason: ${pr.rejectionReason}');
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return Center(child: Text(emptyLabel));
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final pr = items[i];
        return Card(
          child: ListTile(
            onTap: onTap == null ? null : () => onTap!(pr),
            title: Text('${pr.prNumber} · ${pr.status}', style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(_subtitle(pr)),
            isThreeLine: true,
            trailing: trailingBuilder?.call(pr),
          ),
        );
      },
    );
  }
}
