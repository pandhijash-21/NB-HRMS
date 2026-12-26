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
  String? _downloadingId;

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

  Future<void> _downloadUploaded(ErpPoRegisterItem po) async {
    if (_downloadingId != null) return;
    setState(() => _downloadingId = po.id);
    try {
      final file = await context.read<PurchaseRepository>().downloadUploadedPurchaseOrder(
            po.id,
            fallbackFileName: po.fileName,
            fallbackMimeType: po.mimeType,
          );
      await downloadBytes(file.bytes, file.fileName, mimeType: file.mimeType);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _downloadingId = null);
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
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF212F3D),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Purchase order register',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Uploaded Excel/PDF files download with the original name. System POs stay grouped by date.',
                      style: TextStyle(color: Color(0xFFD6DEE8), fontSize: 13),
                    ),
                  ],
                ),
              ),
              if (canWrite)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFC5A059),
                    foregroundColor: const Color(0xFF212F3D),
                  ),
                  onPressed: _uploading ? null : _upload,
                  icon: _uploading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upload_file),
                  label: const Text('Upload old PO'),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _StatChip(label: 'Uploaded', value: '${uploaded.length}', color: const Color(0xFF1D4ED8)),
            _StatChip(label: 'System generated', value: '${system.length}', color: const Color(0xFF0F766E)),
            _StatChip(
              label: 'Total',
              value: '${uploaded.length + system.length}',
              color: const Color(0xFF212F3D),
            ),
          ],
        ),
        const SizedBox(height: 20),
        _SectionHeader(title: 'Uploaded files', count: uploaded.length),
        const SizedBox(height: 8),
        if (uploaded.isEmpty)
          const _EmptyState(
            icon: Icons.folder_open_outlined,
            text: 'No uploaded purchase orders yet. Use Upload old PO to add Excel or PDF files.',
          )
        else
          ..._groupedUploaded(uploaded, canWrite),
        const SizedBox(height: 20),
        _SectionHeader(title: 'System generated', count: system.length),
        const SizedBox(height: 8),
        if (system.isEmpty)
          const _EmptyState(
            icon: Icons.receipt_long_outlined,
            text: 'No system-generated purchase orders yet.',
          )
        else
          ..._groupedSystem(system, theme),
      ],
    );
  }

  List<Widget> _groupedUploaded(List<ErpPoRegisterItem> items, bool canWrite) {
    return _groupedByDate(
      items,
      (po) => _UploadedPoCard(
        po: po,
        downloading: _downloadingId == po.id,
        canWrite: canWrite,
        onDownload: () => _downloadUploaded(po),
        onDelete: () => _deleteUploaded(po),
      ),
    );
  }

  List<Widget> _groupedSystem(List<ErpPoRegisterItem> items, ThemeData theme) {
    return _groupedByDate(
      items,
      (po) => Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: theme.dividerColor.withValues(alpha: 0.7)),
        ),
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: const Color(0xFF0F766E).withValues(alpha: 0.12),
            child: const Icon(Icons.receipt_long_outlined, color: Color(0xFF0F766E)),
          ),
          title: Text(po.displayNumber, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
            [
              if ((po.vendorName ?? '').trim().isNotEmpty) po.vendorName!.trim(),
              if ((po.projectName ?? '').trim().isNotEmpty) po.projectName!.trim(),
              if ((po.status ?? '').trim().isNotEmpty) po.status!.trim(),
              if (po.totalAmount != null) '₹${po.totalAmount!.toStringAsFixed(2)}',
            ].join(' · '),
          ),
          trailing: const Icon(Icons.download_outlined),
          onTap: () => _openSystemPo(po),
        ),
      ),
    );
  }

  List<Widget> _groupedByDate(
    List<ErpPoRegisterItem> items,
    Widget Function(ErpPoRegisterItem po) builder,
  ) {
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
        Card(
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Colors.black.withValues(alpha: 0.06)),
          ),
          child: ExpansionTile(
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
                            for (final po in byYear[year]![month]![day]!) builder(po),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      );
    }
    return widgets;
  }
}

class _UploadedPoCard extends StatelessWidget {
  const _UploadedPoCard({
    required this.po,
    required this.downloading,
    required this.canWrite,
    required this.onDownload,
    required this.onDelete,
  });

  final ErpPoRegisterItem po;
  final bool downloading;
  final bool canWrite;
  final VoidCallback onDownload;
  final VoidCallback onDelete;

  bool get _isPdf => (po.fileName ?? '').toLowerCase().endsWith('.pdf');

  @override
  Widget build(BuildContext context) {
    final accent = _isPdf ? const Color(0xFFB91C1C) : const Color(0xFF047857);
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: accent.withValues(alpha: 0.18)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: accent.withValues(alpha: 0.12),
              child: Icon(
                _isPdf ? Icons.picture_as_pdf_outlined : Icons.table_view_outlined,
                color: accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(po.displayNumber, style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if ((po.vendorName ?? '').trim().isNotEmpty) po.vendorName!.trim(),
                      if ((po.fileName ?? '').trim().isNotEmpty) po.fileName!.trim(),
                    ].join(' · '),
                    style: const TextStyle(fontSize: 12),
                  ),
                  if ((po.remarks ?? '').trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        po.remarks!.trim(),
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Chip(
              visualDensity: VisualDensity.compact,
              label: Text(_isPdf ? 'PDF' : 'Excel'),
              backgroundColor: accent.withValues(alpha: 0.1),
              labelStyle: TextStyle(color: accent, fontWeight: FontWeight.w700, fontSize: 11),
            ),
            IconButton(
              tooltip: 'Download original file',
              onPressed: downloading ? null : onDownload,
              icon: downloading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_outlined),
            ),
            if (canWrite)
              IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.delete_outline),
                onPressed: onDelete,
              ),
          ],
        ),
      ),
    );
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

class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
          Text(value, style: TextStyle(fontSize: 18, color: color, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55)),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
