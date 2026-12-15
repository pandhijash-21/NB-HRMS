import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:nb_crm_flutter/features/admin/domain/admin_models.dart';
import 'package:nb_crm_flutter/features/visitors/data/visitor_repository.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_models.dart';

class ManageBuildingsSheet extends StatefulWidget {
  const ManageBuildingsSheet({
    super.key,
    required this.visitorRepo,
    required this.employees,
    required this.buildings,
    required this.onBuildingsChanged,
  });

  final VisitorRepository visitorRepo;
  final List<EmployeeNameOption> employees;
  final List<VisitorBuilding> buildings;
  final ValueChanged<List<VisitorBuilding>> onBuildingsChanged;

  static Future<void> show(
    BuildContext context, {
    required VisitorRepository visitorRepo,
    required List<EmployeeNameOption> employees,
    required List<VisitorBuilding> buildings,
    required ValueChanged<List<VisitorBuilding>> onBuildingsChanged,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: ManageBuildingsSheet(
          visitorRepo: visitorRepo,
          employees: employees,
          buildings: buildings,
          onBuildingsChanged: onBuildingsChanged,
        ),
      ),
    );
  }

  @override
  State<ManageBuildingsSheet> createState() => _ManageBuildingsSheetState();
}

class _SheetPalette {
  const _SheetPalette({
    required this.isDark,
    required this.gold,
    required this.onGold,
    required this.card,
    required this.surface,
    required this.border,
    required this.textPrimary,
    required this.textMuted,
    required this.chipBg,
  });

  final bool isDark;
  final Color gold;
  final Color onGold;
  final Color card;
  final Color surface;
  final Color border;
  final Color textPrimary;
  final Color textMuted;
  final Color chipBg;

  factory _SheetPalette.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark
        ? const _SheetPalette(
            isDark: true,
            gold: Color(0xFFC5A059),
            onGold: Colors.black,
            card: Color(0xFF161C18),
            surface: Color(0xFF1C241F),
            border: Color(0xFF2A362D),
            textPrimary: Color(0xFFE8E4DC),
            textMuted: Color(0xFF9AA399),
            chipBg: Colors.white10,
          )
        : const _SheetPalette(
            isDark: false,
            gold: Color(0xFFB48228),
            onGold: Colors.white,
            card: Color(0xFFFFFFFF),
            surface: Color(0xFFF8FAFC),
            border: Color(0xFFE2E8F0),
            textPrimary: Color(0xFF0F172A),
            textMuted: Color(0xFF64748B),
            chipBg: Color(0xFFF1F5F9),
          );
  }
}

class _ManageBuildingsSheetState extends State<ManageBuildingsSheet> {
  late List<VisitorBuilding> _buildingList;
  List<Map<String, dynamic>> _attendanceLocations = [];
  bool _isSaving = false;
  bool _loadingLocations = true;

  @override
  void initState() {
    super.initState();
    _buildingList = List.from(widget.buildings);
    _loadAttendanceLocations();
  }

  Future<void> _loadAttendanceLocations() async {
    try {
      final locs = await widget.visitorRepo.listAttendanceLocations();
      if (!mounted) return;
      setState(() {
        _attendanceLocations = locs.where((l) => l['deletedAt'] == null).toList();
        _loadingLocations = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingLocations = false);
    }
  }

  void _showAddOrEditDialog([VisitorBuilding? existing]) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final gateCtrl = TextEditingController(text: existing?.gateName ?? '');
    final addrCtrl = TextEditingController(text: existing?.address ?? '');
    bool waEnabled = existing?.whatsappEnabled ?? true;
    bool emailEnabled = existing?.emailEnabled ?? true;
    final waCheckInCtrl = TextEditingController(text: existing?.checkInWhatsappTemplate ?? '');
    final waSchedCtrl = TextEditingController(text: existing?.scheduleWhatsappTemplate ?? '');
    final emailCheckInSubjCtrl = TextEditingController(text: existing?.checkInEmailSubject ?? '');
    final emailCheckInBodyCtrl = TextEditingController(text: existing?.checkInEmailBody ?? '');
    final emailSchedSubjCtrl = TextEditingController(text: existing?.scheduleEmailSubject ?? '');
    final emailSchedBodyCtrl = TextEditingController(text: existing?.scheduleEmailBody ?? '');
    String? selectedLocId = existing?.attendanceLocationId;

    EmployeeNameOption? selectedOp;
    if (existing?.operatorUserId != null) {
      for (final e in widget.employees) {
        if (e.userId == existing!.operatorUserId) {
          selectedOp = e;
          break;
        }
      }
    } else if (existing?.operatorEmployeeId != null) {
      for (final e in widget.employees) {
        if (e.employeeId == existing!.operatorEmployeeId) {
          selectedOp = e;
          break;
        }
      }
    }

    final isEdit = existing != null;

    showDialog<void>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (dlgCtx, setDlgState) {
          final p = _SheetPalette.of(dlgCtx);
          return AlertDialog(
            backgroundColor: p.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: p.border),
            ),
            title: Row(
              children: [
                Icon(Icons.business_rounded, color: p.gold),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    isEdit ? 'Edit Building & Operator' : 'Add New Building / Desk',
                    style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: p.textPrimary, fontSize: 16),
                  ),
                ),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('BUILDING / SITE NAME *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: nameCtrl,
                      style: GoogleFonts.inter(color: p.textPrimary),
                      decoration: _dialogInputDeco(p, hint: 'e.g. Headquarters / Tower A / Site Office Surat'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('CODE (OPTIONAL)', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                              const SizedBox(height: 6),
                              TextField(
                                controller: codeCtrl,
                                style: GoogleFonts.inter(color: p.textPrimary),
                                decoration: _dialogInputDeco(p, hint: 'e.g. HQ-01'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('GATE / RECEPTION NAME', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                              const SizedBox(height: 6),
                              TextField(
                                controller: gateCtrl,
                                style: GoogleFonts.inter(color: p.textPrimary),
                                decoration: _dialogInputDeco(p, hint: 'e.g. Main Gate / Desk 1'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('GEOFENCED ATTENDANCE LOCATION', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                    const SizedBox(height: 6),
                    NbDropdownButtonFormField<String?>(
                      // ignore: deprecated_member_use — controlled field inside StatefulBuilder
                      value: selectedLocId,
                      isExpanded: true,
                      dropdownColor: p.surface,
                      style: GoogleFonts.inter(color: p.textPrimary, fontSize: 13),
                      decoration: _dialogInputDeco(p, hint: 'Link to geofenced zone (optional)', prefixIcon: Icons.location_on_outlined),
                      items: [
                        DropdownMenuItem<String?>(
                          value: null,
                          child: Text('None / Not linked', style: GoogleFonts.inter(color: p.textMuted, fontSize: 13)),
                        ),
                        ..._attendanceLocations.map((loc) {
                          final id = loc['id']?.toString() ?? '';
                          final name = loc['name']?.toString() ?? 'Location';
                          return DropdownMenuItem<String?>(
                            value: id,
                            child: Text(name, overflow: TextOverflow.ellipsis, style: GoogleFonts.inter(color: p.textPrimary, fontSize: 13)),
                          );
                        }),
                      ],
                      onChanged: (v) => setDlgState(() => selectedLocId = v),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _loadingLocations
                          ? 'Loading geofenced zones…'
                          : 'Links this desk to an attendance geofence for scanner / location checks.',
                      style: GoogleFonts.inter(fontSize: 11, color: p.textMuted),
                    ),
                    const SizedBox(height: 12),
                    Text('ASSIGNED DESK OPERATOR', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                    const SizedBox(height: 6),
                    NbSearchableDropdown<EmployeeNameOption>(
                      items: widget.employees,
                      value: selectedOp,
                      itemLabel: (e) => e.fullName,
                      itemSubtitle: (e) => '${e.designationName ?? "Employee"} • #${e.employeeCode ?? e.employeeId ?? ""}',
                      itemValue: (e) => e.userId,
                      hint: 'Select employee operator for this desk...',
                      prefixIcon: Icons.badge_outlined,
                      dropdownColor: p.surface,
                      decoration: _dialogInputDeco(p, hint: 'Select employee operator for this desk...', prefixIcon: Icons.badge_outlined),
                      onChanged: (v) => setDlgState(() => selectedOp = v),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Only this operator will manage the visitor desk for this specific building.',
                      style: GoogleFonts.inter(fontSize: 11, color: p.textMuted),
                    ),
                    const SizedBox(height: 12),
                    Text('ADDRESS / LOCATION NOTES', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: addrCtrl,
                      style: GoogleFonts.inter(color: p.textPrimary),
                      maxLines: 2,
                      decoration: _dialogInputDeco(p, hint: 'e.g. Ground Floor, East Wing reception counter'),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: ExpansionTile(
                        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        title: Text(
                          'Custom WhatsApp & Email Messages (Optional)',
                          style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.gold),
                        ),
                        subtitle: Text(
                          'Leave blank to use global defaults. Supports {{visitorName}}, {{buildingName}}, {{entryCode}}, {{hostName}}, etc.',
                          style: GoogleFonts.inter(fontSize: 11, color: p.textMuted),
                        ),
                        children: [
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text('Enable WhatsApp for this building', style: GoogleFonts.inter(fontSize: 12.5, color: p.textPrimary)),
                            value: waEnabled,
                            activeTrackColor: p.gold,
                            onChanged: (v) => setDlgState(() => waEnabled = v),
                          ),
                          TextField(
                            controller: waCheckInCtrl,
                            style: GoogleFonts.inter(fontSize: 12.5, color: p.textPrimary),
                            maxLines: 3,
                            decoration: _dialogInputDeco(p, hint: 'Check-In Welcome WhatsApp (blank = global default)'),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: waSchedCtrl,
                            style: GoogleFonts.inter(fontSize: 12.5, color: p.textPrimary),
                            maxLines: 3,
                            decoration: _dialogInputDeco(p, hint: 'Scheduled Visit + {{entryCode}} WhatsApp (blank = global)'),
                          ),
                          const SizedBox(height: 8),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text('Enable Email for this building (when visitor email provided)', style: GoogleFonts.inter(fontSize: 12.5, color: p.textPrimary)),
                            value: emailEnabled,
                            activeTrackColor: p.gold,
                            onChanged: (v) => setDlgState(() => emailEnabled = v),
                          ),
                          TextField(
                            controller: emailCheckInSubjCtrl,
                            style: GoogleFonts.inter(fontSize: 12.5, color: p.textPrimary),
                            decoration: _dialogInputDeco(p, hint: 'Check-In Email Subject (optional)'),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: emailCheckInBodyCtrl,
                            style: GoogleFonts.inter(fontSize: 12.5, color: p.textPrimary),
                            maxLines: 2,
                            decoration: _dialogInputDeco(p, hint: 'Check-In Email Intro (optional)'),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: emailSchedSubjCtrl,
                            style: GoogleFonts.inter(fontSize: 12.5, color: p.textPrimary),
                            decoration: _dialogInputDeco(p, hint: 'Scheduled Email Subject (optional)'),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: emailSchedBodyCtrl,
                            style: GoogleFonts.inter(fontSize: 12.5, color: p.textPrimary),
                            maxLines: 2,
                            decoration: _dialogInputDeco(p, hint: 'Scheduled Email Intro (optional)'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dlgCtx),
                child: Text('Cancel', style: GoogleFonts.inter(color: p.textMuted)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: p.gold, foregroundColor: p.onGold),
                onPressed: () async {
                  final name = nameCtrl.text.trim();
                  if (name.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Please enter building name')),
                    );
                    return;
                  }

                  Navigator.pop(dlgCtx);
                  setState(() => _isSaving = true);

                  try {
                    final payload = {
                      'name': name,
                      'code': codeCtrl.text.trim().isEmpty ? null : codeCtrl.text.trim(),
                      'gateName': gateCtrl.text.trim().isEmpty ? null : gateCtrl.text.trim(),
                      'address': addrCtrl.text.trim().isEmpty ? null : addrCtrl.text.trim(),
                      'operatorEmployeeId': selectedOp?.employeeId,
                      'operatorUserId': selectedOp?.userId,
                      'operatorName': selectedOp?.fullName,
                      'attendanceLocationId': selectedLocId,
                      'whatsappEnabled': waEnabled,
                      'checkInWhatsappTemplate': waCheckInCtrl.text.trim().isEmpty ? null : waCheckInCtrl.text.trim(),
                      'scheduleWhatsappTemplate': waSchedCtrl.text.trim().isEmpty ? null : waSchedCtrl.text.trim(),
                      'emailEnabled': emailEnabled,
                      'checkInEmailSubject': emailCheckInSubjCtrl.text.trim().isEmpty ? null : emailCheckInSubjCtrl.text.trim(),
                      'checkInEmailBody': emailCheckInBodyCtrl.text.trim().isEmpty ? null : emailCheckInBodyCtrl.text.trim(),
                      'scheduleEmailSubject': emailSchedSubjCtrl.text.trim().isEmpty ? null : emailSchedSubjCtrl.text.trim(),
                      'scheduleEmailBody': emailSchedBodyCtrl.text.trim().isEmpty ? null : emailSchedBodyCtrl.text.trim(),
                    };

                    VisitorBuilding updated;
                    if (isEdit) {
                      updated = await widget.visitorRepo.updateBuilding(existing.id, payload);
                      final idx = _buildingList.indexWhere((b) => b.id == existing.id);
                      if (idx >= 0) _buildingList[idx] = updated;
                    } else {
                      updated = await widget.visitorRepo.createBuilding(payload);
                      _buildingList.add(updated);
                    }

                    widget.onBuildingsChanged(_buildingList);
                    if (mounted) {
                      setState(() => _isSaving = false);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(isEdit ? 'Building updated' : 'Building added successfully'),
                          backgroundColor: Colors.green.shade800,
                        ),
                      );
                    }
                  } catch (e) {
                    if (mounted) {
                      setState(() => _isSaving = false);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Error saving building: $e'), backgroundColor: Colors.red.shade900),
                      );
                    }
                  }
                },
                child: Text(isEdit ? 'Save Changes' : 'Add Building', style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _deleteBuilding(VisitorBuilding b) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final p = _SheetPalette.of(ctx);
        return AlertDialog(
          backgroundColor: p.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
          title: Text('Remove Building', style: GoogleFonts.inter(color: p.textPrimary, fontWeight: FontWeight.bold)),
          content: Text('Remove "${b.name}" from active visitor desks? Existing visitor logs will remain preserved.',
              style: GoogleFonts.inter(color: p.textMuted)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel', style: GoogleFonts.inter(color: p.textMuted))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove'),
            ),
          ],
        );
      },
    );

    if (confirm != true) return;
    setState(() => _isSaving = true);
    try {
      await widget.visitorRepo.deleteBuilding(b.id);
      _buildingList.removeWhere((item) => item.id == b.id);
      widget.onBuildingsChanged(_buildingList);
      if (mounted) {
        setState(() => _isSaving = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red.shade900));
      }
    }
  }

  InputDecoration _dialogInputDeco(_SheetPalette p, {required String hint, IconData? prefixIcon}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: GoogleFonts.inter(color: p.textMuted, fontSize: 13),
      prefixIcon: prefixIcon != null ? Icon(prefixIcon, color: p.gold, size: 18) : null,
      filled: true,
      fillColor: p.surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.gold, width: 1.5)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      isDense: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _SheetPalette.of(context);
    final mediaQuery = MediaQuery.of(context);
    final isDesktop = mediaQuery.size.width > 700;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isDesktop ? 680 : double.infinity,
          maxHeight: mediaQuery.size.height * 0.85,
        ),
        child: Container(
          margin: isDesktop ? const EdgeInsets.all(24) : EdgeInsets.zero,
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: isDesktop ? BorderRadius.circular(18) : const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border.all(color: p.border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: p.isDark ? 0.5 : 0.16),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 14, 14),
                child: Row(
                  children: [
                    Icon(Icons.apartment_rounded, color: p.gold, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Manage Buildings & Operators', style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 16, color: p.textPrimary)),
                          Text('Configure facilities and assign desk operators for visitor management',
                              style: GoogleFonts.inter(color: p.textMuted, fontSize: 11)),
                        ],
                      ),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: p.gold,
                        foregroundColor: p.onGold,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                      onPressed: () => _showAddOrEditDialog(),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: Text('Add Building', style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: p.textMuted),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: p.border),

              // Buildings list
              Flexible(
                child: _isSaving
                    ? Center(child: Padding(padding: const EdgeInsets.all(40), child: CircularProgressIndicator(color: p.gold)))
                    : _buildingList.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(40),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.location_city_outlined, size: 48, color: p.textMuted),
                                const SizedBox(height: 12),
                                Text('No buildings configured yet', style: GoogleFonts.inter(color: p.textPrimary, fontWeight: FontWeight.bold, fontSize: 15)),
                                const SizedBox(height: 6),
                                Text(
                                  'Tap "+ Add Building" to set up your first reception desk and assign an employee operator.',
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.inter(color: p.textMuted, fontSize: 12),
                                ),
                              ],
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(16),
                            shrinkWrap: true,
                            itemCount: _buildingList.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (ctx, i) {
                              final b = _buildingList[i];
                              return Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: p.border),
                                ),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 20,
                                      backgroundColor: p.gold.withValues(alpha: 0.15),
                                      child: Icon(Icons.business_rounded, color: p.gold, size: 20),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  b.name,
                                                  style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: p.textPrimary, fontSize: 14),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                              if (b.code != null && b.code!.isNotEmpty) ...[
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: p.chipBg,
                                                    borderRadius: BorderRadius.circular(6),
                                                  ),
                                                  child: Text(b.code!, style: GoogleFonts.inter(fontSize: 10, color: p.textMuted, fontWeight: FontWeight.bold)),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          Row(
                                            children: [
                                              Icon(Icons.badge_outlined, size: 14, color: p.gold),
                                              const SizedBox(width: 5),
                                              Text(
                                                b.operatorName != null ? 'Operator: ${b.operatorName}' : 'No Operator Assigned (Admin managed)',
                                                style: GoogleFonts.inter(
                                                  fontSize: 12,
                                                  color: b.operatorName != null ? p.textPrimary : p.textMuted,
                                                  fontWeight: b.operatorName != null ? FontWeight.w600 : FontWeight.normal,
                                                ),
                                              ),
                                              if (b.gateName != null && b.gateName!.isNotEmpty) ...[
                                                Text(' • ${b.gateName}', style: GoogleFonts.inter(fontSize: 12, color: p.textMuted)),
                                              ],
                                            ],
                                          ),
                                          if (b.attendanceLocationId != null) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              'Geofence: ${b.attendanceLocationName ?? b.attendanceLocationId}',
                                              style: GoogleFonts.inter(fontSize: 11, color: p.gold),
                                            ),
                                          ],
                                          if (b.address != null && b.address!.isNotEmpty) ...[
                                            const SizedBox(height: 2),
                                            Text(b.address!, style: GoogleFonts.inter(fontSize: 11, color: p.textMuted)),
                                          ],
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Edit Building & Operator',
                                      icon: Icon(Icons.edit_outlined, color: p.gold, size: 18),
                                      onPressed: () => _showAddOrEditDialog(b),
                                    ),
                                    IconButton(
                                      tooltip: 'Remove',
                                      icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 18),
                                      onPressed: () => _deleteBuilding(b),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
