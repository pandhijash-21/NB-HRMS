import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/router/app_back_button.dart';
import '../../../lookups/data/lookup_repository.dart';
import '../../../lookups/domain/lookup_models.dart';
import '../../data/boq_repository.dart';
import '../../data/project_repository.dart';
import '../../data/purchase_repository.dart';
import '../../data/work_order_repository.dart';
import '../../domain/contractor_lookup_keys.dart';
import '../../domain/project_models.dart';
import '../../domain/resource_models.dart';
import '../../domain/work_order_models.dart';
import '../widgets/quick_create_vendor_dialog.dart';
import '../widgets/store_contact_picker_dialog.dart';

/// Approving manager creates a PO directly with all vendor-portal commercial fields.
/// Saved POs are OPEN (auto-approved).
class DirectPurchaseOrderScreen extends StatefulWidget {
  const DirectPurchaseOrderScreen({super.key});

  @override
  State<DirectPurchaseOrderScreen> createState() =>
      _DirectPurchaseOrderScreenState();
}

class _LineDraft {
  _LineDraft({
    this.materialId,
    this.itemCode,
    required this.itemName,
    this.brand,
    this.unitCode,
    this.size,
    this.qty = 1,
    this.rate = 0,
  }) : nameCtrl = TextEditingController(text: itemName),
       nameFocus = FocusNode(),
       unitCtrl = TextEditingController(text: unitCode ?? ''),
       unitFocus = FocusNode(),
       qtyCtrl = TextEditingController(text: qty > 0 ? qty.toString() : ''),
       rateCtrl = TextEditingController(text: rate > 0 ? rate.toString() : '');

  String? materialId;
  String? itemCode;
  String itemName;
  String? brand;
  String? unitCode;
  String? size;
  double qty;
  double rate;
  final TextEditingController nameCtrl;
  final FocusNode nameFocus;
  final TextEditingController unitCtrl;
  final FocusNode unitFocus;
  final TextEditingController qtyCtrl;
  final TextEditingController rateCtrl;

  double get amount => double.parse((qty * rate).toStringAsFixed(2));

  void syncFromMaterial({
    required String name,
    String? materialId,
    String? itemCode,
    String? unitCode,
    String? brand,
  }) {
    this.materialId = materialId;
    this.itemCode = itemCode;
    itemName = name;
    this.unitCode = unitCode;
    this.brand = brand;
    nameCtrl.text = name;
    unitCtrl.text = unitCode ?? '';
  }

  void dispose() {
    nameCtrl.dispose();
    nameFocus.dispose();
    unitCtrl.dispose();
    unitFocus.dispose();
    qtyCtrl.dispose();
    rateCtrl.dispose();
  }

  Map<String, dynamic> toJson() => {
    'materialId': materialId,
    'itemCode': itemCode,
    'itemName': itemName,
    'brand': brand,
    'unitCode': unitCode,
    'size': size,
    'qty': qty,
    'rate': rate,
    'amount': amount,
  };
}

class _DbSuggestField extends StatefulWidget {
  const _DbSuggestField({
    required this.controller,
    required this.focusNode,
    required this.labelText,
    required this.options,
    this.validator,
    this.onChanged,
    this.onSelected,
    this.maxLines = 1,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String labelText;
  final List<String> options;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSelected;
  final int maxLines;

  @override
  State<_DbSuggestField> createState() => _DbSuggestFieldState();
}

class _DbSuggestFieldState extends State<_DbSuggestField> {
  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(covariant _DbSuggestField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChange);
      widget.focusNode.addListener(_onFocusChange);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocusChange);
    super.dispose();
  }

  void _onFocusChange() {
    if (!widget.focusNode.hasFocus) return;
    // RawAutocomplete rebuilds options when the controller notifies. Focusing
    // an empty field should still open the suggestion list for arrow keys.
    final value = widget.controller.value;
    widget.controller.value = value.copyWith(
      composing: const TextRange(start: 0, end: 0),
    );
    widget.controller.value = value;
  }

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<String>(
      textEditingController: widget.controller,
      focusNode: widget.focusNode,
      optionsBuilder: (text) {
        final q = text.text.trim().toLowerCase();
        final unique = <String>{};
        for (final o in widget.options) {
          final v = o.trim();
          if (v.isEmpty) continue;
          if (q.isEmpty || v.toLowerCase().contains(q)) unique.add(v);
        }
        return unique.take(12);
      },
      displayStringForOption: (o) => o,
      onSelected: (v) {
        widget.controller.text = v;
        widget.controller.selection = TextSelection.collapsed(offset: v.length);
        widget.onSelected?.call(v);
        widget.onChanged?.call(v);
      },
      fieldViewBuilder: (ctx, ctrl, focus, onSubmit) {
        return TextFormField(
          controller: ctrl,
          focusNode: focus,
          maxLines: widget.maxLines,
          decoration: InputDecoration(
            labelText: widget.labelText,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          validator: widget.validator,
          onChanged: widget.onChanged,
          onFieldSubmitted: (_) => onSubmit(),
        );
      },
      optionsViewBuilder: (ctx, onSelectedOpt, opts) {
        return _DbSuggestOptionsView(
          options: opts.toList(),
          onSelected: onSelectedOpt,
        );
      },
    );
  }
}

class _DbSuggestOptionsView extends StatefulWidget {
  const _DbSuggestOptionsView({
    required this.options,
    required this.onSelected,
  });

  final List<String> options;
  final AutocompleteOnSelected<String> onSelected;

  @override
  State<_DbSuggestOptionsView> createState() => _DbSuggestOptionsViewState();
}

class _DbSuggestOptionsViewState extends State<_DbSuggestOptionsView> {
  final _scroll = ScrollController();
  final _highlightKey = GlobalKey();
  int _lastHighlight = -1;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _ensureHighlightVisible(int index) {
    if (index == _lastHighlight) return;
    _lastHighlight = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _highlightKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(ctx, alignment: 0.45);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.options;
    if (list.isEmpty) return const SizedBox.shrink();
    final highlighted = AutocompleteHighlightedOption.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final highlightFill = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : const Color(0xFF0F172A).withValues(alpha: 0.07);
    _ensureHighlightVisible(highlighted);

    return Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 220, maxWidth: 420),
          child: ListView.builder(
            controller: _scroll,
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            itemCount: list.length,
            itemBuilder: (_, i) {
              final v = list[i];
              final isHighlighted = i == highlighted;
              return Material(
                key: isHighlighted ? _highlightKey : null,
                color: isHighlighted ? highlightFill : Colors.transparent,
                child: ListTile(
                  dense: true,
                  title: Text(
                    v,
                    style: TextStyle(
                      fontWeight: isHighlighted
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                  onTap: () => widget.onSelected(v),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _DirectPurchaseOrderScreenState extends State<DirectPurchaseOrderScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _gstCtrl = TextEditingController();
  final _panCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _remarksCtrl = TextEditingController();
  final _paymentTermsCtrl = TextEditingController();
  final _cgstRateCtrl = TextEditingController(text: '2.5');
  final _sgstRateCtrl = TextEditingController(text: '2.5');
  final _igstRateCtrl = TextEditingController(text: '5');
  final _freightAmtCtrl = TextEditingController();
  final _deliveryCtrl = TextEditingController();
  final _warrantyCtrl = TextEditingController();
  final _nameFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _addressFocus = FocusNode();
  final _gstFocus = FocusNode();
  final _panFocus = FocusNode();
  final _paymentFocus = FocusNode();

  String? _vendorId;
  String? _vendorStateCode;
  String? _projectId;
  String? _previewPoNumber;
  DateTime _orderDate = DateTime.now();
  String _gstMode = 'INCLUSIVE';
  String _gstTaxType = 'CGST_SGST';
  String _freightMode = 'INCLUSIVE';
  bool _freightGstApplicable = false;
  List<_LineDraft> _lines = [_LineDraft(itemName: '')];
  List<ErpContractor> _vendors = [];
  List<ErpProject> _projects = [];
  List<ErpMaterial> _materials = [];
  List<LookupOption> _paymentTermOptions = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addressCtrl.dispose();
    _gstCtrl.dispose();
    _panCtrl.dispose();
    _emailCtrl.dispose();
    _remarksCtrl.dispose();
    _paymentTermsCtrl.dispose();
    _cgstRateCtrl.dispose();
    _sgstRateCtrl.dispose();
    _igstRateCtrl.dispose();
    _freightAmtCtrl.dispose();
    _deliveryCtrl.dispose();
    _warrantyCtrl.dispose();
    _nameFocus.dispose();
    _emailFocus.dispose();
    _addressFocus.dispose();
    _gstFocus.dispose();
    _panFocus.dispose();
    _paymentFocus.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _bootstrap() async {
    try {
      final results = await Future.wait([
        context.read<WorkOrderRepository>().listContractors(),
        context.read<ProjectRepository>().list(),
        context.read<BoqRepository>().listMaterials(),
        context.read<LookupRepository>().listByCategory(kPaymentTerms),
      ]);
      if (!mounted) return;
      setState(() {
        _vendors = results[0] as List<ErpContractor>;
        _projects = results[1] as List<ErpProject>;
        _materials = results[2] as List<ErpMaterial>;
        _paymentTermOptions = results[3] as List<LookupOption>;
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

  Future<void> _refreshPoPreview(String? projectId) async {
    if (projectId == null || projectId.isEmpty) {
      setState(() => _previewPoNumber = null);
      return;
    }
    try {
      final preview = await context
          .read<PurchaseRepository>()
          .previewDocNumbers(projectId: projectId, date: _orderDate);
      if (!mounted) return;
      setState(
        () => _previewPoNumber = preview.poNumber.isEmpty
            ? null
            : preview.poNumber,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _previewPoNumber = null);
    }
  }

  double get _subtotal => _lines.fold(0.0, (s, l) => s + l.amount);
  double get _cgstRate => double.tryParse(_cgstRateCtrl.text.trim()) ?? 0;
  double get _sgstRate => double.tryParse(_sgstRateCtrl.text.trim()) ?? 0;
  double get _igstRate => double.tryParse(_igstRateCtrl.text.trim()) ?? 0;
  double get _freightAmt => double.tryParse(_freightAmtCtrl.text.trim()) ?? 0;
  bool get _gstOnFreight =>
      _gstMode == 'EXCLUSIVE' &&
      _freightMode == 'EXCLUSIVE' &&
      _freightGstApplicable;
  double get _freightAdd => _freightMode == 'EXCLUSIVE' ? _freightAmt : 0;
  double get _taxableBase => _gstOnFreight
      ? double.parse((_subtotal + _freightAdd).toStringAsFixed(2))
      : _subtotal;
  double get _cgstAmount =>
      _gstMode == 'EXCLUSIVE' && _gstTaxType == 'CGST_SGST'
      ? double.parse(((_taxableBase * _cgstRate) / 100).toStringAsFixed(2))
      : 0;
  double get _sgstAmount =>
      _gstMode == 'EXCLUSIVE' && _gstTaxType == 'CGST_SGST'
      ? double.parse(((_taxableBase * _sgstRate) / 100).toStringAsFixed(2))
      : 0;
  double get _igstAmount => _gstMode == 'EXCLUSIVE' && _gstTaxType == 'IGST'
      ? double.parse(((_taxableBase * _igstRate) / 100).toStringAsFixed(2))
      : 0;
  double get _finalAmount => _gstOnFreight
      ? double.parse(
          (_taxableBase + _cgstAmount + _sgstAmount + _igstAmount)
              .toStringAsFixed(2),
        )
      : double.parse(
          (_subtotal + _cgstAmount + _sgstAmount + _igstAmount + _freightAdd)
              .toStringAsFixed(2),
        );

  void _setTaxTypeFromState(String? stateCode) {
    final state = (stateCode ?? '').trim().toUpperCase();
    if (state.isEmpty) return;
    _vendorStateCode = state;
    _gstTaxType = state == 'GUJARAT' ? 'CGST_SGST' : 'IGST';
  }

  Future<void> _onVendorPicked(String? id) async {
    setState(() => _vendorId = id);
    if (id == null) return;
    final v = _vendors.where((c) => c.id == id).firstOrNull;
    if (v == null) return;
    _nameCtrl.text = v.name;
    if ((v.email ?? '').trim().isNotEmpty) _emailCtrl.text = v.email!.trim();
    try {
      final detail = await context.read<WorkOrderRepository>().getContractor(
        id,
      );
      if (!mounted) return;
      final loc = detail.locations.isNotEmpty ? detail.locations.first : null;
      setState(() {
        if (loc != null) {
          _gstCtrl.text = loc.gstNo ?? _gstCtrl.text;
          _panCtrl.text = loc.panNo ?? _panCtrl.text;
          final addr = [
            loc.address1,
            loc.address2,
            loc.cityCode,
            loc.stateCode,
          ].whereType<String>().where((x) => x.trim().isNotEmpty).join(', ');
          if (addr.isNotEmpty) _addressCtrl.text = addr;
          _setTaxTypeFromState(loc.stateCode);
        }
        if ((detail.paymentTerms ?? '').trim().isNotEmpty) {
          _paymentTermsCtrl.text = detail.paymentTerms!.trim();
        }
      });
    } catch (_) {}
  }

  Future<void> _pickMaterial(int index) async {
    final selected = await showDialog<ErpMaterial>(
      context: context,
      builder: (ctx) {
        var q = '';
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            final filtered = _materials.where((m) {
              if (q.isEmpty) return true;
              final s = q.toLowerCase();
              return m.name.toLowerCase().contains(s) ||
                  (m.itemCode ?? '').toLowerCase().contains(s);
            }).toList();
            return AlertDialog(
              title: const Text('Select material'),
              content: SizedBox(
                width: 480,
                height: 420,
                child: Column(
                  children: [
                    TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search materials…',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) => setLocal(() => q = v.trim()),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.builder(
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final m = filtered[i];
                          return ListTile(
                            title: Text(m.name),
                            subtitle: Text(
                              [
                                if ((m.itemCode ?? '').isNotEmpty) m.itemCode,
                                if ((m.unitCode ?? '').isNotEmpty) m.unitCode,
                              ].whereType<String>().join(' · '),
                            ),
                            onTap: () => Navigator.pop(ctx, m),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        );
      },
    );
    if (selected == null || !mounted) return;
    setState(() {
      _lines[index].syncFromMaterial(
        name: selected.name,
        materialId: selected.id,
        itemCode: selected.itemCode,
        unitCode: selected.unitCode,
        brand: selected.brand,
      );
    });
  }

  List<String> get _materialNames =>
      _materials.map((m) => m.name).where((n) => n.trim().isNotEmpty).toList();

  List<String> get _unitCodes => _materials
      .map((m) => m.unitCode ?? '')
      .where((u) => u.trim().isNotEmpty)
      .toSet()
      .toList();

  List<String> get _vendorNames =>
      _vendors.map((v) => v.name).where((n) => n.trim().isNotEmpty).toList();

  List<String> get _vendorEmails => _vendors
      .map((v) => v.email ?? '')
      .where((e) => e.trim().isNotEmpty)
      .toList();

  void _applyMaterialByName(int index, String name) {
    final match = _materials
        .where((m) => m.name.toLowerCase() == name.toLowerCase())
        .firstOrNull;
    if (match == null) {
      _lines[index].itemName = name;
      return;
    }
    _lines[index].syncFromMaterial(
      name: match.name,
      materialId: match.id,
      itemCode: match.itemCode,
      unitCode: match.unitCode,
      brand: match.brand,
    );
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final lines = _lines
        .where((l) => l.itemName.trim().isNotEmpty && l.qty > 0 && l.rate > 0)
        .toList();
    if (lines.isEmpty) {
      setState(() => _error = 'Add at least one line with name, qty and rate');
      return;
    }
    if (_paymentTermsCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Payment terms are required');
      return;
    }
    if (_deliveryCtrl.text.trim().isEmpty ||
        int.tryParse(_deliveryCtrl.text.trim()) == null) {
      setState(() => _error = 'Delivery Day(s) / Work Period are required');
      return;
    }
    if (_addressCtrl.text.trim().isEmpty ||
        _gstCtrl.text.trim().isEmpty ||
        _panCtrl.text.trim().isEmpty) {
      setState(
        () =>
            _error = 'Address, GST and PAN are required (same as vendor link)',
      );
      return;
    }

    final contact = await showStoreContactPickerDialog(
      context,
      title: 'Create Direct PO',
      subtitle:
          'Same shared number format as PR/PO. Pick the store / site contact printed on the PO.',
      confirmLabel: 'Create PO',
    );
    if (contact == null || !mounted) return;

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final body = {
        'vendorId': _vendorId,
        'vendorName': _nameCtrl.text.trim(),
        'vendorEmail': _emailCtrl.text.trim().isEmpty
            ? null
            : _emailCtrl.text.trim(),
        'address': _addressCtrl.text.trim(),
        'gstNo': _gstCtrl.text.trim(),
        'panNo': _panCtrl.text.trim(),
        'projectId': _projectId,
        'orderDate': DateFormat('yyyy-MM-dd').format(_orderDate),
        'remarks': _remarksCtrl.text.trim().isEmpty
            ? null
            : _remarksCtrl.text.trim(),
        'gstMode': _gstMode,
        'gstTaxType': _gstMode == 'EXCLUSIVE' ? _gstTaxType : null,
        'vendorStateCode': _vendorStateCode,
        'cgstRate': _gstMode == 'EXCLUSIVE' && _gstTaxType == 'CGST_SGST'
            ? _cgstRate
            : null,
        'sgstRate': _gstMode == 'EXCLUSIVE' && _gstTaxType == 'CGST_SGST'
            ? _sgstRate
            : null,
        'igstRate': _gstMode == 'EXCLUSIVE' && _gstTaxType == 'IGST'
            ? _igstRate
            : null,
        'freightMode': _freightMode,
        'freightAmount': _freightAmt,
        'freightGstApplicable': _freightMode == 'EXCLUSIVE'
            ? _freightGstApplicable
            : false,
        'paymentTerms': _paymentTermsCtrl.text.trim(),
        'deliveryDays': int.parse(_deliveryCtrl.text.trim()),
        'warrantyMonths': _warrantyCtrl.text.trim().isEmpty
            ? null
            : int.tryParse(_warrantyCtrl.text.trim()),
        'storeContactName': contact.name,
        'storeContactPhone': contact.phone,
        'storeContactEmployeeId': contact.employeeId,
        'lines': lines.map((l) => l.toJson()).toList(),
      };
      final res = await context
          .read<PurchaseRepository>()
          .createDirectPurchaseOrder(body);
      if (!mounted) return;
      final po = res['purchaseOrder'] is Map
          ? Map<String, dynamic>.from(res['purchaseOrder'] as Map)
          : <String, dynamic>{};
      final poId = po['id']?.toString();
      final poNumber = po['poNumber']?.toString() ?? 'PO';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$poNumber created (auto-approved)')),
      );
      if (poId != null && poId.isNotEmpty) {
        final prId = res['purchaseRequestId']?.toString();
        if (prId != null && prId.isNotEmpty) {
          context.go('/erp/purchase/requests/$prId/quotations');
        } else {
          context.pop(true);
        }
      } else {
        context.pop(true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Widget _modeToggle({
    required String label,
    required String value,
    required ValueChanged<String> onChanged,
    required List<({String value, String label})> options,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final o in options)
              ChoiceChip(
                label: Text(o.label),
                selected: value == o.value,
                onSelected: (_) => onChanged(o.value),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF121212)
          : const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: const Text('Create Direct PO'),
        leading: const AppBackButton(fallbackLocation: '/erp/purchase'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'Enter the same details vendors provide on the quotation link. '
                    'This PO is saved as OPEN (auto-approved).',
                    style: TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  NbDropdownButtonFormField<String?>(
                    value: _projectId,
                    decoration: InputDecoration(
                      labelText: 'Project *',
                      helperText: _previewPoNumber != null
                          ? 'Next PO No.: $_previewPoNumber (shared with PR sequence)'
                          : 'Required for PR/PO number (ProjCode/PR|PO/0001/MM-YYYY-YY)',
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      for (final p in _projects)
                        DropdownMenuItem<String?>(
                          value: p.id,
                          child: Text(
                            [
                              p.name,
                              if ((p.purchaseCode ?? '').isNotEmpty)
                                '(${p.purchaseCode})',
                            ].join(' '),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      setState(() => _projectId = v);
                      _refreshPoPreview(v);
                    },
                    validator: (v) =>
                        (v == null || v.isEmpty) ? 'Required' : null,
                  ),
                  if (_previewPoNumber != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'PO No. (preview): $_previewPoNumber',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF212F3D),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _orderDate,
                        firstDate: DateTime(1990),
                        lastDate: DateTime.now(),
                      );
                      if (picked == null) return;
                      setState(() => _orderDate = picked);
                      _refreshPoPreview(_projectId);
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'PO date *',
                        helperText:
                            'Use an earlier date to enter old POs. Numbering keeps the same PR/PO format for that date.',
                        border: OutlineInputBorder(),
                      ),
                      child: Text(DateFormat('dd/MM/yyyy').format(_orderDate)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: NbDropdownButtonFormField<String?>(
                          value: _vendorId,
                          decoration: const InputDecoration(
                            labelText: 'Agency (optional pick)',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('Manual entry'),
                            ),
                            for (final v in _vendors)
                              DropdownMenuItem<String?>(
                                value: v.id,
                                child: Text(
                                  v.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: _onVendorPicked,
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'Quick create vendor',
                        onPressed: () async {
                          final created = await showQuickCreateVendorDialog(
                            context,
                          );
                          if (created == null || !mounted) return;
                          final list = await context
                              .read<WorkOrderRepository>()
                              .listContractors();
                          if (!mounted) return;
                          setState(() => _vendors = list);
                          await _onVendorPicked(created.id);
                        },
                        icon: const Icon(Icons.person_add_alt_1),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _DbSuggestField(
                    controller: _nameCtrl,
                    focusNode: _nameFocus,
                    labelText: 'Company / vendor name *',
                    options: _vendorNames,
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                    onSelected: (name) {
                      final match = _vendors
                          .where(
                            (v) => v.name.toLowerCase() == name.toLowerCase(),
                          )
                          .firstOrNull;
                      if (match != null) _onVendorPicked(match.id);
                    },
                  ),
                  const SizedBox(height: 10),
                  _DbSuggestField(
                    controller: _emailCtrl,
                    focusNode: _emailFocus,
                    labelText: 'Vendor email',
                    options: _vendorEmails,
                  ),
                  const SizedBox(height: 10),
                  _DbSuggestField(
                    controller: _addressCtrl,
                    focusNode: _addressFocus,
                    labelText: 'Address *',
                    maxLines: 2,
                    options: _vendors
                        .expand((v) => v.locations)
                        .map(
                          (loc) =>
                              [
                                    loc.address1,
                                    loc.address2,
                                    loc.cityCode,
                                    loc.stateCode,
                                  ]
                                  .whereType<String>()
                                  .where((x) => x.trim().isNotEmpty)
                                  .join(', '),
                        )
                        .where((a) => a.trim().isNotEmpty)
                        .toList(),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _DbSuggestField(
                          controller: _gstCtrl,
                          focusNode: _gstFocus,
                          labelText: 'GST No *',
                          options: _vendors
                              .expand((v) => v.locations)
                              .map((l) => l.gstNo ?? '')
                              .where((g) => g.trim().isNotEmpty)
                              .toList(),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Required'
                              : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _DbSuggestField(
                          controller: _panCtrl,
                          focusNode: _panFocus,
                          labelText: 'PAN *',
                          options: _vendors
                              .expand((v) => v.locations)
                              .map((l) => l.panNo ?? '')
                              .where((p) => p.trim().isNotEmpty)
                              .toList(),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Required'
                              : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Lines',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => setState(
                          () => _lines = [..._lines, _LineDraft(itemName: '')],
                        ),
                        icon: const Icon(Icons.add),
                        label: const Text('Add line'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (var i = 0; i < _lines.length; i++) ...[
                    Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: _DbSuggestField(
                                    controller: _lines[i].nameCtrl,
                                    focusNode: _lines[i].nameFocus,
                                    labelText: 'Item name *',
                                    options: _materialNames,
                                    onChanged: (v) => _lines[i].itemName = v,
                                    onSelected: (v) {
                                      _applyMaterialByName(i, v);
                                      setState(() {});
                                    },
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Pick material',
                                  onPressed: () => _pickMaterial(i),
                                  icon: const Icon(Icons.inventory_2_outlined),
                                ),
                                if (_lines.length > 1)
                                  IconButton(
                                    onPressed: () => setState(() {
                                      final next = [..._lines];
                                      next.removeAt(i).dispose();
                                      _lines = next;
                                    }),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _lines[i].qtyCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Qty *',
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    onChanged: (v) {
                                      _lines[i].qty =
                                          double.tryParse(v.trim()) ?? 0;
                                      setState(() {});
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _DbSuggestField(
                                    controller: _lines[i].unitCtrl,
                                    focusNode: _lines[i].unitFocus,
                                    labelText: 'Unit',
                                    options: _unitCodes,
                                    onChanged: (v) => _lines[i].unitCode =
                                        v.trim().isEmpty ? null : v.trim(),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextFormField(
                                    controller: _lines[i].rateCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Rate *',
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    onChanged: (v) {
                                      _lines[i].rate =
                                          double.tryParse(v.trim()) ?? 0;
                                      setState(() {});
                                    },
                                  ),
                                ),
                              ],
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  'Amount: ${_lines[i].amount.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  _modeToggle(
                    label: 'GST',
                    value: _gstMode,
                    onChanged: (v) => setState(() => _gstMode = v),
                    options: const [
                      (value: 'INCLUSIVE', label: 'Inclusive'),
                      (value: 'EXCLUSIVE', label: 'Exclusive'),
                    ],
                  ),
                  if (_gstMode == 'EXCLUSIVE') ...[
                    const SizedBox(height: 10),
                    _modeToggle(
                      label: 'Tax type',
                      value: _gstTaxType,
                      onChanged: (v) => setState(() => _gstTaxType = v),
                      options: const [
                        (value: 'CGST_SGST', label: 'CGST + SGST'),
                        (value: 'IGST', label: 'IGST'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (_gstTaxType == 'CGST_SGST')
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _cgstRateCtrl,
                              decoration: const InputDecoration(
                                labelText: 'CGST %',
                                border: OutlineInputBorder(),
                              ),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: _sgstRateCtrl,
                              decoration: const InputDecoration(
                                labelText: 'SGST %',
                                border: OutlineInputBorder(),
                              ),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                        ],
                      )
                    else
                      TextFormField(
                        controller: _igstRateCtrl,
                        decoration: const InputDecoration(
                          labelText: 'IGST %',
                          border: OutlineInputBorder(),
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                  ],
                  const SizedBox(height: 12),
                  _modeToggle(
                    label: 'Freight',
                    value: _freightMode,
                    onChanged: (v) => setState(() => _freightMode = v),
                    options: const [
                      (value: 'INCLUSIVE', label: 'Inclusive'),
                      (value: 'EXCLUSIVE', label: 'Exclusive'),
                    ],
                  ),
                  if (_freightMode == 'EXCLUSIVE') ...[
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _freightAmtCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Freight amount',
                        border: OutlineInputBorder(),
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    if (_gstMode == 'EXCLUSIVE') ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            label: const Text('Do not add GST on freight'),
                            selected: !_freightGstApplicable,
                            onSelected: (_) =>
                                setState(() => _freightGstApplicable = false),
                          ),
                          ChoiceChip(
                            label: const Text('Add GST on freight'),
                            selected: _freightGstApplicable,
                            onSelected: (_) =>
                                setState(() => _freightGstApplicable = true),
                          ),
                        ],
                      ),
                    ],
                  ],
                  const SizedBox(height: 12),
                  _DbSuggestField(
                    controller: _paymentTermsCtrl,
                    focusNode: _paymentFocus,
                    labelText: 'Payment terms *',
                    options: _paymentTermOptions
                        .map((o) => o.label)
                        .where((l) => l.trim().isNotEmpty)
                        .toList(),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  if (_paymentTermOptions.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final o in _paymentTermOptions)
                          ActionChip(
                            label: Text(
                              o.label.isNotEmpty ? o.label : o.code,
                              style: const TextStyle(fontSize: 12),
                            ),
                            onPressed: () => setState(() {
                              _paymentTermsCtrl.text = o.label.isNotEmpty
                                  ? o.label
                                  : o.code;
                            }),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _deliveryCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Delivery Day(s) / Work Period *',
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Required'
                              : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _warrantyCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Warranty (months)',
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _remarksCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Vendor remarks',
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 3,
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1E1E1E)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Subtotal: ${_subtotal.toStringAsFixed(2)}'),
                        if (_cgstAmount > 0)
                          Text('CGST: ${_cgstAmount.toStringAsFixed(2)}'),
                        if (_sgstAmount > 0)
                          Text('SGST: ${_sgstAmount.toStringAsFixed(2)}'),
                        if (_igstAmount > 0)
                          Text('IGST: ${_igstAmount.toStringAsFixed(2)}'),
                        if (_freightAdd > 0)
                          Text('Freight: ${_freightAdd.toStringAsFixed(2)}'),
                        const SizedBox(height: 4),
                        Text(
                          'Final: ${_finalAmount.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check),
                    label: Text(
                      _saving ? 'Creating…' : 'Create & auto-approve PO',
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
    );
  }
}
