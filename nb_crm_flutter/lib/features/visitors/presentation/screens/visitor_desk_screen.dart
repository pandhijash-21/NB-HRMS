import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nb_crm_flutter/core/network/app_config.dart';
import 'package:nb_crm_flutter/core/utils/open_url.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:nb_crm_flutter/features/admin/data/admin_repository.dart';
import 'package:nb_crm_flutter/features/admin/domain/admin_models.dart';
import 'package:nb_crm_flutter/features/auth/domain/permissions.dart';
import 'package:nb_crm_flutter/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:nb_crm_flutter/features/crm/data/crm_repository.dart';
import 'package:nb_crm_flutter/features/lookups/presentation/lookup_dropdown.dart';
import 'package:nb_crm_flutter/features/visitors/data/visitor_repository.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_lookup_keys.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_models.dart';
import 'package:nb_crm_flutter/features/visitors/presentation/widgets/manage_buildings_sheet.dart';
import 'package:nb_crm_flutter/features/visitors/presentation/widgets/visitor_desk_scanner_sheet.dart';

/// Adaptive gold/bronze + dark/light palette matching NB-HRMS standard design language.
class _VmsPalette {
  const _VmsPalette({
    required this.isDark,
    required this.gold,
    required this.onGold,
    required this.bg,
    required this.card,
    required this.surface,
    required this.border,
    required this.textPrimary,
    required this.textMuted,
    required this.toastBg,
    required this.green,
    required this.amber,
    required this.blue,
    required this.red,
    required this.purple,
    required this.slate,
  });

  final bool isDark;
  final Color gold;
  final Color onGold;
  final Color bg;
  final Color card;
  final Color surface;
  final Color border;
  final Color textPrimary;
  final Color textMuted;
  final Color toastBg;
  final Color green;
  final Color amber;
  final Color blue;
  final Color red;
  final Color purple;
  final Color slate;

  factory _VmsPalette.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      return const _VmsPalette(
        isDark: true,
        gold: Color(0xFFC5A059),
        onGold: Colors.black,
        bg: Color(0xFF121212),
        card: Color(0xFF1E1B18),
        surface: Color(0xFF25221E),
        border: Color(0xFF3E3830),
        textPrimary: Color(0xFFE8E4DC),
        textMuted: Color(0xFFB3ADA0),
        toastBg: Color(0xFF1E1B18),
        green: Color(0xFF22C55E),
        amber: Color(0xFFF59E0B),
        blue: Color(0xFF3B82F6),
        red: Color(0xFFEF4444),
        purple: Color(0xFFA855F7),
        slate: Color(0xFF94A3B8),
      );
    }
    return const _VmsPalette(
      isDark: false,
      gold: Color(0xFFB48228),
      onGold: Colors.white,
      bg: Color(0xFFF4F6F8),
      card: Color(0xFFFFFFFF),
      surface: Color(0xFFF8FAFC),
      border: Color(0xFFE2E8F0),
      textPrimary: Color(0xFF0F172A),
      textMuted: Color(0xFF64748B),
      toastBg: Color(0xFF0F172A),
      green: Color(0xFF16A34A),
      amber: Color(0xFFD97706),
      blue: Color(0xFF2563EB),
      red: Color(0xFFDC2626),
      purple: Color(0xFF9333EA),
      slate: Color(0xFF475569),
    );
  }
}

enum _VmsLedgerTab {
  inBuilding,
  expected,
  checkedOut,
  overstay,
  couriers,
}

class VisitorDeskScreen extends StatefulWidget {
  const VisitorDeskScreen({super.key});

  @override
  State<VisitorDeskScreen> createState() => _VisitorDeskScreenState();
}

class _VisitorDeskScreenState extends State<VisitorDeskScreen> {
  late final VisitorRepository _visitorRepo;
  late final AdminRepository _adminRepo;

  // Data state
  VisitorStats _stats = const VisitorStats();
  List<VisitorLog> _visitors = [];
  List<CourierLog> _couriers = [];
  VisitorDeskConfig _config = const VisitorDeskConfig();
  List<EmployeeNameOption> _employees = [];
  DeskScopeInfo _deskScope = const DeskScopeInfo();
  List<VisitorBuilding> _buildings = [];
  VisitorBuilding? _selectedBuilding;

  bool _loading = true;
  String? _errorMessage;

  // Filter & Search
  _VmsLedgerTab _activeTab = _VmsLedgerTab.inBuilding;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  // Real-time clock & periodic polling
  Timer? _clockTimer;
  Timer? _pollTimer;
  DateTime _now = DateTime.now();

  // Check-In Form Controllers & State
  final _formKey = GlobalKey<FormState>();
  final _phoneCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _companyCtrl = TextEditingController();
  final _clientCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _idNumberCtrl = TextEditingController();
  final _vehicleCtrl = TextEditingController();
  final _remarksCtrl = TextEditingController();
  final _membersCountCtrl = TextEditingController(text: '1');
  final _memberNamesCtrl = TextEditingController();

  String _selectedVisitorType = 'CLIENT';
  String _selectedPurpose = 'MEETING';
  // Retained for profile autofill compatibility; not shown on minimal walk-in form.
  // ignore: unused_field, prefer_final_fields
  String _selectedMeetingLocation = 'RECEPTION_LOUNGE';
  // Retained for profile autofill compatibility; not shown on minimal walk-in form.
  // ignore: unused_field, prefer_final_fields
  String _selectedIdType = 'AADHAAR';
  EmployeeNameOption? _selectedHost;
  List<ChannelPartnerOption> _channelPartners = [];
  List<VisitorCpOption> _visitorCps = [];
  ChannelPartnerOption? _selectedChannelPartner;
  ChannelPartnerOption? _referredByCp;
  CpCustomerMatch? _cpCustomerMatch;
  EmployeeNameOption? _assignedToEmployee;
  EmployeeNameOption? _currentlyHandledByEmployee;
  bool _isNewCp = false;
  /// Walk-in terminal is always immediate check-in; scheduling uses the schedule dialog.
  final bool _checkInNow = true;
  bool _showKpis = true;
  double _leftPaneWidth = 440;
  final Set<String> _declaredAssets = {};
  ReturningVisitorProfile? _returningProfile;
  bool _submittingCheckIn = false;
  Timer? _phoneLookupDebounce;

  static const _prefsKpiKey = 'visitor_desk_show_kpis';
  static const _prefsLeftWidthKey = 'visitor_desk_left_pane_width';

  bool get _isChannelPartner {
    final t = _selectedVisitorType.toUpperCase();
    return t == 'CHANNEL_PARTNER' || t == 'VISITOR_CP';
  }

  bool get _needsCompanyClient {
    final t = _selectedVisitorType.toUpperCase();
    return t == 'CHANNEL_PARTNER' || t == 'VISITOR_CP' || t == 'DSA' || t == 'CP';
  }

  bool get _isCpCustomerType => _selectedVisitorType.toUpperCase() == 'CP_CUSTOMER';

  // Mobile navigation tab (0: Check-In Terminal, 1: Live Ledger)
  int _mobileTab = 0;

  @override
  void initState() {
    super.initState();
    _visitorRepo = context.read<VisitorRepository>();
    _adminRepo = context.read<AdminRepository>();

    _loadUiPrefs();
    _startClock();
    _loadInitialData();

    // Auto-refresh ledger every 20 seconds
    _pollTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) _refreshData(silent: true);
    });

    _searchCtrl.addListener(() {
      setState(() => _searchQuery = _searchCtrl.text.trim().toLowerCase());
    });
  }

  Future<void> _loadUiPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _showKpis = prefs.getBool(_prefsKpiKey) ?? true;
        _leftPaneWidth = (prefs.getDouble(_prefsLeftWidthKey) ?? 440).clamp(320, 640);
      });
    } catch (_) {}
  }

  Future<void> _persistKpiPref(bool value) async {
    setState(() => _showKpis = value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsKpiKey, value);
    } catch (_) {}
  }

  Future<void> _persistLeftWidth(double value) async {
    final clamped = value.clamp(320.0, 640.0);
    setState(() => _leftPaneWidth = clamped);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_prefsLeftWidthKey, clamped);
    } catch (_) {}
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _pollTimer?.cancel();
    _phoneLookupDebounce?.cancel();
    _searchCtrl.dispose();
    _phoneCtrl.dispose();
    _nameCtrl.dispose();
    _companyCtrl.dispose();
    _clientCtrl.dispose();
    _emailCtrl.dispose();
    _idNumberCtrl.dispose();
    _vehicleCtrl.dispose();
    _remarksCtrl.dispose();
    _membersCountCtrl.dispose();
    _memberNamesCtrl.dispose();
    super.dispose();
  }

  void _startClock() {
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
    });
  }

  Future<void> _loadInitialData() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        _visitorRepo.getMyDeskScope().catchError((_) => const DeskScopeInfo(isAdmin: true)),
        _visitorRepo.listBuildings().catchError((_) => <VisitorBuilding>[]),
        _visitorRepo.getConfig(),
        _adminRepo.listEmployeeNames().catchError((_) => <EmployeeNameOption>[]),
        _visitorRepo.listChannelPartners().catchError((_) => <ChannelPartnerOption>[]),
        _visitorRepo.listVisitorCps().catchError((_) => <VisitorCpOption>[]),
      ]);

      final deskScope = results[0] as DeskScopeInfo;
      final buildings = results[1] as List<VisitorBuilding>;
      final channelPartners = results[4] as List<ChannelPartnerOption>;
      final visitorCps = results[5] as List<VisitorCpOption>;
      VisitorBuilding? selectedB;

      if (deskScope.isOperator && !deskScope.isAdmin) {
        selectedB = deskScope.assignedBuilding;
      }

      final dataResults = await Future.wait([
        _visitorRepo.getStats(buildingId: selectedB?.id),
        _visitorRepo.listVisitors(buildingId: selectedB?.id),
        _visitorRepo.listCouriers(buildingId: selectedB?.id),
      ]);

      if (!mounted) return;
      setState(() {
        _deskScope = deskScope;
        _buildings = buildings;
        _selectedBuilding = selectedB;
        _config = results[2] as VisitorDeskConfig;
        _employees = (results[3] as List<EmployeeNameOption>)
            .where((e) =>
                !e.fullName.toLowerCase().contains('superadmin') &&
                e.userId.toLowerCase() != 'superadmin' &&
                (e.employeeCode?.toLowerCase() != 'superadmin'))
            .toList();
        _channelPartners = channelPartners;
        _visitorCps = visitorCps;
        _stats = dataResults[0] as VisitorStats;
        _visitors = dataResults[1] as List<VisitorLog>;
        _couriers = dataResults[2] as List<CourierLog>;
        _loading = false;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = 'Failed to load front desk data. Please tap retry.';
      });
    }
  }

  Future<void> _refreshData({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final results = await Future.wait([
        _visitorRepo.getStats(buildingId: _selectedBuilding?.id),
        _visitorRepo.listVisitors(buildingId: _selectedBuilding?.id),
        _visitorRepo.listCouriers(buildingId: _selectedBuilding?.id),
      ]);
      if (!mounted) return;
      setState(() {
        _stats = results[0] as VisitorStats;
        _visitors = results[1] as List<VisitorLog>;
        _couriers = results[2] as List<CourierLog>;
        if (!silent) _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (!silent) {
        setState(() => _loading = false);
        _showToast('Failed to refresh data', isError: true);
      }
    }
  }

  EmployeeNameOption? _findEmployeeById(int? employeeId) {
    if (employeeId == null) return null;
    for (final e in _employees) {
      if (e.employeeId == employeeId) return e;
    }
    return null;
  }

  void _onPhoneChanged(String value) {
    _phoneLookupDebounce?.cancel();
    final clean = value.replaceAll(RegExp(r'\D'), '');
    if (clean.length == 10) {
      _phoneLookupDebounce = Timer(const Duration(milliseconds: 300), () async {
        final profile = await _visitorRepo.lookupPhone(clean);
        if (!mounted) return;

        // Autofill unregistered Visitor CP from Hub / visitor-cps when phone matches.
        final visitorCpMatch = _visitorCps.where((c) {
          final p = (c.phoneNumber).replaceAll(RegExp(r'\D'), '');
          final last10 = p.length > 10 ? p.substring(p.length - 10) : p;
          return last10 == clean;
        });
        if (profile == null && visitorCpMatch.isNotEmpty) {
          final cp = visitorCpMatch.first;
          setState(() {
            _returningProfile = ReturningVisitorProfile(
              visitorName: cp.visitorName,
              phoneNumber: clean,
              companyName: cp.companyName,
              email: cp.email,
              visitorType: 'VISITOR_CP',
              isVisitorCp: true,
              isNewCp: true,
              hubPartnerId: cp.hubPartnerId,
            );
          });
          _autofillFromProfile(_returningProfile!);
          return;
        }

        if (profile == null) {
          setState(() => _returningProfile = null);
          return;
        }
        setState(() => _returningProfile = profile);
        if (profile.isCpSelf) {
          _autofillFromProfile(profile);
        } else if (_isCpCustomerType || profile.crmLeadId != null) {
          _maybeMatchCpCustomer();
        }
      });
    } else {
      if (_returningProfile != null) {
        setState(() => _returningProfile = null);
      }
    }
  }

  Future<void> _maybeMatchCpCustomer() async {
    final match = await _visitorRepo.matchCpCustomer(
      phoneNumber: _phoneCtrl.text.trim(),
      visitorName: _nameCtrl.text.trim(),
      email: _emailCtrl.text.trim(),
      companyName: _companyCtrl.text.trim(),
      cpId: _referredByCp?.id,
    );
    if (!mounted || match == null) return;
    setState(() => _cpCustomerMatch = match);
    if (match.leadName != null && _nameCtrl.text.trim().isEmpty) {
      _nameCtrl.text = match.leadName!;
    }
    if (match.companyName != null && _companyCtrl.text.trim().isEmpty) {
      _companyCtrl.text = match.companyName!;
    }
    if (match.currentCpId != null) {
      final cp = _channelPartners.where((c) => c.id == match.currentCpId);
      if (cp.isNotEmpty) {
        setState(() => _referredByCp = cp.first);
      }
    }
  }

  Future<void> _promptOwningCpForCustomer(ChannelPartnerOption? suggested) async {
    ChannelPartnerOption? selected = suggested ?? _referredByCp;
    final confirmed = await showDialog<ChannelPartnerOption>(
      context: context,
      builder: (ctx) {
        final p = _VmsPalette.of(ctx);
        return StatefulBuilder(
          builder: (ctx, setDlg) => AlertDialog(
            backgroundColor: p.card,
            title: Text('Which CP owns this customer?', style: GoogleFonts.inter(color: p.textPrimary, fontWeight: FontWeight.bold)),
            content: SizedBox(
              width: 420,
              child: NbSearchableDropdown<ChannelPartnerOption>(
                items: _channelPartners,
                value: selected,
                hint: 'Select referring Channel Partner',
                itemLabel: (c) => c.displayName,
                itemSubtitle: (c) => c.phone ?? c.email,
                onChanged: (v) => setDlg(() => selected = v),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Skip', style: TextStyle(color: p.textMuted))),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: p.gold, foregroundColor: p.onGold),
                onPressed: selected == null ? null : () => Navigator.pop(ctx, selected),
                child: const Text('Confirm CP'),
              ),
            ],
          ),
        );
      },
    );
    if (confirmed != null && mounted) {
      setState(() => _referredByCp = confirmed);
      final profile = _returningProfile;
      if (profile?.crmLeadId != null &&
          profile!.crmLeadHubPartnerId != null &&
          profile.crmLeadHubPartnerId != confirmed.id) {
        await _openTransferLeadToCpDialog(profile, _VmsPalette.of(context), preselected: confirmed);
      }
    }
  }

  void _onChannelPartnerSelected(ChannelPartnerOption? cp) {
    if (cp == null) {
      setState(() {
        _selectedChannelPartner = null;
        _isNewCp = false;
      });
      return;
    }
    final cleanPhone = (cp.phone ?? '').replaceAll(RegExp(r'\D'), '');
    final phone10 = cleanPhone.length > 10 ? cleanPhone.substring(cleanPhone.length - 10) : cleanPhone;
    if (phone10.isNotEmpty) _phoneCtrl.text = phone10;
    final contactName = (cp.contactPersonName ?? '').trim();
    final firmName = (cp.companyOrFirmName ?? '').trim();
    _nameCtrl.text = contactName.isNotEmpty ? contactName : firmName;
    if (firmName.isNotEmpty) _companyCtrl.text = firmName;
    if (cp.email.trim().isNotEmpty) _emailCtrl.text = cp.email.trim();

    final assignedEmp = _findEmployeeById(cp.assignedToEmployeeId);
    setState(() {
      _selectedChannelPartner = cp;
      _selectedVisitorType = 'CHANNEL_PARTNER';
      _isNewCp = cp.isNewCp;
      _assignedToEmployee = assignedEmp;
      _currentlyHandledByEmployee = assignedEmp;
      _selectedHost = assignedEmp;
    });
    _showToast(
      assignedEmp != null
          ? 'Loaded CP ${cp.displayName} (Assigned to ${assignedEmp.fullName})'
          : 'Loaded CP ${cp.displayName} — please select available staff',
    );
  }

  Future<void> _openTransferLeadToCpDialog(
    ReturningVisitorProfile profile,
    _VmsPalette p, {
    ChannelPartnerOption? preselected,
  }) async {
    if (profile.crmLeadId == null || profile.isCpSelf) return;
    final currentCpId = profile.crmLeadHubPartnerId;
    final currentCpName = profile.crmLeadCpName;
    final candidates = _channelPartners
        .where((c) =>
            (currentCpId == null || c.id != currentCpId) &&
            (currentCpName == null || c.displayName.toLowerCase() != currentCpName.toLowerCase()))
        .toList();

    if (candidates.isEmpty) {
      _showToast('No other registered Channel Partners found in NB Hub.', isError: true);
      return;
    }

    ChannelPartnerOption? selectedTarget = preselected;
    final remarksCtrl = TextEditingController();
    bool submitting = false;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: p.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: p.border),
          ),
          title: Row(
            children: [
              Icon(Icons.swap_horiz_rounded, color: p.purple),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Transfer customer to another CP',
                  style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.bold, color: p.textPrimary),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Customer: ${profile.crmLeadName ?? profile.visitorName} (${profile.phoneNumber})',
                  style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: p.textPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  'Current CP: ${currentCpName ?? "Direct / Unassigned"}',
                  style: GoogleFonts.inter(fontSize: 12, color: p.textMuted),
                ),
                const SizedBox(height: 14),
                NbSearchableDropdown<ChannelPartnerOption>(
                  label: 'Target Registered Channel Partner *',
                  hint: 'Choose registered CP from NB Hub',
                  items: candidates,
                  value: selectedTarget,
                  itemLabel: (c) => c.displayName,
                  itemSubtitle: (c) => '${c.phone ?? ""} ${c.companyOrFirmName != null ? "• ${c.companyOrFirmName}" : ""}'.trim(),
                  prefixIcon: Icons.handshake_outlined,
                  onChanged: (val) => setDlgState(() => selectedTarget = val),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: remarksCtrl,
                  maxLines: 2,
                  style: TextStyle(color: p.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Transfer Reason / Notes (Optional)',
                    labelStyle: TextStyle(color: p.textMuted, fontSize: 12),
                    hintText: 'e.g., Customer visited front desk with this CP',
                    hintStyle: TextStyle(color: p.textMuted, fontSize: 12),
                    filled: true,
                    fillColor: p.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: p.border),
                    ),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(ctx, false),
              child: Text('Cancel', style: TextStyle(color: p.textMuted)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: p.purple,
                foregroundColor: Colors.white,
              ),
              onPressed: submitting || selectedTarget == null
                  ? null
                  : () async {
                      setDlgState(() => submitting = true);
                      final crmRepo = context.read<CrmRepository>();
                      try {
                        try {
                          await _visitorRepo.transferCustomerToCp(
                            leadId: profile.crmLeadId!,
                            toCpId: selectedTarget!.id,
                            toCpName: selectedTarget!.displayName,
                            remarks: remarksCtrl.text.trim().isNotEmpty ? remarksCtrl.text.trim() : null,
                          );
                        } catch (_) {
                          await crmRepo.transferLeadToCp(
                            profile.crmLeadId!,
                            toCpId: selectedTarget!.id,
                            toCpName: selectedTarget!.displayName,
                            remarks: remarksCtrl.text.trim().isNotEmpty ? remarksCtrl.text.trim() : null,
                            source: 'FRONT_DESK',
                          );
                        }
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        setDlgState(() => submitting = false);
                        if (mounted) _showToast(e.toString(), isError: true);
                      }
                    },
              icon: submitting
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.check_rounded, size: 16),
              label: Text(submitting ? 'Transferring...' : 'Transfer customer'),
            ),
          ],
        ),
      ),
    );
    remarksCtrl.dispose();

    if (confirmed == true && mounted) {
      _showToast('Customer transferred to ${selectedTarget?.displayName ?? "new CP"}');
      final updated = await context.read<VisitorRepository>().lookupPhone(profile.phoneNumber);
      if (mounted && updated != null) {
        setState(() {
          _returningProfile = updated;
          _referredByCp = selectedTarget;
        });
      }
    }
  }

  void _autofillFromProfile(ReturningVisitorProfile p) {
    _nameCtrl.text = p.visitorName;
    if (p.companyName != null) _companyCtrl.text = p.companyName!;
    if (p.email != null) _emailCtrl.text = p.email!;
    if (p.govIdNumber != null) _idNumberCtrl.text = p.govIdNumber!;
    setState(() {
      final type = p.isVisitorCp
          ? 'VISITOR_CP'
          : (p.isChannelPartner ? 'CHANNEL_PARTNER' : p.visitorType);
      _selectedVisitorType = type;
      if (p.govIdType != null) _selectedIdType = p.govIdType!;
      if (p.isCpSelf) {
        _isNewCp = p.isNewCp || p.isVisitorCp;
        if (p.hubPartnerId != null) {
          final cpMatch = _channelPartners.where((c) => c.id == p.hubPartnerId);
          if (cpMatch.isNotEmpty) _selectedChannelPartner = cpMatch.first;
        }
        final assignedEmp = _findEmployeeById(p.assignedToEmployeeId ?? p.lastHostId);
        _assignedToEmployee = assignedEmp;
        _currentlyHandledByEmployee = assignedEmp;
        _selectedHost = assignedEmp;
      } else if (p.lastHostId != null) {
        final match = _employees.where((e) => e.employeeId == p.lastHostId);
        if (match.isNotEmpty) {
          _selectedHost = match.first;
        }
      }
      if (p.crmLeadHubPartnerId != null) {
        final ref = _channelPartners.where((c) => c.id == p.crmLeadHubPartnerId);
        if (ref.isNotEmpty) _referredByCp = ref.first;
      }
    });
    _showToast(
      p.isCpSelf
          ? 'Channel Partner matched & autofilled (${p.assignedToName ?? "Unassigned"})'
          : 'Autofilled visitor profile (${p.totalVisits} prior visits)',
    );
  }

  Future<void> _submitCheckIn() async {
    final allowed = _checkInNow ? _canCheckIn : _canPreRegister;
    if (!allowed) {
      _showToast(
        _checkInNow
            ? 'You do not have DESK_CHECKIN permission'
            : 'You do not have DESK_PREREGISTER permission',
        isError: true,
      );
      return;
    }
    if (_checkInNow && !visitorHasBuildingAssigned(
          buildingId: _selectedBuilding?.id,
          buildingName: _selectedBuilding?.name,
        )) {
      _showToast(kVisitorBuildingRequiredMessage, isError: true);
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    EmployeeNameOption? effectiveHost = _selectedHost;
    if (_isChannelPartner) {
      effectiveHost = _currentlyHandledByEmployee ?? _assignedToEmployee;
      if (_assignedToEmployee?.employeeId == null || _currentlyHandledByEmployee?.employeeId == null) {
        _showToast('Please select both Assigned To and Currently Handled By staff', isError: true);
        return;
      }
    } else if (effectiveHost == null || effectiveHost.employeeId == null) {
      _showToast('Please select a Host Employee (To meet)', isError: true);
      return;
    }

    if (_needsCompanyClient) {
      if (_companyCtrl.text.trim().isEmpty || _clientCtrl.text.trim().isEmpty) {
        _showToast('Company name and Client name are required for CP / DSA', isError: true);
        return;
      }
    }

    setState(() => _submittingCheckIn = true);

    try {
      final isNewCpWalkIn = _isChannelPartner &&
          _selectedChannelPartner == null &&
          (_returningProfile?.hubPartnerId == null);
      final payload = {
        'visitorName': _nameCtrl.text.trim(),
        'phoneNumber': _phoneCtrl.text.trim(),
        'companyName': _companyCtrl.text.trim().isNotEmpty ? _companyCtrl.text.trim() : null,
        'clientName': _clientCtrl.text.trim().isNotEmpty ? _clientCtrl.text.trim() : null,
        'visitorType': _selectedVisitorType,
        'purpose': _selectedPurpose,
        'hostEmployeeId': effectiveHost!.employeeId,
        'buildingId': _selectedBuilding?.id,
        'buildingName': _selectedBuilding?.name,
        'checkInNow': true,
        'membersCount': 1,
        if (_isChannelPartner) ...{
          'assignedToEmployeeId': _assignedToEmployee?.employeeId,
          'assignedToName': _assignedToEmployee?.fullName,
          'currentlyHandledById': _currentlyHandledByEmployee?.employeeId,
          'currentlyHandledByName': _currentlyHandledByEmployee?.fullName,
          'hubPartnerId': _selectedChannelPartner?.id ?? _returningProfile?.hubPartnerId,
          'isNewCp': _isNewCp || isNewCpWalkIn || _selectedVisitorType.toUpperCase() == 'VISITOR_CP',
        },
        if (_isCpCustomerType) ...{
          'referredByCpId': _referredByCp?.id,
          'referredByCpName': _referredByCp?.displayName,
          'crmLeadId': _cpCustomerMatch?.leadId ?? _returningProfile?.crmLeadId,
          if (_cpCustomerMatch != null) 'cpMatchScore': _cpCustomerMatch!.score,
        },
      };

      final checkedInVisitor = await _visitorRepo.checkIn(payload);

      if (!mounted) return;
      _showToast('Visitor ${checkedInVisitor.visitorName} checked in successfully!');
      _resetForm();
      await _refreshData(silent: true);

      if (mounted) {
        _showBadgeDialog(checkedInVisitor);
      }
    } catch (e) {
      if (!mounted) return;
      _showToast('Check-in failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _submittingCheckIn = false);
    }
  }

  void _resetForm() {
    _formKey.currentState?.reset();
    _phoneCtrl.clear();
    _nameCtrl.clear();
    _companyCtrl.clear();
    _clientCtrl.clear();
    _emailCtrl.clear();
    _idNumberCtrl.clear();
    _vehicleCtrl.clear();
    _remarksCtrl.clear();
    _membersCountCtrl.text = '1';
    _memberNamesCtrl.clear();
    setState(() {
      _returningProfile = null;
      _declaredAssets.clear();
      _selectedHost = null;
      _selectedChannelPartner = null;
      _referredByCp = null;
      _cpCustomerMatch = null;
      _assignedToEmployee = null;
      _currentlyHandledByEmployee = null;
      _isNewCp = false;
    });
  }

  void _openInAppScanner() {
    VisitorDeskScannerSheet.show(
      context,
      visitorRepo: _visitorRepo,
      buildingId: _selectedBuilding?.id,
      onScanned: (_) => _refreshData(silent: true),
    );
  }

  Future<void> _openScannerLinkDialog() async {
    final p = _VmsPalette.of(context);
    final pinCtrl = TextEditingController();
    final labelCtrl = TextEditingController(text: _selectedBuilding?.displayName ?? 'Front Desk Scanner');
    bool creating = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: p.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
          title: Text('Open scanner link', style: GoogleFonts.inter(color: p.textPrimary, fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: labelCtrl,
                  style: TextStyle(color: p.textPrimary),
                  decoration: _inputDecoration(p, hint: 'Label', prefixIcon: Icons.label_outline_rounded),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  style: TextStyle(color: p.textPrimary, letterSpacing: 3),
                  decoration: _inputDecoration(p, hint: '4–8 digit PIN', prefixIcon: Icons.lock_outline_rounded)
                      .copyWith(counterText: ''),
                ),
                const SizedBox(height: 6),
                Text(
                  'Creates a PIN-protected public scanner page for another device.',
                  style: GoogleFonts.inter(fontSize: 12, color: p.textMuted),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: creating ? null : () => Navigator.pop(ctx), child: Text('Cancel', style: TextStyle(color: p.textMuted))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: p.gold, foregroundColor: p.onGold),
              onPressed: creating
                  ? null
                  : () async {
                      final pin = pinCtrl.text.trim();
                      if (!RegExp(r'^\d{4,8}$').hasMatch(pin)) {
                        _showToast('PIN must be 4–8 digits', isError: true);
                        return;
                      }
                      setDlg(() => creating = true);
                      try {
                        final link = await _visitorRepo.createScannerLink(
                          pin: pin,
                          label: labelCtrl.text.trim(),
                          buildingId: _selectedBuilding?.id,
                        );
                        final origin = Uri.base.origin;
                        final path = link.urlPath ?? '/visitor-scanner/${link.token}';
                        final url = link.url?.isNotEmpty == true
                            ? link.url!
                            : (kIsWeb ? '$origin$path' : '${AppConfig.apiBaseUrl.replaceAll(RegExp(r"/api/?$"), "")}$path');
                        await Clipboard.setData(ClipboardData(text: url));
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (!mounted) return;
                        _showToast('Scanner link copied');
                        if (kIsWeb && mounted) {
                          final open = await showDialog<bool>(
                            context: context,
                            builder: (d) => AlertDialog(
                              backgroundColor: p.card,
                              title: Text('Open scanner page?', style: GoogleFonts.inter(color: p.textPrimary)),
                              content: Text(url, style: GoogleFonts.inter(color: p.textMuted, fontSize: 12)),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Later')),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(backgroundColor: p.gold, foregroundColor: p.onGold),
                                  onPressed: () => Navigator.pop(d, true),
                                  child: const Text('Open'),
                                ),
                              ],
                            ),
                          );
                          if (open == true && mounted) {
                            context.push('/visitor-scanner/${link.token}');
                          }
                        }
                      } catch (e) {
                        setDlg(() => creating = false);
                        _showToast('$e', isError: true);
                      }
                    },
              child: Text(creating ? 'Creating…' : 'Create & Copy URL'),
            ),
          ],
        ),
      ),
    );
    pinCtrl.dispose();
    labelCtrl.dispose();
  }

  // Checkout recording retired (entry-only). Kept as a no-op guard if any legacy UI calls it.
  // ignore: unused_element
  Future<void> _handleCheckOut(VisitorLog visitor) async {
    _showToast('Checkout recording has been removed (entry-only mode).', isError: true);
  }

  void _notifyHost(VisitorLog visitor) {
    _showToast('Notification sent to Host: ${visitor.hostEmployeeName ?? "Host"}');
  }

  void _showToast(String msg, {bool isError = false}) {
    if (!mounted) return;
    final p = _VmsPalette.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w500)),
          backgroundColor: isError ? p.red : p.toastBg,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: isError ? p.red : p.gold, width: 0.8),
          ),
          duration: const Duration(seconds: 3),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final p = _VmsPalette.of(context);
    final width = MediaQuery.of(context).size.width;
    // Two-column desk needs room for check-in + ledger; below this use tabbed layout.
    final isDesktop = width >= 960;
    final isCompact = width < 720;

    // Do not wrap body in Overlay — it breaks ScaffoldMessenger / dialogs /
    // in-app notifications that expect the navigator Overlay ancestor.
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopAppBar(p, compact: isCompact),
            Expanded(
              child: _loading
                  ? Center(child: CircularProgressIndicator(color: p.gold))
                  : _errorMessage != null
                      ? _buildErrorView(p)
                      : isDesktop
                          ? _buildDesktopLayout(p)
                          : _buildMobileLayout(p),
            ),
          ],
        ),
      ),
    );
  }

  ({PermissionMap? perms, String? role}) _authPerms() {
    final auth = context.read<AuthBloc>().state;
    return (perms: auth.permissions, role: auth.user?.role);
  }

  bool get _canScan {
    final a = _authPerms();
    return Permissions.canDeskScan(a.perms, a.role);
  }

  bool get _canScannerLink {
    final a = _authPerms();
    return _deskScope.isAdmin || Permissions.canDeskScannerLink(a.perms, a.role);
  }

  bool get _canBuildings {
    final a = _authPerms();
    return _deskScope.isAdmin || Permissions.canDeskBuildings(a.perms, a.role);
  }

  bool get _canPreRegister {
    final a = _authPerms();
    return Permissions.canDeskPreRegister(a.perms, a.role);
  }

  bool get _canCheckIn {
    final a = _authPerms();
    return Permissions.canDeskCheckIn(a.perms, a.role);
  }

  // Checkout UI intentionally removed (no-checkout default); keep helper for RBAC parity.
  // ignore: unused_element
  bool get _canCheckOut {
    final a = _authPerms();
    return Permissions.canDeskCheckOut(a.perms, a.role);
  }

  bool get _canManage {
    final a = _authPerms();
    return Permissions.canDeskManage(a.perms, a.role);
  }

  bool get _canCourier {
    final a = _authPerms();
    return Permissions.canDeskCourier(a.perms, a.role);
  }

  bool get _canCpTransfer {
    final a = _authPerms();
    return Permissions.canDeskCpTransfer(a.perms, a.role);
  }

  bool get _canEvacuation {
    final a = _authPerms();
    return Permissions.canDeskFeature(a.perms, 'DESK_EVACUATION', 'READ', a.role) ||
        Permissions.canDeskFeature(a.perms, 'DESK_EVACUATION', 'WRITE', a.role) ||
        Permissions.canReadVisitorDesk(a.perms, a.role);
  }

  void _openBuildingsSheet() {
    ManageBuildingsSheet.show(
      context,
      visitorRepo: _visitorRepo,
      employees: _employees,
      buildings: _buildings,
      onBuildingsChanged: (updated) {
        setState(() {
          _buildings = updated;
          if (_selectedBuilding != null &&
              !updated.any((b) => b.id == _selectedBuilding!.id)) {
            _selectedBuilding = null;
          }
        });
        _refreshData();
      },
    );
  }

  Widget _buildTopAppBar(_VmsPalette p, {bool compact = false}) {
    final timeStr = DateFormat('hh:mm:ss a').format(_now);
    final width = MediaQuery.sizeOf(context).width;
    final stackActions = width < 820;

    Widget toolbarBtn({
      required String tooltip,
      required IconData icon,
      required VoidCallback onPressed,
      Color? color,
      bool emphasize = false,
    }) {
      return Tooltip(
        message: tooltip,
        child: Material(
          color: emphasize
              ? (color ?? p.gold).withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: emphasize
                    ? Border.all(color: (color ?? p.gold).withValues(alpha: 0.45))
                    : null,
              ),
              child: Icon(icon, size: 20, color: color ?? p.gold),
            ),
          ),
        ),
      );
    }

    final actions = <Widget>[
      toolbarBtn(
        tooltip: _showKpis ? 'Hide KPI row' : 'Show KPI row',
        icon: _showKpis ? Icons.insights_rounded : Icons.insights_outlined,
        onPressed: () => _persistKpiPref(!_showKpis),
      ),
      if (_canScan)
        toolbarBtn(
          tooltip: 'Open in-app scanner',
          icon: Icons.qr_code_scanner_rounded,
          onPressed: _openInAppScanner,
        ),
      if (_canScannerLink)
        toolbarBtn(
          tooltip: 'Open scanner link',
          icon: Icons.link_rounded,
          onPressed: _openScannerLinkDialog,
        ),
      if (_canCheckIn || _canScannerLink)
        toolbarBtn(
          tooltip: 'Download this building’s entry poster QR',
          icon: Icons.qr_code_2_rounded,
          onPressed: _showEntryPosterDialog,
          emphasize: true,
        ),
      if (_canBuildings)
        toolbarBtn(
          tooltip: 'Buildings & Operators',
          icon: Icons.apartment_rounded,
          onPressed: _openBuildingsSheet,
          emphasize: true,
        ),
      Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: p.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.access_time_filled_rounded, size: 14, color: p.gold),
            const SizedBox(width: 6),
            Text(
              timeStr,
              style: GoogleFonts.spaceMono(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: p.gold,
              ),
            ),
          ],
        ),
      ),
      if (_canEvacuation)
        toolbarBtn(
          tooltip: 'Evacuation Roll Call',
          icon: Icons.warning_amber_rounded,
          onPressed: _showEmergencyRollCallDialog,
          color: p.red,
          emphasize: true,
        ),
      if (_canPreRegister)
        toolbarBtn(
          tooltip: 'Schedule visitor',
          icon: Icons.schedule_send_rounded,
          onPressed: _showPreRegisterDialog,
          emphasize: true,
        ),
      toolbarBtn(
        tooltip: 'Refresh Desk Data',
        icon: Icons.refresh_rounded,
        onPressed: () => _refreshData(),
        color: p.textMuted,
      ),
    ];

    final titleBlock = Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: p.gold.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: p.gold.withValues(alpha: 0.28)),
          ),
          child: Icon(Icons.badge_rounded, color: p.gold, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      compact ? 'Visitor Terminal' : 'Front Desk Visitor Terminal',
                      style: GoogleFonts.inter(
                        fontSize: compact ? 15 : 17,
                        fontWeight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: p.green.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: p.green.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      'LIVE',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: p.green,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              if (_deskScope.isAdmin)
                DropdownButtonHideUnderline(
                  child: NbDropdownButton<String?>(
                    value: _selectedBuilding?.id,
                    isDense: true,
                    isExpanded: true,
                    hint: Text(
                      'All Buildings',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: p.gold,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    icon: Icon(Icons.arrow_drop_down_rounded, color: p.gold, size: 18),
                    dropdownColor: p.card,
                    style: GoogleFonts.inter(fontSize: 12, color: p.textPrimary),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(
                          'All Buildings (Overview)',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: p.gold,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      ..._buildings.map(
                        (b) => DropdownMenuItem<String?>(
                          value: b.id,
                          child: Text(
                            b.displayName,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(fontSize: 12, color: p.textPrimary),
                          ),
                        ),
                      ),
                    ],
                    onChanged: (val) {
                      setState(() {
                        _selectedBuilding =
                            val == null ? null : _buildings.firstWhere((b) => b.id == val);
                      });
                      _refreshData();
                    },
                  ),
                )
              else
                Text(
                  'Desk: ${_selectedBuilding?.displayName ?? "Assigned Facility"}',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: p.gold,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ],
    );

    final actionStrip = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      reverse: !stackActions,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            actions[i],
          ],
        ],
      ),
    );

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(compact ? 12 : 20, 10, compact ? 12 : 16, 10),
      decoration: BoxDecoration(
        color: p.card,
        border: Border(bottom: BorderSide(color: p.border)),
      ),
      child: stackActions
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                titleBlock,
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerLeft, child: actionStrip),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: titleBlock),
                const SizedBox(width: 12),
                actionStrip,
              ],
            ),
    );
  }

  Widget _buildErrorView(_VmsPalette p) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline_rounded, size: 48, color: p.red),
          const SizedBox(height: 12),
          Text(_errorMessage!, style: GoogleFonts.inter(color: p.textPrimary, fontSize: 16)),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: p.gold,
              foregroundColor: p.onGold,
            ),
            onPressed: _loadInitialData,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  // ── Desktop Layout (Two Column) ───────────────────────────────────────────
  Widget _buildDesktopLayout(_VmsPalette p) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        children: [
          if (_showKpis) ...[
            _buildKpiMetricsRow(p),
            const SizedBox(height: 10),
          ],
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final maxLeft = math.min(640.0, constraints.maxWidth * 0.55);
                final minLeft = math.min(320.0, maxLeft);
                final left = _leftPaneWidth.clamp(minLeft, maxLeft);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: left,
                      child: _buildCheckInTerminalCard(p),
                    ),
                    MouseRegion(
                      cursor: SystemMouseCursors.resizeColumn,
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onHorizontalDragUpdate: (details) {
                          _persistLeftWidth(left + details.delta.dx);
                        },
                        child: SizedBox(
                          width: 10,
                          child: Center(
                            child: Container(
                              width: 3,
                              height: 40,
                              decoration: BoxDecoration(
                                color: p.gold.withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: _buildLedgerWorkspace(p),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ── Mobile / Responsive Layout ────────────────────────────────────────────
  Widget _buildMobileLayout(_VmsPalette p) {
    return Column(
      children: [
        if (_showKpis)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: _buildKpiMetricsRow(p),
          ),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: p.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _mobileTab = 0),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: _mobileTab == 0 ? p.gold : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Check-In Terminal',
                      style: GoogleFonts.inter(
                        color: _mobileTab == 0 ? p.onGold : p.textMuted,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _mobileTab = 1),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: _mobileTab == 1 ? p.gold : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Live Ledger & Courier',
                      style: GoogleFonts.inter(
                        color: _mobileTab == 1 ? p.onGold : p.textMuted,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: _mobileTab == 0 ? _buildCheckInTerminalCard(p) : _buildLedgerWorkspace(p),
          ),
        ),
      ],
    );
  }

  // ── Interactive KPI Row ───────────────────────────────────────────────────
  void _showKpiInfoDialog({
    required _VmsPalette p,
    required String title,
    required String explanation,
  }) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            Icon(Icons.info_outline_rounded, color: p.gold, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w800,
                  color: p.textPrimary,
                  fontSize: 16,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          explanation,
          style: GoogleFonts.inter(
            fontSize: 13.5,
            height: 1.45,
            color: p.textMuted,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Got it',
              style: GoogleFonts.inter(fontWeight: FontWeight.w700, color: p.gold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiMetricsRow(_VmsPalette p) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 1180;
        Widget card({
          required String title,
          required int count,
          required String subtitle,
          required IconData icon,
          required Color accentColor,
          required bool isSelected,
          required VoidCallback onTap,
          required String explanation,
        }) =>
            _buildKpiCard(
              p,
              title: title,
              count: count,
              subtitle: subtitle,
              icon: icon,
              accentColor: accentColor,
              isSelected: isSelected,
              onTap: onTap,
              explanation: explanation,
              expand: wide,
            );

        final cards = [
          card(
            title: 'In-Building',
            count: _stats.inBuilding,
            subtitle: 'Active now',
            icon: Icons.person_pin_circle_rounded,
            accentColor: p.green,
            isSelected: _activeTab == _VmsLedgerTab.inBuilding,
            onTap: () => setState(() => _activeTab = _VmsLedgerTab.inBuilding),
            explanation:
                'Visitors who have completed check-in today. '
                'Use this view for who is on site — evacuation roll-call and host lookups start here.',
          ),
          card(
            title: 'Expected Today',
            count: _stats.expectedToday,
            subtitle: 'Scheduled',
            icon: Icons.upcoming_rounded,
            accentColor: p.amber,
            isSelected: _activeTab == _VmsLedgerTab.expected,
            onTap: () => setState(() => _activeTab = _VmsLedgerTab.expected),
            explanation:
                'Scheduled visits for today that have not checked in yet. '
                'Guests can redeem their WhatsApp entry code on the public entry QR, or reception can check them in.',
          ),
          card(
            title: "Today's Arrivals",
            count: _stats.totalToday,
            subtitle: 'Checked in today',
            icon: Icons.login_rounded,
            accentColor: p.blue,
            isSelected: false,
            onTap: () => setState(() => _activeTab = _VmsLedgerTab.inBuilding),
            explanation:
                'Total check-ins completed today (including people who already left). '
                'Useful for daily footfall reporting; tap to jump to the live in-building ledger.',
          ),
          card(
            title: 'Historical Check-Outs',
            count: _stats.checkedOutToday,
            subtitle: 'Legacy data (read-only)',
            icon: Icons.history_rounded,
            accentColor: p.slate,
            isSelected: _activeTab == _VmsLedgerTab.checkedOut,
            onTap: () => setState(() => _activeTab = _VmsLedgerTab.checkedOut),
            explanation:
                'Older check-out records remain readable. New visits are entry-only — '
                'checkout and overstay tracking are no longer recorded.',
          ),
          card(
            title: 'Courier Packages',
            count: _stats.couriersPending,
            subtitle: 'Pending pickup',
            icon: Icons.local_shipping_rounded,
            accentColor: p.purple,
            isSelected: _activeTab == _VmsLedgerTab.couriers,
            onTap: () => setState(() => _activeTab = _VmsLedgerTab.couriers),
            explanation:
                'Courier / package logs waiting for pickup or handoff. Use Log Courier to '
                'record a delivery, then mark packages collected when the recipient takes them.',
          ),
        ];

        if (wide) {
          return Row(
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: cards[i]),
              ],
            ],
          );
        }

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Row(
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                cards[i],
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildKpiCard(
    _VmsPalette p, {
    required String title,
    required int count,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required bool isSelected,
    required VoidCallback onTap,
    required String explanation,
    bool expand = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: expand ? null : 168,
        padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? accentColor : p.border,
            width: isSelected ? 1.8 : 1.0,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: accentColor.withValues(alpha: 0.15),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  )
                ]
              : null,
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: accentColor, size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    count.toString(),
                    style: GoogleFonts.inter(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: p.textPrimary,
                    ),
                  ),
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    subtitle,
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      color: p.textMuted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'What does $title mean?',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              icon: Icon(Icons.info_outline_rounded, size: 18, color: p.textMuted),
              onPressed: () => _showKpiInfoDialog(
                p: p,
                title: title,
                explanation: explanation,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Side-by-side on wide panes; stacks vertically when the check-in column is narrow.
  // ignore: unused_element
  Widget _responsiveFieldPair(Widget left, Widget right, {double gap = 10}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 360) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              left,
              SizedBox(height: gap),
              right,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            SizedBox(width: gap),
            Expanded(child: right),
          ],
        );
      },
    );
  }

  // ── Left Pane: Check-In Terminal ──────────────────────────────────────────
  Widget _buildCheckInTerminalCard(_VmsPalette p) {
    return Container(
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: p.border)),
            ),
            child: Row(
              children: [
                Icon(Icons.touch_app_rounded, color: p.gold, size: 20),
                const SizedBox(width: 8),
                Text(
                  'Quick Check-In Terminal',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: p.textPrimary,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _resetForm,
                  child: Text('Clear', style: GoogleFonts.inter(color: p.textMuted, fontSize: 12)),
                ),
              ],
            ),
          ),
          Expanded(
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                children: [
                  Text(
                    'PHONE NUMBER (AUTO-LOOKUP) *',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
                  ),
                  const SizedBox(height: 4),
                  TextFormField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    onChanged: _onPhoneChanged,
                    style: GoogleFonts.inter(color: p.textPrimary),
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(10),
                    ],
                    validator: (v) {
                      if (v == null || v.trim().length < 10) return 'Valid 10-digit phone required';
                      return null;
                    },
                    decoration: _inputDecoration(
                      p,
                      hint: 'Enter 10-digit mobile number',
                      prefixIcon: Icons.phone_android_rounded,
                    ),
                  ),
                  if (_returningProfile != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.gold.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.gold.withValues(alpha: 0.4)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.star_rounded, color: p.gold, size: 18),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Returning Visitor: ${_returningProfile!.visitorName}',
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.bold,
                                    color: p.gold,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: p.gold,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '${_returningProfile!.totalVisits} Visits',
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: p.onGold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Company: ${_returningProfile!.companyName ?? "Independent"} • Type: ${_returningProfile!.visitorType}',
                            style: GoogleFonts.inter(fontSize: 11, color: p.textMuted),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: p.gold,
                                  foregroundColor: p.onGold,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  minimumSize: Size.zero,
                                ),
                                onPressed: () => _autofillFromProfile(_returningProfile!),
                                icon: const Icon(Icons.flash_on_rounded, size: 14),
                                label: const Text('Autofill Visitor Profile', style: TextStyle(fontSize: 12)),
                              ),
                              if (_returningProfile!.canTransferCustomerToCp && _canCpTransfer)
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: p.purple,
                                    side: BorderSide(color: p.purple.withValues(alpha: 0.6)),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    minimumSize: Size.zero,
                                  ),
                                  onPressed: () => _openTransferLeadToCpDialog(_returningProfile!, p),
                                  icon: const Icon(Icons.swap_horiz_rounded, size: 14),
                                  label: Text(
                                    _returningProfile!.crmLeadCpName != null &&
                                            _returningProfile!.crmLeadCpName!.isNotEmpty
                                        ? 'Transfer customer (${_returningProfile!.crmLeadCpName})'
                                        : 'Transfer customer to another CP',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                  ),
                                ),
                            ],
                          ),
                          if (_returningProfile!.crmLeadId != null) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: p.purple.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: p.purple.withValues(alpha: 0.28)),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.handshake_outlined, size: 14, color: p.purple),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'CRM Lead (${_returningProfile!.crmLeadStatus ?? 'ACTIVE'}) • CP: ${_returningProfile!.crmLeadCpName ?? 'Direct / Unassigned'}'
                                      '${_returningProfile!.crmLeadCpTransfers.isNotEmpty ? ' • ${_returningProfile!.crmLeadCpTransfers.length} CP transfer(s)' : ''}',
                                      style: GoogleFonts.inter(fontSize: 11, color: p.textPrimary, fontWeight: FontWeight.w500),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),

                  Text(
                    'VISITOR FULL NAME *',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
                  ),
                  const SizedBox(height: 4),
                  TextFormField(
                    controller: _nameCtrl,
                    style: GoogleFonts.inter(color: p.textPrimary),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Visitor name is required' : null,
                    decoration: _inputDecoration(p, hint: 'e.g. Ramesh Patel', prefixIcon: Icons.person_rounded),
                  ),
                  const SizedBox(height: 8),

                  // Minimal walk-in: type (+ company/client for CP/DSA), to meet, purpose.
                  Text(
                    'VISITOR TYPE *',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
                  ),
                  const SizedBox(height: 4),
                  lookupDropdown(
                    category: kVisitorType,
                    label: 'Visitor Type',
                    value: _selectedVisitorType,
                    fallback: kDefaultVisitorTypes,
                    required: true,
                    showLabel: false,
                    dropdownColor: p.card,
                    iconColor: p.gold,
                    textStyle: GoogleFonts.inter(color: p.textPrimary, fontSize: 13.5),
                    decoration: _inputDecoration(p, hint: 'Select visitor type', prefixIcon: Icons.category_rounded),
                    onChanged: (v) {
                      setState(() {
                        _selectedVisitorType = v;
                        final upper = v.toUpperCase();
                        if (upper != 'CHANNEL_PARTNER' && upper != 'VISITOR_CP') {
                          _selectedChannelPartner = null;
                          _assignedToEmployee = null;
                          _currentlyHandledByEmployee = null;
                          _isNewCp = false;
                        }
                        if (upper != 'CP_CUSTOMER') {
                          _referredByCp = null;
                          _cpCustomerMatch = null;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 8),

                  if (_isCpCustomerType) ...[
                    Text(
                      'CP CUSTOMER — REFERRING CHANNEL PARTNER',
                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
                    ),
                    const SizedBox(height: 6),
                    NbSearchableDropdown<ChannelPartnerOption>(
                      items: _channelPartners,
                      value: _referredByCp,
                      hint: 'Select which CP owns this customer…',
                      prefixIcon: Icons.handshake_outlined,
                      dropdownColor: p.card,
                      itemLabel: (cp) => cp.displayName,
                      itemSubtitle: (cp) => cp.phone ?? cp.email,
                      onChanged: (val) async {
                        setState(() => _referredByCp = val);
                        if (val != null) {
                          await _promptOwningCpForCustomer(val);
                        }
                      },
                      decoration: _inputDecoration(
                        p,
                        hint: 'Select referring CP…',
                        prefixIcon: Icons.handshake_outlined,
                      ),
                    ),
                    if (_cpCustomerMatch != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Match ${_cpCustomerMatch!.score}% • ${_cpCustomerMatch!.leadName ?? "Lead"}'
                        '${_cpCustomerMatch!.currentCpName != null ? " • Current CP: ${_cpCustomerMatch!.currentCpName}" : ""}',
                        style: GoogleFonts.inter(fontSize: 11, color: p.purple),
                      ),
                    ],
                    const SizedBox(height: 8),
                  ],

                  if (_isChannelPartner) ...[
                    if (_channelPartners.isNotEmpty) ...[
                      Text(
                        'CHANNEL PARTNER (AUTO-FETCH FROM NB HUB)',
                        style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
                      ),
                      const SizedBox(height: 6),
                      NbSearchableDropdown<ChannelPartnerOption>(
                        key: ValueKey('cp-picker-${_selectedChannelPartner?.id ?? "none"}'),
                        items: _channelPartners,
                        value: _selectedChannelPartner,
                        hint: 'Search existing Channel Partner (or enter phone above)...',
                        prefixIcon: Icons.handshake_outlined,
                        dropdownColor: p.card,
                        itemLabel: (cp) => cp.displayName,
                        itemSubtitle: (cp) =>
                            '${cp.phone ?? cp.email}${cp.assignedToName != null ? " • Assigned: ${cp.assignedToName}" : " • New / Unassigned CP"}',
                        itemValue: (cp) => cp.id,
                        onChanged: _onChannelPartnerSelected,
                        decoration: _inputDecoration(
                          p,
                          hint: 'Search existing Channel Partner...',
                          prefixIcon: Icons.handshake_outlined,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Text(
                      'ASSIGNED TO *',
                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
                    ),
                    const SizedBox(height: 6),
                    NbSearchableDropdown<EmployeeNameOption>(
                      key: ValueKey('cp-assigned-${_assignedToEmployee?.employeeId ?? "none"}'),
                      items: _employees,
                      value: _assignedToEmployee,
                      hint: 'Assigned staff member...',
                      prefixIcon: Icons.assignment_ind_outlined,
                      dropdownColor: p.card,
                      itemLabel: (e) => e.fullName,
                      itemSubtitle: (e) => '${e.designationName ?? "Employee"} • #${e.employeeCode ?? e.employeeId}',
                      onChanged: (val) {
                        setState(() {
                          final prevAssignedId = _assignedToEmployee?.employeeId;
                          _assignedToEmployee = val;
                          if (_currentlyHandledByEmployee == null ||
                              _currentlyHandledByEmployee?.employeeId == prevAssignedId) {
                            _currentlyHandledByEmployee = val;
                          }
                          _selectedHost = _currentlyHandledByEmployee ?? val;
                        });
                      },
                      decoration: _inputDecoration(
                        p,
                        hint: 'Assigned staff member...',
                        prefixIcon: Icons.assignment_ind_outlined,
                      ).copyWith(
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: _assignedToEmployee != null ? p.gold : p.border),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'CURRENTLY HANDLED BY *',
                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
                    ),
                    const SizedBox(height: 6),
                    NbSearchableDropdown<EmployeeNameOption>(
                      key: ValueKey('cp-handled-${_currentlyHandledByEmployee?.employeeId ?? "none"}'),
                      items: _employees,
                      value: _currentlyHandledByEmployee,
                      hint: 'Currently handled by available staff...',
                      prefixIcon: Icons.support_agent_rounded,
                      dropdownColor: p.card,
                      itemLabel: (e) => e.fullName,
                      itemSubtitle: (e) => '${e.designationName ?? "Employee"} • #${e.employeeCode ?? e.employeeId}',
                      onChanged: (val) {
                        setState(() {
                          _currentlyHandledByEmployee = val;
                          _selectedHost = val ?? _assignedToEmployee;
                        });
                      },
                      decoration: _inputDecoration(
                        p,
                        hint: 'Currently handled by available staff...',
                        prefixIcon: Icons.support_agent_rounded,
                      ).copyWith(
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: _currentlyHandledByEmployee != null ? p.gold : p.border),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ] else ...[
                    // Host Employee Picker
                    Text(
                      'TO MEET (HOST EMPLOYEE) *',
                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
                    ),
                    const SizedBox(height: 6),
                    _buildHostEmployeeSelector(p),
                    const SizedBox(height: 8),
                  ],

                  if (_needsCompanyClient) ...[
                    Text('COMPANY NAME *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _companyCtrl,
                      style: GoogleFonts.inter(color: p.textPrimary),
                      validator: (v) =>
                          _needsCompanyClient && (v == null || v.trim().isEmpty) ? 'Company name required' : null,
                      decoration: _inputDecoration(p, hint: 'Company / firm', prefixIcon: Icons.business_rounded),
                    ),
                    const SizedBox(height: 8),
                    Text('CLIENT NAME *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _clientCtrl,
                      style: GoogleFonts.inter(color: p.textPrimary),
                      validator: (v) =>
                          _needsCompanyClient && (v == null || v.trim().isEmpty) ? 'Client name required' : null,
                      decoration: _inputDecoration(p, hint: 'Client name', prefixIcon: Icons.handshake_outlined),
                    ),
                    const SizedBox(height: 8),
                  ],

                  Text('PURPOSE *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                  const SizedBox(height: 6),
                  lookupDropdown(
                    category: kVisitorPurpose,
                    label: 'Purpose',
                    value: _selectedPurpose,
                    fallback: kDefaultVisitorPurposes,
                    required: true,
                    showLabel: false,
                    dropdownColor: p.card,
                    iconColor: p.gold,
                    textStyle: GoogleFonts.inter(color: p.textPrimary, fontSize: 13.5),
                    decoration: _inputDecoration(p, hint: 'Select purpose', prefixIcon: Icons.assignment_outlined),
                    onChanged: (v) {
                      setState(() => _selectedPurpose = v);
                    },
                  ),
                  const SizedBox(height: 16),

                  if (_canCheckIn) ...[
                    if (!visitorHasBuildingAssigned(
                      buildingId: _selectedBuilding?.id,
                      buildingName: _selectedBuilding?.name,
                    ))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          kVisitorBuildingRequiredMessage,
                          style: GoogleFonts.inter(color: p.amber, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: p.gold,
                          foregroundColor: p.onGold,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          elevation: 3,
                        ),
                        onPressed: _submittingCheckIn ||
                                !visitorHasBuildingAssigned(
                                  buildingId: _selectedBuilding?.id,
                                  buildingName: _selectedBuilding?.name,
                                )
                            ? null
                            : _submitCheckIn,
                        icon: _submittingCheckIn
                            ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: p.onGold))
                            : const Icon(Icons.qr_code_2_rounded, size: 20),
                        label: Text(
                          _submittingCheckIn ? 'Processing…' : 'Issue Badge & Check In',
                          style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHostEmployeeSelector(_VmsPalette p) {
    return NbSearchableDropdown<EmployeeNameOption>(
      items: _employees,
      value: _selectedHost,
      hint: 'Tap to choose Host Employee...',
      prefixIcon: Icons.badge_outlined,
      dropdownColor: p.card,
      itemLabel: (e) => e.fullName,
      itemSubtitle: (e) => '${e.designationName ?? "Employee"} • #${e.employeeCode ?? e.employeeId}',
      onChanged: (val) {
        setState(() => _selectedHost = val);
      },
      decoration: _inputDecoration(
        p,
        hint: 'Tap to choose Host Employee...',
        prefixIcon: Icons.badge_outlined,
      ).copyWith(
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _selectedHost != null ? p.gold : p.border),
        ),
      ),
    );
  }

  // ── Right Pane: Live Ledger Workspace ────────────────────────────────────
  Widget _buildLedgerWorkspace(_VmsPalette p) {
    return Container(
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final stackSearch = constraints.maxWidth < 420;
                final searchField = TextField(
                  controller: _searchCtrl,
                  style: GoogleFonts.inter(color: p.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: stackSearch
                        ? 'Search visitors…'
                        : 'Search by visitor name, phone, pass #, company, or host...',
                    hintStyle: GoogleFonts.inter(color: p.textMuted, fontSize: 13),
                    prefixIcon: Icon(Icons.search_rounded, color: p.gold, size: 20),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: Icon(Icons.close_rounded, size: 18, color: p.textMuted),
                            onPressed: () => _searchCtrl.clear(),
                          )
                        : null,
                    filled: true,
                    fillColor: p.surface,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: p.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: p.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: p.gold),
                    ),
                  ),
                );
                final courierBtn = !_canCourier
                    ? null
                    : ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: p.purple.withValues(alpha: 0.14),
                          foregroundColor: p.purple,
                          side: BorderSide(color: p.purple, width: 1),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: _showNewCourierDialog,
                        icon: const Icon(Icons.local_shipping_rounded, size: 18),
                        label: Text(
                          'Log Courier',
                          style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                      );

                if (stackSearch) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      searchField,
                      if (courierBtn != null) ...[
                        const SizedBox(height: 10),
                        Align(alignment: Alignment.centerRight, child: courierBtn),
                      ],
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: searchField),
                    if (courierBtn != null) ...[
                      const SizedBox(width: 12),
                      courierBtn,
                    ],
                  ],
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: p.border)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildLedgerTabButton(p, 'In-Building (${_stats.inBuilding})', _VmsLedgerTab.inBuilding, Icons.groups_rounded, p.green),
                  _buildLedgerTabButton(p, 'Expected (${_stats.expectedToday})', _VmsLedgerTab.expected, Icons.upcoming_rounded, p.amber),
                  _buildLedgerTabButton(p, 'Checked Out (${_stats.checkedOutToday})', _VmsLedgerTab.checkedOut, Icons.history_rounded, p.slate),
                  _buildLedgerTabButton(p, 'Couriers (${_stats.couriersPending})', _VmsLedgerTab.couriers, Icons.markunread_mailbox_rounded, p.purple),
                ],
              ),
            ),
          ),
          Expanded(
            child: _activeTab == _VmsLedgerTab.couriers ? _buildCourierList(p) : _buildVisitorList(p),
          ),
        ],
      ),
    );
  }

  Widget _buildLedgerTabButton(_VmsPalette p, String label, _VmsLedgerTab tab, IconData icon, Color color) {
    final active = _activeTab == tab;
    return InkWell(
      onTap: () => setState(() => _activeTab = tab),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: active ? color : Colors.transparent, width: 2.5),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: active ? color : p.textMuted),
            const SizedBox(width: 6),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: active ? FontWeight.bold : FontWeight.w500,
                color: active ? color : p.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVisitorList(_VmsPalette p) {
    var filtered = _visitors.where((v) {
      if (_activeTab == _VmsLedgerTab.inBuilding && !v.isCheckedIn) return false;
      if (_activeTab == _VmsLedgerTab.expected && !v.isExpected) return false;
      if (_activeTab == _VmsLedgerTab.checkedOut && !v.isCheckedOut) return false;
      if (_activeTab == _VmsLedgerTab.overstay) return false;

      if (_searchQuery.isNotEmpty) {
        final matches = v.visitorName.toLowerCase().contains(_searchQuery) ||
            v.phoneNumber.contains(_searchQuery) ||
            (v.passNumber?.toLowerCase().contains(_searchQuery) ?? false) ||
            (v.companyName?.toLowerCase().contains(_searchQuery) ?? false) ||
            (v.hostEmployeeName?.toLowerCase().contains(_searchQuery) ?? false);
        if (!matches) return false;
      }
      return true;
    }).toList();

    if (filtered.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.badge_outlined, size: 48, color: p.textMuted.withValues(alpha: 0.5)),
            const SizedBox(height: 10),
            Text('No visitors matching this view', style: GoogleFonts.inter(color: p.textMuted, fontSize: 14)),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: filtered.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (ctx, i) => _buildVisitorCard(p, filtered[i]),
    );
  }

  Widget _buildVisitorCard(_VmsPalette p, VisitorLog visitor) {
    final isOverstay = visitor.isOverstay(_config.overstayThresholdHours);
    final stayMins = visitor.currentStayMinutes;
    final stayHours = stayMins ~/ 60;
    final stayRemMins = stayMins % 60;
    final stayStr = stayHours > 0 ? '${stayHours}h ${stayRemMins}m' : '${stayMins}m';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isOverstay ? p.red.withValues(alpha: 0.6) : p.border,
          width: isOverstay ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: p.gold.withValues(alpha: 0.2),
                child: Text(
                  visitor.visitorName.isNotEmpty ? visitor.visitorName[0].toUpperCase() : 'V',
                  style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: p.gold, fontSize: 16),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          visitor.visitorName,
                          style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 15, color: p.textPrimary),
                        ),
                        const SizedBox(width: 8),
                        if (visitor.passNumber != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: p.gold.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: p.gold.withValues(alpha: 0.4)),
                            ),
                            child: Text(
                              visitor.passNumber!,
                              style: GoogleFonts.spaceMono(fontSize: 10, fontWeight: FontWeight.bold, color: p.gold),
                            ),
                          ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: p.blue.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            visitor.visitorType,
                            style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.bold, color: p.blue),
                          ),
                        ),
                        if (visitor.isNewCp) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: p.amber.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: p.amber.withValues(alpha: 0.5)),
                            ),
                            child: Text(
                              'NEW CP',
                              style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.bold, color: p.amber),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${visitor.phoneNumber} • ${visitor.companyName ?? "Independent"}',
                      style: GoogleFonts.inter(color: p.textMuted, fontSize: 12),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      visitor.isExpected
                          ? 'Expected: ${DateFormat(kVisitorStaffTimePattern).format(visitor.checkInTime.toLocal())}'
                          : visitor.isCheckedOut && visitor.checkOutTime != null
                              ? 'In: ${DateFormat(kVisitorStaffTimePattern).format(visitor.checkInTime.toLocal())} • Out: ${DateFormat(kVisitorStaffTimePattern).format(visitor.checkOutTime!.toLocal())}'
                              : 'In: ${DateFormat(kVisitorStaffTimePattern).format(visitor.checkInTime.toLocal())}',
                      style: GoogleFonts.spaceMono(color: p.textMuted, fontSize: 11),
                    ),
                    if (visitor.assignedToName != null || visitor.currentlyHandledByName != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Members: ${visitor.membersCount} • Assigned: ${visitor.assignedToName ?? "Unassigned"} • Handled by: ${visitor.currentlyHandledByName ?? visitor.assignedToName ?? "Staff"}',
                        style: GoogleFonts.inter(color: p.gold, fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isOverstay ? p.red.withValues(alpha: 0.2) : p.card,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: isOverstay ? p.red : p.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isOverstay ? Icons.timer_off_rounded : Icons.access_time_rounded,
                      size: 13,
                      color: isOverstay ? p.red : p.gold,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      stayStr,
                      style: GoogleFonts.spaceMono(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: isOverstay ? p.red : p.gold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(color: p.border, height: 1),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.person_pin_rounded, size: 15, color: p.gold),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Host: ${visitor.hostEmployeeName ?? "Staff"} (${visitor.hostDepartment ?? "Dept"}) • Loc: ${visitor.meetingLocation ?? "Reception"}',
                  style: GoogleFonts.inter(fontSize: 12, color: p.textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: 'Ping Host',
                icon: Icon(Icons.notifications_active_rounded, size: 18, color: p.amber),
                onPressed: () => _notifyHost(visitor),
              ),
              IconButton(
                tooltip: 'Print / View Badge',
                icon: Icon(Icons.qr_code_rounded, size: 18, color: p.gold),
                onPressed: () => _showBadgeDialog(visitor),
              ),
            ],
          ),
          if (visitor.isExpected || _canManage) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (_canManage)
                  OutlinedButton.icon(
                    onPressed: () => _showEditVisitorDialog(visitor),
                    icon: const Icon(Icons.edit_outlined, size: 14),
                    label: const Text('Edit', style: TextStyle(fontSize: 11)),
                  ),
                if (visitor.isExpected && _canPreRegister) ...[
                  OutlinedButton.icon(
                    onPressed: () => _resendCode(visitor),
                    icon: const Icon(Icons.sms_outlined, size: 14),
                    label: const Text('Resend code', style: TextStyle(fontSize: 11)),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _showRescheduleDialog(visitor),
                    icon: const Icon(Icons.event_repeat_rounded, size: 14),
                    label: const Text('Reschedule', style: TextStyle(fontSize: 11)),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _cancelScheduled(visitor),
                    icon: const Icon(Icons.cancel_outlined, size: 14),
                    label: const Text('Cancel', style: TextStyle(fontSize: 11)),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ── Courier Management Tab ────────────────────────────────────────────────
  Widget _buildCourierList(_VmsPalette p) {
    var list = _couriers;
    if (_searchQuery.isNotEmpty) {
      list = list.where((c) {
        return c.courierCompany.toLowerCase().contains(_searchQuery) ||
            (c.trackingNumber?.toLowerCase().contains(_searchQuery) ?? false) ||
            (c.recipientName?.toLowerCase().contains(_searchQuery) ?? false) ||
            (c.senderName?.toLowerCase().contains(_searchQuery) ?? false);
      }).toList();
    }

    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.local_shipping_outlined, size: 48, color: p.textMuted.withValues(alpha: 0.5)),
            const SizedBox(height: 10),
            Text('No couriers logged at front desk', style: GoogleFonts.inter(color: p.textMuted, fontSize: 14)),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (ctx, i) {
        final c = list[i];
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: c.isPending ? p.purple.withValues(alpha: 0.5) : p.border,
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.purple.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.local_shipping_rounded, color: p.purple, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          c.courierCompany,
                          style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 14, color: p.textPrimary),
                        ),
                        const SizedBox(width: 8),
                        if (c.trackingNumber != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: p.card,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: p.border),
                            ),
                            child: Text(
                              c.trackingNumber!,
                              style: GoogleFonts.spaceMono(fontSize: 10, color: p.gold),
                            ),
                          ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: (c.isPending ? p.amber : p.green).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            c.status,
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: c.isPending ? p.amber : p.green,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'For: ${c.recipientName ?? "Employee"} • Sender: ${c.senderName ?? "Unknown"}',
                      style: GoogleFonts.inter(color: p.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (c.isPending) ...[
                const SizedBox(width: 12),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: p.purple,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  onPressed: () async {
                    try {
                      await _visitorRepo.collectCourier(c.id);
                      if (!mounted) return;
                      _showToast('Courier marked as collected!');
                      _refreshData(silent: true);
                    } catch (e) {
                      if (!mounted) return;
                      _showToast('Error: $e', isError: true);
                    }
                  },
                  child: Text('Hand Over', style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 11)),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  // ── Dialog: New Courier Logging ───────────────────────────────────────────
  void _showNewCourierDialog() {
    String courierCompany = 'BLUE_DART';
    final trackingCtrl = TextEditingController();
    final senderCtrl = TextEditingController();
    EmployeeNameOption? recipient;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final p = _VmsPalette.of(ctx);
          return AlertDialog(
            backgroundColor: p.card,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
            title: Row(
              children: [
                Icon(Icons.markunread_mailbox_rounded, color: p.purple),
                const SizedBox(width: 10),
                Text('Log Incoming Courier', style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: p.textPrimary)),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('COURIER SERVICE *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                  const SizedBox(height: 6),
                  lookupDropdown(
                    category: kCourierCompany,
                    label: 'Courier Company',
                    value: courierCompany,
                    fallback: kDefaultCourierCompanies,
                    required: true,
                    showLabel: false,
                    dropdownColor: p.card,
                    iconColor: p.gold,
                    textStyle: GoogleFonts.inter(color: p.textPrimary, fontSize: 13.5),
                    decoration: _inputDecoration(p, hint: 'Select courier service', prefixIcon: Icons.local_shipping_outlined),
                    onChanged: (v) {
                      setDlgState(() => courierCompany = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  Text('TRACKING / AWB NUMBER', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: trackingCtrl,
                    style: GoogleFonts.inter(color: p.textPrimary),
                    decoration: _inputDecoration(p, hint: 'e.g. BD948302194', prefixIcon: Icons.numbers_rounded),
                  ),
                  const SizedBox(height: 12),
                  Text('SENDER / VENDOR', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: senderCtrl,
                    style: GoogleFonts.inter(color: p.textPrimary),
                    decoration: _inputDecoration(p, hint: 'e.g. Amazon / Govt Office', prefixIcon: Icons.send_rounded),
                  ),
                  const SizedBox(height: 12),
                  Text('RECIPIENT EMPLOYEE *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                  const SizedBox(height: 6),
                  NbSearchableDropdown<EmployeeNameOption>(
                    items: _employees,
                    value: recipient,
                    itemLabel: (e) => e.fullName,
                    itemSubtitle: (e) => '${e.designationName ?? "Employee"} • #${e.employeeCode ?? e.employeeId ?? ""}',
                    itemValue: (e) => e.userId,
                    dropdownColor: p.surface,
                    decoration: _inputDecoration(p, hint: 'Select recipient employee', prefixIcon: Icons.person_rounded),
                    onChanged: (v) => setDlgState(() => recipient = v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Cancel', style: GoogleFonts.inter(color: p.textMuted)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: p.purple, foregroundColor: Colors.white),
                onPressed: () async {
                  if (recipient == null || recipient!.employeeId == null) {
                    _showToast('Please select a recipient employee', isError: true);
                    return;
                  }
                  Navigator.pop(ctx);
                  try {
                    await _visitorRepo.createCourier({
                      'courierCompany': courierCompany,
                      'trackingNumber': trackingCtrl.text.trim().isNotEmpty ? trackingCtrl.text.trim() : null,
                      'senderName': senderCtrl.text.trim().isNotEmpty ? senderCtrl.text.trim() : null,
                      'recipientId': recipient!.employeeId,
                      'buildingId': _selectedBuilding?.id,
                    });
                    if (!mounted) return;
                    _showToast('Courier logged successfully!');
                    _refreshData(silent: true);
                  } catch (e) {
                    if (!mounted) return;
                    _showToast('Failed to log courier: $e', isError: true);
                  }
                },
                child: Text('Save Courier Entry', style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  // ── Dialog: Schedule Future Visitor (date + time + WhatsApp code) ─────────
  void _showPreRegisterDialog() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final companyCtrl = TextEditingController();
    final clientCtrl = TextEditingController();
    String visitorType = 'CLIENT';
    String purpose = 'MEETING';
    EmployeeNameOption? host = _selectedHost;
    DateTime scheduledAt = DateTime.now().add(const Duration(hours: 1));

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final p = _VmsPalette.of(ctx);
          final needsCc = visitorType.toUpperCase() == 'CHANNEL_PARTNER' ||
              visitorType.toUpperCase() == 'DSA' ||
              visitorType.toUpperCase() == 'VISITOR_CP';
          return AlertDialog(
            backgroundColor: p.card,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
            title: Row(
              children: [
                Icon(Icons.schedule_send_rounded, color: p.gold),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Schedule Visitor', style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: p.textPrimary)),
                ),
              ],
            ),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('VISITOR NAME *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                    const SizedBox(height: 6),
                    TextField(controller: nameCtrl, style: GoogleFonts.inter(color: p.textPrimary), decoration: _inputDecoration(p, hint: 'Full Name', prefixIcon: Icons.person_rounded)),
                    const SizedBox(height: 12),
                    Text('WHATSAPP MOBILE *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                    const SizedBox(height: 6),
                    TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, style: GoogleFonts.inter(color: p.textPrimary), decoration: _inputDecoration(p, hint: '10-digit mobile number', prefixIcon: Icons.phone_android_rounded)),
                    const SizedBox(height: 12),
                    Text('DATE & TIME (Asia/Kolkata) *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final d = await showDatePicker(
                                context: ctx,
                                initialDate: scheduledAt,
                                firstDate: DateTime.now().subtract(const Duration(days: 1)),
                                lastDate: DateTime.now().add(const Duration(days: 365)),
                              );
                              if (d == null) return;
                              setDlgState(() {
                                scheduledAt = DateTime(d.year, d.month, d.day, scheduledAt.hour, scheduledAt.minute);
                              });
                            },
                            icon: const Icon(Icons.calendar_today_outlined, size: 16),
                            label: Text(DateFormat('dd MMM yyyy').format(scheduledAt)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final t = await showTimePicker(
                                context: ctx,
                                initialTime: TimeOfDay.fromDateTime(scheduledAt),
                              );
                              if (t == null) return;
                              setDlgState(() {
                                scheduledAt = DateTime(
                                  scheduledAt.year,
                                  scheduledAt.month,
                                  scheduledAt.day,
                                  t.hour,
                                  t.minute,
                                );
                              });
                            },
                            icon: const Icon(Icons.access_time_rounded, size: 16),
                            label: Text(DateFormat('hh:mm a').format(scheduledAt)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('VISITOR TYPE', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                    const SizedBox(height: 6),
                    lookupDropdown(
                      category: kVisitorType,
                      label: 'Visitor Type',
                      value: visitorType,
                      fallback: kDefaultVisitorTypes,
                      showLabel: false,
                      dropdownColor: p.card,
                      iconColor: p.gold,
                      textStyle: GoogleFonts.inter(color: p.textPrimary, fontSize: 13.5),
                      decoration: _inputDecoration(p, hint: 'Select visitor type', prefixIcon: Icons.category_rounded),
                      onChanged: (v) => setDlgState(() => visitorType = v),
                    ),
                    if (needsCc) ...[
                      const SizedBox(height: 12),
                      Text('COMPANY NAME *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                      const SizedBox(height: 6),
                      TextField(controller: companyCtrl, style: GoogleFonts.inter(color: p.textPrimary), decoration: _inputDecoration(p, hint: 'Company', prefixIcon: Icons.business_rounded)),
                      const SizedBox(height: 12),
                      Text('CLIENT NAME *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                      const SizedBox(height: 6),
                      TextField(controller: clientCtrl, style: GoogleFonts.inter(color: p.textPrimary), decoration: _inputDecoration(p, hint: 'Client name', prefixIcon: Icons.handshake_outlined)),
                    ],
                    const SizedBox(height: 12),
                    Text('PURPOSE', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                    const SizedBox(height: 6),
                    lookupDropdown(
                      category: kVisitorPurpose,
                      label: 'Purpose',
                      value: purpose,
                      fallback: kDefaultVisitorPurposes,
                      showLabel: false,
                      dropdownColor: p.card,
                      iconColor: p.gold,
                      textStyle: GoogleFonts.inter(color: p.textPrimary, fontSize: 13.5),
                      decoration: _inputDecoration(p, hint: 'Select purpose', prefixIcon: Icons.assignment_outlined),
                      onChanged: (v) => setDlgState(() => purpose = v),
                    ),
                    const SizedBox(height: 12),
                    Text('TO MEET *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                    const SizedBox(height: 6),
                    NbSearchableDropdown<EmployeeNameOption>(
                      items: _employees,
                      value: host,
                      itemLabel: (e) => e.fullName,
                      itemSubtitle: (e) => '${e.designationName ?? "Employee"} • #${e.employeeCode ?? e.employeeId ?? ""}',
                      itemValue: (e) => e.userId,
                      dropdownColor: p.surface,
                      decoration: _inputDecoration(p, hint: 'Select Host', prefixIcon: Icons.badge_outlined),
                      onChanged: (v) => setDlgState(() => host = v),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'A single-use entry code will be WhatsApp’d to the visitor (valid any time on the visit day, Asia/Kolkata).',
                      style: GoogleFonts.inter(fontSize: 12, color: p.textMuted),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Cancel', style: GoogleFonts.inter(color: p.textMuted)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: p.gold, foregroundColor: p.onGold),
                onPressed: () async {
                  if (nameCtrl.text.trim().isEmpty || phoneCtrl.text.trim().isEmpty || host == null || host!.employeeId == null) {
                    _showToast('Name, phone, and To meet are required', isError: true);
                    return;
                  }
                  if (needsCc && (companyCtrl.text.trim().isEmpty || clientCtrl.text.trim().isEmpty)) {
                    _showToast('Company and Client name required for CP / DSA', isError: true);
                    return;
                  }
                  Navigator.pop(ctx);
                  try {
                    final created = await _visitorRepo.preRegister({
                      'visitorName': nameCtrl.text.trim(),
                      'phoneNumber': phoneCtrl.text.trim(),
                      'companyName': companyCtrl.text.trim().isNotEmpty ? companyCtrl.text.trim() : null,
                      'clientName': clientCtrl.text.trim().isNotEmpty ? clientCtrl.text.trim() : null,
                      'visitorType': visitorType,
                      'purpose': purpose,
                      'hostEmployeeId': host!.employeeId,
                      'buildingId': _selectedBuilding?.id,
                      'buildingName': _selectedBuilding?.name,
                      'expectedAt': scheduledAt.toUtc().toIso8601String(),
                      'sendWhatsApp': true,
                    });
                    if (!mounted) return;
                    final code = created.entryCode ?? '';
                    _showToast(
                      code.isNotEmpty
                          ? 'Scheduled ${created.visitorName}. Code $code sent (or stubbed if WhatsApp not configured).'
                          : 'Scheduled ${created.visitorName}.',
                    );
                    _refreshData(silent: true);
                  } catch (e) {
                    if (!mounted) return;
                    _showToast('Schedule failed: $e', isError: true);
                  }
                },
                child: Text('Schedule & Send Code', style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showEntryPosterDialog() async {
    final buildingId = _selectedBuilding?.id;
    final buildingName = _selectedBuilding?.name ?? 'Building';
    if (buildingId == null || buildingId.isEmpty) {
      _showToast('Select a building to download that building’s entry poster QR', isError: true);
      return;
    }
    try {
      final meta = await _visitorRepo.getEntryPoster(buildingId: buildingId);
      final url = (meta['entryUrl'] ?? '').toString();
      final label = (meta['buildingName'] ?? buildingName).toString();
      if (url.isEmpty || !url.contains('/visitor-entry/$buildingId')) {
        _showToast('Could not build a building-specific entry poster URL', isError: true);
        return;
      }
      if (!mounted) return;
      final p = _VmsPalette.of(context);

      const presets = <String, ({double w, double h})>{
        'A3': (w: 297, h: 420),
        'A4': (w: 210, h: 297),
        'A5': (w: 148, h: 210),
        'A6': (w: 105, h: 148),
        'TENT': (w: 100, h: 150),
        'STICKER': (w: 80, h: 80),
      };
      const minMm = 40.0;
      const maxMm = 1200.0;

      var selectedSize = 'A4';
      var unit = 'mm';
      var widthCtrl = TextEditingController(text: '210');
      var heightCtrl = TextEditingController(text: '297');
      var downloading = false;
      String? sizeError;

      double toMm(double v, String u) {
        switch (u) {
          case 'cm':
            return v * 10;
          case 'inch':
            return v * 25.4;
          default:
            return v;
        }
      }

      double fromMm(double mm, String u) {
        switch (u) {
          case 'cm':
            return mm / 10;
          case 'inch':
            return mm / 25.4;
          default:
            return mm;
        }
      }

      String fmtDim(double v) {
        final s = v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
        return s.replaceFirst(RegExp(r'\.?0+$'), '');
      }

      await showDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) {
            void applyPreset(String id) {
              final dims = presets[id];
              if (dims == null) return;
              selectedSize = id;
              sizeError = null;
              widthCtrl.text = fmtDim(fromMm(dims.w, unit));
              heightCtrl.text = fmtDim(fromMm(dims.h, unit));
            }

            void markCustom() {
              selectedSize = 'CUSTOM';
            }

            ({double wMm, double hMm})? parseDims() {
              final w = double.tryParse(widthCtrl.text.trim());
              final h = double.tryParse(heightCtrl.text.trim());
              if (w == null || h == null || w <= 0 || h <= 0) {
                sizeError = 'Enter valid width and height';
                return null;
              }
              final wMm = toMm(w, unit);
              final hMm = toMm(h, unit);
              if (wMm < minMm || hMm < minMm) {
                sizeError = 'Minimum is ${minMm.toInt()} mm per side';
                return null;
              }
              if (wMm > maxMm || hMm > maxMm) {
                sizeError = 'Maximum is ${maxMm.toInt()} mm per side';
                return null;
              }
              sizeError = null;
              return (wMm: wMm, hMm: hMm);
            }

            Future<void> download(String format) async {
              if (downloading) return;
              final dims = parseDims();
              setLocal(() {});
              if (dims == null) return;
              setLocal(() => downloading = true);
              try {
                final sizeKey = selectedSize == 'CUSTOM' ? 'CUSTOM' : selectedSize;
                final bytes = await _visitorRepo.downloadEntryPoster(
                  buildingId: buildingId,
                  size: sizeKey,
                  format: format,
                  width: sizeKey == 'CUSTOM' ? double.tryParse(widthCtrl.text.trim()) : null,
                  height: sizeKey == 'CUSTOM' ? double.tryParse(heightCtrl.text.trim()) : null,
                  unit: unit,
                );
                final dimTag = sizeKey == 'CUSTOM'
                    ? 'custom-${dims.wMm.round()}x${dims.hMm.round()}mm'
                    : sizeKey.toLowerCase();
                final name =
                    'nb-visitor-self-check-in-${buildingId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}-$dimTag.$format';
                final ok = await downloadBytes(
                  bytes,
                  name,
                  mimeType: format == 'pdf' ? 'application/pdf' : 'image/png',
                );
                if (!ctx.mounted) return;
                _showToast(ok
                    ? 'Downloaded ${format.toUpperCase()} for $label (${dims.wMm.round()}×${dims.hMm.round()} mm)'
                    : 'Download blocked — allow downloads in the browser');
              } catch (e) {
                if (ctx.mounted) _showToast('Download failed: $e', isError: true);
              } finally {
                if (ctx.mounted) setLocal(() => downloading = false);
              }
            }

            final dims = parseDims();
            final aspect = dims == null ? (210 / 297) : (dims.wMm / dims.hMm);
            const previewMaxW = 280.0;
            const previewMaxH = 320.0;
            late final double previewW;
            late final double previewH;
            if (aspect >= previewMaxW / previewMaxH) {
              previewW = previewMaxW;
              previewH = previewMaxW / aspect;
            } else {
              previewH = previewMaxH;
              previewW = previewMaxH * aspect;
            }
            final short = math.min(previewW, previewH);
            final qrBox = short * 0.48;

            const charcoal = Color(0xFF1A1A1C);
            const gold = Color(0xFFC4A46A);
            const goldSoft = Color(0xFFD4BC88);

            return AlertDialog(
              backgroundColor: p.card,
              title: Text(
                'Entry poster · $label',
                style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: p.textPrimary),
              ),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Building-specific · never expires. Sheet shows only “Self Check-IN”, QR, and NB logo.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(fontSize: 12.5, color: p.textMuted),
                      ),
                      const SizedBox(height: 14),
                      // Live printable-art preview (branded charcoal + gold).
                      Container(
                        width: previewW,
                        height: previewH,
                        decoration: BoxDecoration(
                          color: charcoal,
                          border: Border.all(color: gold, width: 2),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.25),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Stack(
                          children: [
                            Positioned(
                              left: short * 0.04,
                              top: short * 0.04,
                              child: _PosterCorner(color: gold, size: short * 0.08, tl: true),
                            ),
                            Positioned(
                              right: short * 0.04,
                              top: short * 0.04,
                              child: _PosterCorner(color: gold, size: short * 0.08, tr: true),
                            ),
                            Positioned(
                              left: short * 0.04,
                              bottom: short * 0.04,
                              child: _PosterCorner(color: gold, size: short * 0.08, bl: true),
                            ),
                            Positioned(
                              right: short * 0.04,
                              bottom: short * 0.04,
                              child: _PosterCorner(color: gold, size: short * 0.08, br: true),
                            ),
                            Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: short * 0.08,
                                vertical: short * 0.07,
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    'Self Check-IN',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontFamily: 'PlayfairDisplay',
                                      fontSize: short * 0.065,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: short * 0.006,
                                      color: goldSoft,
                                      height: 1.05,
                                    ),
                                  ),
                                  SizedBox(height: short * 0.018),
                                  SizedBox(
                                    width: short * 0.28,
                                    height: short * 0.028,
                                    child: CustomPaint(painter: _PosterOrnamentPainter(color: gold)),
                                  ),
                                  SizedBox(height: short * 0.035),
                                  Expanded(
                                    child: Center(
                                      child: Container(
                                        width: qrBox + 16,
                                        height: qrBox + 16,
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(short * 0.025),
                                          border: Border.all(color: gold.withValues(alpha: 0.45)),
                                        ),
                                        child: QrImageView(
                                          data: url,
                                          size: qrBox,
                                          backgroundColor: Colors.white,
                                          eyeStyle: const QrEyeStyle(
                                            eyeShape: QrEyeShape.square,
                                            color: Color(0xFF000000),
                                          ),
                                          dataModuleStyle: const QrDataModuleStyle(
                                            dataModuleShape: QrDataModuleShape.square,
                                            color: Color(0xFF000000),
                                          ),
                                          errorCorrectionLevel: QrErrorCorrectLevel.H,
                                          padding: EdgeInsets.zero,
                                        ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(height: short * 0.03),
                                  Image.asset(
                                    'assets/images/nb-logo.png',
                                    height: short * 0.14,
                                    fit: BoxFit.contain,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (dims != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          '${dims.wMm.toStringAsFixed(dims.wMm == dims.wMm.roundToDouble() ? 0 : 1)} × ${dims.hMm.toStringAsFixed(dims.hMm == dims.hMm.roundToDouble() ? 0 : 1)} mm · 300 DPI',
                          style: GoogleFonts.inter(fontSize: 11, color: p.textMuted),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Presets',
                          style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: p.textPrimary),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final id in presets.keys)
                            ChoiceChip(
                              label: Text(id == 'TENT' ? 'Tent' : (id == 'STICKER' ? 'Sticker' : id)),
                              selected: selectedSize == id,
                              onSelected: downloading
                                  ? null
                                  : (_) => setLocal(() => applyPreset(id)),
                            ),
                          ChoiceChip(
                            label: const Text('Custom'),
                            selected: selectedSize == 'CUSTOM',
                            onSelected: downloading
                                ? null
                                : (_) => setLocal(() {
                                      selectedSize = 'CUSTOM';
                                      sizeError = null;
                                    }),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Dimensions',
                          style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: p.textPrimary),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: widthCtrl,
                              enabled: !downloading,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(
                                labelText: 'Width',
                                isDense: true,
                                border: const OutlineInputBorder(),
                              ),
                              onChanged: (_) => setLocal(markCustom),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: heightCtrl,
                              enabled: !downloading,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(
                                labelText: 'Height',
                                isDense: true,
                                border: const OutlineInputBorder(),
                              ),
                              onChanged: (_) => setLocal(markCustom),
                            ),
                          ),
                          const SizedBox(width: 8),
                          NbDropdownButton<String>(
                            value: unit,
                            items: const [
                              DropdownMenuItem(value: 'mm', child: Text('mm')),
                              DropdownMenuItem(value: 'cm', child: Text('cm')),
                              DropdownMenuItem(value: 'inch', child: Text('inch')),
                            ],
                            onChanged: downloading
                                ? null
                                : (v) {
                                    if (v == null) return;
                                    setLocal(() {
                                      final cur = parseDims();
                                      unit = v;
                                      if (cur != null) {
                                        widthCtrl.text = fmtDim(fromMm(cur.wMm, unit));
                                        heightCtrl.text = fmtDim(fromMm(cur.hMm, unit));
                                      }
                                    });
                                  },
                          ),
                        ],
                      ),
                      if (sizeError != null) ...[
                        const SizedBox(height: 8),
                        Text(sizeError!, style: GoogleFonts.inter(fontSize: 12, color: Colors.redAccent)),
                      ],
                      const SizedBox(height: 12),
                      if (downloading) const LinearProgressIndicator(minHeight: 2),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: downloading
                      ? null
                      : () async {
                          await Clipboard.setData(ClipboardData(text: url));
                          if (ctx.mounted) Navigator.pop(ctx);
                          _showToast('Entry URL for $label copied');
                        },
                  child: const Text('Copy URL'),
                ),
                TextButton(
                  onPressed: downloading ? null : () => download('png'),
                  child: const Text('PNG'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: p.gold, foregroundColor: p.onGold),
                  onPressed: downloading ? null : () => download('pdf'),
                  child: const Text('PDF'),
                ),
              ],
            );
          },
        ),
      );
      widthCtrl.dispose();
      heightCtrl.dispose();
    } catch (e) {
      _showToast('Entry poster failed: $e', isError: true);
    }
  }

  Future<void> _resendCode(VisitorLog visitor) async {
    try {
      final result = await _visitorRepo.resendEntryCode(visitor.id);
      final wa = result['whatsapp'];
      final stubbed = wa is Map && (wa['stubbed'] == true);
      _showToast(stubbed
          ? 'Code resend stubbed (WhatsApp not configured). Code: ${visitor.entryCode ?? "—"}'
          : 'Entry code resent to ${visitor.phoneNumber}');
    } catch (e) {
      _showToast('Resend failed: $e', isError: true);
    }
  }

  Future<void> _cancelScheduled(VisitorLog visitor) async {
    try {
      await _visitorRepo.cancelScheduled(visitor.id);
      _showToast('Visit cancelled');
      _refreshData(silent: true);
    } catch (e) {
      _showToast('Cancel failed: $e', isError: true);
    }
  }

  Future<void> _showRescheduleDialog(VisitorLog visitor) async {
    DateTime scheduledAt = visitor.expectedAt?.toLocal() ?? DateTime.now().add(const Duration(hours: 1));
    final p = _VmsPalette.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: p.card,
          title: Text('Reschedule ${visitor.visitorName}', style: GoogleFonts.inter(color: p.textPrimary)),
          content: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate: scheduledAt,
                      firstDate: DateTime.now().subtract(const Duration(days: 1)),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (d == null) return;
                    setDlg(() => scheduledAt = DateTime(d.year, d.month, d.day, scheduledAt.hour, scheduledAt.minute));
                  },
                  child: Text(DateFormat('dd MMM yyyy').format(scheduledAt)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final t = await showTimePicker(context: ctx, initialTime: TimeOfDay.fromDateTime(scheduledAt));
                    if (t == null) return;
                    setDlg(() => scheduledAt = DateTime(scheduledAt.year, scheduledAt.month, scheduledAt.day, t.hour, t.minute));
                  },
                  child: Text(DateFormat('hh:mm a').format(scheduledAt)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: p.gold, foregroundColor: p.onGold),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Reschedule'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await _visitorRepo.rescheduleVisitor(visitor.id, expectedAt: scheduledAt.toUtc().toIso8601String());
      _showToast('Rescheduled — new code sent');
      _refreshData(silent: true);
    } catch (e) {
      _showToast('Reschedule failed: $e', isError: true);
    }
  }

  Future<void> _showEditVisitorDialog(VisitorLog visitor) async {
    final nameCtrl = TextEditingController(text: visitor.visitorName);
    final phoneCtrl = TextEditingController(text: visitor.phoneNumber);
    final companyCtrl = TextEditingController(text: visitor.companyName ?? '');
    final clientCtrl = TextEditingController(text: visitor.clientName ?? '');
    final purposeCtrl = TextEditingController(text: visitor.purpose);
    final remarksCtrl = TextEditingController(text: visitor.remarks ?? '');
    String visitorType = visitor.visitorType;
    final p = _VmsPalette.of(context);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.card,
        title: Text('Edit visitor', style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: p.textPrimary)),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: _inputDecoration(p, hint: 'Name', prefixIcon: Icons.person_rounded)),
                const SizedBox(height: 10),
                TextField(controller: phoneCtrl, decoration: _inputDecoration(p, hint: 'Mobile', prefixIcon: Icons.phone_android_rounded)),
                const SizedBox(height: 10),
                TextField(controller: companyCtrl, decoration: _inputDecoration(p, hint: 'Company', prefixIcon: Icons.business_rounded)),
                const SizedBox(height: 10),
                TextField(controller: clientCtrl, decoration: _inputDecoration(p, hint: 'Client name', prefixIcon: Icons.handshake_outlined)),
                const SizedBox(height: 10),
                TextField(controller: purposeCtrl, decoration: _inputDecoration(p, hint: 'Purpose', prefixIcon: Icons.assignment_outlined)),
                const SizedBox(height: 10),
                TextField(controller: remarksCtrl, decoration: _inputDecoration(p, hint: 'Remarks', prefixIcon: Icons.notes_rounded)),
                const SizedBox(height: 10),
                lookupDropdown(
                  category: kVisitorType,
                  label: 'Visitor Type',
                  value: visitorType,
                  fallback: kDefaultVisitorTypes,
                  showLabel: false,
                  dropdownColor: p.card,
                  iconColor: p.gold,
                  textStyle: GoogleFonts.inter(color: p.textPrimary, fontSize: 13.5),
                  decoration: _inputDecoration(p, hint: 'Visitor type', prefixIcon: Icons.category_rounded),
                  onChanged: (v) => visitorType = v,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: p.gold, foregroundColor: p.onGold),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != true) return;
    try {
      await _visitorRepo.updateVisitor(visitor.id, {
        'visitorName': nameCtrl.text.trim(),
        'phoneNumber': phoneCtrl.text.trim(),
        'companyName': companyCtrl.text.trim().isEmpty ? null : companyCtrl.text.trim(),
        'clientName': clientCtrl.text.trim().isEmpty ? null : clientCtrl.text.trim(),
        'purpose': purposeCtrl.text.trim(),
        'remarks': remarksCtrl.text.trim().isEmpty ? null : remarksCtrl.text.trim(),
        'visitorType': visitorType,
      });
      _showToast('Visitor updated');
      _refreshData(silent: true);
    } catch (e) {
      _showToast('Update failed: $e', isError: true);
    }
  }

  // ── Dialog: Printable Digital Visitor Pass ────────────────────────────────
  void _showBadgeDialog(VisitorLog visitor) {
    final qrData = () {
      final link = (visitor.passLink ?? '').trim();
      if (link.isNotEmpty) return link;
      final token = (visitor.qrToken ?? '').trim();
      if (token.isNotEmpty) {
        final origin = kIsWeb ? Uri.base.origin : AppConfig.apiBaseUrl.replaceAll(RegExp(r'/api/?$'), '');
        return '$origin/visitor-pass/$token';
      }
      return visitor.qrPayload;
    }();

    showDialog(
      context: context,
      builder: (ctx) {
        final p = _VmsPalette.of(ctx);
        // Visitor-facing badge / printed pass — no seconds.
        final timeFmt = DateFormat(kVisitorFacingTimePattern);
        return AlertDialog(
          backgroundColor: Colors.transparent,
          contentPadding: EdgeInsets.zero,
          content: Container(
            width: 400,
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: p.gold, width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: p.gold.withValues(alpha: 0.25),
                  blurRadius: 25,
                  offset: const Offset(0, 10),
                )
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: p.gold,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            kVisitorPassBrandBadge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.cinzel(
                              color: p.onGold,
                              fontWeight: FontWeight.w900,
                              fontSize: 10,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        visitor.isExpected ? 'EXPECTED PASS' : 'VISITOR PASS',
                        style: GoogleFonts.spaceMono(
                          color: p.gold,
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: 168,
                    height: 168,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.border),
                    ),
                    child: QrImageView(
                      data: qrData,
                      version: QrVersions.auto,
                      backgroundColor: Colors.white,
                      eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
                      dataModuleStyle: const QrDataModuleStyle(
                        dataModuleShape: QrDataModuleShape.square,
                        color: Colors.black,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    visitor.passNumber ?? 'NB-VIS-0000',
                    style: GoogleFonts.spaceMono(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: p.gold,
                      letterSpacing: 1.5,
                    ),
                  ),
                  if (visitor.entryCode != null && visitor.entryCode!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Entry code: ${visitor.entryCode}',
                      style: GoogleFonts.spaceMono(fontSize: 13, color: p.textPrimary, fontWeight: FontWeight.w700),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Divider(color: p.border, thickness: 1),
                  const SizedBox(height: 10),
                  Text(
                    visitor.visitorName,
                    style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.bold, color: p.textPrimary),
                    textAlign: TextAlign.center,
                  ),
                  Text(
                    visitor.companyName ?? 'Independent Visitor',
                    style: GoogleFonts.inter(fontSize: 13, color: p.textMuted),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.border),
                    ),
                    child: Column(
                      children: [
                        _badgeInfoRow(p, 'Type', visitor.visitorType),
                        const SizedBox(height: 6),
                        _badgeInfoRow(p, 'Host', visitor.hostEmployeeName ?? 'Staff'),
                        const SizedBox(height: 6),
                        _badgeInfoRow(p, 'Building', visitor.buildingName ?? '—'),
                        const SizedBox(height: 6),
                        _badgeInfoRow(p, 'Location', visitor.meetingLocation ?? 'Reception'),
                        const SizedBox(height: 6),
                        _badgeInfoRow(
                          p,
                          'Members',
                          '${visitor.membersCount}${visitor.memberNames != null && visitor.memberNames!.isNotEmpty ? ' • ${visitor.memberNames}' : ''}',
                        ),
                        const SizedBox(height: 6),
                        _badgeInfoRow(
                          p,
                          visitor.isExpected ? 'Expected' : 'Time In',
                          timeFmt.format(visitor.checkInTime.toLocal()),
                        ),
                        if (visitor.checkOutTime != null) ...[
                          const SizedBox(height: 6),
                          _badgeInfoRow(p, 'Time Out', timeFmt.format(visitor.checkOutTime!.toLocal())),
                        ],
                        if (visitor.referredByCpName != null) ...[
                          const SizedBox(height: 6),
                          _badgeInfoRow(p, 'CP', visitor.referredByCpName!),
                        ],
                        if (visitor.vehicleNumber != null) ...[
                          const SizedBox(height: 6),
                          _badgeInfoRow(p, 'Vehicle', visitor.vehicleNumber!),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.textPrimary,
                            side: BorderSide(color: p.border),
                          ),
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close_rounded, size: 16),
                          label: const Text('Close'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: p.gold,
                            foregroundColor: p.onGold,
                          ),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: qrData));
                            if (ctx.mounted) Navigator.pop(ctx);
                            _showToast('Pass QR link copied');
                          },
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: const Text('Copy QR Link', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _badgeInfoRow(_VmsPalette p, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 78, child: Text(label, style: GoogleFonts.inter(fontSize: 12, color: p.textMuted))),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: p.textPrimary),
          ),
        ),
      ],
    );
  }

  // ── Dialog: Emergency Evacuation Roll Call ─────────────────────────────────
  void _showEmergencyRollCallDialog() {
    final inside = _visitors.where((v) => v.isCheckedIn).toList();

    showDialog(
      context: context,
      builder: (ctx) {
        final p = _VmsPalette.of(ctx);
        final rollBg = p.isDark ? const Color(0xFF1E1010) : const Color(0xFFFEF2F2);
        final rollDivider = p.isDark ? const Color(0xFF3E1C1C) : const Color(0xFFFECACA);
        return AlertDialog(
          backgroundColor: rollBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: p.red, width: 1.5),
          ),
          title: Row(
            children: [
              Icon(Icons.emergency_rounded, color: p.red, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('EMERGENCY EVACUATION ROLL CALL', style: GoogleFonts.inter(fontWeight: FontWeight.w900, color: p.textPrimary, fontSize: 16)),
                    Text('Live safety ledger of all ${inside.length} visitors inside', style: GoogleFonts.inter(color: p.red, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 550,
            height: 400,
            child: inside.isEmpty
                ? Center(child: Text('Building Clear: Zero external visitors currently logged inside', style: GoogleFonts.inter(color: p.textMuted)))
                : ListView.separated(
                    itemCount: inside.length,
                    separatorBuilder: (_, __) => Divider(color: rollDivider, height: 1),
                    itemBuilder: (ctx, i) {
                      final v = inside[i];
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        leading: CircleAvatar(
                          backgroundColor: p.red.withValues(alpha: 0.2),
                          child: Text('${i + 1}', style: TextStyle(color: p.red, fontWeight: FontWeight.bold)),
                        ),
                        title: Text(v.visitorName, style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: p.textPrimary)),
                        subtitle: Text('${v.phoneNumber} • Host: ${v.hostEmployeeName ?? "Staff"} • Loc: ${v.meetingLocation ?? "Reception"}', style: TextStyle(color: p.textMuted, fontSize: 12)),
                        trailing: Text(
                          'In: ${DateFormat(kVisitorStaffTimePattern).format(v.checkInTime.toLocal())}',
                          style: GoogleFonts.spaceMono(color: p.amber, fontWeight: FontWeight.bold),
                        ),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Dismiss', style: TextStyle(color: p.textMuted)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: p.red, foregroundColor: Colors.white),
              onPressed: () {
                Navigator.pop(ctx);
                _showToast('Evacuation roll call exported to Safety Officers');
              },
              icon: const Icon(Icons.share_rounded, size: 16),
              label: const Text('Export Safety Manifest', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  InputDecoration _inputDecoration(_VmsPalette p, {required String hint, required IconData prefixIcon}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: GoogleFonts.inter(color: p.textMuted, fontSize: 13),
      prefixIcon: Icon(prefixIcon, color: p.gold, size: 18),
      filled: true,
      fillColor: p.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.gold, width: 1.2)),
      errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.red)),
    );
  }
}

/// Gold L-corner accent for the branded entry-poster live preview.
class _PosterCorner extends StatelessWidget {
  const _PosterCorner({
    required this.color,
    required this.size,
    this.tl = false,
    this.tr = false,
    this.bl = false,
    this.br = false,
  });

  final Color color;
  final double size;
  final bool tl;
  final bool tr;
  final bool bl;
  final bool br;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _PosterCornerPainter(color: color, tl: tl, tr: tr, bl: bl, br: br),
    );
  }
}

class _PosterCornerPainter extends CustomPainter {
  _PosterCornerPainter({
    required this.color,
    required this.tl,
    required this.tr,
    required this.bl,
    required this.br,
  });

  final Color color;
  final bool tl;
  final bool tr;
  final bool bl;
  final bool br;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final paint = Paint()
      ..color = color
      ..strokeWidth = math.max(1.5, s * 0.08)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.square;
    final path = Path();
    if (tl) {
      path.moveTo(0, s);
      path.lineTo(0, 0);
      path.lineTo(s, 0);
    } else if (tr) {
      path.moveTo(0, 0);
      path.lineTo(s, 0);
      path.lineTo(s, s);
    } else if (bl) {
      path.moveTo(0, 0);
      path.lineTo(0, s);
      path.lineTo(s, s);
    } else if (br) {
      path.moveTo(s, 0);
      path.lineTo(s, s);
      path.lineTo(0, s);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _PosterCornerPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.tl != tl || oldDelegate.tr != tr || oldDelegate.bl != bl || oldDelegate.br != br;
}

class _PosterOrnamentPainter extends CustomPainter {
  _PosterOrnamentPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height * 0.35;
    final paint = Paint()
      ..color = color
      ..strokeWidth = math.max(1.0, size.height * 0.12)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt;
    final diamond = size.height * 0.35;
    canvas.drawLine(Offset(0, cy), Offset(size.width * 0.5 - diamond * 1.6, cy), paint);
    canvas.drawLine(Offset(size.width * 0.5 + diamond * 1.6, cy), Offset(size.width, cy), paint);
    final fill = Paint()..color = color;
    final path = Path()
      ..moveTo(size.width * 0.5, cy - diamond)
      ..lineTo(size.width * 0.5 + diamond, cy)
      ..lineTo(size.width * 0.5, cy + diamond)
      ..lineTo(size.width * 0.5 - diamond, cy)
      ..close();
    canvas.drawPath(path, fill);
  }

  @override
  bool shouldRepaint(covariant _PosterOrnamentPainter oldDelegate) => oldDelegate.color != color;
}
