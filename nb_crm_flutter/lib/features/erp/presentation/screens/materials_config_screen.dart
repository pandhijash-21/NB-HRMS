import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/realtime/app_event_bus.dart';
import '../../../../core/router/app_back_button.dart';
import '../../../lookups/data/lookup_repository.dart';
import '../../../lookups/domain/lookup_models.dart';
import '../../../lookups/presentation/lookup_dropdown.dart';
import '../../../lookups/presentation/quick_create_lookup_dialog.dart';
import '../../data/boq_repository.dart';
import '../../data/work_order_repository.dart';
import '../../domain/contractor_lookup_keys.dart';
import '../../domain/resource_models.dart';
import '../../domain/work_order_lookup_keys.dart';
import '../../domain/work_order_models.dart';
import '../widgets/material_stock_logs_sheet.dart';
import '../widgets/quick_create_masters.dart';

enum KpiFilterType {
  none,
  allSkus,
  totalStockIn,
  totalConsumed,
  availableStock,
  todayUsed,
  lowStock,
}

class MaterialsConfigScreen extends StatefulWidget {
  const MaterialsConfigScreen({super.key});

  @override
  State<MaterialsConfigScreen> createState() => _MaterialsConfigScreenState();
}

class _MaterialsConfigScreenState extends State<MaterialsConfigScreen> {
  final _searchCtrl = TextEditingController();
  final _brandCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _sizeCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '0');

  String? _categoryCode;
  String? _unitCode;
  String? _activityId;
  String? _subtaskId;

  String? _selectedCategoryCode; // null = Category Hub overview; non-null = inside a category
  String _searchQuery = '';
  KpiFilterType _activeKpiFilter = KpiFilterType.none;
  bool _showAddForm = false;

  void _setKpiFilter(KpiFilterType filter) {
    setState(() {
      if (_activeKpiFilter == filter) {
        _activeKpiFilter = KpiFilterType.none;
      } else {
        _activeKpiFilter = filter;
        _selectedCategoryCode = null;
        _searchQuery = '';
        _searchCtrl.clear();
      }
    });
  }

  List<ErpMaterial> _materials = [];
  List<ErpActivity> _activities = [];
  List<LookupOption> _categories = [];
  bool _loading = true;
  String? _error;
  StreamSubscription<ErpRealtimeEvent>? _busSub;

  static const String _kUncategorizedCode = '__UNCATEGORIZED__';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadData();
    });

    _busSub = AppEventBus.instance.on<ErpRealtimeEvent>().listen((e) {
      if (e.module == 'lookups' || e.module == 'erp' || e.module == 'store') {
        if (mounted) _loadData(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _busSub?.cancel();
    _searchCtrl.dispose();
    _brandCtrl.dispose();
    _nameCtrl.dispose();
    _sizeCtrl.dispose();
    _qtyCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final boqRepo = context.read<BoqRepository>();
      final workRepo = context.read<WorkOrderRepository>();
      final lookupRepo = context.read<LookupRepository>();

      final results = await Future.wait([
        boqRepo.listMaterials(),
        workRepo.listActivities(),
        lookupRepo.listByCategory(kInventoryCategory),
      ]);

      if (mounted) {
        setState(() {
          _materials = results[0] as List<ErpMaterial>;
          _activities = results[1] as List<ErpActivity>;
          _categories = results[2] as List<LookupOption>;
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

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Material name is required')),
      );
      return;
    }
    try {
      await context.read<BoqRepository>().createMaterial({
        'categoryCode': _categoryCode,
        'brand': _brandCtrl.text.trim(),
        'name': name,
        'unitCode': _unitCode,
        'size': _sizeCtrl.text.trim(),
        'activityId': _activityId,
        'subtaskId': _subtaskId,
        'qtyOnHand': double.tryParse(_qtyCtrl.text) ?? 0,
      });

      _brandCtrl.clear();
      _nameCtrl.clear();
      _sizeCtrl.clear();
      _qtyCtrl.text = '0';
      setState(() {
        if (_categoryCode != null && _categoryCode!.isNotEmpty) {
          _selectedCategoryCode = _categoryCode;
        }
        _unitCode = null;
        _activityId = null;
        _subtaskId = null;
        _showAddForm = false;
      });
      _loadData(silent: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Material "$name" saved successfully')),
        );
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _addStock(String id) async {
    final qtyCtrl = TextEditingController();
    final remarksCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add stock (purchase)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: qtyCtrl,
              decoration: const InputDecoration(labelText: 'Quantity', border: OutlineInputBorder()),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: remarksCtrl,
              decoration: const InputDecoration(labelText: 'Remarks (optional)', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add Stock')),
        ],
      ),
    );
    if (ok != true) return;
    if (!mounted) return;
    try {
      await context.read<BoqRepository>().addMaterialStock(id, {
        'quantity': double.tryParse(qtyCtrl.text) ?? 0,
        'logType': 'PURCHASE',
        'remarks': remarksCtrl.text.trim(),
      });
      _loadData(silent: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Stock added successfully')),
        );
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _showAddCategoryDialog() async {
    final created = await showQuickCreateLookupDialog(
      context,
      category: kInventoryCategory,
      title: 'Add Material Category',
    );
    if (created != null) {
      await _loadData(silent: true);
      if (mounted) {
        setState(() {
          _selectedCategoryCode = created.code;
          _categoryCode = created.code;
        });
      }
    }
  }

  // ── Metrics & Low Stock Calculations ──────────────────────────────────────

  bool _isLowStock(ErpMaterial m) {
    if (m.qtyAvailable <= 0) return true;
    if (m.qtyTotal > 0 && (m.qtyAvailable / m.qtyTotal <= 0.20)) return true;
    return m.qtyAvailable <= 5;
  }

  bool _isOutOfStock(ErpMaterial m) => m.qtyAvailable <= 0;

  String _getCategoryLabel(String? code) {
    if (code == null || code.isEmpty || code == _kUncategorizedCode) {
      return 'Uncategorized';
    }
    final match = _categories.where((c) => c.code == code).firstOrNull;
    if (match != null) return match.label;
    return code.replaceAll('_', ' ').trim();
  }

  IconData _getCategoryIcon(String codeOrLabel) {
    final l = codeOrLabel.toLowerCase();
    if (l.contains('cement') || l.contains('concrete')) return Icons.foundation_outlined;
    if (l.contains('steel') || l.contains('metal') || l.contains('iron') || l.contains('tmt')) {
      return Icons.construction_outlined;
    }
    if (l.contains('electr') || l.contains('wire') || l.contains('light')) return Icons.electrical_services_outlined;
    if (l.contains('plumb') || l.contains('pipe') || l.contains('sanitary')) return Icons.plumbing_outlined;
    if (l.contains('paint') || l.contains('coat')) return Icons.format_paint_outlined;
    if (l.contains('wood') || l.contains('timber') || l.contains('carpenter')) return Icons.carpenter_outlined;
    if (l.contains('tile') || l.contains('marble') || l.contains('granite')) return Icons.grid_view_outlined;
    if (l.contains('brick') || l.contains('block') || l.contains('mason')) return Icons.crop_landscape_outlined;
    if (l.contains('glass')) return Icons.window_outlined;
    if (l.contains('hard') || l.contains('tool')) return Icons.hardware_outlined;
    return Icons.inventory_2_outlined;
  }

  InputDecoration _dec(String label, {bool required = false, String? hint, bool readOnly = false}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      labelText: required ? '$label *' : label,
      hintText: hint,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0),
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFFC5A059) : const Color(0xFF2563EB),
          width: 1.5,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFDC2626)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFDC2626), width: 1.5),
      ),
      filled: true,
      fillColor: isDark
          ? (readOnly ? const Color(0xFF161412) : const Color(0xFF252220))
          : (readOnly ? const Color(0xFFF1F5F9) : Colors.white),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    );
  }

  // ── Build Method ──────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Materials & Inventory'),
        leading: const AppBackButton(fallbackLocation: '/erp/home'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => _loadData(),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: [
                    _buildGlobalSearchBar(isDark),
                    const SizedBox(height: 14),
                    _buildUsageInventoryDashboard(isDark),
                    const SizedBox(height: 16),
                    if (_searchQuery.isNotEmpty)
                      _buildSearchResults(isDark)
                    else if (_activeKpiFilter != KpiFilterType.none)
                      _buildKpiFilteredView(isDark)
                    else if (_selectedCategoryCode == null)
                      _buildCategoryHub(isDark)
                    else
                      _buildCategoryDetail(isDark, _selectedCategoryCode!),
                  ],
                ),
    );
  }

  // ── Global Search Bar ─────────────────────────────────────────────────────

  Widget _buildGlobalSearchBar(bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: TextField(
        controller: _searchCtrl,
        onChanged: (v) {
          setState(() {
            _searchQuery = v.trim();
          });
        },
        decoration: InputDecoration(
          hintText: 'Search across all categories, materials, brands, item codes...',
          hintStyle: TextStyle(fontSize: 13, color: isDark ? const Color(0xFFA8A8A8) : const Color(0xFF94A3B8)),
          prefixIcon: Icon(Icons.search, size: 20, color: isDark ? const Color(0xFFC5A059) : const Color(0xFF2563EB)),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _searchQuery = '');
                  },
                )
              : null,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        ),
      ),
    );
  }

  // ── Usage & Inventory Dashboard ───────────────────────────────────────────

  Widget _buildUsageInventoryDashboard(bool isDark) {
    final totalSkus = _materials.length;
    final totalQty = _materials.fold<double>(0, (sum, m) => sum + m.qtyTotal);
    final usedQty = _materials.fold<double>(0, (sum, m) => sum + m.qtyUsed);
    final availQty = _materials.fold<double>(0, (sum, m) => sum + m.qtyAvailable);
    final todayQty = _materials.fold<double>(0, (sum, m) => sum + m.qtyUsedToday);

    final lowStockItems = _materials.where(_isLowStock).toList();
    final outOfStockItems = _materials.where(_isOutOfStock).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.analytics_outlined, size: 20, color: Color(0xFFC5A059)),
            const SizedBox(width: 8),
            Text(
              'Inventory & Usage Dashboard',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 15,
                color: isDark ? const Color(0xFFE8E4DC) : const Color(0xFF1E293B),
              ),
            ),
            const Spacer(),
            if (_activeKpiFilter != KpiFilterType.none)
              TextButton.icon(
                icon: const Icon(Icons.filter_alt_off, size: 16),
                label: const Text('Show All Categories'),
                onPressed: () => setState(() => _activeKpiFilter = KpiFilterType.none),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFC5A059),
                  textStyle: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth;
            final isNarrow = w < 720;
            return GridView.count(
              crossAxisCount: isNarrow ? 2 : (w < 1100 ? 3 : 6),
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: isNarrow ? 1.45 : 1.55,
              children: [
                _kpiCard(
                  title: 'Material SKUs',
                  value: '$totalSkus',
                  subtitle: '${_categories.length} Categories',
                  icon: Icons.inventory_2_outlined,
                  iconColor: const Color(0xFF3B82F6),
                  isDark: isDark,
                  isActive: _activeKpiFilter == KpiFilterType.allSkus,
                  onTap: () => _setKpiFilter(KpiFilterType.allSkus),
                ),
                _kpiCard(
                  title: 'Total Stock In',
                  value: _formatNumber(totalQty),
                  subtitle: 'All-time inward',
                  icon: Icons.add_business_outlined,
                  iconColor: const Color(0xFF10B981),
                  isDark: isDark,
                  isActive: _activeKpiFilter == KpiFilterType.totalStockIn,
                  onTap: () => _setKpiFilter(KpiFilterType.totalStockIn),
                ),
                _kpiCard(
                  title: 'Total Consumed',
                  value: _formatNumber(usedQty),
                  subtitle: 'Site usage',
                  icon: Icons.construction_outlined,
                  iconColor: const Color(0xFF8B5CF6),
                  isDark: isDark,
                  isActive: _activeKpiFilter == KpiFilterType.totalConsumed,
                  onTap: () => _setKpiFilter(KpiFilterType.totalConsumed),
                ),
                _kpiCard(
                  title: 'Available Stock',
                  value: _formatNumber(availQty),
                  subtitle: 'On-hand balance',
                  icon: Icons.check_circle_outline,
                  iconColor: const Color(0xFF059669),
                  isDark: isDark,
                  isActive: _activeKpiFilter == KpiFilterType.availableStock,
                  onTap: () => _setKpiFilter(KpiFilterType.availableStock),
                ),
                _kpiCard(
                  title: "Today's Used",
                  value: _formatNumber(todayQty),
                  subtitle: 'DPR consumption',
                  icon: Icons.today_outlined,
                  iconColor: const Color(0xFFF59E0B),
                  isDark: isDark,
                  isActive: _activeKpiFilter == KpiFilterType.todayUsed,
                  onTap: () => _setKpiFilter(KpiFilterType.todayUsed),
                ),
                _kpiAlertCard(
                  lowCount: lowStockItems.length,
                  outCount: outOfStockItems.length,
                  isActive: _activeKpiFilter == KpiFilterType.lowStock,
                  isDark: isDark,
                  onTap: () => _setKpiFilter(KpiFilterType.lowStock),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _kpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required bool isDark,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isActive
              ? iconColor.withValues(alpha: isDark ? 0.28 : 0.12)
              : (isDark ? const Color(0xFF1E1B18) : Colors.white),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isActive ? iconColor : (isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0)),
            width: isActive ? 1.5 : 1.0,
          ),
          boxShadow: isActive
              ? [
                  BoxShadow(
                    color: iconColor.withValues(alpha: isDark ? 0.35 : 0.18),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: isDark ? 0.25 : 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 16, color: iconColor),
                ),
                const Spacer(),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                    color: isActive ? iconColor : (isDark ? const Color(0xFFA8A8A8) : const Color(0xFF64748B)),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: isActive ? (isDark ? const Color(0xFFFFFFFF) : iconColor) : (isDark ? const Color(0xFFE8E4DC) : const Color(0xFF0F172A)),
                    letterSpacing: -0.5,
                  ),
                ),
                if (isActive) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: iconColor.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'ACTIVE',
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: iconColor, letterSpacing: 0.5),
                    ),
                  ),
                ],
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    isActive ? 'Filtering · Tap to reset' : subtitle,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
                      color: isActive ? iconColor : (isDark ? const Color(0xFF707070) : const Color(0xFF94A3B8)),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(
                  isActive ? Icons.filter_alt : Icons.touch_app_outlined,
                  size: 11,
                  color: isActive ? iconColor : (isDark ? const Color(0xFF505050) : const Color(0xFFCBD5E1)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _kpiAlertCard({
    required int lowCount,
    required int outCount,
    required bool isActive,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final hasAlert = lowCount > 0 || outCount > 0;
    final alertColor = outCount > 0 ? const Color(0xFFDC2626) : const Color(0xFFD97706);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isActive
              ? alertColor.withValues(alpha: isDark ? 0.35 : 0.15)
              : (isDark ? const Color(0xFF1E1B18) : Colors.white),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isActive ? alertColor : (hasAlert ? alertColor.withValues(alpha: 0.6) : (isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0))),
            width: isActive ? 1.5 : 1.0,
          ),
          boxShadow: isActive
              ? [
                  BoxShadow(
                    color: alertColor.withValues(alpha: isDark ? 0.35 : 0.18),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: (hasAlert ? alertColor : const Color(0xFF059669)).withValues(alpha: isDark ? 0.2 : 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    hasAlert ? Icons.warning_amber_rounded : Icons.shield_outlined,
                    size: 16,
                    color: hasAlert ? alertColor : const Color(0xFF059669),
                  ),
                ),
                const Spacer(),
                Text(
                  'Stock Alerts',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: hasAlert ? alertColor : (isDark ? const Color(0xFFA8A8A8) : const Color(0xFF64748B)),
                  ),
                ),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  hasAlert ? '$lowCount Items' : 'All Healthy',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: hasAlert ? alertColor : (isDark ? const Color(0xFFE8E4DC) : const Color(0xFF0F172A)),
                  ),
                ),
                if (isActive) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: alertColor.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'ACTIVE',
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: alertColor, letterSpacing: 0.5),
                    ),
                  ),
                ],
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    hasAlert ? '${isActive ? "Filtering" : "Tap to filter"} · $outCount empty' : 'No low stock',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.normal,
                      color: hasAlert ? alertColor : const Color(0xFF059669),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(
                  isActive ? Icons.filter_alt : Icons.touch_app_outlined,
                  size: 11,
                  color: isActive ? alertColor : (isDark ? const Color(0xFF505050) : const Color(0xFFCBD5E1)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── Category Hub (Overview) ───────────────────────────────────────────────

  Widget _buildCategoryHub(bool isDark) {
    // Collect all unique categories from options plus any unlisted codes from materials
    final categoriesMap = <String, String>{};
    for (final opt in _categories) {
      categoriesMap[opt.code] = opt.label;
    }
    // Check if any materials have custom/legacy category codes
    for (final m in _materials) {
      final code = m.categoryCode;
      if (code != null && code.isNotEmpty && !categoriesMap.containsKey(code)) {
        categoriesMap[code] = code.replaceAll('_', ' ');
      }
    }

    final hasUncategorized = _materials.any((m) => m.categoryCode == null || m.categoryCode!.isEmpty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Material Categories',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: isDark ? const Color(0xFFE8E4DC) : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Select a category to view inventory, add stock, and manage materials',
                  style: TextStyle(fontSize: 12, color: isDark ? const Color(0xFFA8A8A8) : const Color(0xFF64748B)),
                ),
              ],
            ),
            FilledButton.icon(
              onPressed: _showAddCategoryDialog,
              icon: const Icon(Icons.add_circle_outline, size: 16),
              label: const Text('New Category'),
              style: FilledButton.styleFrom(
                backgroundColor: isDark ? const Color(0xFFC5A059) : const Color(0xFF2563EB),
                foregroundColor: isDark ? const Color(0xFF161616) : Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth;
            final cols = w < 600 ? 1 : (w < 950 ? 2 : (w < 1300 ? 3 : 4));

            final categoryCards = <Widget>[
              for (final entry in categoriesMap.entries)
                _buildCategoryCard(
                  code: entry.key,
                  label: entry.value,
                  isDark: isDark,
                ),
              if (hasUncategorized)
                _buildCategoryCard(
                  code: _kUncategorizedCode,
                  label: 'Uncategorized Materials',
                  isDark: isDark,
                  isUncategorized: true,
                ),
            ];

            return GridView.count(
              crossAxisCount: cols,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1.85,
              children: categoryCards,
            );
          },
        ),
      ],
    );
  }

  Widget _buildCategoryCard({
    required String code,
    required String label,
    required bool isDark,
    bool isUncategorized = false,
  }) {
    final catMaterials = isUncategorized
        ? _materials.where((m) => m.categoryCode == null || m.categoryCode!.isEmpty).toList()
        : _materials.where((m) => m.categoryCode == code).toList();

    final count = catMaterials.length;
    final totalStock = catMaterials.fold<double>(0, (sum, m) => sum + m.qtyTotal);
    final availStock = catMaterials.fold<double>(0, (sum, m) => sum + m.qtyAvailable);
    final lowStockCount = catMaterials.where(_isLowStock).length;
    final icon = isUncategorized ? Icons.folder_special_outlined : _getCategoryIcon(label);

    return InkWell(
      onTap: () {
        setState(() {
          _selectedCategoryCode = code;
          _categoryCode = isUncategorized ? null : code;
          _showAddForm = false;
        });
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1B18) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: lowStockCount > 0
                ? const Color(0xFFD97706).withValues(alpha: 0.5)
                : (isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0)),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFFC5A059).withValues(alpha: 0.15)
                        : const Color(0xFF2563EB).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    icon,
                    size: 22,
                    color: isDark ? const Color(0xFFC5A059) : const Color(0xFF2563EB),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: isDark ? const Color(0xFFE8E4DC) : const Color(0xFF0F172A),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$count Materials',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? const Color(0xFFA8A8A8) : const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                if (lowStockCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.25 : 0.12),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.warning_amber_rounded, size: 12, color: Color(0xFFD97706)),
                        const SizedBox(width: 3),
                        Text(
                          '$lowStockCount Low',
                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFFD97706)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            Row(
              children: [
                Text(
                  'Available: ${_formatNumber(availStock)}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isDark ? const Color(0xFF9AA399) : const Color(0xFF475569),
                  ),
                ),
                const SizedBox(width: 6),
                Text('·', style: TextStyle(color: isDark ? const Color(0xFF707070) : const Color(0xFF94A3B8))),
                const SizedBox(width: 6),
                Text(
                  'Total: ${_formatNumber(totalStock)}',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? const Color(0xFF707070) : const Color(0xFF94A3B8),
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 16,
                  color: isDark ? const Color(0xFFC5A059) : const Color(0xFF2563EB),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── Category Detail View ──────────────────────────────────────────────────

  Widget _buildCategoryDetail(bool isDark, String categoryCode) {
    final isUncategorized = categoryCode == _kUncategorizedCode;
    final categoryLabel = _getCategoryLabel(categoryCode);
    final categoryMaterials = isUncategorized
        ? _materials.where((m) => m.categoryCode == null || m.categoryCode!.isEmpty).toList()
        : _materials.where((m) => m.categoryCode == categoryCode).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Breadcrumb & Action Row
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: () => setState(() => _selectedCategoryCode = null),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.arrow_back, size: 18, color: isDark ? const Color(0xFFC5A059) : const Color(0xFF2563EB)),
                        const SizedBox(width: 4),
                        Text(
                          'Categories',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: isDark ? const Color(0xFFC5A059) : const Color(0xFF2563EB),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Text('/', style: TextStyle(color: isDark ? const Color(0xFF707070) : const Color(0xFF94A3B8))),
                const SizedBox(width: 6),
                Text(
                  '$categoryLabel (${categoryMaterials.length})',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: isDark ? const Color(0xFFE8E4DC) : const Color(0xFF0F172A),
                  ),
                ),
              ],
            ),
            FilledButton.icon(
              onPressed: () {
                setState(() {
                  _showAddForm = !_showAddForm;
                  if (_showAddForm) {
                    _categoryCode = isUncategorized ? null : categoryCode;
                  }
                });
              },
              icon: Icon(_showAddForm ? Icons.expand_less : Icons.add, size: 16),
              label: Text(_showAddForm ? 'Close Form' : 'Add Material'),
              style: FilledButton.styleFrom(
                backgroundColor: isDark ? const Color(0xFFC5A059) : const Color(0xFF2563EB),
                foregroundColor: isDark ? const Color(0xFF161616) : Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Scoped Add Material Form
        if (_showAddForm) ...[
          _buildAddMaterialForm(isDark),
          const SizedBox(height: 16),
        ],

        // Scoped Materials Table
        _buildMaterialsTableCard(
          title: 'Materials in $categoryLabel',
          subtitle: 'Available inventory, usage logs, and purchase entry for this category',
          materials: categoryMaterials,
          isDark: isDark,
          emptyMessage: 'No materials under "$categoryLabel" yet. Tap "Add Material" above to add the first item.',
        ),
      ],
    );
  }

  // ── Scoped Add Material Form Card ─────────────────────────────────────────

  Widget _buildAddMaterialForm(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFFC5A059).withValues(alpha: 0.5) : const Color(0xFF2563EB).withValues(alpha: 0.3),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.add_box_outlined, size: 20, color: isDark ? const Color(0xFFC5A059) : const Color(0xFF2563EB)),
              const SizedBox(width: 8),
              Text(
                'Add Material',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: isDark ? const Color(0xFFE8E4DC) : const Color(0xFF0F172A),
                ),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => setState(() => _showAddForm = false),
                tooltip: 'Close',
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Row 1: Category with (+) button and Brand
          LayoutBuilder(
            builder: (context, c) {
              final isWide = c.maxWidth >= 720;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: isWide ? (c.maxWidth - 12) / 2 : c.maxWidth,
                    child: lookupDropdown(
                      context: context,
                      category: kInventoryCategory,
                      label: 'Category',
                      value: _categoryCode,
                      required: true,
                      onChanged: (v) => setState(() => _categoryCode = v),
                    ),
                  ),
                  SizedBox(
                    width: isWide ? (c.maxWidth - 12) / 2 : c.maxWidth,
                    child: TextField(
                      controller: _brandCtrl,
                      decoration: _dec('Brand (e.g. UltraTech, Tata Steel, Finolex)'),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),

          // Row 2: Name and Unit (UOM)
          LayoutBuilder(
            builder: (context, c) {
              final isWide = c.maxWidth >= 720;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: isWide ? (c.maxWidth - 12) / 2 : c.maxWidth,
                    child: TextField(
                      controller: _nameCtrl,
                      decoration: _dec('Material Name', required: true, hint: 'e.g. OPC 53 Grade Cement'),
                    ),
                  ),
                  SizedBox(
                    width: isWide ? (c.maxWidth - 12) / 2 : c.maxWidth,
                    child: lookupDropdown(
                      context: context,
                      category: kWoMeasurementUnit,
                      value: _unitCode,
                      label: 'Unit of Measure (UOM)',
                      onChanged: (v) => setState(() => _unitCode = v),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),

          // Row 3: Size, Initial Qty, Activity (optional)
          LayoutBuilder(
            builder: (context, c) {
              final isWide = c.maxWidth >= 900;
              final colW = isWide ? (c.maxWidth - 24) / 3 : c.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: colW,
                    child: TextField(
                      controller: _sizeCtrl,
                      decoration: _dec('Size / Dimensions (e.g. 50kg, 12mm)'),
                    ),
                  ),
                  SizedBox(
                    width: colW,
                    child: TextField(
                      controller: _qtyCtrl,
                      decoration: _dec('Initial Qty on hand'),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                    ),
                  ),
                  SizedBox(
                    width: colW,
                    child: ActivityDropdownWithCreate(
                      value: _activityId,
                      activities: _activities,
                      includeNullOption: true,
                      nullLabel: 'Activity (optional)',
                      decoration: _dec('Activity (optional)'),
                      onChanged: (v) => setState(() {
                        _activityId = v;
                        _subtaskId = null;
                      }),
                      onActivityCreated: (created) => setState(() {
                        _activities = [..._activities, created];
                        _activityId = created.id;
                        _subtaskId = null;
                      }),
                    ),
                  ),
                ],
              );
            },
          ),

          if (_activityId != null) ...[
            const SizedBox(height: 12),
            () {
              final act = _activities.where((a) => a.id == _activityId).firstOrNull;
              if (act == null || act.subtasks.isEmpty) return const SizedBox.shrink();
              return NbDropdownButtonFormField<String>(
                initialValue: _subtaskId,
                dropdownColor: isDark ? const Color(0xFF262626) : Colors.white,
                decoration: _dec('Sub-activity (optional)'),
                items: act.subtasks.map((s) => DropdownMenuItem(value: s.id, child: Text(s.name))).toList(),
                onChanged: (v) => setState(() => _subtaskId = v),
              );
            }(),
          ],

          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => setState(() => _showAddForm = false),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.check, size: 16),
                label: const Text('Save Material'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF1e3a5f),
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Materials Table View Card ─────────────────────────────────────────────

  Widget _buildMaterialsTableCard({
    required String title,
    required String subtitle,
    required List<ErpMaterial> materials,
    required bool isDark,
    required String emptyMessage,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: isDark ? const Color(0xFFE8E4DC) : const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 12, color: isDark ? const Color(0xFFA8A8A8) : const Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF252220) : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${materials.length} Items',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isDark ? const Color(0xFFC5A059) : const Color(0xFF2563EB),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (materials.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.inventory_2_outlined, size: 36, color: isDark ? const Color(0xFF707070) : const Color(0xFF94A3B8)),
                    const SizedBox(height: 10),
                    Text(
                      emptyMessage,
                      style: TextStyle(fontSize: 13, color: isDark ? const Color(0xFFA8A8A8) : const Color(0xFF64748B)),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                showCheckboxColumn: false,
                headingRowColor: WidgetStateProperty.all(
                  isDark ? const Color(0xFF161412) : const Color(0xFFF8FAFC),
                ),
                columns: const [
                  DataColumn(label: Text('Material')),
                  DataColumn(label: Text('Category')),
                  DataColumn(label: Text('UOM')),
                  DataColumn(label: Text('Total In'), numeric: true),
                  DataColumn(label: Text('Used'), numeric: true),
                  DataColumn(label: Text('Available'), numeric: true),
                  DataColumn(label: Text('Today'), numeric: true),
                  DataColumn(label: Text('Status')),
                  DataColumn(label: Text('Actions')),
                ],
                rows: [
                  for (final m in materials)
                    DataRow(
                      onSelectChanged: (_) => showMaterialStockLogsSheet(context, m),
                      cells: [
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    m.name,
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (m.brand != null && m.brand!.isNotEmpty)
                                    Text(
                                      m.brand!,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: isDark ? const Color(0xFFA8A8A8) : const Color(0xFF64748B),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                          onTap: () => showMaterialStockLogsSheet(context, m),
                        ),
                        DataCell(
                          Text(
                            _getCategoryLabel(m.categoryCode),
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark ? const Color(0xFFC5A059) : const Color(0xFF2563EB),
                            ),
                          ),
                          onTap: () => showMaterialStockLogsSheet(context, m),
                        ),
                        DataCell(
                          Text(m.unitCode ?? '—'),
                          onTap: () => showMaterialStockLogsSheet(context, m),
                        ),
                        DataCell(
                          Text(_formatNumber(m.qtyTotal)),
                          onTap: () => showMaterialStockLogsSheet(context, m),
                        ),
                        DataCell(
                          Text(_formatNumber(m.qtyUsed)),
                          onTap: () => showMaterialStockLogsSheet(context, m),
                        ),
                        DataCell(
                          Text(
                            _formatNumber(m.qtyAvailable),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: m.qtyAvailable <= 0
                                  ? const Color(0xFFDC2626)
                                  : (_isLowStock(m) ? const Color(0xFFD97706) : null),
                            ),
                          ),
                          onTap: () => showMaterialStockLogsSheet(context, m),
                        ),
                        DataCell(
                          Text(_formatNumber(m.qtyUsedToday)),
                          onTap: () => showMaterialStockLogsSheet(context, m),
                        ),
                        DataCell(
                          _buildStockStatusBadge(m, isDark),
                          onTap: () => showMaterialStockLogsSheet(context, m),
                        ),
                        DataCell(
                          IconButton(
                            icon: const Icon(Icons.add_shopping_cart_outlined, size: 18),
                            tooltip: 'Add purchase stock',
                            onPressed: () => _addStock(m.id),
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

  // ── Stock Status Badge Widget ─────────────────────────────────────────────

  Widget _buildStockStatusBadge(ErpMaterial m, bool isDark) {
    if (m.qtyAvailable <= 0) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFDC2626).withValues(alpha: isDark ? 0.22 : 0.1),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFDC2626).withValues(alpha: 0.4)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cancel_outlined, size: 11, color: Color(0xFFDC2626)),
            SizedBox(width: 4),
            Text(
              'Out of Stock',
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFFDC2626)),
            ),
          ],
        ),
      );
    }
    if (_isLowStock(m)) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFD97706).withValues(alpha: isDark ? 0.22 : 0.1),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.4)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.warning_amber_rounded, size: 11, color: Color(0xFFD97706)),
            SizedBox(width: 4),
            Text(
              'Low Stock',
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFFD97706)),
            ),
          ],
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFF16A34A).withValues(alpha: isDark ? 0.22 : 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF16A34A).withValues(alpha: 0.4)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle_outline, size: 11, color: Color(0xFF16A34A)),
          SizedBox(width: 4),
          Text(
            'In Stock',
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF16A34A)),
          ),
        ],
      ),
    );
  }

  // ── Global Search Results View ────────────────────────────────────────────

  Widget _buildSearchResults(bool isDark) {
    final query = _searchQuery.toLowerCase();
    final matches = _materials.where((m) {
      final name = m.name.toLowerCase();
      final brand = (m.brand ?? '').toLowerCase();
      final cat = _getCategoryLabel(m.categoryCode).toLowerCase();
      final code = (m.itemCode ?? '').toLowerCase();
      final size = (m.size ?? '').toLowerCase();
      return name.contains(query) || brand.contains(query) || cat.contains(query) || code.contains(query) || size.contains(query);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width > 600 ? 400 : 200),
                  child: Text(
                    'Search Results for "$_searchQuery"',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: isDark ? const Color(0xFFE8E4DC) : const Color(0xFF0F172A),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF252220) : const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${matches.length} found',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            TextButton(
              onPressed: () {
                _searchCtrl.clear();
                setState(() => _searchQuery = '');
              },
              child: const Text('Clear Search'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _buildMaterialsTableCard(
          title: 'Matching Materials',
          subtitle: 'Results matching "$_searchQuery" across all categories and brands',
          materials: matches,
          isDark: isDark,
          emptyMessage: 'No materials found matching "$_searchQuery". Try another keyword or create a new material.',
        ),
      ],
    );
  }

  // ── KPI Filtered Inventory View ───────────────────────────────────────────

  Widget _buildKpiFilteredView(bool isDark) {
    List<ErpMaterial> filtered;
    String title;
    String subtitle;
    String emptyMsg;
    Color accentColor;
    IconData headerIcon;

    switch (_activeKpiFilter) {
      case KpiFilterType.allSkus:
        filtered = List.of(_materials);
        title = 'All Material SKUs Catalogue';
        subtitle = 'Complete inventory catalog of ${_materials.length} SKUs across all categories';
        emptyMsg = 'No materials found in inventory catalogue.';
        accentColor = const Color(0xFF3B82F6);
        headerIcon = Icons.inventory_2_outlined;
        break;

      case KpiFilterType.totalStockIn:
        filtered = _materials.where((m) => m.qtyTotal > 0).toList()
          ..sort((a, b) => b.qtyTotal.compareTo(a.qtyTotal));
        title = 'Total Inward Stock Inventory';
        subtitle = 'Showing ${filtered.length} materials with recorded purchase/inward receipts';
        emptyMsg = 'No inward stock recorded yet. Tap "+ Add purchase stock" on any item to log inwards.';
        accentColor = const Color(0xFF10B981);
        headerIcon = Icons.add_business_outlined;
        break;

      case KpiFilterType.totalConsumed:
        filtered = _materials.where((m) => m.qtyUsed > 0).toList()
          ..sort((a, b) => b.qtyUsed.compareTo(a.qtyUsed));
        title = 'Site Consumed Inventory';
        subtitle = 'Showing ${filtered.length} materials consumed across DPRs and site tasks';
        emptyMsg = 'No materials consumed yet. Consumption is updated automatically from Daily Progress Reports.';
        accentColor = const Color(0xFF8B5CF6);
        headerIcon = Icons.construction_outlined;
        break;

      case KpiFilterType.availableStock:
        filtered = _materials.where((m) => m.qtyAvailable > 0).toList()
          ..sort((a, b) => b.qtyAvailable.compareTo(a.qtyAvailable));
        title = 'Available On-Hand Stock';
        subtitle = 'Showing ${filtered.length} materials ready for site allocation and issue';
        emptyMsg = 'No stock currently available on hand. Check Stock Alerts for depleted items.';
        accentColor = const Color(0xFF059669);
        headerIcon = Icons.check_circle_outline;
        break;

      case KpiFilterType.todayUsed:
        filtered = _materials.where((m) => m.qtyUsedToday > 0).toList()
          ..sort((a, b) => b.qtyUsedToday.compareTo(a.qtyUsedToday));
        title = "Today's Consumed Materials";
        subtitle = 'Showing ${filtered.length} materials consumed in DPR logs created today';
        emptyMsg = "No materials consumed today. When DPRs are submitted today, consumed items will appear here.";
        accentColor = const Color(0xFFF59E0B);
        headerIcon = Icons.today_outlined;
        break;

      case KpiFilterType.lowStock:
      default:
        filtered = _materials.where(_isLowStock).toList()
          ..sort((a, b) => a.qtyAvailable.compareTo(b.qtyAvailable));
        title = 'Low Stock & Depleted Alerts';
        subtitle = 'Showing ${filtered.length} materials requiring immediate purchase reorder or site replenishment';
        emptyMsg = 'Great news! No materials are running low or out of stock.';
        accentColor = const Color(0xFFDC2626);
        headerIcon = Icons.warning_amber_rounded;
        break;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: accentColor.withValues(alpha: isDark ? 0.2 : 0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: accentColor.withValues(alpha: 0.4)),
          ),
          child: LayoutBuilder(
            builder: (context, c) {
              final isNarrow = c.maxWidth < 480;
              if (isNarrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(headerIcon, color: accentColor, size: 22),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            title,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: accentColor),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(() => _activeKpiFilter = KpiFilterType.none),
                          child: const Text('Back'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12, color: isDark ? const Color(0xFFA8A8A8) : const Color(0xFF64748B)),
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Icon(headerIcon, color: accentColor, size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: accentColor),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(fontSize: 12, color: isDark ? const Color(0xFFA8A8A8) : const Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: const Text('Back to Categories'),
                    onPressed: () => setState(() => _activeKpiFilter = KpiFilterType.none),
                    style: TextButton.styleFrom(foregroundColor: accentColor),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        _buildMaterialsTableCard(
          title: title,
          subtitle: subtitle,
          materials: filtered,
          isDark: isDark,
          emptyMessage: emptyMsg,
        ),
      ],
    );
  }

  String _formatNumber(double val) {
    if (val == val.roundToDouble()) {
      return val.toInt().toString();
    }
    return val.toStringAsFixed(2);
  }
}
