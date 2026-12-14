import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import 'package:nb_crm_flutter/core/theme/app_breakpoints.dart';
import 'package:nb_crm_flutter/core/utils/open_url.dart';
import 'package:nb_crm_flutter/core/utils/platform_file_picker.dart';
import 'package:nb_crm_flutter/core/widgets/nb_form_layout.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:nb_crm_flutter/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:nb_crm_flutter/features/auth/domain/permissions.dart';
import 'package:nb_crm_flutter/features/business_diary/data/business_diary_repository.dart';
import 'package:nb_crm_flutter/features/business_diary/domain/business_diary_models.dart';
import 'package:nb_crm_flutter/features/admin/data/admin_repository.dart';
import 'package:nb_crm_flutter/features/admin/domain/admin_models.dart';
import 'package:nb_crm_flutter/features/visitors/data/visitor_repository.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_models.dart';

typedef _ExportCol = ({String key, String label, bool isDefault});

const List<_ExportCol> _kDiaryExportCols = [
  (key: 'serialNo', label: 'SR No', isDefault: true),
  (key: 'contactName', label: 'Name', isDefault: true),
  (key: 'companyName', label: 'Company', isDefault: true),
  (key: 'mobileNumber', label: 'Mobile', isDefault: true),
  (key: 'alternateNumber', label: 'Alternate', isDefault: false),
  (key: 'companyEmail', label: 'Email', isDefault: false),
  (key: 'departmentCategory', label: 'Department', isDefault: true),
  (key: 'city', label: 'City', isDefault: true),
  (key: 'year', label: 'Year', isDefault: true),
  (key: 'assignedToName', label: 'Assigned To', isDefault: true),
  (key: 'liaisonName', label: 'Liaison', isDefault: false),
  (key: 'rating', label: 'Rating', isDefault: true),
  (key: 'officeBranch', label: 'Branch', isDefault: false),
  (key: 'remarks', label: 'Remarks', isDefault: true),
  (key: 'frontImageUrl', label: 'Front URL', isDefault: false),
  (key: 'backImageUrl', label: 'Back URL', isDefault: false),
];

const List<_ExportCol> _kVisitorExportCols = [
  (key: 'passNumber', label: 'Pass No', isDefault: true),
  (key: 'visitorName', label: 'Visitor Name', isDefault: true),
  (key: 'phoneNumber', label: 'Mobile', isDefault: true),
  (key: 'email', label: 'Email', isDefault: false),
  (key: 'companyName', label: 'Company', isDefault: true),
  (key: 'clientName', label: 'Client', isDefault: false),
  (key: 'visitorType', label: 'Type', isDefault: true),
  (key: 'status', label: 'Status', isDefault: true),
  (key: 'buildingName', label: 'Building', isDefault: true),
  (key: 'hostName', label: 'Host', isDefault: true),
  (key: 'hostDepartment', label: 'Host Dept', isDefault: false),
  (key: 'purpose', label: 'Purpose', isDefault: true),
  (key: 'meetingLocation', label: 'Location', isDefault: false),
  (key: 'checkInTime', label: 'Time (IST)', isDefault: true),
  (key: 'entryCode', label: 'Entry Code', isDefault: true),
  (key: 'checkInVia', label: 'Check-In Via', isDefault: false),
  (key: 'membersCount', label: 'Members', isDefault: false),
  (key: 'vehicleNumber', label: 'Vehicle', isDefault: false),
  (key: 'remarks', label: 'Remarks', isDefault: false),
];

class BusinessDiaryScreen extends StatefulWidget {
  const BusinessDiaryScreen({super.key, this.initialEntryId});

  final String? initialEntryId;

  @override
  State<BusinessDiaryScreen> createState() => _BusinessDiaryScreenState();
}

class _BusinessDiaryScreenState extends State<BusinessDiaryScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  String _activeSection = 'DIARY'; // 'DIARY' | 'VISITORS'
  late final BusinessDiaryRepository _repo;
  late final VisitorRepository _visitorRepo;

  final _searchCtrl = TextEditingController();
  String? _department;
  String? _city;
  String? _rating;
  String? _officeBranch;
  int? _year;
  int _page = 1;
  bool _loading = true;
  String? _error;
  List<BusinessDiaryEntry> _rows = const [];
  List<BusinessDiaryInboxItem> _inbox = const [];
  int _total = 0;

  // Visitor Data management & export state (Admin / Reception)
  final _vSearchCtrl = TextEditingController();
  String? _vStatus;
  String? _vType;
  String? _vBuildingId;
  DateTime? _vFrom;
  DateTime? _vTo;
  int _vPage = 1;
  int _vTotal = 0;
  bool _vLoading = false;
  List<BusinessDiaryVisitorRow> _visitors = const [];
  List<VisitorBuilding> _buildings = const [];

  bool get _canManage {
    final auth = context.read<AuthBloc>().state;
    return Permissions.canManageBusinessDiary(auth.permissions, auth.user?.role);
  }

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _tabs.addListener(() {
      if (mounted) setState(() {});
    });
    _repo = context.read<BusinessDiaryRepository>();
    _visitorRepo = context.read<VisitorRepository>();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _reload();
      if (_canManage) {
        _loadBuildings();
        _reloadVisitors();
      }
      final id = widget.initialEntryId;
      if (id != null && id.isNotEmpty && mounted) {
        await _openEditor(id: id);
      }
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    _searchCtrl.dispose();
    _vSearchCtrl.dispose();
    super.dispose();
  }

  String? _fmtApiDate(DateTime? d) => d == null ? null : DateFormat('yyyy-MM-dd').format(d);

  Future<void> _loadBuildings() async {
    try {
      final list = await _visitorRepo.listBuildings();
      if (!mounted) return;
      setState(() => _buildings = list);
    } catch (_) {}
  }

  Future<void> _reloadVisitors() async {
    if (!_canManage) return;
    setState(() => _vLoading = true);
    try {
      final res = await _repo.listVisitors(
        search: _vSearchCtrl.text.trim(),
        status: _vStatus,
        visitorType: _vType,
        buildingId: _vBuildingId,
        from: _fmtApiDate(_vFrom),
        to: _fmtApiDate(_vTo),
        page: _vPage,
      );
      if (!mounted) return;
      setState(() {
        _visitors = res.rows;
        _vTotal = res.total;
        _vLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _vLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to load visitor data: $e')));
    }
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _repo.list(
        search: _searchCtrl.text.trim(),
        department: _department,
        city: _city,
        year: _year,
        rating: _rating,
        officeBranch: _officeBranch,
        page: _page,
      );
      List<BusinessDiaryInboxItem> inbox = const [];
      if (_canManage) {
        try {
          inbox = await _repo.listInbox();
        } catch (_) {
          inbox = const [];
        }
      }
      if (!mounted) return;
      setState(() {
        _rows = list.rows;
        _total = list.total;
        _inbox = inbox;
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

  Future<void> _openEditor({String? id, BusinessDiaryEntry? seed}) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _DiaryEditorSheet(
        entryId: id,
        seed: seed,
        canManage: _canManage,
      ),
    );
    if (saved == true) await _reload();
  }

  Future<void> _shareVisitor(BusinessDiaryInboxItem item) async {
    final admin = context.read<AdminRepository>();
    final employees = await admin.listEmployeeNames();
    if (!mounted) return;
    final usable = employees.where((e) => e.employeeId != null).toList();
    // Default to host employee; receptionist may change or leave blank.
    int? selectedId = item.hostEmployeeId;
    if (selectedId != null && !usable.any((e) => e.employeeId == selectedId)) {
      selectedId = null;
    }
    final branchCtrl = TextEditingController(text: 'MUMB');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Share to Business Diary', style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${item.visitorName} · ${item.phoneNumber ?? ""}'),
                const SizedBox(height: 12),
                NbDropdownButtonFormField<int?>(
                  // ignore: deprecated_member_use
                  value: selectedId,
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('Unassigned')),
                    for (final EmployeeNameOption e in usable)
                      DropdownMenuItem(
                        value: e.employeeId,
                        child: Text('${e.fullName}${e.employeeCode != null ? " (${e.employeeCode})" : ""}'),
                      ),
                  ],
                  onChanged: (v) => setLocal(() => selectedId = v),
                  decoration: const InputDecoration(
                    labelText: 'Assign to employee (defaults to host)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: branchCtrl,
                  decoration: const InputDecoration(labelText: 'Office / Branch', border: OutlineInputBorder()),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Share'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await _repo.shareVisitor(
        visitorId: item.visitorId,
        assignedToEmployeeId: selectedId,
        officeBranch: branchCtrl.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Shared to Business Diary')));
      await _reload();
      if (_canManage) await _reloadVisitors();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Share failed: $e')));
    }
  }

  Future<void> _importExcel() async {
    final picked = await pickFileFromDevice(
      imagesOnly: false,
      extensions: const ['xlsx', 'csv'],
    );
    if (picked == null) return;
    try {
      final preview = await _repo.previewImport(
        bytes: picked.bytes,
        filename: picked.name,
        officeBranch: 'MUMB',
      );
      if (!mounted) return;
      final rows = (preview['rows'] as List? ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final unmatched = (preview['unmatchedAssignees'] as List? ?? const []).map((e) => e.toString()).toList();
      var onDuplicate = 'skip';
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: const Text('Import preview'),
            content: SizedBox(
              width: 520,
              height: 420,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Total ${preview['stats']?['total']} · valid ${preview['stats']?['valid']} · '
                    'invalid ${preview['stats']?['invalid']} · duplicates ${preview['stats']?['duplicates']}',
                  ),
                  if (unmatched.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Unmatched ASSIGN TO (${unmatched.length}): ${unmatched.take(8).join(', ')}'
                      '${unmatched.length > 8 ? '…' : ''}',
                      style: const TextStyle(color: Colors.orange),
                    ),
                  ],
                  const SizedBox(height: 8),
                  NbDropdownButtonFormField<String>(
                    // ignore: deprecated_member_use
                    value: onDuplicate,
                    items: const [
                      DropdownMenuItem(value: 'skip', child: Text('Skip duplicates (mobile+company+year)')),
                      DropdownMenuItem(value: 'update', child: Text('Update duplicates')),
                    ],
                    onChanged: (v) => setLocal(() => onDuplicate = v ?? 'skip'),
                    decoration: const InputDecoration(labelText: 'On duplicate', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.builder(
                      itemCount: rows.length.clamp(0, 40),
                      itemBuilder: (_, i) {
                        final r = rows[i];
                        final errs = (r['errors'] as List? ?? const []).join(', ');
                        final warns = (r['warnings'] as List? ?? const []).join(', ');
                        return ListTile(
                          dense: true,
                          title: Text(
                            'Row ${r['rowNumber']}: ${r['values']?['contactName'] ?? r['values']?['companyName'] ?? ''}',
                          ),
                          subtitle: Text(
                            errs.isNotEmpty ? errs : (warns.isNotEmpty ? warns : 'OK'),
                            style: TextStyle(color: errs.isNotEmpty ? Colors.red : Colors.black54),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Import valid rows')),
            ],
          ),
        ),
      );
      if (proceed != true) return;
      final commitRows = rows
          .where((r) => ((r['errors'] as List?) ?? const []).isEmpty)
          .map((r) => {
                'values': r['values'],
                'duplicateId': r['duplicateId'],
                'errors': r['errors'],
              })
          .toList();
      final result = await _repo.commitImport(rows: commitRows, onDuplicate: onDuplicate);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Imported ${result['created']} · updated ${result['updated']} · skipped ${result['skipped']}')),
      );
      await _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Import failed: $e')));
    }
  }

  Future<void> _openExportDialog({required bool visitorsMode}) async {
    final catalog = visitorsMode ? _kVisitorExportCols : _kDiaryExportCols;
    final selected = <String>{
      for (final c in catalog)
        if (c.isDefault) c.key,
    };
    String format = 'xlsx';
    String? expStatus = _vStatus;
    DateTime? expFrom = _vFrom;
    DateTime? expTo = _vTo;
    bool exporting = false;
    String? dlgError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(visitorsMode ? 'Export Visitor Data' : 'Export Business Diary'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'xlsx', label: Text('Excel (.xlsx)'), icon: Icon(Icons.table_chart_outlined)),
                      ButtonSegment(value: 'pdf', label: Text('PDF (.pdf)'), icon: Icon(Icons.picture_as_pdf_outlined)),
                    ],
                    selected: {format},
                    onSelectionChanged: exporting ? null : (s) => setDlg(() => format = s.first),
                  ),
                  if (visitorsMode) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: exporting
                                ? null
                                : () async {
                                    final d = await showDatePicker(
                                      context: ctx,
                                      initialDate: expFrom ?? DateTime.now(),
                                      firstDate: DateTime(2020),
                                      lastDate: DateTime(2100),
                                    );
                                    if (d != null) setDlg(() => expFrom = d);
                                  },
                            icon: const Icon(Icons.date_range_outlined, size: 16),
                            label: Text(expFrom == null ? 'From: Any' : 'From: ${DateFormat('dd MMM yyyy').format(expFrom!)}'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: exporting
                                ? null
                                : () async {
                                    final d = await showDatePicker(
                                      context: ctx,
                                      initialDate: expTo ?? DateTime.now(),
                                      firstDate: DateTime(2020),
                                      lastDate: DateTime(2100),
                                    );
                                    if (d != null) setDlg(() => expTo = d);
                                  },
                            icon: const Icon(Icons.event_outlined, size: 16),
                            label: Text(expTo == null ? 'To: Any' : 'To: ${DateFormat('dd MMM yyyy').format(expTo!)}'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    NbDropdownButtonFormField<String?>(
                      // ignore: deprecated_member_use
                      value: expStatus,
                      items: const [
                        DropdownMenuItem(value: null, child: Text('All statuses')),
                        DropdownMenuItem(value: 'CHECKED_IN', child: Text('Checked In')),
                        DropdownMenuItem(value: 'EXPECTED', child: Text('Expected')),
                        DropdownMenuItem(value: 'CANCELLED', child: Text('Cancelled')),
                      ],
                      onChanged: exporting ? null : (v) => setDlg(() => expStatus = v),
                      decoration: const InputDecoration(labelText: 'Status filter', border: OutlineInputBorder(), isDense: true),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Text('Columns (${selected.length})', style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
                      const Spacer(),
                      TextButton(
                        onPressed: exporting ? null : () => setDlg(() => selected..clear()..addAll(catalog.where((c) => c.isDefault).map((c) => c.key))),
                        child: const Text('Default'),
                      ),
                      TextButton(
                        onPressed: exporting ? null : () => setDlg(() => selected.addAll(catalog.map((c) => c.key))),
                        child: const Text('All'),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final col in catalog)
                        FilterChip(
                          label: Text(col.label, style: const TextStyle(fontSize: 12)),
                          selected: selected.contains(col.key),
                          onSelected: exporting
                              ? null
                              : (on) {
                                  setDlg(() {
                                    dlgError = null;
                                    if (on) {
                                      selected.add(col.key);
                                    } else if (selected.length > 1) {
                                      selected.remove(col.key);
                                    } else {
                                      dlgError = 'Select at least one column';
                                    }
                                  });
                                },
                        ),
                    ],
                  ),
                  if (dlgError != null) ...[
                    const SizedBox(height: 8),
                    Text(dlgError!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: exporting ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton.icon(
              onPressed: exporting
                  ? null
                  : () async {
                      if (selected.isEmpty) {
                        setDlg(() => dlgError = 'Select at least one column');
                        return;
                      }
                      final orderedCols = catalog.where((c) => selected.contains(c.key)).map((c) => c.key).toList();
                      setDlg(() {
                        exporting = true;
                        dlgError = null;
                      });
                      try {
                        late final Uint8List bytes;
                        late final String filename;
                        final mime = format == 'pdf'
                            ? 'application/pdf'
                            : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
                        if (visitorsMode) {
                          filename = 'visitor-data.$format';
                          bytes = format == 'pdf'
                              ? await _repo.exportVisitorsPdf(
                                  search: _vSearchCtrl.text.trim(),
                                  status: expStatus,
                                  visitorType: _vType,
                                  buildingId: _vBuildingId,
                                  from: _fmtApiDate(expFrom),
                                  to: _fmtApiDate(expTo),
                                  columns: orderedCols,
                                )
                              : await _repo.exportVisitorsExcel(
                                  search: _vSearchCtrl.text.trim(),
                                  status: expStatus,
                                  visitorType: _vType,
                                  buildingId: _vBuildingId,
                                  from: _fmtApiDate(expFrom),
                                  to: _fmtApiDate(expTo),
                                  columns: orderedCols,
                                );
                        } else {
                          filename = 'business-diary-export.$format';
                          bytes = format == 'pdf'
                              ? await _repo.exportPdf(
                                  search: _searchCtrl.text.trim(),
                                  department: _department,
                                  city: _city,
                                  year: _year,
                                  rating: _rating,
                                  officeBranch: _officeBranch,
                                  columns: orderedCols,
                                )
                              : await _repo.exportExcel(
                                  search: _searchCtrl.text.trim(),
                                  department: _department,
                                  city: _city,
                                  year: _year,
                                  rating: _rating,
                                  officeBranch: _officeBranch,
                                  columns: orderedCols,
                                );
                        }
                        await downloadBytes(bytes, filename, mimeType: mime);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        if (ctx.mounted) {
                          setDlg(() {
                            exporting = false;
                            dlgError = e.toString().replaceFirst('Exception: ', '');
                          });
                        }
                      }
                    },
              icon: exporting
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.download_rounded),
              label: Text(exporting ? 'Exporting…' : 'Download ${format.toUpperCase()}'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editVisitorRow(BusinessDiaryVisitorRow v) async {
    final nameCtrl = TextEditingController(text: v.visitorName);
    final phoneCtrl = TextEditingController(text: v.phoneNumber);
    final companyCtrl = TextEditingController(text: v.companyName ?? '');
    final clientCtrl = TextEditingController(text: v.clientName ?? '');
    final purposeCtrl = TextEditingController(text: v.purpose);
    final remarksCtrl = TextEditingController(text: v.remarks ?? '');
    String vType = v.visitorType;
    bool saving = false;
    String? dlgError;

    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlg) {
            final upper = vType.toUpperCase();
            final needsCc = upper == 'CHANNEL_PARTNER' || upper == 'VISITOR_CP' || upper == 'DSA' || upper == 'CP';
            return AlertDialog(
              title: const Text('Edit Visitor Data'),
              content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (dlgError != null) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: Colors.red.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(dlgError!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                        ),
                      ],
                      TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Visitor Name *', border: OutlineInputBorder())),
                      const SizedBox(height: 10),
                      TextField(
                        controller: phoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(labelText: 'Mobile *', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 10),
                      NbDropdownButtonFormField<String>(
                        // ignore: deprecated_member_use
                        value: const ['CLIENT', 'CHANNEL_PARTNER', 'DSA', 'VISITOR_CP', 'VENDOR', 'GUEST', 'OTHER'].contains(vType)
                            ? vType
                            : 'CLIENT',
                        items: const [
                          DropdownMenuItem(value: 'CLIENT', child: Text('Client / Customer')),
                          DropdownMenuItem(value: 'CHANNEL_PARTNER', child: Text('Channel Partner')),
                          DropdownMenuItem(value: 'DSA', child: Text('DSA')),
                          DropdownMenuItem(value: 'VISITOR_CP', child: Text('Visitor CP')),
                          DropdownMenuItem(value: 'VENDOR', child: Text('Vendor')),
                          DropdownMenuItem(value: 'GUEST', child: Text('Personal Guest')),
                          DropdownMenuItem(value: 'OTHER', child: Text('Other')),
                        ],
                        onChanged: (val) => setDlg(() => vType = val ?? 'CLIENT'),
                        decoration: const InputDecoration(labelText: 'Visitor Type', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: companyCtrl,
                        decoration: InputDecoration(labelText: needsCc ? 'Company *' : 'Company', border: const OutlineInputBorder()),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: clientCtrl,
                        decoration: InputDecoration(labelText: needsCc ? 'Client Name *' : 'Client Name', border: const OutlineInputBorder()),
                      ),
                      const SizedBox(height: 10),
                      TextField(controller: purposeCtrl, decoration: const InputDecoration(labelText: 'Purpose *', border: OutlineInputBorder())),
                      const SizedBox(height: 10),
                      TextField(controller: remarksCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Remarks', border: OutlineInputBorder())),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(onPressed: saving ? null : () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          final digits = phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
                          final phone = digits.length >= 10 ? digits.substring(digits.length - 10) : digits;
                          if (nameCtrl.text.trim().isEmpty) {
                            setDlg(() => dlgError = 'Visitor name is required.');
                            return;
                          }
                          if (phone.length != 10) {
                            setDlg(() => dlgError = 'Enter a 10-digit mobile number.');
                            return;
                          }
                          if (!RegExp(r'^[6-9]\d{9}$').hasMatch(phone)) {
                            setDlg(() => dlgError = 'Enter a valid 10-digit Indian mobile number (starting with 6–9).');
                            return;
                          }
                          if (purposeCtrl.text.trim().isEmpty) {
                            setDlg(() => dlgError = 'Purpose is required.');
                            return;
                          }
                          if (needsCc && (companyCtrl.text.trim().isEmpty || clientCtrl.text.trim().isEmpty)) {
                            setDlg(() => dlgError = 'Company and Client name are required for CP / DSA.');
                            return;
                          }
                          setDlg(() {
                            saving = true;
                            dlgError = null;
                          });
                          try {
                            await _visitorRepo.updateVisitor(v.id, {
                              'visitorName': nameCtrl.text.trim(),
                              'phoneNumber': phone,
                              'visitorType': vType,
                              'companyName': companyCtrl.text.trim().isEmpty ? null : companyCtrl.text.trim(),
                              'clientName': clientCtrl.text.trim().isEmpty ? null : clientCtrl.text.trim(),
                              'purpose': purposeCtrl.text.trim(),
                              'remarks': remarksCtrl.text.trim().isEmpty ? null : remarksCtrl.text.trim(),
                            });
                            if (ctx.mounted) Navigator.pop(ctx, true);
                          } catch (e) {
                            if (ctx.mounted) {
                              setDlg(() {
                                saving = false;
                                dlgError = e.toString().replaceFirst('Exception: ', '');
                              });
                            }
                          }
                        },
                  child: Text(saving ? 'Saving…' : 'Save'),
                ),
              ],
            );
          },
        ),
      );
      if (saved == true && mounted) {
        await _reloadVisitors();
        await _reload();
      }
    } finally {
      nameCtrl.dispose();
      phoneCtrl.dispose();
      companyCtrl.dispose();
      clientCtrl.dispose();
      purposeCtrl.dispose();
      remarksCtrl.dispose();
    }
  }

  Future<void> _checkInVisitorRow(BusinessDiaryVisitorRow v) async {
    try {
      await _visitorRepo.checkInExpected(v.id, buildingId: v.buildingId, buildingName: v.buildingName);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${v.visitorName} checked in')));
      await _reloadVisitors();
      await _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Check-in failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = AppBreakpoints.isDesktop(context);
    final onVisitorsTab = _canManage && _activeSection == 'VISITORS';

    return Scaffold(
      body: NestedScrollView(
        headerSliverBuilder: (context, _) => [
          SliverAppBar(
            pinned: true,
            title: Text(
              onVisitorsTab ? 'Visitor Data' : 'Business Diary',
              style: GoogleFonts.inter(fontWeight: FontWeight.w700),
            ),
            actions: [
              if (_canManage)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                  child: SegmentedButton<String>(
                    style: const ButtonStyle(visualDensity: VisualDensity.compact),
                    segments: [
                      const ButtonSegment(value: 'DIARY', label: Text('Business Diary', style: TextStyle(fontSize: 12))),
                      ButtonSegment(
                        value: 'VISITORS',
                        label: Text('Visitor Data ($_vTotal)', style: const TextStyle(fontSize: 12)),
                      ),
                    ],
                    selected: {_activeSection},
                    onSelectionChanged: (s) => setState(() => _activeSection = s.first),
                  ),
                ),
              if (!onVisitorsTab)
                IconButton(
                  tooltip: 'Download template',
                  onPressed: () async {
                    final bytes = await _repo.downloadTemplate();
                    await downloadBytes(bytes, 'business-diary-template.xlsx',
                        mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
                  },
                  icon: const Icon(Icons.table_view_outlined),
                ),
              if (!onVisitorsTab)
                IconButton(
                  tooltip: 'Import Excel',
                  onPressed: _importExcel,
                  icon: const Icon(Icons.upload_file_outlined),
                ),
              IconButton(
                tooltip: onVisitorsTab ? 'Export Visitor Excel / PDF' : 'Export Excel / PDF',
                onPressed: () => _openExportDialog(visitorsMode: onVisitorsTab),
                icon: const Icon(Icons.download_outlined),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: onVisitorsTab ? _reloadVisitors : _reload,
                icon: const Icon(Icons.refresh),
              ),
            ],
            bottom: onVisitorsTab
                ? null
                : TabBar(
                    controller: _tabs,
                    isScrollable: !wide,
                    tabs: [
                      Tab(text: _canManage ? 'Inbox (${_inbox.length})' : 'Inbox'),
                      Tab(text: 'Records ($_total)'),
                    ],
                  ),
          ),
        ],
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Text(_error!))
                : onVisitorsTab
                    ? _VisitorDataPane(
                        wide: wide,
                        loading: _vLoading,
                        rows: _visitors,
                        buildings: _buildings,
                        searchCtrl: _vSearchCtrl,
                        status: _vStatus,
                        visitorType: _vType,
                        buildingId: _vBuildingId,
                        from: _vFrom,
                        to: _vTo,
                        page: _vPage,
                        total: _vTotal,
                        onApply: (st, type, bId, from, to) {
                          setState(() {
                            _vStatus = st;
                            _vType = type;
                            _vBuildingId = bId;
                            _vFrom = from;
                            _vTo = to;
                            _vPage = 1;
                          });
                          _reloadVisitors();
                        },
                        onReset: () {
                          _vSearchCtrl.clear();
                          setState(() {
                            _vStatus = null;
                            _vType = null;
                            _vBuildingId = null;
                            _vFrom = null;
                            _vTo = null;
                            _vPage = 1;
                          });
                          _reloadVisitors();
                        },
                        onPage: (p) {
                          setState(() => _vPage = p);
                          _reloadVisitors();
                        },
                        onExport: () => _openExportDialog(visitorsMode: true),
                        onEdit: _editVisitorRow,
                        onCheckIn: _checkInVisitorRow,
                        onShare: (v) => _shareVisitor(v.toInboxItem()),
                        onToggleTest: (v) async {
                          final messenger = ScaffoldMessenger.of(context);
                          await context.read<VisitorRepository>().updateVisitor(v.id, {'isTest': !v.isTest});
                          if (!mounted) return;
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                v.isTest
                                    ? 'Unmarked "${v.visitorName}" as test entry'
                                    : 'Marked "${v.visitorName}" as test (excluded from exports)',
                              ),
                            ),
                          );
                          await _reloadVisitors();
                        },
                        onOpenDiaryEntry: (entryId) {
                          setState(() => _activeSection = 'DIARY');
                          _openEditor(id: entryId);
                        },
                      )
                    : TabBarView(
                        controller: _tabs,
                        children: [
                          _InboxPane(items: _inbox, canManage: _canManage, onShare: _shareVisitor),
                          _RecordsPane(
                            wide: wide,
                            rows: _rows,
                            searchCtrl: _searchCtrl,
                            department: _department,
                            city: _city,
                            year: _year,
                            rating: _rating,
                            officeBranch: _officeBranch,
                            page: _page,
                            total: _total,
                            canManage: _canManage,
                            onFilter: (d, c, y, r, b) {
                              setState(() {
                                _department = d;
                                _city = c;
                                _year = y;
                                _rating = r;
                                _officeBranch = b;
                                _page = 1;
                              });
                              _reload();
                            },
                            onSearch: () {
                              setState(() => _page = 1);
                              _reload();
                            },
                            onPage: (p) {
                              setState(() => _page = p);
                              _reload();
                            },
                            onOpen: (e) => _openEditor(id: e.id),
                            onCreate: () => _openEditor(),
                            onSubmitToAdmin: (e) async {
                              final messenger = ScaffoldMessenger.of(context);
                              await _repo.update(e.id, {'isSubmitted': true});
                              if (!mounted) return;
                              messenger.showSnackBar(
                                const SnackBar(content: Text('Submitted to Admin!')),
                              );
                              await _reload();
                            },
                            onDelete: (e) async {
                              final isEmployeeSubmitted = !_canManage && e.isSubmitted;
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Delete contact?'),
                                  content: Text(
                                    isEmployeeSubmitted
                                        ? 'Remove SR ${e.serialNo} · ${e.contactName ?? e.companyName ?? ""} from your diary?\n\nSince it was submitted, it will remain saved in Admin.'
                                        : 'Delete SR ${e.serialNo} · ${e.contactName ?? e.companyName ?? ""}?',
                                  ),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
                                  ],
                                ),
                              );
                              if (ok != true) return;
                              await _repo.delete(e.id);
                              await _reload();
                            },
                          ),
                        ],
                      ),
      ),
      floatingActionButton: onVisitorsTab
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.add),
              label: const Text('New entry'),
            ),
    );
  }
}

class _InboxPane extends StatelessWidget {
  const _InboxPane({required this.items, required this.canManage, required this.onShare});

  final List<BusinessDiaryInboxItem> items;
  final bool canManage;
  final Future<void> Function(BusinessDiaryInboxItem) onShare;

  @override
  Widget build(BuildContext context) {
    if (!canManage) {
      return const Center(child: Text('Inbox is available to reception/admin.'));
    }
    if (items.isEmpty) {
      return const Center(child: Text('No checked-in visitors waiting to be shared.'));
    }
    return ListView.separated(
      padding: AppBreakpoints.pagePadding(context),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final item = items[i];
        return Card(
          child: ListTile(
            title: Text(item.visitorName, style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
            subtitle: Text(
              [
                item.phoneNumber,
                item.companyName,
                item.buildingName,
                item.purpose,
              ].where((e) => e != null && e.toString().isNotEmpty).join(' · '),
            ),
            trailing: FilledButton(
              onPressed: () => onShare(item),
              child: const Text('Share'),
            ),
          ),
        );
      },
    );
  }
}

class _RecordsPane extends StatelessWidget {
  const _RecordsPane({
    required this.wide,
    required this.rows,
    required this.searchCtrl,
    required this.department,
    required this.city,
    required this.year,
    required this.rating,
    required this.officeBranch,
    required this.page,
    required this.total,
    required this.canManage,
    required this.onFilter,
    required this.onSearch,
    required this.onPage,
    required this.onOpen,
    required this.onCreate,
    this.onSubmitToAdmin,
    this.onDelete,
  });

  final bool wide;
  final List<BusinessDiaryEntry> rows;
  final TextEditingController searchCtrl;
  final String? department;
  final String? city;
  final int? year;
  final String? rating;
  final String? officeBranch;
  final int page;
  final int total;
  final bool canManage;
  final void Function(String? d, String? c, int? y, String? r, String? b) onFilter;
  final VoidCallback onSearch;
  final void Function(int page) onPage;
  final void Function(BusinessDiaryEntry) onOpen;
  final VoidCallback onCreate;
  final Future<void> Function(BusinessDiaryEntry)? onSubmitToAdmin;
  final void Function(BusinessDiaryEntry)? onDelete;

  @override
  Widget build(BuildContext context) {
    final deptCtrl = TextEditingController(text: department ?? '');
    final cityCtrl = TextEditingController(text: city ?? '');
    final yearCtrl = TextEditingController(text: year?.toString() ?? '');
    final branchCtrl = TextEditingController(text: officeBranch ?? '');

    return Column(
      children: [
        Padding(
          padding: AppBreakpoints.pagePadding(context).copyWith(bottom: 8),
          child: NbFormSection(
            title: 'Filters',
            child: NbFormGrid(
              children: [
                TextField(
                  controller: searchCtrl,
                  decoration: const InputDecoration(labelText: 'Search', border: OutlineInputBorder()),
                  onSubmitted: (_) => onSearch(),
                ),
                TextField(
                  controller: deptCtrl,
                  decoration: const InputDecoration(labelText: 'Department', border: OutlineInputBorder()),
                ),
                TextField(
                  controller: cityCtrl,
                  decoration: const InputDecoration(labelText: 'City', border: OutlineInputBorder()),
                ),
                TextField(
                  controller: yearCtrl,
                  decoration: const InputDecoration(labelText: 'Year', border: OutlineInputBorder()),
                  keyboardType: TextInputType.number,
                ),
                NbFormDropdownWidth(
                  child: NbDropdownButtonFormField<String?>(
                    // ignore: deprecated_member_use
                    value: rating,
                    items: const [
                      DropdownMenuItem(value: null, child: Text('Any rating')),
                      DropdownMenuItem(value: 'GOOD', child: Text('Good')),
                      DropdownMenuItem(value: 'BETTER', child: Text('Better')),
                      DropdownMenuItem(value: 'BEST', child: Text('Best')),
                    ],
                    onChanged: (v) => onFilter(
                      deptCtrl.text.trim().isEmpty ? null : deptCtrl.text.trim(),
                      cityCtrl.text.trim().isEmpty ? null : cityCtrl.text.trim(),
                      int.tryParse(yearCtrl.text.trim()),
                      v,
                      branchCtrl.text.trim().isEmpty ? null : branchCtrl.text.trim(),
                    ),
                    decoration: const InputDecoration(labelText: 'Rating', border: OutlineInputBorder()),
                  ),
                ),
                TextField(
                  controller: branchCtrl,
                  decoration: const InputDecoration(labelText: 'Office / Branch', border: OutlineInputBorder()),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: () {
                      onFilter(
                        deptCtrl.text.trim().isEmpty ? null : deptCtrl.text.trim(),
                        cityCtrl.text.trim().isEmpty ? null : cityCtrl.text.trim(),
                        int.tryParse(yearCtrl.text.trim()),
                        rating,
                        branchCtrl.text.trim().isEmpty ? null : branchCtrl.text.trim(),
                      );
                      onSearch();
                    },
                    icon: const Icon(Icons.search),
                    label: const Text('Apply'),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('No records'))
              : wide
                  ? SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minWidth: MediaQuery.sizeOf(context).width),
                        child: DataTable(
                          columns: const [
                            DataColumn(label: Text('SR')),
                            DataColumn(label: Text('Name')),
                            DataColumn(label: Text('Company')),
                            DataColumn(label: Text('Mobile')),
                            DataColumn(label: Text('City')),
                            DataColumn(label: Text('Year')),
                            DataColumn(label: Text('Assign')),
                            DataColumn(label: Text('Rating')),
                            DataColumn(label: Text('State')),
                            DataColumn(label: Text('Actions')),
                          ],
                          rows: [
                            for (final e in rows)
                              DataRow(
                                cells: [
                                  DataCell(Text('${e.serialNo}')),
                                  DataCell(Text(e.contactName ?? '—')),
                                  DataCell(Text(e.companyName ?? '—')),
                                  DataCell(Text(e.mobileNumber ?? '—')),
                                  DataCell(Text(e.city ?? '—')),
                                  DataCell(Text('${e.year ?? '—'}')),
                                  DataCell(Text(e.assignedToName ?? '—')),
                                  DataCell(Text(e.rating ?? '—')),
                                  DataCell(
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: (e.isSubmitted ? Colors.green : Colors.amber).withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        e.isSubmitted ? 'Submitted' : 'Saved',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: e.isSubmitted ? Colors.green.shade700 : Colors.amber.shade800,
                                        ),
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: 'Edit contact',
                                          icon: const Icon(Icons.edit_outlined),
                                          onPressed: () => onOpen(e),
                                        ),
                                        if (!e.isSubmitted && onSubmitToAdmin != null)
                                          TextButton(
                                            onPressed: () => onSubmitToAdmin!(e),
                                            child: const Text('Submit'),
                                          ),
                                        if (onDelete != null)
                                          IconButton(
                                            tooltip: 'Delete contact',
                                            icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                                            onPressed: () => onDelete!(e),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: AppBreakpoints.pagePadding(context),
                      itemCount: rows.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final e = rows[i];
                        return Card(
                          child: ListTile(
                            title: Row(
                              children: [
                                Expanded(child: Text('SR ${e.serialNo} · ${e.contactName ?? e.companyName ?? "Entry"}')),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: (e.isSubmitted ? Colors.green : Colors.amber).withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    e.isSubmitted ? 'Submitted' : 'Saved',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: e.isSubmitted ? Colors.green.shade700 : Colors.amber.shade800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Text(
                              [
                                e.companyName,
                                e.mobileNumber,
                                e.city,
                                e.year?.toString(),
                                e.assignedToName,
                                e.rating,
                              ].where((x) => x != null && x.toString().isNotEmpty).join(' · '),
                            ),
                            onTap: () => onOpen(e),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!e.isSubmitted && onSubmitToAdmin != null)
                                  TextButton(
                                    onPressed: () => onSubmitToAdmin!(e),
                                    child: const Text('Submit'),
                                  ),
                                if (onDelete != null)
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                                    onPressed: () => onDelete!(e),
                                  )
                                else
                                  const Icon(Icons.chevron_right),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Text('Page $page · $total total'),
              const Spacer(),
              IconButton(
                onPressed: page > 1 ? () => onPage(page - 1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                onPressed: page * 25 < total ? () => onPage(page + 1) : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DiaryEditorSheet extends StatefulWidget {
  const _DiaryEditorSheet({this.entryId, this.seed, required this.canManage});

  final String? entryId;
  final BusinessDiaryEntry? seed;
  final bool canManage;

  @override
  State<_DiaryEditorSheet> createState() => _DiaryEditorSheetState();
}

class _DiaryEditorSheetState extends State<_DiaryEditorSheet> {
  late final BusinessDiaryRepository _repo;
  final _dept = TextEditingController();
  final _liaison = TextEditingController();
  final _city = TextEditingController();
  final _year = TextEditingController();
  final _company = TextEditingController();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _alt = TextEditingController();
  final _email = TextEditingController();
  final _remarks = TextEditingController();
  final _branch = TextEditingController(text: 'MUMB');
  String? _rating;
  String? _frontUrl;
  String? _backUrl;
  int? _assignId;
  String? _assignName;
  List<EmployeeNameOption> _employees = const [];
  bool _saving = false;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _repo = context.read<BusinessDiaryRepository>();
    final s = widget.seed;
    if (s != null) _hydrate(s);
    context.read<AdminRepository>().listEmployeeNames().then((list) {
      if (!mounted) return;
      setState(() {
        _employees = list.where((e) => e.employeeId != null).toList();
      });
    }).catchError((_) {});
    if (widget.entryId != null) {
      _loading = true;
      _repo.get(widget.entryId!).then((e) {
        if (!mounted) return;
        setState(() {
          _hydrate(e);
          _loading = false;
        });
      }).catchError((e) {
        if (!mounted) return;
        setState(() => _loading = false);
      });
    }
  }

  void _hydrate(BusinessDiaryEntry e) {
    _dept.text = e.departmentCategory ?? '';
    _liaison.text = e.liaisonName ?? '';
    _city.text = e.city ?? '';
    _year.text = e.year?.toString() ?? '';
    _company.text = e.companyName ?? '';
    _name.text = e.contactName ?? '';
    _mobile.text = e.mobileNumber ?? '';
    _alt.text = e.alternateNumber ?? '';
    _email.text = e.companyEmail ?? '';
    _remarks.text = e.remarks ?? '';
    _branch.text = e.officeBranch ?? 'MUMB';
    _assignName = e.assignedToName;
    _assignId = e.assignedToEmployeeId;
    _rating = e.rating;
    _frontUrl = e.frontImageUrl;
    _backUrl = e.backImageUrl;
  }

  @override
  void dispose() {
    _dept.dispose();
    _liaison.dispose();
    _city.dispose();
    _year.dispose();
    _company.dispose();
    _name.dispose();
    _mobile.dispose();
    _alt.dispose();
    _email.dispose();
    _remarks.dispose();
    _branch.dispose();
    super.dispose();
  }

  Future<void> _pickCard(bool front) async {
    final file = await pickFileFromDevice(imagesOnly: true, extensions: const ['jpg', 'jpeg', 'png', 'webp']);
    if (file == null) return;
    final url = await _repo.uploadCardImage(bytes: file.bytes, filename: file.name);
    if (!mounted) return;
    setState(() {
      if (front) {
        _frontUrl = url;
      } else {
        _backUrl = url;
      }
    });
  }

  Future<void> _save({required bool submitToAdmin}) async {
    setState(() => _saving = true);
    try {
      final payload = {
        'departmentCategory': _dept.text.trim(),
        'liaisonName': _liaison.text.trim(),
        'city': _city.text.trim(),
        'year': int.tryParse(_year.text.trim()),
        'companyName': _company.text.trim(),
        'contactName': _name.text.trim(),
        'mobileNumber': _mobile.text.trim(),
        'alternateNumber': _alt.text.trim(),
        'companyEmail': _email.text.trim(),
        'remarks': _remarks.text.trim(),
        'officeBranch': _branch.text.trim(),
        'assignedToEmployeeId': _assignId,
        'assignedToName': _assignName,
        'rating': _rating,
        'frontImageUrl': _frontUrl,
        'backImageUrl': _backUrl,
        'isSubmitted': submitToAdmin,
      };
      if (widget.entryId == null) {
        await _repo.create(payload);
      } else {
        await _repo.update(widget.entryId!, payload);
      }
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Save failed: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    return SizedBox(
      height: h * 0.92,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.entryId == null ? 'New Business Diary entry' : 'Edit entry'),
          actions: [
            TextButton(
              onPressed: _saving ? null : () => _save(submitToAdmin: false),
              child: _saving ? const Text('Saving…') : const Text('Save'),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(
                onPressed: _saving ? null : () => _save(submitToAdmin: true),
                child: const Text('Submit to Admin'),
              ),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : NbFormBody(
                child: NbFormFieldStack(
                  children: [
                    NbFormSection(
                      title: 'Details',
                      child: NbFormGrid(
                        children: [
                          TextField(controller: _branch, decoration: const InputDecoration(labelText: 'Office / Branch', border: OutlineInputBorder())),
                          TextField(controller: _dept, decoration: const InputDecoration(labelText: 'Department / Category', border: OutlineInputBorder())),
                          NbFormDropdownWidth(
                            child: NbDropdownButtonFormField<int?>(
                              // ignore: deprecated_member_use
                              value: _assignId != null && _employees.any((e) => e.employeeId == _assignId)
                                  ? _assignId
                                  : null,
                              items: [
                                const DropdownMenuItem(value: null, child: Text('Unassigned')),
                                for (final e in _employees)
                                  DropdownMenuItem(
                                    value: e.employeeId,
                                    child: Text(
                                      '${e.fullName}${e.employeeCode != null ? " (${e.employeeCode})" : ""}',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: (v) {
                                setState(() {
                                  _assignId = v;
                                  _assignName = v == null
                                      ? null
                                      : _employees
                                          .where((e) => e.employeeId == v)
                                          .map((e) => e.fullName)
                                          .cast<String?>()
                                          .firstWhere((_) => true, orElse: () => null);
                                });
                              },
                              decoration: const InputDecoration(labelText: 'Assign to', border: OutlineInputBorder()),
                            ),
                          ),
                          TextField(controller: _liaison, decoration: const InputDecoration(labelText: 'Liaison Name', border: OutlineInputBorder())),
                          TextField(controller: _city, decoration: const InputDecoration(labelText: 'City', border: OutlineInputBorder())),
                          TextField(controller: _year, decoration: const InputDecoration(labelText: 'Year', border: OutlineInputBorder()), keyboardType: TextInputType.number),
                          TextField(controller: _company, decoration: const InputDecoration(labelText: 'Company Name', border: OutlineInputBorder())),
                          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder())),
                          TextField(controller: _mobile, decoration: const InputDecoration(labelText: 'Mobile Number', border: OutlineInputBorder()), keyboardType: TextInputType.phone),
                          TextField(controller: _alt, decoration: const InputDecoration(labelText: 'Alternate Number', border: OutlineInputBorder()), keyboardType: TextInputType.phone),
                          TextField(controller: _email, decoration: const InputDecoration(labelText: 'Company Email ID', border: OutlineInputBorder()), keyboardType: TextInputType.emailAddress),
                          NbFormDropdownWidth(
                            child: NbDropdownButtonFormField<String?>(
                              // ignore: deprecated_member_use
                              value: _rating,
                              items: const [
                                DropdownMenuItem(value: null, child: Text('Select rating')),
                                DropdownMenuItem(value: 'GOOD', child: Text('Good')),
                                DropdownMenuItem(value: 'BETTER', child: Text('Better')),
                                DropdownMenuItem(value: 'BEST', child: Text('Best')),
                              ],
                              onChanged: (v) => setState(() => _rating = v),
                              decoration: const InputDecoration(labelText: 'Good / Better / Best', border: OutlineInputBorder()),
                            ),
                          ),
                          TextField(controller: _remarks, maxLines: 3, decoration: const InputDecoration(labelText: 'Remarks', border: OutlineInputBorder())),
                        ],
                      ),
                    ),
                    NbFormSection(
                      title: 'Business card images',
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _pickCard(true),
                              icon: const Icon(Icons.image_outlined),
                              label: Text(_frontUrl == null ? 'Front' : 'Front ✓'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _pickCard(false),
                              icon: const Icon(Icons.image_outlined),
                              label: Text(_backUrl == null ? 'Back' : 'Back ✓'),
                            ),
                          ),
                        ],
                      ),
                    ),
                      if (_frontUrl != null || _backUrl != null)
                        NbFormSection(
                          title: 'Preview',
                          child: Row(
                            children: [
                              if (_frontUrl != null)
                                Expanded(child: Image.network(_frontUrl!, height: 120, fit: BoxFit.contain)),
                              if (_backUrl != null)
                                Expanded(child: Image.network(_backUrl!, height: 120, fit: BoxFit.contain)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      );
  }
}

class _VisitorDataPane extends StatefulWidget {
  const _VisitorDataPane({
    required this.wide,
    required this.loading,
    required this.rows,
    required this.buildings,
    required this.searchCtrl,
    required this.status,
    required this.visitorType,
    required this.buildingId,
    required this.from,
    required this.to,
    required this.page,
    required this.total,
    required this.onApply,
    required this.onReset,
    required this.onPage,
    required this.onExport,
    required this.onEdit,
    required this.onCheckIn,
    required this.onShare,
    required this.onToggleTest,
    required this.onOpenDiaryEntry,
  });

  final bool wide;
  final bool loading;
  final List<BusinessDiaryVisitorRow> rows;
  final List<VisitorBuilding> buildings;
  final TextEditingController searchCtrl;
  final String? status;
  final String? visitorType;
  final String? buildingId;
  final DateTime? from;
  final DateTime? to;
  final int page;
  final int total;
  final void Function(String? status, String? visitorType, String? buildingId, DateTime? from, DateTime? to) onApply;
  final VoidCallback onReset;
  final void Function(int page) onPage;
  final VoidCallback onExport;
  final Future<void> Function(BusinessDiaryVisitorRow) onEdit;
  final Future<void> Function(BusinessDiaryVisitorRow) onCheckIn;
  final Future<void> Function(BusinessDiaryVisitorRow) onShare;
  final Future<void> Function(BusinessDiaryVisitorRow) onToggleTest;
  final void Function(String entryId) onOpenDiaryEntry;

  @override
  State<_VisitorDataPane> createState() => _VisitorDataPaneState();
}

class _VisitorDataPaneState extends State<_VisitorDataPane> {
  String? _draftStatus;
  String? _draftType;
  String? _draftBuildingId;
  DateTime? _draftFrom;
  DateTime? _draftTo;

  @override
  void initState() {
    super.initState();
    _syncFromWidget();
  }

  @override
  void didUpdateWidget(covariant _VisitorDataPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.status != widget.status ||
        oldWidget.visitorType != widget.visitorType ||
        oldWidget.buildingId != widget.buildingId ||
        oldWidget.from != widget.from ||
        oldWidget.to != widget.to) {
      _syncFromWidget();
    }
  }

  void _syncFromWidget() {
    _draftStatus = widget.status;
    _draftType = widget.visitorType;
    _draftBuildingId = widget.buildingId;
    _draftFrom = widget.from;
    _draftTo = widget.to;
  }

  Color _statusColor(String status) {
    switch (status.toUpperCase()) {
      case 'CHECKED_IN':
        return Colors.green;
      case 'EXPECTED':
        return Colors.orange;
      case 'CANCELLED':
        return Colors.redAccent;
      default:
        return Colors.blueGrey;
    }
  }

  String _fmtDateTime(BusinessDiaryVisitorRow v) {
    final dt = (v.isExpected ? v.expectedAt : v.checkInTime) ?? v.checkInTime ?? v.expectedAt;
    if (dt == null) return '—';
    return DateFormat('dd MMM yyyy · hh:mm a').format(dt.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: AppBreakpoints.pagePadding(context).copyWith(bottom: 8),
          child: NbFormSection(
            title: 'Visitor Filters & Dynamic Export',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NbFormGrid(
                  children: [
                    TextField(
                      controller: widget.searchCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Search name, mobile, pass, company, host',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => widget.onApply(_draftStatus, _draftType, _draftBuildingId, _draftFrom, _draftTo),
                    ),
                    NbFormDropdownWidth(
                      child: NbDropdownButtonFormField<String?>(
                        // ignore: deprecated_member_use
                        value: _draftStatus,
                        items: const [
                          DropdownMenuItem(value: null, child: Text('All statuses')),
                          DropdownMenuItem(value: 'CHECKED_IN', child: Text('Checked In')),
                          DropdownMenuItem(value: 'EXPECTED', child: Text('Expected')),
                          DropdownMenuItem(value: 'CANCELLED', child: Text('Cancelled')),
                        ],
                        onChanged: (v) => setState(() => _draftStatus = v),
                        decoration: const InputDecoration(labelText: 'Status', border: OutlineInputBorder()),
                      ),
                    ),
                    NbFormDropdownWidth(
                      child: NbDropdownButtonFormField<String?>(
                        // ignore: deprecated_member_use
                        value: _draftType,
                        items: const [
                          DropdownMenuItem(value: null, child: Text('All types')),
                          DropdownMenuItem(value: 'CLIENT', child: Text('Client / Customer')),
                          DropdownMenuItem(value: 'CHANNEL_PARTNER', child: Text('Channel Partner')),
                          DropdownMenuItem(value: 'DSA', child: Text('DSA')),
                          DropdownMenuItem(value: 'VISITOR_CP', child: Text('Visitor CP')),
                          DropdownMenuItem(value: 'VENDOR', child: Text('Vendor')),
                          DropdownMenuItem(value: 'GUEST', child: Text('Personal Guest')),
                          DropdownMenuItem(value: 'OTHER', child: Text('Other')),
                        ],
                        onChanged: (v) => setState(() => _draftType = v),
                        decoration: const InputDecoration(labelText: 'Visitor Type', border: OutlineInputBorder()),
                      ),
                    ),
                    NbFormDropdownWidth(
                      child: NbDropdownButtonFormField<String?>(
                        // ignore: deprecated_member_use
                        value: _draftBuildingId != null && widget.buildings.any((b) => b.id == _draftBuildingId)
                            ? _draftBuildingId
                            : null,
                        items: [
                          const DropdownMenuItem<String?>(value: null, child: Text('All buildings')),
                          for (final b in widget.buildings)
                            DropdownMenuItem<String?>(value: b.id, child: Text(b.displayName, overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: (v) => setState(() => _draftBuildingId = v),
                        decoration: const InputDecoration(labelText: 'Building', border: OutlineInputBorder()),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _draftFrom ?? DateTime.now(),
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                        );
                        if (d != null) setState(() => _draftFrom = d);
                      },
                      icon: const Icon(Icons.date_range_outlined, size: 18),
                      label: Text(_draftFrom == null ? 'From Date' : 'From: ${DateFormat('dd MMM yyyy').format(_draftFrom!)}'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _draftTo ?? DateTime.now(),
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                        );
                        if (d != null) setState(() => _draftTo = d);
                      },
                      icon: const Icon(Icons.event_outlined, size: 18),
                      label: Text(_draftTo == null ? 'To Date' : 'To: ${DateFormat('dd MMM yyyy').format(_draftTo!)}'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () => widget.onApply(_draftStatus, _draftType, _draftBuildingId, _draftFrom, _draftTo),
                      icon: const Icon(Icons.search),
                      label: const Text('Apply'),
                    ),
                    OutlinedButton.icon(
                      onPressed: widget.onReset,
                      icon: const Icon(Icons.clear_all),
                      label: const Text('Reset'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: widget.onExport,
                      icon: const Icon(Icons.download_rounded),
                      label: const Text('Export Excel / PDF'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: widget.loading
              ? const Center(child: CircularProgressIndicator())
              : widget.rows.isEmpty
                  ? const Center(child: Text('No visitor records matched'))
                  : widget.wide
                      ? SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minWidth: MediaQuery.sizeOf(context).width),
                            child: DataTable(
                              columns: const [
                                DataColumn(label: Text('Pass')),
                                DataColumn(label: Text('Visitor')),
                                DataColumn(label: Text('Mobile')),
                                DataColumn(label: Text('Company / Client')),
                                DataColumn(label: Text('Type')),
                                DataColumn(label: Text('Building')),
                                DataColumn(label: Text('Host')),
                                DataColumn(label: Text('Status')),
                                DataColumn(label: Text('Time (IST)')),
                                DataColumn(label: Text('Actions')),
                              ],
                              rows: [
                                for (final v in widget.rows)
                                  DataRow(
                                    cells: [
                                      DataCell(Text(v.passNumber ?? '—')),
                                      DataCell(Text(v.visitorName)),
                                      DataCell(Text(v.phoneNumber)),
                                      DataCell(
                                        Text(
                                          [v.companyName, v.clientName].where((x) => x != null && x.isNotEmpty).join(' · ').isEmpty
                                              ? '—'
                                              : [v.companyName, v.clientName].where((x) => x != null && x.isNotEmpty).join(' · '),
                                        ),
                                      ),
                                      DataCell(Text(v.visitorType)),
                                      DataCell(Text(v.buildingName ?? '—')),
                                      DataCell(Text(v.hostName ?? '#${v.hostEmployeeId}')),
                                      DataCell(
                                        Wrap(
                                          spacing: 4,
                                          crossAxisAlignment: WrapCrossAlignment.center,
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: _statusColor(v.status).withValues(alpha: 0.14),
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                v.status,
                                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _statusColor(v.status)),
                                              ),
                                            ),
                                            if (v.isTest)
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: Colors.redAccent.withValues(alpha: 0.14),
                                                  borderRadius: BorderRadius.circular(6),
                                                  border: Border.all(color: Colors.redAccent.withValues(alpha: 0.45)),
                                                ),
                                                child: const Text(
                                                  'TEST',
                                                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.redAccent),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      DataCell(Text(_fmtDateTime(v))),
                                      DataCell(
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              tooltip: 'Edit visitor',
                                              icon: const Icon(Icons.edit_outlined, size: 18),
                                              onPressed: () => widget.onEdit(v),
                                            ),
                                            if (v.isExpected)
                                              IconButton(
                                                tooltip: 'Check in visitor',
                                                icon: const Icon(Icons.check_circle_outline, size: 18, color: Colors.green),
                                                onPressed: () => widget.onCheckIn(v),
                                              ),
                                            if (v.isCheckedIn && !v.isShared)
                                              TextButton(
                                                onPressed: () => widget.onShare(v),
                                                child: const Text('Share'),
                                              ),
                                            if (v.isShared)
                                              TextButton(
                                                onPressed: () => widget.onOpenDiaryEntry(v.sharedEntryId!),
                                                child: const Text('In Diary'),
                                              ),
                                            TextButton(
                                              onPressed: () => widget.onToggleTest(v),
                                              style: TextButton.styleFrom(
                                                foregroundColor: v.isTest ? Colors.green : Colors.redAccent,
                                              ),
                                              child: Text(v.isTest ? 'Unmark Test' : 'Mark Test'),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: AppBreakpoints.pagePadding(context),
                          itemCount: widget.rows.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final v = widget.rows[i];
                            return Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${v.visitorName}${v.passNumber != null ? " · ${v.passNumber}" : ""}',
                                            style: GoogleFonts.inter(fontWeight: FontWeight.w700),
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: _statusColor(v.status).withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            v.status,
                                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _statusColor(v.status)),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      [
                                        v.phoneNumber,
                                        v.companyName,
                                        v.visitorType,
                                        v.buildingName,
                                        v.hostName,
                                      ].where((x) => x != null && x.toString().isNotEmpty).join(' · '),
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${_fmtDateTime(v)} · ${v.purpose}${v.entryCode != null ? " · Code ${v.entryCode}" : ""}',
                                      style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        OutlinedButton.icon(
                                          onPressed: () => widget.onEdit(v),
                                          icon: const Icon(Icons.edit_outlined, size: 15),
                                          label: const Text('Edit'),
                                        ),
                                        if (v.isExpected)
                                          FilledButton.icon(
                                            onPressed: () => widget.onCheckIn(v),
                                            icon: const Icon(Icons.check_circle_outline, size: 15),
                                            label: const Text('Check In'),
                                          ),
                                        if (v.isCheckedIn && !v.isShared)
                                          FilledButton.tonal(
                                            onPressed: () => widget.onShare(v),
                                            child: const Text('Share to Diary'),
                                          ),
                                        if (v.isShared)
                                          OutlinedButton(
                                            onPressed: () => widget.onOpenDiaryEntry(v.sharedEntryId!),
                                            child: const Text('Open in Diary'),
                                          ),
                                        OutlinedButton(
                                          onPressed: () => widget.onToggleTest(v),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: v.isTest ? Colors.green : Colors.redAccent,
                                          ),
                                          child: Text(v.isTest ? 'Unmark Test' : 'Mark as Test'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Text('Page ${widget.page} · ${widget.total} total'),
              const Spacer(),
              IconButton(
                onPressed: widget.page > 1 ? () => widget.onPage(widget.page - 1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                onPressed: widget.page * 25 < widget.total ? () => widget.onPage(widget.page + 1) : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
