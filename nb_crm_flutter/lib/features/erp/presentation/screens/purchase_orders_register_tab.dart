import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../core/utils/open_url.dart';
import '../../../../core/utils/platform_file_picker.dart';
import '../../../auth/domain/permissions.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/purchase_repository.dart';
import '../../domain/purchase_models.dart';

class PurchaseOrdersRegisterTab extends StatefulWidget {
  const PurchaseOrdersRegisterTab({super.key});

  @override
  State<PurchaseOrdersRegisterTab> createState() => PurchaseOrdersRegisterTabState();
}

class PurchaseOrdersRegisterTabState extends State<PurchaseOrdersRegisterTab> {
  ErpPoRegister? _register;
  bool _loading = true;
  String? _error;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final register = await context.read<PurchaseRepository>().listPurchaseOrderRegister();
      if (!mounted) return;
      setState(() {
        _register = register;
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

  Future<void> silentReload() async {
    try {
      final register = await context.read<PurchaseRepository>().listPurchaseOrderRegister();
      if (!mounted) return;
      setState(() => _register = register);
    } catch (_) {}
  }

  bool get _canWrite {
    final auth = context.read<AuthBloc>().state;
    return Permissions.canWritePurchase(auth.permissions, auth.user?.role) ||
        Permissions.canApprovePurchase(auth.permissions, auth.user?.role);
  }

  Future<void> _upload() async {
    final picked = await pickFileFromDevice(
      imagesOnly: false,
      extensions: const ['pdf', 'xls', 'xlsx'],
    );
    if (picked == null || !mounted) return;

    final poCtrl = TextEditingController();
    final vendorCtrl = TextEditingController();
    final remarksCtrl = TextEditingController();
    DateTime orderDate = DateTime.now();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            return AlertDialog(
              title: const Text('Upload old PO'),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(picked.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: poCtrl,
                      decoration: const InputDecoration(
                        labelText: 'PO number (optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: vendorCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Vendor (optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: () async {
                        final pickedDate = await showDatePicker(
                          context: ctx,
                          initialDate: orderDate,
                          firstDate: DateTime(1990),
                          lastDate: DateTime.now().add(const Duration(days: 365)),
                        );
                        if (pickedDate != null) setLocal(() => orderDate = pickedDate);
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'PO date',
                          border: OutlineInputBorder(),
                        ),
                        child: Text(DateFormat('dd/MM/yyyy').format(orderDate)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: remarksCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Remarks (optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Upload')),
              ],
            );
          },
        );
      },
    );

    final poNumber = poCtrl.text;
    final vendorName = vendorCtrl.text;
    final remarks = remarksCtrl.text;
    poCtrl.dispose();
    vendorCtrl.dispose();
    remarksCtrl.dispose();
    if (confirmed != true || !mounted) return;

    setState(() => _uploading = true);
    try {
      await context.read<PurchaseRepository>().uploadHistoricalPurchaseOrder(
            bytes: picked.bytes,
            filename: picked.name,
            poNumber: poNumber,
            vendorName: vendorName,
            orderDate: DateFormat('yyyy-MM-dd').format(orderDate),
            remarks: remarks,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Old PO uploaded')),
      );
      await reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _openSystemPo(ErpPoRegisterItem po) async {
    final format = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: const Text('Download PDF'),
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
    try {
      final repo = context.read<PurchaseRepository>();
      final bytes = format == 'pdf'
          ? await repo.exportPurchaseOrderPdf(po.id)
          : await repo.exportPurchaseOrderExcel(po.id);
      final safe = po.displayNumber.replaceAll(RegExp(r'[^\w.-]+'), '_');
      await downloadBytes(
        bytes,
        'PO_$safe.${format == 'pdf' ? 'pdf' : 'xlsx'}',
        mimeType: format == 'pdf'
            ? 'application/pdf'
            : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _openUploaded(ErpPoRegisterItem po) async {
    final url = po.fileUrl?.trim();
    if (url == null || url.isEmpty) return;
    final ok = await openExternalUrl(url);
    if (!ok && mounted) {
      await downloadUrl(url, po.fileName ?? 'purchase-order');
    }
  }

  Future<void> _deleteUploaded(ErpPoRegisterItem po) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove uploaded PO?'),
        content: Text(po.displayNumber),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await context.read<PurchaseRepository>().deleteUploadedPurchaseOrder(po.id);
      await reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: reload, child: const Text('Retry')),
          ],
        ),
      );
    }

    final system = _register?.system ?? const <ErpPoRegisterItem>[];
    final uploaded = _register?.uploaded ?? const <ErpPoRegisterItem>[];
    final canWrite = _canWrite;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'All purchase orders',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ),
            if (canWrite)
              FilledButton.icon(
                onPressed: _uploading ? null : _upload,
                icon: _uploading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.upload_file),
                label: const Text('Upload old PO'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'Uploaded Excel/PDF POs and system-generated POs are listed together.',
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 16),
        _SectionHeader(
          title: 'Uploaded',
          count: uploaded.length,
        ),
        const SizedBox(height: 8),
        if (uploaded.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text('No uploaded purchase orders yet.'),
          )
        else
          ...uploaded.map(
            (po) => Card(
              child: ListTile(
                leading: Icon(
                  (po.fileName ?? '').toLowerCase().endsWith('.pdf')
                      ? Icons.picture_as_pdf_outlined
                      : Icons.table_view_outlined,
                ),
                title: Text(po.displayNumber, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(_uploadedSubtitle(po)),
                onTap: () => _openUploaded(po),
                trailing: canWrite
                    ? IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _deleteUploaded(po),
                      )
                    : const Icon(Icons.open_in_new),
              ),
            ),
          ),
        const SizedBox(height: 16),
        _SectionHeader(
          title: 'System generated',
          count: system.length,
        ),
        const SizedBox(height: 8),
        if (system.isEmpty)
          const Text('No system-generated purchase orders yet.')
        else
          ..._groupedSystem(system),
      ],
    );
  }

  String _uploadedSubtitle(ErpPoRegisterItem po) {
    final parts = <String>[
      if (po.orderDate != null) DateFormat('dd/MM/yyyy').format(po.orderDate!),
      if ((po.vendorName ?? '').trim().isNotEmpty) po.vendorName!.trim(),
      if ((po.fileName ?? '').trim().isNotEmpty) po.fileName!.trim(),
      if ((po.remarks ?? '').trim().isNotEmpty) po.remarks!.trim(),
    ];
    return parts.isEmpty ? 'Uploaded document' : parts.join(' · ');
  }

  List<Widget> _groupedSystem(List<ErpPoRegisterItem> items) {
    final byYear = <int, Map<int, Map<int, List<ErpPoRegisterItem>>>>{};
    for (final po in items) {
      final d = po.orderDate ?? po.createdAt ?? DateTime.now();
      byYear.putIfAbsent(d.year, () => {});
      byYear[d.year]!.putIfAbsent(d.month, () => {});
      byYear[d.year]![d.month]!.putIfAbsent(d.day, () => []);
      byYear[d.year]![d.month]![d.day]!.add(po);
    }
    final years = byYear.keys.toList()..sort((a, b) => b.compareTo(a));
    final widgets = <Widget>[];
    for (final year in years) {
      final months = byYear[year]!.keys.toList()..sort((a, b) => b.compareTo(a));
      widgets.add(
        ExpansionTile(
          initiallyExpanded: year == years.first,
          title: Text('$year', style: const TextStyle(fontWeight: FontWeight.w800)),
          children: [
            for (final month in months)
              ExpansionTile(
                initiallyExpanded: year == years.first && month == months.first,
                title: Text(
                  DateFormat('MMMM').format(DateTime(year, month)),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                children: [
                  for (final day in (byYear[year]![month]!.keys.toList()..sort((a, b) => b.compareTo(a))))
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6, top: 4),
                            child: Text(
                              DateFormat('dd MMM yyyy').format(DateTime(year, month, day)),
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          for (final po in byYear[year]![month]![day]!)
                            Card(
                              child: ListTile(
                                title: Text(
                                  po.displayNumber,
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                subtitle: Text(
                                  [
                                    if ((po.vendorName ?? '').trim().isNotEmpty) po.vendorName!.trim(),
                                    if ((po.projectName ?? '').trim().isNotEmpty) po.projectName!.trim(),
                                    if ((po.status ?? '').trim().isNotEmpty) po.status!.trim(),
                                    if (po.totalAmount != null)
                                      '₹${po.totalAmount!.toStringAsFixed(2)}',
                                  ].join(' · '),
                                ),
                                trailing: const Icon(Icons.download_outlined),
                                onTap: () => _openSystemPo(po),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      );
    }
    return widgets;
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        const SizedBox(width: 8),
        Chip(
          visualDensity: VisualDensity.compact,
          label: Text('$count'),
        ),
      ],
    );
  }
}
