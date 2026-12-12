import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';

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

class BusinessDiaryScreen extends StatefulWidget {
  const BusinessDiaryScreen({super.key, this.initialEntryId});

  final String? initialEntryId;

  @override
  State<BusinessDiaryScreen> createState() => _BusinessDiaryScreenState();
}

class _BusinessDiaryScreenState extends State<BusinessDiaryScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late final BusinessDiaryRepository _repo;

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

  bool get _canManage {
    final auth = context.read<AuthBloc>().state;
    return Permissions.canManageBusinessDiary(auth.permissions, auth.user?.role);
  }

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _repo = context.read<BusinessDiaryRepository>();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _reload();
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
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    final wide = AppBreakpoints.isDesktop(context);

    return Scaffold(
      body: NestedScrollView(
        headerSliverBuilder: (context, _) => [
          SliverAppBar(
            pinned: true,
            title: Text('Business Diary', style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
            actions: [
              if (_canManage)
                IconButton(
                  tooltip: 'Download template',
                  onPressed: () async {
                    final bytes = await _repo.downloadTemplate();
                    await downloadBytes(bytes, 'business-diary-template.xlsx',
                        mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
                  },
                  icon: const Icon(Icons.table_view_outlined),
                ),
              if (_canManage)
                IconButton(
                  tooltip: 'Import Excel',
                  onPressed: _importExcel,
                  icon: const Icon(Icons.upload_file_outlined),
                ),
              IconButton(
                tooltip: 'Export Excel',
                onPressed: () async {
                  final bytes = await _repo.exportExcel(
                    search: _searchCtrl.text.trim(),
                    department: _department,
                    city: _city,
                    year: _year,
                    rating: _rating,
                    officeBranch: _officeBranch,
                  );
                  await downloadBytes(bytes, 'business-diary-export.xlsx',
                      mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
                },
                icon: const Icon(Icons.download_outlined),
              ),
              IconButton(tooltip: 'Refresh', onPressed: _reload, icon: const Icon(Icons.refresh)),
            ],
            bottom: TabBar(
              controller: _tabs,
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
                        onDelete: _canManage
                            ? (e) async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text('Delete record?'),
                                    content: Text('Delete SR ${e.serialNo} · ${e.contactName ?? e.companyName ?? ""}?'),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
                                    ],
                                  ),
                                );
                                if (ok != true) return;
                                await _repo.delete(e.id);
                                await _reload();
                              }
                            : null,
                      ),
                    ],
                  ),
      ),
      floatingActionButton: FloatingActionButton.extended(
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
                            DataColumn(label: Text('')),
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
                                    Row(
                                      children: [
                                        IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => onOpen(e)),
                                        if (onDelete != null)
                                          IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => onDelete!(e)),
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
                            title: Text('SR ${e.serialNo} · ${e.contactName ?? e.companyName ?? "Entry"}'),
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
                            trailing: onDelete == null
                                ? const Icon(Icons.chevron_right)
                                : IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => onDelete!(e)),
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

  Future<void> _save() async {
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
            TextButton(onPressed: _saving ? null : _save, child: _saving ? const Text('Saving…') : const Text('Save')),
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
