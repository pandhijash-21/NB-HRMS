import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/router/app_back_button.dart';
import '../../../../core/services/form_draft_service.dart';
import '../../../../core/widgets/form_draft_banner.dart';
import '../../../../core/widgets/nb_form_layout.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../lookups/presentation/lookup_dropdown.dart';
import '../../data/boq_repository.dart';
import '../../data/project_repository.dart';
import '../../data/purchase_repository.dart';
import '../../data/work_order_repository.dart';
import '../../domain/contractor_lookup_keys.dart';
import '../../domain/project_models.dart';
import '../../domain/purchase_models.dart';
import '../../domain/resource_models.dart';
import '../../domain/store_models.dart';
import '../../domain/work_order_models.dart';
import '../../../earth/data/earth_repository.dart';
import '../../../earth/domain/earth_models.dart';
import '../widgets/quick_create_masters.dart';
import '../widgets/quick_create_vendor_dialog.dart';

class PurchaseRequestListScreen extends StatefulWidget {
  const PurchaseRequestListScreen({super.key});

  @override
  State<PurchaseRequestListScreen> createState() => _PurchaseRequestListScreenState();
}

class _PurchaseRequestListScreenState extends State<PurchaseRequestListScreen> {
  List<ErpPurchaseRequest> _items = [];
  bool _loading = true;
  String? _error;
  String? _projectFilterId;
  String? _statusFilter;
  DateTime? _dateFrom;
  DateTime? _dateTo;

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
    try {
      final list = await context.read<PurchaseRepository>().listRequests();
      if (!mounted) return;
      setState(() {
        _items = list;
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

  List<({String id, String name})> get _projectOptions {
    final map = <String, String>{};
    for (final pr in _items) {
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

  List<ErpPurchaseRequest> get _filtered {
    var out = _items;
    if (_projectFilterId != null && _projectFilterId!.isNotEmpty) {
      out = out.where((pr) => pr.projectId == _projectFilterId).toList();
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filtered = _filtered;
    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: const Text('Purchase Requests'),
        leading: const AppBackButton(fallbackLocation: '/erp/store'),
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _load)],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await context.push('/erp/store/purchase-requests/new');
          if (mounted) _load();
        },
        icon: const Icon(Icons.add),
        label: const Text('New PR'),
        backgroundColor: const Color(0xFFC5A059),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : Column(
                  children: [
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
                                  onChanged: (v) => setState(() => _statusFilter = v),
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
                                  onPressed: () => setState(() {
                                    _projectFilterId = null;
                                    _statusFilter = null;
                                    _dateFrom = null;
                                    _dateTo = null;
                                  }),
                                  icon: const Icon(Icons.filter_alt_off_outlined),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: filtered.isEmpty
                          ? Center(
                              child: Text(
                                _items.isEmpty
                                    ? 'No purchase requests yet.'
                                    : 'No PRs match the selected filters.',
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 8),
                              itemBuilder: (context, i) {
                                final pr = filtered[i];
                                return Card(
                                  child: ListTile(
                                    title: Text(
                                      '${pr.prNumber} · ${pr.status}',
                                      style: const TextStyle(fontWeight: FontWeight.w700),
                                    ),
                                    subtitle: Text(
                                      [
                                        DateFormat('dd/MM/yyyy').format(pr.prDate),
                                        if (pr.projectName != null) pr.projectName!,
                                        if (pr.vendorName != null) pr.vendorName!,
                                        '${pr.lines.length} line(s)',
                                      ].join(' · '),
                                    ),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () async {
                                      await context.push('/erp/store/purchase-requests/${pr.id}');
                                      if (mounted) _load();
                                    },
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
    );
  }
}

class PurchaseRequestFormScreen extends StatefulWidget {
  const PurchaseRequestFormScreen({super.key, this.id});

  final String? id;
  bool get isEdit => id != null && id!.isNotEmpty;

  @override
  State<PurchaseRequestFormScreen> createState() => _PurchaseRequestFormScreenState();
}

class _PrLineDraft {
  String? materialId;
  String? itemCode;
  String? categoryCode;
  String? brandCode;
  String? brand;
  String itemName = '';
  String? unitCode;
  String? sizeCode;
  String? size;
  final qtyCtrl = TextEditingController(text: '1');
  final remarkCtrl = TextEditingController();

  void dispose() {
    qtyCtrl.dispose();
    remarkCtrl.dispose();
  }

  Map<String, dynamic> toJson() => {
        'materialId': materialId,
        'itemCode': itemCode,
        'categoryCode': categoryCode,
        'brandCode': brandCode,
        'brand': brand,
        'itemName': itemName,
        'unitCode': unitCode,
        'sizeCode': sizeCode,
        'size': size,
        'qty': double.tryParse(qtyCtrl.text.trim()) ?? 0,
        'remark': remarkCtrl.text.trim().isEmpty ? null : remarkCtrl.text.trim(),
      };
}

class _PurchaseRequestFormScreenState extends State<PurchaseRequestFormScreen> {
  final _prNoCtrl = TextEditingController();
  /// Document date defaults to today on new PRs; user can change via picker.
  DateTime _prDate = _dateOnly(DateTime.now());
  DateTime? _requiredBy;

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
  String? _prTypeCode;
  String? _priorityCode;
  String? _projectId;
  String? _activityId;
  String? _vendorId;
  String? _storeId;
  String? _propertyId;
  String? _status;
  String? _previewPrNumber;
  String? _previewPrError;
  bool _previewLoading = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  FormDraftInfo? _draftInfo;

  List<ErpProject> _projects = [];
  List<ErpActivity> _activities = [];
  List<ErpContractor> _vendors = [];
  List<ErpStoreMaster> _stores = [];
  List<EarthProperty> _properties = [];
  List<ErpMaterial> _inventory = [];
  final List<_PrLineDraft> _lines = [_PrLineDraft()];

  String get _requestedByLabel {
    final auth = context.read<AuthBloc>().state;
    return auth.user?.name ?? auth.user?.username ?? 'You';
  }

  @override
  void initState() {
    super.initState();
    _prNoCtrl.addListener(_autoSaveDraft);
    for (final l in _lines) {
      l.qtyCtrl.addListener(_autoSaveDraft);
      l.remarkCtrl.addListener(_autoSaveDraft);
    }
    _bootstrap();
  }

  void _autoSaveDraft({bool immediate = false}) {
    if (_saving || _loading) return;
    final data = {
      'prNumber': _prNoCtrl.text.trim(),
      'prDate': _prDate.toIso8601String(),
      'requiredByDate': _requiredBy?.toIso8601String(),
      'prTypeCode': _prTypeCode,
      'priorityCode': _priorityCode,
      'projectId': _projectId,
      'activityId': _activityId,
      'vendorId': _vendorId,
      'storeId': _storeId,
      'propertyId': _propertyId,
      'lines': _lines.map((l) => l.toJson()).toList(),
    };
    FormDraftService.instance.autoSave(
      formId: 'erp_purchase_request',
      entityId: widget.id,
      data: data,
      immediate: immediate,
    );
  }

  Future<void> _restoreDraftIfAny() async {
    if (widget.isEdit) return;
    final draft = await FormDraftService.instance.loadDraftInfo('erp_purchase_request');
    if (draft != null && mounted) {
      setState(() {
        _draftInfo = draft;
        final d = draft.data;
        if ((d['prNumber'] as String?)?.isNotEmpty == true) _prNoCtrl.text = d['prNumber'];
        // Keep PR date as today for new docs — stale draft dates should not stick.
        _prDate = _dateOnly(DateTime.now());
        if (d['requiredByDate'] != null) {
          _requiredBy = DateTime.tryParse(d['requiredByDate'].toString());
        }
        if (d['prTypeCode'] != null) _prTypeCode = d['prTypeCode'];
        if (d['priorityCode'] != null) _priorityCode = d['priorityCode'];
        if (d['projectId'] != null) _projectId = d['projectId'];
        if (d['activityId'] != null) _activityId = d['activityId'];
        if (d['vendorId'] != null) _vendorId = d['vendorId'];
        if (d['storeId'] != null) _storeId = d['storeId'];
        if (d['propertyId'] != null) _propertyId = d['propertyId'];
        if (d['lines'] is List && (d['lines'] as List).isNotEmpty) {
          for (final l in _lines) {
            l.dispose();
          }
          _lines.clear();
          for (final raw in d['lines'] as List) {
            final m = raw as Map<String, dynamic>;
            final l = _PrLineDraft();
            l.materialId = m['materialId'];
            l.itemCode = m['itemCode'];
            l.categoryCode = m['categoryCode'];
            l.brandCode = m['brandCode'];
            l.brand = m['brand'];
            l.itemName = m['itemName'] ?? '';
            l.unitCode = m['unitCode'];
            l.sizeCode = m['sizeCode'];
            l.size = m['size'];
            if (m['qty'] != null) l.qtyCtrl.text = m['qty'].toString();
            if (m['remark'] != null) l.remarkCtrl.text = m['remark'].toString();
            l.qtyCtrl.addListener(_autoSaveDraft);
            l.remarkCtrl.addListener(_autoSaveDraft);
            _lines.add(l);
          }
        }
      });
    }
  }

  void _discardDraft() {
    FormDraftService.instance.clearDraft('erp_purchase_request', entityId: widget.id);
    setState(() {
      _draftInfo = null;
      _prNoCtrl.clear();
      _previewPrNumber = null;
      _previewPrError = null;
      _prDate = _dateOnly(DateTime.now());
      _requiredBy = null;
      _prTypeCode = null;
      _priorityCode = null;
      _projectId = null;
      _activityId = null;
      _vendorId = null;
      _storeId = null;
      _propertyId = null;
      for (final l in _lines) {
        l.dispose();
      }
      _lines.clear();
      _lines.add(_PrLineDraft());
    });
  }

  @override
  void dispose() {
    _autoSaveDraft(immediate: true);
    _prNoCtrl.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  Future<void> _bootstrap() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        context.read<ProjectRepository>().list(),
        context.read<WorkOrderRepository>().listActivities(),
        context.read<WorkOrderRepository>().listContractors(),
        context.read<BoqRepository>().listStores(),
        context.read<EarthRepository>().list(),
        context.read<BoqRepository>().listMaterials(),
      ]);
      _projects = results[0] as List<ErpProject>;
      _activities = results[1] as List<ErpActivity>;
      _vendors = results[2] as List<ErpContractor>;
      _stores = results[3] as List<ErpStoreMaster>;
      _properties = results[4] as List<EarthProperty>;
      _inventory = results[5] as List<ErpMaterial>;

      if (widget.isEdit) {
        final pr = await context.read<PurchaseRepository>().getRequest(widget.id!);
        _hydrate(pr);
      } else {
        _prDate = _dateOnly(DateTime.now());
      }
      if (!mounted) return;
      await _restoreDraftIfAny();
      if (!widget.isEdit) {
        _prDate = _dateOnly(DateTime.now());
      }
      setState(() => _loading = false);
      if (!widget.isEdit) {
        await _refreshPrPreview();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  void _hydrate(ErpPurchaseRequest pr) {
    _prNoCtrl.text = pr.prNumber;
    _prDate = pr.prDate;
    _requiredBy = pr.requiredByDate;
    _prTypeCode = pr.prTypeCode;
    _priorityCode = pr.priorityCode;
    _projectId = pr.projectId;
    _activityId = pr.activityId;
    _vendorId = pr.vendorId;
    _storeId = pr.storeId;
    _propertyId = pr.propertyId;
    _status = pr.status;
    for (final l in _lines) {
      l.dispose();
    }
    _lines.clear();
    if (pr.lines.isEmpty) {
      _lines.add(_PrLineDraft());
    } else {
      for (final line in pr.lines) {
        final d = _PrLineDraft()
          ..materialId = line.materialId
          ..itemCode = line.itemCode
          ..categoryCode = line.categoryCode
          ..brandCode = line.brandCode
          ..brand = line.brand
          ..itemName = line.itemName
          ..unitCode = line.unitCode
          ..sizeCode = line.sizeCode
          ..size = line.size;
        d.qtyCtrl.text = line.qty.toString();
        d.remarkCtrl.text = line.remark ?? '';
        _lines.add(d);
      }
    }
  }

  void _onPropertyChanged(String? propertyId) {
    setState(() {
      _propertyId = propertyId;
      if (propertyId == null) return;
      final linked = _stores.where((s) => s.propertyId == propertyId).toList();
      if (linked.length == 1) {
        _storeId = linked.first.id;
      } else if (linked.isNotEmpty && (_storeId == null || !linked.any((s) => s.id == _storeId))) {
        _storeId = linked.first.id;
      }
    });
    _autoSaveDraft();
  }

  void _applyMaterial(_PrLineDraft line, ErpMaterial? m) {
    setState(() {
      if (m == null) {
        line.materialId = null;
        return;
      }
      line.materialId = m.id;
      line.itemCode = m.itemCode;
      line.categoryCode = m.categoryCode;
      line.brandCode = m.brandCode ?? m.brand;
      line.brand = m.brand ?? m.brandCode;
      line.itemName = m.name;
      line.unitCode = m.unitCode;
      line.sizeCode = m.sizeCode ?? m.size;
      line.size = m.size ?? m.sizeCode;
    });
    _autoSaveDraft();
  }

  Future<void> _pickDate({required bool requiredBy}) async {
    final initial = requiredBy ? (_requiredBy ?? DateTime.now()) : _prDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
    );
    if (picked == null) return;
    setState(() {
      if (requiredBy) {
        _requiredBy = _dateOnly(picked);
        _priorityCode = _autoPriorityFor(picked) ?? _priorityCode;
      } else {
        _prDate = _dateOnly(picked);
      }
    });
    _autoSaveDraft();
    if (!requiredBy) _refreshPrPreview();
  }

  Future<void> _refreshPrPreview() async {
    if (widget.isEdit) return;
    final projectId = _projectId;
    if (projectId == null || projectId.isEmpty) {
      if (!mounted) return;
      setState(() {
        _previewPrNumber = null;
        _previewPrError = null;
        _previewLoading = false;
      });
      return;
    }
    setState(() {
      _previewLoading = true;
      _previewPrError = null;
    });
    try {
      final preview = await context.read<PurchaseRepository>().previewPrNumber(
            projectId: projectId,
            date: _prDate,
          );
      if (!mounted) return;
      setState(() {
        _previewPrNumber = preview.isEmpty ? null : preview;
        _previewLoading = false;
        _prNoCtrl.text = preview;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _previewPrNumber = null;
        _previewLoading = false;
        _previewPrError = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
        _prNoCtrl.clear();
      });
    }
  }

  /// HIGH / MEDIUM / LOW from Purchase settings thresholds (need-by vs today).
  String? _autoPriorityFor(DateTime needBy) {
    // Defaults match backend ErpPurchaseSettings (3 / 7). Settings UI can change them;
    // form uses same defaults so UI stays consistent before submit.
    const highWithin = 3;
    const medWithin = 7;
    final today = DateTime.now();
    final t0 = DateTime(today.year, today.month, today.day);
    final t1 = DateTime(needBy.year, needBy.month, needBy.day);
    final days = t1.difference(t0).inDays;
    if (days <= highWithin) return 'HIGH';
    if (days <= medWithin) return 'MEDIUM';
    return 'LOW';
  }

  Future<void> _save({required bool submit}) async {
    if (_projectId == null || _projectId!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Project is required (PR number is auto: Proj/PR/0001/MM-YYYY-YY)')),
      );
      return;
    }
    final lines = _lines.map((e) => e.toJson()).toList();
    for (final l in lines) {
      if ((l['itemName'] as String?)?.isEmpty ?? true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Each line needs an inventory item / name')),
        );
        return;
      }
      if ((l['qty'] as num) <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Each line needs quantity > 0')),
        );
        return;
      }
    }
    setState(() => _saving = true);
    try {
      final body = {
        'prDate': DateFormat('yyyy-MM-dd').format(_prDate),
        'prTypeCode': _prTypeCode,
        'projectId': _projectId,
        'activityId': _activityId,
        'vendorId': _vendorId,
        'requiredByDate': _requiredBy != null ? DateFormat('yyyy-MM-dd').format(_requiredBy!) : null,
        'priorityCode': _priorityCode,
        'storeId': _storeId,
        'propertyId': _propertyId,
        'submit': submit && !widget.isEdit,
        'lines': lines,
      };
      final repo = context.read<PurchaseRepository>();
      if (widget.isEdit) {
        await repo.updateRequest(widget.id!, body);
        if (submit) await repo.submitRequest(widget.id!);
      } else {
        await repo.createRequest(body);
      }
      if (!mounted) return;
      await FormDraftService.instance.clearDraft('erp_purchase_request', entityId: widget.id);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(submit ? 'Purchase request submitted for approval' : 'Purchase request saved')),
      );
      context.go('/erp/store/purchase-requests');
    } catch (e) {
      if (!mounted) return;
      await FormDraftService.instance.clearDraft('erp_purchase_request', entityId: widget.id);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final filteredStores = _propertyId == null
        ? _stores
        : _stores.where((s) => s.propertyId == null || s.propertyId == _propertyId).toList();

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _autoSaveDraft(immediate: true);
      },
      child: Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(widget.isEdit ? 'Purchase Request' : 'New Purchase Request'),
        leading: const AppBackButton(fallbackLocation: '/erp/store/purchase-requests'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : NbFormBody(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FormDraftBanner(
                        formId: 'erp_purchase_request',
                        entityId: widget.id,
                        draftInfo: _draftInfo,
                        onDiscard: _draftInfo != null ? _discardDraft : null,
                      ),
                      if (_status != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: NbFormMetrics.sectionGap),
                          child: Text('Status: $_status', style: const TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      NbFormSection(
                        title: 'Request details',
                        child: NbFormGrid(
                          children: [
                            NbFormDropdownWidth(
                              child: NbDropdownButtonFormField<String>(
                                key: ValueKey('project_$_projectId'),
                                isExpanded: true,
                                initialValue: _projectId,
                                decoration: const InputDecoration(
                                  labelText: 'Project *',
                                  border: OutlineInputBorder(),
                                ),
                                items: [
                                  const DropdownMenuItem(value: null, child: Text('Select project')),
                                  ..._projects.map(
                                    (p) => DropdownMenuItem(
                                      value: p.id,
                                      child: Text(
                                        [
                                          p.name,
                                          if ((p.purchaseCode ?? '').isNotEmpty) '(${p.purchaseCode})',
                                        ].join(' '),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ],
                                onChanged: (v) {
                                  setState(() => _projectId = v);
                                  _autoSaveDraft();
                                  _refreshPrPreview();
                                },
                              ),
                            ),
                            InkWell(
                              onTap: () => _pickDate(requiredBy: false),
                              child: InputDecorator(
                                decoration: const InputDecoration(
                                  labelText: 'PR Date *',
                                  border: OutlineInputBorder(),
                                  helperText: 'Defaults to today — tap to change',
                                ),
                                child: Text(DateFormat('dd/MM/yyyy').format(_prDate)),
                              ),
                            ),
                            InputDecorator(
                              decoration: InputDecoration(
                                labelText: 'PR No.',
                                border: const OutlineInputBorder(),
                                helperText: widget.isEdit
                                    ? null
                                    : (_previewPrError ??
                                        (_projectId == null
                                            ? 'Select project to auto-fill PR number'
                                            : 'Auto-filled from project purchase code · reserved on save')),
                                helperStyle: TextStyle(
                                  color: _previewPrError != null ? Colors.red.shade700 : null,
                                  fontSize: 12,
                                ),
                                suffixIcon: _previewLoading
                                    ? const Padding(
                                        padding: EdgeInsets.all(12),
                                        child: SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        ),
                                      )
                                    : null,
                              ),
                              child: Text(
                                widget.isEdit
                                    ? (_prNoCtrl.text.trim().isNotEmpty
                                        ? _prNoCtrl.text.trim()
                                        : '—')
                                    : (_previewPrNumber?.isNotEmpty == true
                                        ? _previewPrNumber!
                                        : (_projectId == null
                                            ? 'Select project first'
                                            : (_previewLoading ? 'Loading…' : 'Set purchase code on project'))),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.2,
                                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.9),
                                ),
                              ),
                            ),
                            lookupNullableDropdown(
                              category: kPrType,
                              label: 'PR Type',
                              value: _prTypeCode,
                              onChanged: (v) {
                                setState(() => _prTypeCode = v);
                                _autoSaveDraft();
                              },
                            ),
                            ActivityDropdownWithCreate(
                              value: _activityId,
                              activities: _activities,
                              includeNullOption: true,
                              nullLabel: 'Select activity',
                              decoration: const InputDecoration(
                                labelText: 'Activity',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (v) {
                                setState(() => _activityId = v);
                                _autoSaveDraft();
                              },
                              onActivityCreated: (created) {
                                setState(() {
                                  _activities = [..._activities, created];
                                  _activityId = created.id;
                                });
                                _autoSaveDraft();
                              },
                            ),
                            VendorDropdownWithCreate(
                              value: _vendorId,
                              vendors: _vendors,
                              includeNullOption: true,
                              nullLabel: 'Select vendor',
                              decoration: const InputDecoration(
                                labelText: 'Name of Vendor',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (v) {
                                setState(() => _vendorId = v);
                                _autoSaveDraft();
                              },
                              onVendorCreated: (created) {
                                setState(() {
                                  _vendors = [..._vendors, created];
                                  _vendorId = created.id;
                                });
                                _autoSaveDraft();
                              },
                            ),
                            InputDecorator(
                              decoration: const InputDecoration(labelText: 'Requested By', border: OutlineInputBorder()),
                              child: Text(_requestedByLabel),
                            ),
                            InkWell(
                              onTap: () => _pickDate(requiredBy: true),
                              child: InputDecorator(
                                decoration: const InputDecoration(labelText: 'Require by date', border: OutlineInputBorder()),
                                child: Text(
                                  _requiredBy == null ? 'Select date' : DateFormat('dd/MM/yyyy').format(_requiredBy!),
                                ),
                              ),
                            ),
                            lookupNullableDropdown(
                              category: kPrPriority,
                              label: 'Priority',
                              value: _priorityCode,
                              onChanged: (v) {
                                setState(() => _priorityCode = v);
                                _autoSaveDraft();
                              },
                            ),
                            NbFormDropdownWidth(
                              child: NbDropdownButtonFormField<String>(
                                key: ValueKey('prop_$_propertyId'),
                                isExpanded: true,
                                initialValue: _propertyId,
                                decoration: const InputDecoration(labelText: 'Property', border: OutlineInputBorder()),
                                items: [
                                  const DropdownMenuItem(value: null, child: Text('Select property (optional)')),
                                  ..._properties.map((p) => DropdownMenuItem(value: p.id, child: Text(p.name))),
                                ],
                                onChanged: _onPropertyChanged,
                              ),
                            ),
                            StoreDropdownWithCreate(
                              value: _storeId,
                              stores: filteredStores,
                              includeNullOption: true,
                              nullLabel: 'Select store',
                              decoration: const InputDecoration(
                                labelText: 'Store',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (v) {
                                setState(() => _storeId = v);
                                _autoSaveDraft();
                              },
                              onStoreCreated: (created) {
                                setState(() {
                                  _stores = [..._stores, created];
                                  _storeId = created.id;
                                });
                                _autoSaveDraft();
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: NbFormMetrics.sectionGap),
                      NbFormSection(
                        title: 'Material Details',
                        trailing: FilledButton.tonalIcon(
                          onPressed: () {
                            setState(() {
                              final newLine = _PrLineDraft();
                              newLine.qtyCtrl.addListener(_autoSaveDraft);
                              newLine.remarkCtrl.addListener(_autoSaveDraft);
                              _lines.add(newLine);
                            });
                            _autoSaveDraft();
                          },
                          icon: const Icon(Icons.add),
                          label: const Text('Add'),
                        ),
                        child: NbFormFieldStack(
                          children: [
                            for (var i = 0; i < _lines.length; i++)
                              Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        children: [
                                          Text('SR# ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                          const Spacer(),
                                          if (_lines.length > 1)
                                            IconButton(
                                              onPressed: () {
                                                setState(() {
                                                  _lines[i].dispose();
                                                  _lines.removeAt(i);
                                                });
                                                _autoSaveDraft();
                                              },
                                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                                            ),
                                        ],
                                      ),
                                      MaterialDropdownWithCreate(
                                        value: _lines[i].materialId,
                                        materials: _inventory,
                                        includeNullOption: true,
                                        nullLabel: 'Select from inventory',
                                        decoration: const InputDecoration(
                                          labelText: 'Item Code / Material',
                                          border: OutlineInputBorder(),
                                        ),
                                        itemLabel: (m) => [
                                          if (m.itemCode != null && m.itemCode!.isNotEmpty) m.itemCode!,
                                          m.name,
                                        ].join(' — '),
                                        onChanged: (id) {
                                          ErpMaterial? m;
                                          for (final item in _inventory) {
                                            if (item.id == id) {
                                              m = item;
                                              break;
                                            }
                                          }
                                          _applyMaterial(_lines[i], m);
                                        },
                                        onMaterialCreated: (created) {
                                          setState(() {
                                            _inventory = [..._inventory, created];
                                          });
                                          _applyMaterial(_lines[i], created);
                                        },
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        children: [
                                          _chip('Category', _lines[i].categoryCode),
                                          _chip('Brand', _lines[i].brand ?? _lines[i].brandCode),
                                          _chip('Name', _lines[i].itemName),
                                          _chip('UoM', _lines[i].unitCode),
                                          _chip('Size', _lines[i].size ?? _lines[i].sizeCode),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      NbFormGrid(
                                        children: [
                                          TextField(
                                            controller: _lines[i].qtyCtrl,
                                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                            decoration: const InputDecoration(
                                              labelText: 'Quantity *',
                                              border: OutlineInputBorder(),
                                            ),
                                          ),
                                          TextField(
                                            controller: _lines[i].remarkCtrl,
                                            decoration: const InputDecoration(
                                              labelText: 'Remark (optional)',
                                              hintText: 'Shown to approver and on agency quotation link',
                                              border: OutlineInputBorder(),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final stacked = constraints.maxWidth < 420;
                          final saveBtn = OutlinedButton(
                            onPressed: _saving ? null : () => _save(submit: false),
                            child: const Text('Save Draft'),
                          );
                          final submitBtn = FilledButton(
                            onPressed: _saving ? null : () => _save(submit: true),
                            child: _saving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Text('Submit'),
                          );
                          if (stacked) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                saveBtn,
                                const SizedBox(height: 10),
                                submitBtn,
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: saveBtn),
                              const SizedBox(width: 12),
                              Expanded(child: submitBtn),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
    ),
  );
}

  Widget _chip(String label, String? value) {
    return Chip(
      label: Text('$label: ${value?.isNotEmpty == true ? value : '—'}', style: const TextStyle(fontSize: 11)),
      visualDensity: VisualDensity.compact,
    );
  }
}
