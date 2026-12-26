import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../core/router/app_back_button.dart';
import '../../../../core/utils/open_url.dart';
import '../../data/purchase_repository.dart';
import '../../data/work_order_repository.dart';
import '../../domain/purchase_models.dart';
import '../../domain/work_order_models.dart';
import '../widgets/quick_create_vendor_dialog.dart';
import '../widgets/store_contact_picker_dialog.dart';

/// Quotations + Comparison Sheet for one approved Purchase Request.
class PurchaseQuotationScreen extends StatefulWidget {
  const PurchaseQuotationScreen({super.key, required this.purchaseRequestId});

  final String purchaseRequestId;

  @override
  State<PurchaseQuotationScreen> createState() => _PurchaseQuotationScreenState();
}

class _PurchaseQuotationScreenState extends State<PurchaseQuotationScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;
  ErpPurchaseComparisonSheet? _sheet;
  bool _loading = true;
  String? _error;
  bool _selecting = false;
  String _exportCompanyName = 'NB Developer LLP';

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final sheet =
          await context.read<PurchaseRepository>().getComparison(widget.purchaseRequestId);
      if (!mounted) return;
      setState(() {
        _sheet = sheet;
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

  Future<void> _addOrEditQuotation({ErpPurchaseQuotation? existing}) async {
    final sheet = _sheet;
    if (sheet == null) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _QuotationEditorDialog(
        purchaseRequest: sheet.purchaseRequest,
        existing: existing,
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _editLineRate(
    ErpPurchaseQuotation quote,
    ErpPurchaseQuotationLine targetLine,
  ) async {
    final rateCtrl = TextEditingController(
      text: targetLine.rate == 0 ? '' : targetLine.rate.toString(),
    );
    final brandCtrl = TextEditingController(text: targetLine.brand ?? '');
    final edited = await showDialog<({double rate, String brand})>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit quote · ${quote.vendorName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              targetLine.itemName,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              [
                if (targetLine.size != null && targetLine.size!.trim().isNotEmpty)
                  'Size: ${targetLine.size}',
                'Qty: ${targetLine.qty}${targetLine.unitCode != null ? ' ${targetLine.unitCode}' : ''}',
              ].join(' · '),
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: brandCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Brand *',
                border: OutlineInputBorder(),
              ),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: rateCtrl,
              decoration: const InputDecoration(
                labelText: 'Rate *',
                border: OutlineInputBorder(),
              ),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final parsed = double.tryParse(rateCtrl.text.trim());
              final brand = brandCtrl.text.trim();
              if (parsed == null || parsed < 0 || brand.isEmpty) return;
              Navigator.pop(ctx, (rate: parsed, brand: brand));
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    rateCtrl.dispose();
    brandCtrl.dispose();
    if (edited == null || !mounted) return;
    try {
      final updatedLines = quote.lines.map((l) {
        final isTarget = (l.id != null && l.id == targetLine.id) ||
            (l.purchaseRequestLineId != null &&
                l.purchaseRequestLineId == targetLine.purchaseRequestLineId) ||
            l.itemName == targetLine.itemName;
        return (isTarget ? l.copyWith(rate: edited.rate, brand: edited.brand) : l).toJson();
      }).toList();
      await context.read<PurchaseRepository>().updateQuotation(quote.id, {
        'lines': updatedLines,
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _submit(ErpPurchaseQuotation q) async {
    try {
      await context.read<PurchaseRepository>().submitQuotation(q.id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _delete(ErpPurchaseQuotation q) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete quotation?'),
        content: Text(q.quotationNo),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await context.read<PurchaseRepository>().deleteQuotation(q.id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _selectWinner(ErpPurchaseQuotation q) async {
    final contact = await showStoreContactPickerDialog(
      context,
      title: 'Approve Comparison Sheet',
      subtitle:
          'Select ${q.vendorName} (${q.quotationNo}) as winner. This creates the final PO.',
      confirmLabel: 'Approve & create PO',
    );
    if (contact == null || !mounted) return;
    setState(() => _selecting = true);
    try {
      final result = await context.read<PurchaseRepository>().selectQuotation(
            q.id,
            storeContactName: contact.name,
            storeContactPhone: contact.phone,
            storeContactEmployeeId: contact.employeeId,
          );
      await _load();
      if (!mounted) return;
      final po = result['purchaseOrder'];
      final poNo = po is Map ? po['poNumber']?.toString() : null;
      final poId = po is Map ? po['id']?.toString() : null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(poNo != null ? 'Final PO created: $poNo' : 'Quotation selected'),
          backgroundColor: Colors.green.shade700,
          action: poId == null
              ? null
              : SnackBarAction(
                  label: 'Print PO',
                  textColor: Colors.white,
                  onPressed: () => _printPo(poId),
                ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  Future<void> _printCs() async {
    final format = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: const Text('Print / Download PDF'),
              onTap: () => Navigator.pop(ctx, 'pdf'),
            ),
            ListTile(
              leading: const Icon(Icons.table_view_outlined),
              title: const Text('Download Excel'),
              onTap: () => Navigator.pop(ctx, 'xlsx'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (format == null || !mounted) return;

    final companyCtrl = TextEditingController(text: _exportCompanyName);
    final chosenCompany = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Company Name for Export'),
        content: TextField(
          controller: companyCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Company Name *',
            hintText: 'Enter company name shown on header',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) {
            final name = v.trim();
            if (name.isNotEmpty) Navigator.pop(ctx, name);
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final name = companyCtrl.text.trim();
              if (name.isEmpty) return;
              Navigator.pop(ctx, name);
            },
            child: Text(format == 'pdf' ? 'Export PDF' : 'Export Excel'),
          ),
        ],
      ),
    );
    companyCtrl.dispose();
    if (chosenCompany == null || !mounted) return;
    _exportCompanyName = chosenCompany;

    try {
      final repo = context.read<PurchaseRepository>();
      final bytes = format == 'pdf'
          ? await repo.exportComparisonPdf(
              widget.purchaseRequestId,
              companyName: chosenCompany,
            )
          : await repo.exportComparisonExcel(
              widget.purchaseRequestId,
              companyName: chosenCompany,
            );
      final prNo = _sheet?.purchaseRequest.prNumber ?? 'PR';
      final safe = prNo.replaceAll(RegExp(r'[^\w.-]+'), '_');
      await downloadBytes(
        bytes,
        'CS_$safe.${format == 'pdf' ? 'pdf' : 'xlsx'}',
        mimeType: format == 'pdf'
            ? 'application/pdf'
            : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(format == 'pdf' ? 'CS PDF downloaded' : 'CS Excel downloaded')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _printPo(String purchaseOrderId) async {
    final repo = context.read<PurchaseRepository>();
    ErpPurchaseOrderDetail po;
    try {
      po = await repo.getPurchaseOrder(purchaseOrderId);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      return;
    }
    if (!mounted) return;

    // Confirm addresses before final print — CS approver can edit for this PO only
    final confirm = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Confirm addresses · ${po.poNumber}'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Before printing the Purchase Order, confirm Delivery / Shipping and Billing addresses.',
              ),
              const SizedBox(height: 14),
              Text('Delivery / Shipping', style: Theme.of(ctx).textTheme.labelLarge),
              const SizedBox(height: 4),
              Text(
                po.effectiveShipping.isEmpty ? '—' : po.effectiveShipping,
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              Text('Billing', style: Theme.of(ctx).textTheme.labelLarge),
              const SizedBox(height: 4),
              Text(
                po.effectiveBilling.isEmpty ? '—' : po.effectiveBilling,
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              Text('Commercial', style: Theme.of(ctx).textTheme.labelLarge),
              const SizedBox(height: 4),
              Text(po.freightSummary, style: const TextStyle(fontSize: 13)),
              if (po.totalAmount != null) ...[
                const SizedBox(height: 4),
                Text(
                  'PO total: ₹${po.totalAmount!.toStringAsFixed(2)}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Need changes for this PO only?',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'edit'),
            child: const Text('Yes, edit'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'print'),
            child: const Text('No, print as-is'),
          ),
        ],
      ),
    );
    if (confirm == null || !mounted) return;

    if (confirm == 'edit') {
      final shipCtrl = TextEditingController(text: po.effectiveShipping);
      final billCtrl = TextEditingController(text: po.effectiveBilling);
      final saved = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Edit addresses · ${po.poNumber}'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: shipCtrl,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: 'Delivery / Shipping address',
                      border: OutlineInputBorder(),
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: billCtrl,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: 'Billing address',
                      border: OutlineInputBorder(),
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Saved on this PO only. Future prints use these addresses.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save & continue'),
            ),
          ],
        ),
      );
      if (saved != true || !mounted) {
        shipCtrl.dispose();
        billCtrl.dispose();
        return;
      }
      try {
        po = await repo.updatePurchaseOrder(
          purchaseOrderId,
          shippingAddress: shipCtrl.text.trim(),
          billingAddress: billCtrl.text.trim(),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
        shipCtrl.dispose();
        billCtrl.dispose();
        return;
      }
      shipCtrl.dispose();
      billCtrl.dispose();
      if (!mounted) return;
    }

    final format = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: const Text('Print / Download PDF'),
              subtitle: const Text('Printable Purchase Order'),
              onTap: () => Navigator.pop(ctx, 'pdf'),
            ),
            ListTile(
              leading: const Icon(Icons.table_view_outlined),
              title: const Text('Download Excel'),
              subtitle: const Text('Formatted PO workbook'),
              onTap: () => Navigator.pop(ctx, 'xlsx'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (format == null || !mounted) return;

    try {
      final bytes = format == 'pdf'
          ? await repo.exportPurchaseOrderPdf(purchaseOrderId)
          : await repo.exportPurchaseOrderExcel(purchaseOrderId);
      final safe = po.poNumber.replaceAll(RegExp(r'[^\w.-]+'), '_');
      await downloadBytes(
        bytes,
        'PO_$safe.${format == 'pdf' ? 'pdf' : 'xlsx'}',
        mimeType: format == 'pdf'
            ? 'application/pdf'
            : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(format == 'pdf' ? 'PO PDF downloaded' : 'PO Excel downloaded'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _editPoTerms(String purchaseOrderId) async {
    final repo = context.read<PurchaseRepository>();
    try {
      final po = await repo.getPurchaseOrder(purchaseOrderId);
      if (!mounted) return;
      final ctrl = TextEditingController(text: po.termsAndConditions.join('\n'));
      final saved = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Terms & Conditions · ${po.poNumber}'),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'One term per line. These print on the Purchase Order.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  maxLines: 14,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    alignLabelWithHint: true,
                    labelText: 'Terms & Conditions',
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
      final terms = ctrl.text
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      await repo.updatePurchaseOrder(purchaseOrderId, termsAndConditions: terms);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Terms & Conditions saved')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pr = _sheet?.purchaseRequest;
    final quotes = _sheet?.quotations ?? const <ErpPurchaseQuotation>[];
    final hasSelected = quotes.any((q) => q.status == 'SELECTED');
    ErpPurchaseQuotation? selected;
    for (final q in quotes) {
      if (q.status == 'SELECTED') {
        selected = q;
        break;
      }
    }

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: Text(pr != null ? 'Quotations · ${pr.prNumber}' : 'Quotations'),
        leading: const AppBackButton(fallbackLocation: '/erp/purchase'),
        actions: [
          if (quotes.isNotEmpty)
            IconButton(
              tooltip: 'Print Comparison Sheet',
              icon: const Icon(Icons.print_outlined),
              onPressed: _printCs,
            ),
          if (selected?.purchaseOrderId != null) ...[
            IconButton(
              tooltip: 'Edit PO Terms & Conditions',
              icon: const Icon(Icons.article_outlined),
              onPressed: () => _editPoTerms(selected!.purchaseOrderId!),
            ),
            IconButton(
              tooltip: 'Print Purchase Order',
              icon: const Icon(Icons.picture_as_pdf_outlined),
              onPressed: () => _printPo(selected!.purchaseOrderId!),
            ),
          ],
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
          if (pr != null && !hasSelected)
            IconButton(
              tooltip: 'Add quotation',
              icon: const Icon(Icons.add),
              onPressed: () => _addOrEditQuotation(),
            ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Quotations'),
            Tab(text: 'Comparison Sheet'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : TabBarView(
                  controller: _tabs,
                  children: [
                    Column(
                      children: [
                        if (pr != null)
                          _VendorLineRemarksCard(
                            purchaseRequest: pr,
                            onSaved: _load,
                          ),
                        _VendorPortalInviteCard(purchaseRequestId: widget.purchaseRequestId),
                        Expanded(
                          child: _QuotationsTab(
                            quotes: quotes,
                            hasSelected: hasSelected,
                            onAdd: () => _addOrEditQuotation(),
                            onEdit: (q) => _addOrEditQuotation(existing: q),
                            onSubmit: _submit,
                            onDelete: _delete,
                            onSelect: hasSelected || _selecting ? null : _selectWinner,
                            onPrintPo: (q) {
                              if (q.purchaseOrderId != null) _printPo(q.purchaseOrderId!);
                            },
                            onEditTerms: (q) {
                              if (q.purchaseOrderId != null) _editPoTerms(q.purchaseOrderId!);
                            },
                          ),
                        ),
                      ],
                    ),
                    _ComparisonTab(
                      sheet: _sheet!,
                      selecting: _selecting,
                      onSelect: hasSelected || _selecting ? null : _selectWinner,
                      onEditQuotation: (q) => _addOrEditQuotation(existing: q),
                      onEditLineRate: _editLineRate,
                      onPrintCs: _printCs,
                      onPrintPo: selected?.purchaseOrderId == null
                          ? null
                          : () => _printPo(selected!.purchaseOrderId!),
                      onEditTerms: selected?.purchaseOrderId == null
                          ? null
                          : () => _editPoTerms(selected!.purchaseOrderId!),
                    ),
                  ],
                ),
    );
  }
}

/// Edit per-item remarks after PR approval — these are what vendors see on the portal link.
class _VendorLineRemarksCard extends StatefulWidget {
  const _VendorLineRemarksCard({
    required this.purchaseRequest,
    required this.onSaved,
  });

  final ErpPurchaseRequest purchaseRequest;
  final Future<void> Function() onSaved;

  @override
  State<_VendorLineRemarksCard> createState() => _VendorLineRemarksCardState();
}

class _VendorLineRemarksCardState extends State<_VendorLineRemarksCard> {
  late Map<String, TextEditingController> _ctrls;
  bool _expanded = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _syncCtrls();
  }

  @override
  void didUpdateWidget(covariant _VendorLineRemarksCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.purchaseRequest.lines != widget.purchaseRequest.lines) {
      for (final c in _ctrls.values) {
        c.dispose();
      }
      _syncCtrls();
    }
  }

  void _syncCtrls() {
    _ctrls = {
      for (final l in widget.purchaseRequest.lines)
        if (l.id != null)
          l.id!: TextEditingController(
            text: (l.vendorRemark?.trim().isNotEmpty ?? false)
                ? l.vendorRemark!
                : (l.remark ?? ''),
          ),
    };
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await context.read<PurchaseRepository>().updateLineRemarks(
            widget.purchaseRequest.id,
            lines: [
              for (final e in _ctrls.entries)
                {
                  'id': e.key,
                  'remark': e.value.text.trim().isEmpty ? null : e.value.text.trim(),
                },
            ],
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Agency remarks saved — visible on portal link'),
          backgroundColor: Color(0xFF0F766E),
        ),
      );
      await widget.onSaved();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.purchaseRequest.lines.where((l) => l.id != null).toList();
    if (lines.isEmpty) return const SizedBox.shrink();
    final filled = lines.where((l) => (l.vendorRemark ?? '').trim().isNotEmpty).length;

    return Material(
      color: const Color(0xFFF0FDFA),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Row(
                children: [
                  const Icon(Icons.notes_outlined, size: 18, color: Color(0xFF0F766E)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Item remarks for agency'
                      '${filled > 0 ? ' ($filled set)' : ' — add before sending link'}',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
                  Icon(_expanded ? Icons.expand_less : Icons.expand_more),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'PR remarks are shown to agencies. Edit below to refine what appears on the portal link.',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                  const SizedBox(height: 10),
                  for (final l in lines) ...[
                    Text(
                      '${l.itemName} · Qty ${l.qty}${l.unitCode != null ? ' ${l.unitCode}' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    if ((l.remark ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'From PR: ${l.remark!.trim()}',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                      ),
                    ],
                    const SizedBox(height: 6),
                    TextField(
                      controller: _ctrls[l.id!],
                      decoration: const InputDecoration(
                        labelText: 'Remark for agency',
                        hintText: 'e.g. Any ISI brand',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 12),
                  ],
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.save_outlined, size: 18),
                      label: Text(_saving ? 'Saving…' : 'Save remarks'),
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _VendorPortalInviteCard extends StatefulWidget {
  const _VendorPortalInviteCard({required this.purchaseRequestId});

  final String purchaseRequestId;

  @override
  State<_VendorPortalInviteCard> createState() => _VendorPortalInviteCardState();
}

class _VendorPortalInviteCardState extends State<_VendorPortalInviteCard> {
  Map<String, dynamic>? _invite;
  bool _loading = true;
  String? _error;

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
      final data =
          await context.read<PurchaseRepository>().getVendorPortalInvite(widget.purchaseRequestId);
      if (!mounted) return;
      setState(() {
        _invite = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _ensure() async {
    try {
      final data =
          await context.read<PurchaseRepository>().ensureVendorPortalInvite(widget.purchaseRequestId);
      if (!mounted) return;
      setState(() => _invite = data);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _rotate() async {
    try {
      final data =
          await context.read<PurchaseRepository>().rotateVendorPortalInvite(widget.purchaseRequestId);
      if (!mounted) return;
      setState(() => _invite = data);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invite link regenerated')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _email() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Email invite link'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Agency emails',
            hintText: 'a@x.com, b@y.com',
            border: OutlineInputBorder(),
          ),
          maxLines: 3,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Send')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final emails = ctrl.text
        .split(RegExp(r'[,;\s]+'))
        .map((e) => e.trim())
        .where((e) => e.contains('@'))
        .toList();
    if (emails.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter at least one email')),
      );
      return;
    }
    try {
      final res = await context.read<PurchaseRepository>().emailVendorPortalInvite(
            widget.purchaseRequestId,
            emails: emails,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Sent to ${res['sent']} recipient(s)')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const LinearProgressIndicator(minHeight: 2);
    }
    final enabled = _invite?['vendorPortalEnabled'] == true;
    final expired = _invite?['expired'] == true;
    final closedReason = _invite?['closedReason']?.toString();
    final link = _invite?['link']?.toString();
    final bg = !enabled
        ? const Color(0xFFF8FAFC)
        : expired
            ? const Color(0xFFFFF7ED)
            : const Color(0xFFEFF6FF);
    return Material(
      color: bg,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  expired ? Icons.link_off : Icons.link,
                  size: 18,
                  color: !enabled
                      ? Colors.grey
                      : expired
                          ? const Color(0xFFC2410C)
                          : const Color(0xFF1e3a5f),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    !enabled
                        ? 'Agency portal disabled — enable in Purchase → Settings'
                        : expired
                            ? 'Agency quotation link closed'
                            : 'Agency quotation link (unique for this PR)',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
                if (enabled && !expired)
                  TextButton(onPressed: _ensure, child: const Text('Generate')),
              ],
            ),
            if (expired && (closedReason?.isNotEmpty ?? false)) ...[
              const SizedBox(height: 4),
              Text(
                closedReason!,
                style: const TextStyle(fontSize: 12, color: Color(0xFF9A3412)),
              ),
            ],
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
            if (enabled && !expired && link != null && link.isNotEmpty) ...[
              const SizedBox(height: 6),
              SelectableText(link, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: link));
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Link copied')),
                      );
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('Copy'),
                  ),
                  if (_invite?['vendorPortalAutoEmail'] == true)
                    OutlinedButton.icon(
                      onPressed: _email,
                      icon: const Icon(Icons.mail_outline, size: 16),
                      label: const Text('Email agencies'),
                    ),
                  TextButton(onPressed: _rotate, child: const Text('Rotate link')),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _QuotationsTab extends StatelessWidget {
  const _QuotationsTab({
    required this.quotes,
    required this.hasSelected,
    required this.onAdd,
    required this.onEdit,
    required this.onSubmit,
    required this.onDelete,
    required this.onSelect,
    this.onPrintPo,
    this.onEditTerms,
  });

  final List<ErpPurchaseQuotation> quotes;
  final bool hasSelected;
  final VoidCallback onAdd;
  final ValueChanged<ErpPurchaseQuotation> onEdit;
  final ValueChanged<ErpPurchaseQuotation> onSubmit;
  final ValueChanged<ErpPurchaseQuotation> onDelete;
  final ValueChanged<ErpPurchaseQuotation>? onSelect;
  final ValueChanged<ErpPurchaseQuotation>? onPrintPo;
  final ValueChanged<ErpPurchaseQuotation>? onEditTerms;

  @override
  Widget build(BuildContext context) {
    if (quotes.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('No quotations yet. Add agency quotes against this PR.'),
            const SizedBox(height: 12),
            if (!hasSelected)
              FilledButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add),
                label: const Text('Add quotation'),
              ),
          ],
        ),
      );
    }
    final money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: quotes.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final q = quotes[i];
        final isDraft = q.status == 'DRAFT';
        final canDelete = q.status != 'SELECTED';
        final hasPo = q.purchaseOrderId != null;
        return Card(
          child: ListTile(
            title: Text(
              '${q.quotationNo} · ${q.vendorName}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              [
                q.status,
                money.format(q.displayFinal),
                if (q.gstMode == 'EXCLUSIVE') 'GST excl.',
                if (q.freightMode == 'EXCLUSIVE') 'Freight excl.',
                if (q.freightGstApplicable) 'GST on freight',
                if (q.deliveryDays != null) '${q.deliveryDays}d work',
                if (q.warrantyMonths != null) '${q.warrantyMonths}m warranty',
                if ((q.remarks ?? '').trim().isNotEmpty) 'Has remarks',
                if (q.rating != null) '★ ${q.rating}',
                if (q.purchaseOrderNo != null) 'PO ${q.purchaseOrderNo}',
              ].join(' · '),
            ),
            isThreeLine: true,
            trailing: Wrap(
              spacing: 4,
              children: [
                IconButton(
                  tooltip: 'Edit quotation & rates',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => onEdit(q),
                ),
                if (isDraft)
                  TextButton(onPressed: () => onSubmit(q), child: const Text('Submit')),
                if (canDelete)
                  IconButton(
                    tooltip: 'Delete',
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: () => onDelete(q),
                  ),
                if (hasPo) ...[
                  IconButton(
                    tooltip: 'Edit TnC',
                    icon: const Icon(Icons.article_outlined),
                    onPressed: onEditTerms == null ? null : () => onEditTerms!(q),
                  ),
                  IconButton(
                    tooltip: 'Print PO',
                    icon: const Icon(Icons.print_outlined),
                    onPressed: onPrintPo == null ? null : () => onPrintPo!(q),
                  ),
                ],
                if (!hasSelected && (q.status == 'DRAFT' || q.status == 'SUBMITTED'))
                  FilledButton(
                    onPressed: onSelect == null ? null : () => onSelect!(q),
                    child: const Text('Select'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ComparisonTab extends StatelessWidget {
  const _ComparisonTab({
    required this.sheet,
    required this.selecting,
    required this.onSelect,
    this.onEditQuotation,
    this.onEditLineRate,
    this.onPrintCs,
    this.onPrintPo,
    this.onEditTerms,
  });

  final ErpPurchaseComparisonSheet sheet;
  final bool selecting;
  final ValueChanged<ErpPurchaseQuotation>? onSelect;
  final ValueChanged<ErpPurchaseQuotation>? onEditQuotation;
  final void Function(ErpPurchaseQuotation quote, ErpPurchaseQuotationLine line)? onEditLineRate;
  final VoidCallback? onPrintCs;
  final VoidCallback? onPrintPo;
  final VoidCallback? onEditTerms;

  Color _statusColor(String status) {
    switch (status) {
      case 'SELECTED':
        return const Color(0xFF15803D);
      case 'REJECTED':
        return const Color(0xFFB91C1C);
      case 'SUBMITTED':
        return const Color(0xFF1D4ED8);
      default:
        return const Color(0xFF64748B);
    }
  }

  Widget _statusChip(String status) {
    final c = _statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Text(
        status,
        style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 0.3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final quotes = sheet.quotations;
    final money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final theme = Theme.of(context);
    if (quotes.isEmpty) {
      return const Center(child: Text('Add quotations to build the comparison sheet.'));
    }

    final lineKeys = <String>[];
    final lineMeta = <String, ({
      String name,
      String make,
      String uom,
      String qty,
      String? size,
      String? remark,
    })>{};
    final prRemarkById = {
      for (final l in sheet.purchaseRequest.lines)
        if (l.id != null && (l.displayRemark?.isNotEmpty ?? false))
          l.id!: l.displayRemark!,
    };
    final prSizeById = {
      for (final l in sheet.purchaseRequest.lines)
        if (l.id != null && ((l.size ?? l.sizeCode)?.trim().isNotEmpty ?? false))
          l.id!: (l.size ?? l.sizeCode)!.trim(),
    };
    final prMakeById = {
      for (final l in sheet.purchaseRequest.lines)
        if (l.id != null && (l.brand?.trim().isNotEmpty ?? false))
          l.id!: l.brand!.trim(),
    };
    final prUomById = {
      for (final l in sheet.purchaseRequest.lines)
        if (l.id != null && (l.unitCode?.trim().isNotEmpty ?? false))
          l.id!: l.unitCode!.trim(),
    };
    String fmtQty(double q) => q == q.truncateToDouble() ? q.toInt().toString() : q.toString();
    for (final q in quotes) {
      for (final l in q.lines) {
        final key = l.purchaseRequestLineId ?? '${l.itemName}|${l.materialId ?? ''}';
        if (!lineKeys.contains(key)) {
          lineKeys.add(key);
          final prId = l.purchaseRequestLineId;
          final remark = prId != null ? prRemarkById[prId] : null;
          final size = (l.size?.trim().isNotEmpty ?? false)
              ? l.size!.trim()
              : (prId != null ? prSizeById[prId] : null);
          final make = prId != null
              ? prMakeById[prId]
              : ((l.brand?.trim().isNotEmpty ?? false) ? l.brand!.trim() : null);
          final uom = (l.unitCode?.trim().isNotEmpty ?? false)
              ? l.unitCode!.trim()
              : (prId != null ? prUomById[prId] : null);
          lineMeta[key] = (
            name: l.itemName,
            make: make ?? '—',
            uom: uom ?? '—',
            qty: fmtQty(l.qty),
            size: size,
            remark: remark,
          );
        }
      }
    }

    int rankTierOf(String? rank) {
      if (rank == null || rank.isEmpty) return 0;
      final m = RegExp(r'^L(\d+)').firstMatch(rank);
      return m != null ? (int.tryParse(m.group(1)!) ?? 0) : 0;
    }

    var maxTier = 0;
    for (final q in quotes) {
      final t = rankTierOf(q.comparisonRank);
      if (t > maxTier) maxTier = t;
    }

    String formatRankLabel(String? rank) {
      if (rank == null || rank.isEmpty) return '—';
      final t = rankTierOf(rank);
      if (t == 1 && maxTier >= 2) return '$rank (Lowest)';
      if (t == maxTier && maxTier >= 2) return '$rank (Highest)';
      return rank;
    }

    Color rankColor(String? rank) {
      final t = rankTierOf(rank);
      if (t == 1) return const Color(0xFF15803D);
      if (t == maxTier && maxTier >= 2) return const Color(0xFFC2410C);
      return const Color(0xFF1E3A5F);
    }

    Widget rankBadge(String? rank) {
      if (rank == null || rank.isEmpty) return const SizedBox.shrink();
      final c = rankColor(rank);
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: c.withValues(alpha: 0.35)),
        ),
        child: Text(
          formatRankLabel(rank),
          style: TextStyle(
            color: c,
            fontWeight: FontWeight.w800,
            fontSize: 11,
          ),
        ),
      );
    }

    const colW = 208.0;
    const itemW = 200.0;
    const makeW = 100.0;
    const uomW = 64.0;
    const qtyW = 68.0;

    Widget moneyCell(
      String top, {
      String? brand,
      String? bottom,
      bool bold = false,
      Color? topColor,
      bool editable = false,
    }) {
      return SizedBox(
        width: colW,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (brand != null && brand.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  brand.trim(),
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.75),
                  ),
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (editable)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Icon(
                      Icons.edit_outlined,
                      size: 13,
                      color: theme.colorScheme.primary.withValues(alpha: 0.75),
                    ),
                  ),
                Flexible(
                  child: Text(
                    top,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                      fontSize: bold ? 14 : 13,
                      color: topColor,
                    ),
                  ),
                ),
              ],
            ),
            if (bottom != null && bottom.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  bottom,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    const navyColor = Color(0xFF212F3D);
    const goldColor = Color(0xFFC5A059);
    const softBandColor = Color(0xFFF8F1E3);
    const finalGreenColor = Color(0xFFE8F5E9);

    final pr = sheet.purchaseRequest;
    final prMeta = [
      'PR No.: ${pr.prNumber}',
      'Status: ${pr.status}',
      if (pr.projectName != null && pr.projectName!.trim().isNotEmpty)
        'Project: ${pr.projectName}',
    ].join('   |   ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: onPrintCs,
                icon: const Icon(Icons.print_outlined, size: 18),
                label: const Text('Print / Export CS'),
              ),
              if (onPrintPo != null)
                FilledButton.icon(
                  onPressed: onPrintPo,
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: const Text('Print PO'),
                ),
              if (onEditTerms != null)
                OutlinedButton.icon(
                  onPressed: onEditTerms,
                  icon: const Icon(Icons.article_outlined, size: 18),
                  label: const Text('Edit TnC'),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: navyColor,
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                child: const Text(
                  'COMPARISON SHEET',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              Container(
                color: goldColor,
                padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 12),
                child: Text(
                  prMeta,
                  style: const TextStyle(
                    color: Color(0xFF1E293B),
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            scrollDirection: Axis.horizontal,
            child: SingleChildScrollView(
              child: DataTable(
                headingRowHeight: onSelect != null ? 176 : 136,
                dataRowMinHeight: 52,
                dataRowMaxHeight: 96,
                columnSpacing: 16,
                horizontalMargin: 12,
                border: TableBorder.all(color: const Color(0xFFE0E0E0)),
                headingRowColor: const WidgetStatePropertyAll(navyColor),
                columns: [
                  const DataColumn(
                    label: SizedBox(
                      width: itemW,
                      child: Text(
                        'Item',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const DataColumn(
                    label: SizedBox(
                      width: makeW,
                      child: Text(
                        'Make',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const DataColumn(
                    label: SizedBox(
                      width: uomW,
                      child: Text(
                        'UOM',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const DataColumn(
                    numeric: true,
                    label: SizedBox(
                      width: qtyW,
                      child: Text(
                        'Qty',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  for (final q in quotes)
                    DataColumn(
                      label: SizedBox(
                        width: colW,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    [
                                      q.vendorName,
                                      if (q.contactPerson != null &&
                                          q.contactPerson!.trim().isNotEmpty &&
                                          !q.vendorName
                                              .toLowerCase()
                                              .contains(q.contactPerson!.toLowerCase()))
                                        q.contactPerson!,
                                      if (q.contactNumber != null &&
                                          q.contactNumber!.trim().isNotEmpty)
                                        q.contactNumber!,
                                    ].join(' - '),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12.5,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                if (onEditQuotation != null)
                                  IconButton(
                                    tooltip: 'Edit quotation & rates',
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 17,
                                      color: Colors.white,
                                    ),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                    onPressed: () => onEditQuotation!(q),
                                  ),
                              ],
                            ),
                            Text(
                              '(${q.quotationNo})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.white70,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: _statusChip(q.status),
                                ),
                                if (q.comparisonRank != null &&
                                    q.comparisonRank!.isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: rankBadge(q.comparisonRank),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              money.format(q.displayFinal),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                                color: goldColor,
                              ),
                            ),
                            if (onSelect != null &&
                                (q.status == 'DRAFT' || q.status == 'SUBMITTED')) ...[
                              const SizedBox(height: 6),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton(
                                  onPressed: selecting ? null : () => onSelect!(q),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: goldColor,
                                    foregroundColor: const Color(0xFF1E293B),
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                    minimumSize: const Size(0, 30),
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: Text(
                                    selecting ? 'Selecting…' : 'Select as winner',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
                rows: [
                  for (final key in lineKeys)
                    (() {
                      final ratesForKey = <double>[];
                      for (final q in quotes) {
                        for (final l in q.lines) {
                          final k = l.purchaseRequestLineId ??
                              '${l.itemName}|${l.materialId ?? ''}';
                          if (k == key && l.rate > 0) {
                            ratesForKey.add(l.rate);
                            break;
                          }
                        }
                      }
                      final minRate = ratesForKey.isEmpty
                          ? null
                          : ratesForKey.reduce(math.min);
                      final maxRate = ratesForKey.isEmpty
                          ? null
                          : ratesForKey.reduce(math.max);
                      final hasSpread =
                          minRate != null && maxRate != null && minRate != maxRate;

                      return DataRow(
                        cells: [
                          DataCell(
                            SizedBox(
                              width: itemW,
                              child: Builder(
                                builder: (_) {
                                  final meta = lineMeta[key];
                                  if (meta == null) return Text(key);
                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        meta.name,
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                      ),
                                      if (meta.size != null && meta.size!.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          'Size: ${meta.size}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                                          ),
                                        ),
                                      ],
                                      if (meta.remark != null) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          'Remark: ${meta.remark}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontStyle: FontStyle.italic,
                                            color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                                          ),
                                        ),
                                      ],
                                    ],
                                  );
                                },
                              ),
                            ),
                          ),
                          DataCell(
                            SizedBox(
                              width: makeW,
                              child: Text(
                                lineMeta[key]?.make ?? '—',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                          DataCell(
                            SizedBox(
                              width: uomW,
                              child: Text(
                                lineMeta[key]?.uom ?? '—',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                          DataCell(
                            SizedBox(
                              width: qtyW,
                              child: Text(
                                lineMeta[key]?.qty ?? '—',
                                textAlign: TextAlign.right,
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                              ),
                            ),
                          ),
                          for (final q in quotes)
                            DataCell(() {
                              ErpPurchaseQuotationLine? line;
                              for (final l in q.lines) {
                                final k = l.purchaseRequestLineId ??
                                    '${l.itemName}|${l.materialId ?? ''}';
                                if (k == key) {
                                  line = l;
                                  break;
                                }
                              }
                              if (line == null) {
                                return const SizedBox(
                                  width: colW,
                                  child: Text('—', textAlign: TextAlign.right),
                                );
                              }
                              Color? rateColor;
                              if (hasSpread && line.rate > 0) {
                                if (line.rate == minRate) {
                                  rateColor = const Color(0xFF15803D);
                                } else if (line.rate == maxRate) {
                                  rateColor = const Color(0xFFC2410C);
                                }
                              }
                              final cell = moneyCell(
                                money.format(line.rate),
                                brand: line.brand,
                                bottom: 'Amt ${money.format(line.amount)}',
                                topColor: rateColor,
                                editable: onEditLineRate != null,
                              );
                              if (onEditLineRate == null) return cell;
                              return InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => onEditLineRate!(q, line!),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 4),
                                  child: cell,
                                ),
                              );
                            }()),
                        ],
                      );
                    })(),
                  DataRow(
                    color: const WidgetStatePropertyAll(softBandColor),
                    cells: [
                      const DataCell(
                        SizedBox(
                          width: itemW,
                          child: Text('Subtotal', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ),
                      DataCell.empty,
                      DataCell.empty,
                      DataCell.empty,
                      for (final q in quotes)
                        DataCell(moneyCell(money.format(q.totalAmount), bold: true)),
                    ],
                  ),
                  DataRow(
                    color: const WidgetStatePropertyAll(softBandColor),
                    cells: [
                      const DataCell(SizedBox(width: itemW, child: Text('GST', style: TextStyle(fontWeight: FontWeight.w700)))),
                      DataCell.empty,
                      DataCell.empty,
                      DataCell.empty,
                      for (final q in quotes)
                        DataCell(() {
                          if (q.gstMode != 'EXCLUSIVE') {
                            return moneyCell('Inclusive');
                          }
                          if (q.gstTaxType == 'IGST') {
                            return moneyCell(
                              money.format(q.igstAmount),
                              bottom: 'IGST ${q.igstRate ?? 0}%',
                            );
                          }
                          return moneyCell(
                            money.format((q.cgstAmount) + (q.sgstAmount)),
                            bottom:
                                'CGST ${q.cgstRate ?? 0}% · SGST ${q.sgstRate ?? 0}%',
                          );
                        }()),
                    ],
                  ),
                  DataRow(
                    color: const WidgetStatePropertyAll(softBandColor),
                    cells: [
                      const DataCell(SizedBox(width: itemW, child: Text('Freight', style: TextStyle(fontWeight: FontWeight.w700)))),
                      DataCell.empty,
                      DataCell.empty,
                      DataCell.empty,
                      for (final q in quotes)
                        DataCell(
                          q.freightMode == 'EXCLUSIVE'
                              ? moneyCell(
                                  money.format(q.freightAmount),
                                  bottom: q.freightGstApplicable ? 'Extra · GST on freight' : 'Extra',
                                )
                              : moneyCell('Inclusive'),
                        ),
                    ],
                  ),
                  DataRow(
                    color: const WidgetStatePropertyAll(finalGreenColor),
                    cells: [
                      const DataCell(
                        SizedBox(
                          width: itemW,
                          child: Text(
                            'Final amount',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      DataCell.empty,
                      DataCell.empty,
                      DataCell.empty,
                      for (final q in quotes)
                        DataCell(moneyCell(money.format(q.displayFinal), bold: true)),
                    ],
                  ),
                  DataRow(
                    cells: [
                      const DataCell(SizedBox(width: itemW, child: Text('Email', style: TextStyle(fontWeight: FontWeight.w600)))),
                      DataCell.empty,
                      DataCell.empty,
                      DataCell.empty,
                      for (final q in quotes)
                        DataCell(
                          SizedBox(
                            width: colW,
                            child: Text(q.contactEmail ?? '—', textAlign: TextAlign.right),
                          ),
                        ),
                    ],
                  ),
                  DataRow(
                    cells: [
                      const DataCell(SizedBox(width: itemW, child: Text('Address', style: TextStyle(fontWeight: FontWeight.w600)))),
                      DataCell.empty,
                      DataCell.empty,
                      DataCell.empty,
                      for (final q in quotes)
                        DataCell(
                          SizedBox(
                            width: colW,
                            child: Text(
                              (q.resolvedAddress ?? q.address ?? '').trim().isNotEmpty
                                  ? (q.resolvedAddress ?? q.address)!
                                  : '—',
                              textAlign: TextAlign.right,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                    ],
                  ),
                  DataRow(
                    cells: [
                      const DataCell(SizedBox(width: itemW, child: Text('GST No.', style: TextStyle(fontWeight: FontWeight.w600)))),
                      DataCell.empty,
                      DataCell.empty,
                      DataCell.empty,
                      for (final q in quotes)
                        DataCell(
                          SizedBox(
                            width: colW,
                            child: Text(q.gstNo ?? '—', textAlign: TextAlign.right),
                          ),
                        ),
                    ],
                  ),
                  DataRow(
                    cells: [
                      const DataCell(SizedBox(width: itemW, child: Text('PAN', style: TextStyle(fontWeight: FontWeight.w600)))),
                      DataCell.empty,
                      DataCell.empty,
                      DataCell.empty,
                      for (final q in quotes)
                        DataCell(
                          SizedBox(
                            width: colW,
                            child: Text(q.panNo ?? '—', textAlign: TextAlign.right),
                          ),
                        ),
                    ],
                  ),
                  DataRow(
                    cells: [
                      const DataCell(SizedBox(width: itemW, child: Text('Payment terms', style: TextStyle(fontWeight: FontWeight.w600)))),
                      DataCell.empty,
                      DataCell.empty,
                      DataCell.empty,
                      for (final q in quotes)
                        DataCell(
                          SizedBox(
                            width: colW,
                            child: Text(q.paymentTerms ?? '—', textAlign: TextAlign.right),
                          ),
                        ),
                    ],
                  ),
                  DataRow(
                    cells: [
                      const DataCell(
                        SizedBox(
                          width: itemW,
                          child: Text('Delivery Day(s) / Work Period'),
                        ),
                      ),
                      DataCell.empty,
                      DataCell.empty,
                      DataCell.empty,
                      for (final q in quotes)
                        DataCell(
                          SizedBox(
                            width: colW,
                            child: Text(
                              q.deliveryDays?.toString() ?? '—',
                              textAlign: TextAlign.right,
                            ),
                          ),
                        ),
                    ],
                  ),
                  DataRow(
                    cells: [
                      const DataCell(SizedBox(width: itemW, child: Text('Warranty (months)'))),
                      DataCell.empty,
                      DataCell.empty,
                      DataCell.empty,
                      for (final q in quotes)
                        DataCell(
                          SizedBox(
                            width: colW,
                            child: Text(
                              q.warrantyMonths?.toString() ?? '—',
                              textAlign: TextAlign.right,
                            ),
                          ),
                        ),
                    ],
                  ),
                  DataRow(
                    cells: [
                      const DataCell(SizedBox(width: itemW, child: Text('Vendor remarks'))),
                      DataCell.empty,
                      DataCell.empty,
                      DataCell.empty,
                      for (final q in quotes)
                        DataCell(
                          SizedBox(
                            width: colW,
                            child: Text(
                              (q.remarks != null && q.remarks!.trim().isNotEmpty)
                                  ? q.remarks!
                                  : '—',
                              textAlign: TextAlign.right,
                            ),
                          ),
                        ),
                    ],
                  ),
                  DataRow(
                    cells: [
                      const DataCell(SizedBox(width: itemW, child: Text('Status', style: TextStyle(fontWeight: FontWeight.w600)))),
                      DataCell.empty,
                      DataCell.empty,
                      DataCell.empty,
                      for (final q in quotes)
                        DataCell(
                          SizedBox(
                            width: colW,
                            child: Text(q.status, textAlign: TextAlign.right),
                          ),
                        ),
                    ],
                  ),
                  DataRow(
                    color: const WidgetStatePropertyAll(softBandColor),
                    cells: [
                      const DataCell(SizedBox(width: itemW, child: Text('CS Rank', style: TextStyle(fontWeight: FontWeight.w800)))),
                      DataCell.empty,
                      DataCell.empty,
                      DataCell.empty,
                      for (final q in quotes)
                        DataCell(
                          SizedBox(
                            width: colW,
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: Text(
                                formatRankLabel(q.comparisonRank),
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: (q.comparisonRank != null &&
                                          q.comparisonRank!.isNotEmpty)
                                      ? rankColor(q.comparisonRank)
                                      : null,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _QuotationEditorDialog extends StatefulWidget {
  const _QuotationEditorDialog({
    required this.purchaseRequest,
    this.existing,
  });

  final ErpPurchaseRequest purchaseRequest;
  final ErpPurchaseQuotation? existing;

  @override
  State<_QuotationEditorDialog> createState() => _QuotationEditorDialogState();
}

class _QuotationEditorDialogState extends State<_QuotationEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameCtrl;
  late TextEditingController _addressCtrl;
  late TextEditingController _gstCtrl;
  late TextEditingController _panCtrl;
  late TextEditingController _remarksCtrl;
  late TextEditingController _cgstRateCtrl;
  late TextEditingController _sgstRateCtrl;
  late TextEditingController _igstRateCtrl;
  late TextEditingController _freightAmtCtrl;
  late TextEditingController _deliveryCtrl;
  late TextEditingController _warrantyCtrl;
  late TextEditingController _ratingCtrl;
  String? _vendorId;
  String? _vendorStateCode;
  String _gstMode = 'INCLUSIVE';
  String _gstTaxType = 'CGST_SGST'; // CGST_SGST | IGST
  String _freightMode = 'INCLUSIVE';
  bool _freightGstApplicable = false;
  late TextEditingController _paymentTermsCtrl;
  List<ErpContractor> _vendors = [];
  late List<ErpPurchaseQuotationLine> _lines;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.vendorName ?? '');
    _addressCtrl = TextEditingController(text: e?.address ?? '');
    _gstCtrl = TextEditingController(text: e?.gstNo ?? '');
    _panCtrl = TextEditingController(text: e?.panNo ?? '');
    _remarksCtrl = TextEditingController(text: e?.remarks ?? '');
    _gstMode = e?.gstMode ?? 'INCLUSIVE';
    _gstTaxType = e?.gstTaxType == 'IGST' ? 'IGST' : 'CGST_SGST';
    _vendorStateCode = e?.vendorStateCode;
    _freightMode = e?.freightMode ?? 'INCLUSIVE';
    _freightGstApplicable = e?.freightGstApplicable ?? false;
    _paymentTermsCtrl = TextEditingController(text: e?.paymentTerms ?? '');
    _cgstRateCtrl = TextEditingController(
      text: e?.cgstRate != null && e!.cgstRate! > 0 ? e.cgstRate!.toString() : '2.5',
    );
    _sgstRateCtrl = TextEditingController(
      text: e?.sgstRate != null && e!.sgstRate! > 0 ? e.sgstRate!.toString() : '2.5',
    );
    _igstRateCtrl = TextEditingController(
      text: e?.igstRate != null && e!.igstRate! > 0 ? e.igstRate!.toString() : '5',
    );
    _freightAmtCtrl = TextEditingController(
      text: e != null && e.freightAmount > 0 ? e.freightAmount.toString() : '',
    );
    _deliveryCtrl = TextEditingController(
      text: e?.deliveryDays != null ? e!.deliveryDays!.toString() : '',
    );
    _warrantyCtrl = TextEditingController(
      text: e?.warrantyMonths != null ? e!.warrantyMonths!.toString() : '',
    );
    _ratingCtrl = TextEditingController(
      text: e?.rating != null ? e!.rating!.toString() : '',
    );
    _vendorId = e?.vendorId;
    if (e != null && e.lines.isNotEmpty) {
      _lines = List.of(e.lines);
    } else {
      _lines = widget.purchaseRequest.lines
          .map(
            (l) => ErpPurchaseQuotationLine(
              purchaseRequestLineId: l.id,
              materialId: l.materialId,
              itemCode: l.itemCode,
              brand: l.brand,
              itemName: l.itemName,
              unitCode: l.unitCode,
              size: l.size,
              qty: l.qty,
              rate: 0,
              amount: 0,
            ),
          )
          .toList();
    }
    _loadVendors();
  }

  Future<void> _loadVendors() async {
    try {
      final list = await context.read<WorkOrderRepository>().listContractors();
      if (mounted) setState(() => _vendors = list);
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addressCtrl.dispose();
    _gstCtrl.dispose();
    _panCtrl.dispose();
    _remarksCtrl.dispose();
    _cgstRateCtrl.dispose();
    _sgstRateCtrl.dispose();
    _igstRateCtrl.dispose();
    _freightAmtCtrl.dispose();
    _deliveryCtrl.dispose();
    _warrantyCtrl.dispose();
    _ratingCtrl.dispose();
    _paymentTermsCtrl.dispose();
    super.dispose();
  }

  double get _subtotal => _lines.fold(0.0, (s, l) => s + l.amount);

  double get _cgstRate => double.tryParse(_cgstRateCtrl.text.trim()) ?? 0;
  double get _sgstRate => double.tryParse(_sgstRateCtrl.text.trim()) ?? 0;
  double get _igstRate => double.tryParse(_igstRateCtrl.text.trim()) ?? 0;
  double get _freightAmt => double.tryParse(_freightAmtCtrl.text.trim()) ?? 0;

  bool get _gstOnFreight =>
      _gstMode == 'EXCLUSIVE' && _freightMode == 'EXCLUSIVE' && _freightGstApplicable;
  double get _freightAdd => _freightMode == 'EXCLUSIVE' ? _freightAmt : 0;
  double get _taxableBase =>
      _gstOnFreight ? double.parse((_subtotal + _freightAdd).toStringAsFixed(2)) : _subtotal;
  double get _cgstAmount =>
      _gstMode == 'EXCLUSIVE' && _gstTaxType == 'CGST_SGST'
          ? double.parse(((_taxableBase * _cgstRate) / 100).toStringAsFixed(2))
          : 0;
  double get _sgstAmount =>
      _gstMode == 'EXCLUSIVE' && _gstTaxType == 'CGST_SGST'
          ? double.parse(((_taxableBase * _sgstRate) / 100).toStringAsFixed(2))
          : 0;
  double get _igstAmount =>
      _gstMode == 'EXCLUSIVE' && _gstTaxType == 'IGST'
          ? double.parse(((_taxableBase * _igstRate) / 100).toStringAsFixed(2))
          : 0;
  double get _finalAmount => _gstOnFreight
      ? double.parse((_taxableBase + _cgstAmount + _sgstAmount + _igstAmount).toStringAsFixed(2))
      : double.parse((_subtotal + _cgstAmount + _sgstAmount + _igstAmount + _freightAdd)
          .toStringAsFixed(2));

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
    try {
      final detail = await context.read<WorkOrderRepository>().getContractor(id);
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
          ].where((x) => x != null && x.trim().isNotEmpty).join(', ');
          if (addr.isNotEmpty) _addressCtrl.text = addr;
          _setTaxTypeFromState(loc.stateCode);
        }
      });
    } catch (_) {}
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_nameCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Agency / company name is required');
      return;
    }
    if (_gstMode == 'EXCLUSIVE' &&
        _gstTaxType == 'CGST_SGST' &&
        _cgstRate <= 0 &&
        _sgstRate <= 0) {
      setState(() => _error = 'Enter CGST and/or SGST % for exclusive GST');
      return;
    }
    if (_gstMode == 'EXCLUSIVE' && _gstTaxType == 'IGST' && _igstRate <= 0) {
      setState(() => _error = 'Enter IGST % for exclusive GST');
      return;
    }
    if (_freightMode == 'EXCLUSIVE' && _freightAmt < 0) {
      setState(() => _error = 'Freight amount cannot be negative');
      return;
    }
    for (final line in _lines) {
      if ((line.brand ?? '').trim().isEmpty) {
        setState(() => _error = 'Enter brand for ${line.itemName}');
        return;
      }
      if (line.rate <= 0) {
        setState(() => _error = 'Enter rate for ${line.itemName}');
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final body = {
        'vendorId': _vendorId,
        'vendorName': _nameCtrl.text.trim(),
        'address': _addressCtrl.text.trim().isEmpty ? null : _addressCtrl.text.trim(),
        'gstNo': _gstCtrl.text.trim().isEmpty ? null : _gstCtrl.text.trim(),
        'panNo': _panCtrl.text.trim().isEmpty ? null : _panCtrl.text.trim(),
        'remarks': _remarksCtrl.text.trim().isEmpty ? null : _remarksCtrl.text.trim(),
        'gstMode': _gstMode,
        'gstTaxType': _gstMode == 'EXCLUSIVE' ? _gstTaxType : null,
        'vendorStateCode': _vendorStateCode,
        'cgstRate': _gstMode == 'EXCLUSIVE' && _gstTaxType == 'CGST_SGST' ? _cgstRate : null,
        'sgstRate': _gstMode == 'EXCLUSIVE' && _gstTaxType == 'CGST_SGST' ? _sgstRate : null,
        'igstRate': _gstMode == 'EXCLUSIVE' && _gstTaxType == 'IGST' ? _igstRate : null,
        'freightMode': _freightMode,
        'freightAmount': _freightAmt,
        'freightGstApplicable': _freightMode == 'EXCLUSIVE' ? _freightGstApplicable : false,
        'paymentTerms':
            _paymentTermsCtrl.text.trim().isEmpty ? null : _paymentTermsCtrl.text.trim(),
        'deliveryDays':
            _deliveryCtrl.text.trim().isEmpty ? null : int.tryParse(_deliveryCtrl.text.trim()),
        'warrantyMonths':
            _warrantyCtrl.text.trim().isEmpty ? null : int.tryParse(_warrantyCtrl.text.trim()),
        'rating':
            _ratingCtrl.text.trim().isEmpty ? null : double.tryParse(_ratingCtrl.text.trim()),
        'lines': _lines.map((l) => l.toJson()).toList(),
      };
      final repo = context.read<PurchaseRepository>();
      if (widget.existing == null) {
        await repo.createQuotation(widget.purchaseRequest.id, body);
      } else {
        await repo.updateQuotation(widget.existing!.id, body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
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
  }) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      child: Row(
        children: [
          ChoiceChip(
            label: const Text('Inclusive'),
            selected: value == 'INCLUSIVE',
            onSelected: (_) => onChanged('INCLUSIVE'),
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('Exclusive'),
            selected: value == 'EXCLUSIVE',
            onSelected: (_) => onChanged('EXCLUSIVE'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final money = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    return AlertDialog(
      title: Text(widget.existing == null ? 'Add quotation' : 'Edit quotation'),
      content: SizedBox(
        width: math.min(680.0, MediaQuery.of(context).size.width - 32),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'PR ${widget.purchaseRequest.prNumber} — items & qty from request; enter rates.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                VendorDropdownWithCreate(
                  value: _vendorId,
                  vendors: _vendors,
                  includeNullOption: true,
                  nullLabel: 'Select agency (optional)',
                  decoration: const InputDecoration(
                    labelText: 'Agency (from master)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: _onVendorPicked,
                  onVendorCreated: (created) {
                    setState(() {
                      _vendors = [..._vendors, created];
                      _vendorId = created.id;
                      _nameCtrl.text = created.name;
                    });
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Company name *',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _addressCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Address',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 2,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _gstCtrl,
                        decoration: const InputDecoration(
                          labelText: 'GST No.',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _panCtrl,
                        decoration: const InputDecoration(
                          labelText: 'PAN',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text('Lines', style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                for (var i = 0; i < _lines.length; i++) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _lines[i].itemName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            [
                              if (_lines[i].size != null && _lines[i].size!.trim().isNotEmpty)
                                'Size: ${_lines[i].size}',
                              'Qty ${_lines[i].qty}${_lines[i].unitCode != null ? ' ${_lines[i].unitCode}' : ''}',
                            ].join(' · '),
                            style: const TextStyle(fontSize: 12),
                          ),
                          Builder(builder: (_) {
                            final prLine = widget.purchaseRequest.lines
                                .where((l) => l.id == _lines[i].purchaseRequestLineId)
                                .firstOrNull;
                            final remark = prLine?.displayRemark;
                            if (remark == null || remark.isEmpty) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                'Remark: $remark',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.teal.shade800,
                                ),
                              ),
                            );
                          }),
                          const SizedBox(height: 8),
                          TextFormField(
                            initialValue: _lines[i].brand ?? '',
                            decoration: const InputDecoration(
                              labelText: 'Brand *',
                              hintText: 'Brand / make quoted',
                              border: OutlineInputBorder(),
                            ),
                            textCapitalization: TextCapitalization.words,
                            onChanged: (v) {
                              setState(() => _lines[i] = _lines[i].copyWith(brand: v));
                            },
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            initialValue: _lines[i].rate == 0 ? '' : _lines[i].rate.toString(),
                            decoration: InputDecoration(
                              labelText: 'Rate *',
                              border: const OutlineInputBorder(),
                              helperText: 'Amount: ${money.format(_lines[i].amount)}',
                            ),
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                            ],
                            onChanged: (v) {
                              final rate = double.tryParse(v) ?? 0;
                              setState(() => _lines[i] = _lines[i].copyWith(rate: rate));
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'Subtotal: ${money.format(_subtotal)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 16),
                const Text('GST', style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                _modeToggle(
                  label: 'GST (Inclusive / Exclusive)',
                  value: _gstMode,
                  onChanged: (v) => setState(() => _gstMode = v),
                ),
                if (_gstMode == 'EXCLUSIVE') ...[
                  const SizedBox(height: 10),
                  InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Tax type',
                      border: OutlineInputBorder(),
                      helperText:
                          'Gujarat agency → CGST + SGST; outside Gujarat → IGST (auto from agency state)',
                    ),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('CGST'),
                          selected: _gstTaxType == 'CGST_SGST',
                          onSelected: (_) => setState(() => _gstTaxType = 'CGST_SGST'),
                        ),
                        ChoiceChip(
                          label: const Text('SGST'),
                          selected: _gstTaxType == 'CGST_SGST',
                          onSelected: (_) => setState(() => _gstTaxType = 'CGST_SGST'),
                        ),
                        ChoiceChip(
                          label: const Text('IGST'),
                          selected: _gstTaxType == 'IGST',
                          onSelected: (_) => setState(() => _gstTaxType = 'IGST'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_gstTaxType == 'CGST_SGST')
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _cgstRateCtrl,
                            decoration: InputDecoration(
                              labelText: 'CGST %',
                              border: const OutlineInputBorder(),
                              helperText: 'Amt: ${money.format(_cgstAmount)}',
                            ),
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                            ],
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: _sgstRateCtrl,
                            decoration: InputDecoration(
                              labelText: 'SGST %',
                              border: const OutlineInputBorder(),
                              helperText: 'Amt: ${money.format(_sgstAmount)}',
                            ),
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                            ],
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                      ],
                    )
                  else
                    TextFormField(
                      controller: _igstRateCtrl,
                      decoration: InputDecoration(
                        labelText: 'IGST %',
                        border: const OutlineInputBorder(),
                        helperText: 'Amt: ${money.format(_igstAmount)}',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      ],
                      onChanged: (_) => setState(() {}),
                    ),
                ],
                const SizedBox(height: 16),
                const Text('Freight', style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                _modeToggle(
                  label: 'Freight (Inclusive / Exclusive)',
                  value: _freightMode,
                  onChanged: (v) => setState(() => _freightMode = v),
                ),
                if (_freightMode == 'EXCLUSIVE') ...[
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _freightAmtCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Freight amount',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                    ],
                    onChanged: (_) => setState(() {}),
                  ),
                  if (_gstMode == 'EXCLUSIVE') ...[
                    const SizedBox(height: 10),
                    const Text('GST on freight', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Do not add GST on freight'),
                          selected: !_freightGstApplicable,
                          onSelected: (_) => setState(() => _freightGstApplicable = false),
                        ),
                        ChoiceChip(
                          label: const Text('Add GST on freight'),
                          selected: _freightGstApplicable,
                          onSelected: (_) => setState(() => _freightGstApplicable = true),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        _freightGstApplicable
                            ? 'GST calculated on (subtotal + freight)'
                            : 'GST on subtotal only, then freight added',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 16),
                TextFormField(
                  controller: _paymentTermsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Payment terms',
                    hintText: 'Enter payment terms (free text)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _deliveryCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Delivery Day(s) / Work Period',
                          border: OutlineInputBorder(),
                        ),
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _ratingCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Rating (optional)',
                    hintText: '0 – 5',
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Subtotal: ${money.format(_subtotal)}'),
                      if (_freightMode == 'EXCLUSIVE')
                        Text('Freight: ${money.format(_freightAdd)}'),
                      if (_gstOnFreight)
                        Text('Taxable (subtotal + freight): ${money.format(_taxableBase)}'),
                      if (_gstMode == 'EXCLUSIVE' && _gstTaxType == 'CGST_SGST') ...[
                        Text('CGST: ${money.format(_cgstAmount)}'),
                        Text('SGST: ${money.format(_sgstAmount)}'),
                      ],
                      if (_gstMode == 'EXCLUSIVE' && _gstTaxType == 'IGST')
                        Text('IGST: ${money.format(_igstAmount)}'),
                      const SizedBox(height: 4),
                      Text(
                        'Final amount: ${money.format(_finalAmount)}',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _remarksCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Remarks',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 3,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!, style: const TextStyle(color: Colors.red)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save'),
        ),
      ],
    );
  }
}

