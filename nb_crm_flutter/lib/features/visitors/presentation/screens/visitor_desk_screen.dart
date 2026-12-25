import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nb_crm_flutter/core/keyboard/kb_tap.dart';
import 'package:nb_crm_flutter/core/realtime/app_event_bus.dart';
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
import 'package:nb_crm_flutter/features/visitors/presentation/widgets/visitor_workflows_sheet.dart';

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
  checkedIn,
  expected,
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
  StreamSubscription<ErpRealtimeEvent>? _realtimeSub;

  // Data state
  VisitorStats _stats = const VisitorStats();
  List<VisitorLog> _visitors = [];
  List<CourierLog> _couriers = [];
  List<EmployeeNameOption> _employees = [];
  DeskScopeInfo _deskScope = const DeskScopeInfo();
  List<VisitorBuilding> _buildings = [];
  VisitorBuilding? _selectedBuilding;

  bool _loading = true;
  String? _errorMessage;

  // Filter & Search
  _VmsLedgerTab _activeTab = _VmsLedgerTab.checkedIn;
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
  final _clientPhoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _idNumberCtrl = TextEditingController();
  final _vehicleCtrl = TextEditingController();
  final _remarksCtrl = TextEditingController();
  final _customOtherCtrl = TextEditingController();
  final _partnerPhoneCtrl = TextEditingController();
  final _membersCountCtrl = TextEditingController(text: '1');
  final _memberNamesCtrl = TextEditingController();

  String _selectedVisitorType = 'VISITOR';
  String _selectedPurpose = 'BUSINESS_MEETING';
  // Retained for profile autofill compatibility; not shown on minimal walk-in form.
  // ignore: unused_field, prefer_final_fields
  String _selectedMeetingLocation = 'RECEPTION_LOUNGE';
  // Retained for profile autofill compatibility; not shown on minimal walk-in form.
  // ignore: unused_field, prefer_final_fields
  String _selectedIdType = 'AADHAAR';
  EmployeeNameOption? _selectedHost;
  List<ChannelPartnerOption> _channelPartners = [];
  List<VisitorCpOption> _visitorCps = [];
  List<VisitorTypeWorkflowConfig> _workflows = [];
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

  VisitorTypeWorkflowConfig get _activeWorkflow {
    final code = _selectedVisitorType.toUpperCase();
    for (final w in _workflows) {
      if (w.code.toUpperCase() == code) return w;
    }
    return VisitorTypeWorkflowConfig(
      code: code,
      label: code,
      workflowMode: code == 'CHANNEL_PARTNER'
          ? 'REGISTERED_CP'
          : code == 'VISITOR_CP'
              ? 'UNREGISTERED_CP'
              : code == 'CP_CUSTOMER'
                  ? 'CP_CUSTOMER'
                  : code == 'CLIENT'
                      ? 'DIRECT_CLIENT'
                      : 'VENDOR_OTHER',
      requiresCompanyClient: code == 'CHANNEL_PARTNER' || code == 'VISITOR_CP' || code == 'DSA' || code == 'CP',
      requiresAssignedStaff: code == 'CP_CUSTOMER' || code == 'CA_CUSTOMER' || code == 'DSA_CUSTOMER',
      showHubCpPicker: code == 'CHANNEL_PARTNER',
      showReferringCpPicker: code == 'CP_CUSTOMER',
      isUnregisteredCp: code == 'VISITOR_CP',
      createsLeadOnCheckIn: code == 'CHANNEL_PARTNER' || code == 'CP_CUSTOMER',
      syncsLeadToHub: code == 'CHANNEL_PARTNER' || code == 'CP_CUSTOMER',
      allowsCpTransfer: code == 'CP_CUSTOMER' || code == 'CA_CUSTOMER' || code == 'DSA_CUSTOMER',
    );
  }

  bool get _isChannelPartner {
    final wf = _activeWorkflow;
    return wf.workflowMode == 'REGISTERED_CP' ||
        wf.workflowMode == 'UNREGISTERED_CP' ||
        wf.showHubCpPicker ||
        wf.isUnregisteredCp;
  }

  bool get _isStrictExistingCp {
    final t = _selectedVisitorType.toUpperCase();
    return t == 'CP' || t == 'CA' || t == 'DSA' || t == 'CHANNEL_PARTNER';
  }

  String? get _activePartnerRole {
    final wfRole = _activeWorkflow.partnerRole?.toUpperCase();
    if (wfRole == 'CP' || wfRole == 'CA' || wfRole == 'DSA') return wfRole;
    final t = _selectedVisitorType.toUpperCase();
    if (t == 'CP' || t == 'CP_CUSTOMER' || t == 'CHANNEL_PARTNER' || t == 'VISITOR_CP') return 'CP';
    if (t == 'CA' || t == 'CA_CUSTOMER' || t == 'VISITOR_CA') return 'CA';
    if (t == 'DSA' || t == 'DSA_CUSTOMER' || t == 'VISITOR_DSA') return 'DSA';
    return null;
  }

  List<ChannelPartnerOption> get _filteredPartners {
    final role = _activePartnerRole;
    if (role == null) return _channelPartners;
    final matched = _channelPartners.where((p) => p.role.toUpperCase() == role).toList();
    return matched.isNotEmpty ? matched : _channelPartners;
  }

  bool get _isOtherType =>
      _selectedVisitorType.toUpperCase() == 'OTHER' || _activeWorkflow.requiresCustomText;

  bool get _needsCompanyClient => !_isStrictExistingCp && _activeWorkflow.requiresCompanyClient;

  bool get _isCpCustomerType {
    final wf = _activeWorkflow;
    return wf.workflowMode == 'CP_CUSTOMER' || wf.showReferringCpPicker;
  }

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

    // Auto-refresh ledger every 20 seconds (fallback) + immediate realtime updates.
    _pollTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) _refreshData(silent: true);
    });
    _realtimeSub = AppEventBus.instance
        .on<ErpRealtimeEvent>()
        .where((e) => e.module == 'visitors')
        .listen((_) {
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
    _realtimeSub?.cancel();
    _phoneLookupDebounce?.cancel();
    _searchCtrl.dispose();
    _phoneCtrl.dispose();
    _nameCtrl.dispose();
    _companyCtrl.dispose();
    _clientCtrl.dispose();
    _clientPhoneCtrl.dispose();
    _emailCtrl.dispose();
    _idNumberCtrl.dispose();
    _vehicleCtrl.dispose();
    _remarksCtrl.dispose();
    _customOtherCtrl.dispose();
    _partnerPhoneCtrl.dispose();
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
        _visitorRepo.getMyDeskScope().catchError((_) => const DeskScopeInfo(isAdmin: false)),
        _visitorRepo.listBuildings().catchError((_) => <VisitorBuilding>[]),
        _adminRepo.listEmployeeNames().catchError((_) => <EmployeeNameOption>[]),
        _visitorRepo.listChannelPartners().catchError((_) => <ChannelPartnerOption>[]),
        _visitorRepo.listVisitorCps().catchError((_) => <VisitorCpOption>[]),
        _visitorRepo.getWorkflows().catchError((_) => <VisitorTypeWorkflowConfig>[]),
      ]);

      final deskScope = results[0] as DeskScopeInfo;
      final buildings = results[1] as List<VisitorBuilding>;
      final channelPartners = results[3] as List<ChannelPartnerOption>;
      final visitorCps = results[4] as List<VisitorCpOption>;
      final workflows = results[5] as List<VisitorTypeWorkflowConfig>;
      VisitorBuilding? selectedB;

      if (deskScope.isOperator && !deskScope.isAdmin) {
        selectedB = deskScope.assignedBuilding;
      }

      if (!mounted) return;
      setState(() {
        _deskScope = deskScope;
        _buildings = buildings;
        _selectedBuilding = selectedB;
        _employees = (results[2] as List<EmployeeNameOption>)
            .where((e) =>
                !e.fullName.toLowerCase().contains('superadmin') &&
                e.userId.toLowerCase() != 'superadmin' &&
                (e.employeeCode?.toLowerCase() != 'superadmin'))
            .toList();
        _channelPartners = channelPartners;
        _visitorCps = visitorCps;
        if (workflows.isNotEmpty) {
          _workflows = workflows;
        }
      });

      Object? visitorErr;
      final dataResults = await Future.wait([
        _visitorRepo.getStats(buildingId: selectedB?.id).catchError((_) => const VisitorStats()),
        _visitorRepo.listVisitors(buildingId: selectedB?.id).catchError((e) {
          visitorErr = e;
          return <VisitorLog>[];
        }),
        _visitorRepo.listCouriers(buildingId: selectedB?.id).catchError((_) => <CourierLog>[]),
      ]);

      if (!mounted) return;
      setState(() {
        _stats = dataResults[0] as VisitorStats;
        _visitors = dataResults[1] as List<VisitorLog>;
        _couriers = dataResults[2] as List<CourierLog>;
        _loading = false;
        _errorMessage = visitorErr != null
            ? 'Failed to load front desk data: $visitorErr'
            : null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = 'Failed to load front desk data: $e';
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
        await _runMultiFieldLookup(phoneOverride: clean);
      });
    } else {
      if (_returningProfile != null) {
        setState(() => _returningProfile = null);
      }
    }
  }

  void _scheduleMultiFieldLookup() {
    _phoneLookupDebounce?.cancel();
    final phone = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    final name = _nameCtrl.text.trim();
    final company = _companyCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    if (phone.length < 10 && name.length < 3 && company.length < 3 && email.length < 5) {
      return;
    }
    _phoneLookupDebounce = Timer(const Duration(milliseconds: 450), () async {
      await _runMultiFieldLookup();
    });
  }

  Future<void> _runMultiFieldLookup({String? phoneOverride}) async {
    final clean = phoneOverride ?? _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    final profile = await _visitorRepo.lookupVisitorOrCp(
      phoneNumber: clean.isNotEmpty ? clean : null,
      visitorName: _nameCtrl.text.trim(),
      email: _emailCtrl.text.trim(),
      companyName: _companyCtrl.text.trim(),
      clientName: _clientCtrl.text.trim(),
    );
    if (!mounted) return;

    // Autofill unregistered Visitor CP from Hub / visitor-cps when phone/name/company matches.
    final visitorCpMatch = _visitorCps.where((c) {
      final p = (c.phoneNumber).replaceAll(RegExp(r'\D'), '');
      final last10 = p.length > 10 ? p.substring(p.length - 10) : p;
      if (clean.length == 10 && last10 == clean) return true;
      final qName = _nameCtrl.text.trim().toLowerCase();
      final qComp = _companyCtrl.text.trim().toLowerCase();
      if (qName.length >= 3 && c.visitorName.toLowerCase().contains(qName)) return true;
      if (qComp.length >= 3 && (c.companyName ?? '').toLowerCase().contains(qComp)) return true;
      return false;
    });
    if (profile == null && visitorCpMatch.isNotEmpty) {
      final cp = visitorCpMatch.first;
      setState(() {
        _returningProfile = ReturningVisitorProfile(
          visitorName: cp.visitorName,
          phoneNumber: clean.isNotEmpty ? clean : cp.phoneNumber,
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
      if (_returningProfile != null) setState(() => _returningProfile = null);
      return;
    }
    setState(() => _returningProfile = profile);
    if (profile.isCpSelf && clean.length == 10) {
      _autofillFromProfile(profile);
    } else if (_isCpCustomerType || profile.crmLeadId != null) {
      _maybeMatchCpCustomer();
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

    final suggestedEmp = _findEmployeeById(cp.assignedToEmployeeId);
    setState(() {
      _selectedChannelPartner = cp;
      _selectedVisitorType = cp.role.toUpperCase().isNotEmpty ? cp.role.toUpperCase() : 'CP';
      _isNewCp = cp.isNewCp;
      _assignedToEmployee = null;
      if (suggestedEmp != null) {
        _currentlyHandledByEmployee = suggestedEmp;
        _selectedHost = suggestedEmp;
      }
    });
    _showToast('Loaded ${cp.role} ${cp.displayName}');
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
        final hostEmp = _findEmployeeById(p.lastHostId);
        _assignedToEmployee = null;
        if (hostEmp != null) {
          _currentlyHandledByEmployee = hostEmp;
          _selectedHost = hostEmp;
        }
      } else {
        final toMeetEmp = _findEmployeeById(p.assignedToEmployeeId ?? p.lastHostId);
        if (toMeetEmp != null) {
          _selectedHost = toMeetEmp;
          _assignedToEmployee = toMeetEmp;
          _currentlyHandledByEmployee = toMeetEmp;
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
    EmployeeNameOption? toMeetEmp = _assignedToEmployee ?? _selectedHost;
    EmployeeNameOption? availableEmp = _currentlyHandledByEmployee ?? toMeetEmp;
    if (toMeetEmp == null || toMeetEmp.employeeId == null) {
      _showToast('Please select a Host Employee (To meet)', isError: true);
      return;
    }
    if (availableEmp == null || availableEmp.employeeId == null) {
      availableEmp = toMeetEmp;
    }

    if (_isStrictExistingCp &&
        _selectedChannelPartner == null &&
        _returningProfile?.hubPartnerId == null) {
      _showToast('Please select an existing registered $_selectedVisitorType', isError: true);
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
        if (_clientPhoneCtrl.text.trim().isNotEmpty) 'clientPhone': _clientPhoneCtrl.text.trim(),
        'visitorType': _selectedVisitorType,
        if (_activePartnerRole != null) 'partnerRole': _activePartnerRole,
        if (_isOtherType && _customOtherCtrl.text.trim().isNotEmpty)
          'customVisitorTypeText': _customOtherCtrl.text.trim(),
        if (_remarksCtrl.text.trim().isNotEmpty) 'remarks': _remarksCtrl.text.trim(),
        'purpose': _selectedPurpose,
        'hostEmployeeId': toMeetEmp.employeeId,
        if (_activeWorkflow.requiresAssignedStaff || _isCpCustomerType) ...{
          'assignedToEmployeeId': toMeetEmp.employeeId,
          'assignedToName': toMeetEmp.fullName,
        },
        'currentlyHandledById': availableEmp.employeeId,
        'currentlyHandledByName': availableEmp.fullName,
        'buildingId': _selectedBuilding?.id,
        'buildingName': _selectedBuilding?.name,
        'checkInNow': true,
        'membersCount': 1,
        if (_isChannelPartner) ...{
          'hubPartnerId': _selectedChannelPartner?.id ?? _returningProfile?.hubPartnerId,
          'isNewCp': !_isStrictExistingCp &&
              (_isNewCp ||
                  isNewCpWalkIn ||
                  _selectedVisitorType.toUpperCase().startsWith('VISITOR_')),
        },
        if (_isCpCustomerType) ...{
          'referredByCpId': _referredByCp?.id,
          'referredByCpName': _referredByCp?.displayName,
          if (_referredByCp == null && _partnerPhoneCtrl.text.trim().isNotEmpty)
            'referredByPartnerPhone': _partnerPhoneCtrl.text.trim(),
          'crmLeadId': _cpCustomerMatch?.leadId ?? _returningProfile?.crmLeadId,
          if (_cpCustomerMatch != null) 'cpMatchScore': _cpCustomerMatch!.score,
        },
      };

      final checkedInVisitor = await _visitorRepo.checkIn(payload);

      if (!mounted) return;
      _showToast('Visitor ${checkedInVisitor.visitorName} checked in successfully!');
      _resetForm();
      await _refreshData(silent: true);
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
    _clientPhoneCtrl.clear();
    _emailCtrl.clear();
    _idNumberCtrl.clear();
    _vehicleCtrl.clear();
    _remarksCtrl.clear();
    _customOtherCtrl.clear();
    _partnerPhoneCtrl.clear();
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

  Future<void> _checkInExpectedVisitor(VisitorLog visitor) async {
    if (!visitor.hasBuildingAssigned &&
        !visitorHasBuildingAssigned(
          buildingId: _selectedBuilding?.id,
          buildingName: _selectedBuilding?.name,
        )) {
      _showToast(kVisitorBuildingRequiredMessage, isError: true);
      return;
    }
    try {
      await _visitorRepo.checkInExpected(
        visitor.id,
        buildingId: _selectedBuilding?.id,
        buildingName: _selectedBuilding?.name,
      );
      if (!mounted) return;
      _showToast('${visitor.visitorName} checked in');
      await _refreshData(silent: true);
    } catch (e) {
      if (!mounted) return;
      _showToast('Check-in failed: $e', isError: true);
    }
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

  void _openWorkflowsSheet() {
    VisitorWorkflowsSheet.show(
      context,
      repo: _visitorRepo,
      initialWorkflows: _workflows,
      onSaved: (updated) {
        if (!mounted) return;
        setState(() {
          _workflows = updated;
          if (!updated.any((w) => w.isActive && w.code == _selectedVisitorType) && updated.isNotEmpty) {
            final firstActive = updated.firstWhere((w) => w.isActive, orElse: () => updated.first);
            _selectedVisitorType = firstActive.code;
          }
        });
        _showToast('Visitor workflows & dropdown options updated');
      },
    );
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
      if (_canCheckIn || _canPreRegister || _canManage)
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
      if (_canPreRegister)
        toolbarBtn(
          tooltip: 'Schedule visitor',
          icon: Icons.schedule_send_rounded,
          onPressed: _showPreRegisterDialog,
          emphasize: true,
        ),
      if (_deskScope.isAdmin)
        toolbarBtn(
          tooltip: 'Visitor Workflows & Dropdowns',
          icon: Icons.tune_rounded,
          onPressed: _openWorkflowsSheet,
          color: p.gold,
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
                  _deskScope.assignedBuilding != null
                      ? 'Desk: ${_deskScope.assignedBuilding!.displayName}'
                      : (_deskScope.isAdmin
                          ? 'Desk: All Facilities'
                          : (_deskScope.isHubPartnerAdmin
                              ? 'Desk: Hub Admin (${_deskScope.hubAdminProfiles.join(', ')})'
                              : 'Desk: No Desk Assigned')),
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: (!_deskScope.isAdmin &&
                            _deskScope.assignedBuilding == null &&
                            !_deskScope.isHubPartnerAdmin)
                        ? p.amber
                        : p.gold,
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
                child: KbTap(
                  onTap: () => setState(() => _mobileTab = 0),
                  borderRadius: BorderRadius.circular(8),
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
                child: KbTap(
                  onTap: () => setState(() => _mobileTab = 1),
                  borderRadius: BorderRadius.circular(8),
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
            title: 'Checked In',
            count: _stats.inBuilding,
            subtitle: 'Check-in ledger',
            icon: Icons.how_to_reg_rounded,
            accentColor: p.green,
            isSelected: _activeTab == _VmsLedgerTab.checkedIn,
            onTap: () => setState(() => _activeTab = _VmsLedgerTab.checkedIn),
            explanation:
                'Visitors who have completed check-in at reception or via the self check-in QR. '
                'Tap to browse the check-in ledger and host assignments.',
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
                'Scheduled visits for today awaiting check-in. '
                'Guests can redeem their WhatsApp entry code on the Self Check-IN poster QR, or reception can check them in.',
          ),
          card(
            title: "Today's Check-Ins",
            count: _stats.totalToday,
            subtitle: 'Checked in today',
            icon: Icons.login_rounded,
            accentColor: p.blue,
            isSelected: false,
            onTap: () => setState(() => _activeTab = _VmsLedgerTab.checkedIn),
            explanation:
                'Total check-ins completed today (Asia/Kolkata). '
                'Useful for daily footfall reporting; tap to view the check-in ledger.',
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
                      final digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
                      final phone = digits.length >= 10 ? digits.substring(digits.length - 10) : digits;
                      if (phone.length != 10) return '10-digit mobile number required';
                      if (!RegExp(r'^[6-9]\d{9}$').hasMatch(phone)) {
                        return 'Enter a valid 10-digit Indian mobile (starts with 6–9)';
                      }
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
                    onChanged: (_) => _scheduleMultiFieldLookup(),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Visitor name is required' : null,
                    decoration: _inputDecoration(p, hint: 'e.g. Ramesh Patel', prefixIcon: Icons.person_rounded),
                  ),
                  const SizedBox(height: 8),

                  // Dynamic visitor type dropdown driven by configured workflows.
                  Text(
                    'VISITOR TYPE *',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
                  ),
                  const SizedBox(height: 4),
                  if (_workflows.any((w) => w.isActive))
                    Builder(
                      builder: (context) {
                        final activeTypes = _workflows.where((w) => w.isActive).toList();
                        final effectiveValue = activeTypes.any((w) => w.code == _selectedVisitorType)
                            ? _selectedVisitorType
                            : activeTypes.first.code;
                        return DropdownButtonFormField<String>(
                          initialValue: effectiveValue,
                          isExpanded: true,
                          dropdownColor: p.card,
                          iconEnabledColor: p.gold,
                          style: GoogleFonts.inter(color: p.textPrimary, fontSize: 13.5),
                          decoration: _inputDecoration(p, hint: 'Select visitor type', prefixIcon: Icons.category_rounded),
                          items: activeTypes
                              .map(
                                (w) => DropdownMenuItem<String>(
                                  value: w.code,
                                  child: Text(w.label, overflow: TextOverflow.ellipsis),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() {
                              _selectedVisitorType = v;
                              if (!_isChannelPartner) {
                                _selectedChannelPartner = null;
                                _assignedToEmployee = null;
                                _currentlyHandledByEmployee = null;
                                _isNewCp = false;
                              }
                              if (!_isCpCustomerType) {
                                _referredByCp = null;
                                _cpCustomerMatch = null;
                              }
                            });
                          },
                        );
                      },
                    )
                  else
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
                          if (!_isChannelPartner) {
                            _selectedChannelPartner = null;
                            _assignedToEmployee = null;
                            _currentlyHandledByEmployee = null;
                            _isNewCp = false;
                          }
                          if (!_isCpCustomerType) {
                            _referredByCp = null;
                            _cpCustomerMatch = null;
                          }
                        });
                      },
                    ),
                  const SizedBox(height: 8),

                  if (_isOtherType) ...[
                    Text('SPECIFY VISITOR TYPE (OPTIONAL)', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _customOtherCtrl,
                      style: GoogleFonts.inter(color: p.textPrimary),
                      decoration: _inputDecoration(p, hint: 'Enter visitor type details', prefixIcon: Icons.edit_note_rounded),
                    ),
                    const SizedBox(height: 8),
                  ],

                  if (_isCpCustomerType) ...[
                    Text(
                      '${_activePartnerRole ?? "CP"} CUSTOMER — REFERRING ${_activePartnerRole ?? "PARTNER"}',
                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
                    ),
                    const SizedBox(height: 6),
                    NbSearchableDropdown<ChannelPartnerOption>(
                      items: _filteredPartners,
                      value: _referredByCp,
                      hint: 'Select which ${_activePartnerRole ?? "CP"} owns this customer…',
                      prefixIcon: Icons.handshake_outlined,
                      dropdownColor: p.card,
                      itemLabel: (cp) => cp.displayName,
                      itemSubtitle: (cp) => cp.phone ?? cp.email,
                      onChanged: (val) {
                        setState(() => _referredByCp = val);
                      },
                      decoration: _inputDecoration(
                        p,
                        hint: 'Select referring ${_activePartnerRole ?? "CP"}…',
                        prefixIcon: Icons.handshake_outlined,
                      ),
                    ),
                    if (_referredByCp == null) ...[
                      const SizedBox(height: 8),
                      Text(
                        '${_activePartnerRole ?? "CP"} COMPANY / FIRM (IF UNREGISTERED)',
                        style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: _companyCtrl,
                        style: GoogleFonts.inter(color: p.textPrimary),
                        decoration: _inputDecoration(p, hint: '${_activePartnerRole ?? "CP"} company / firm', prefixIcon: Icons.business_rounded),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${_activePartnerRole ?? "CP"} MOBILE NO. (IF UNREGISTERED)',
                        style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: _partnerPhoneCtrl,
                        keyboardType: TextInputType.phone,
                        style: GoogleFonts.inter(color: p.textPrimary),
                        decoration: _inputDecoration(p, hint: '10-digit mobile of ${_activePartnerRole ?? "CP"}', prefixIcon: Icons.phone_rounded),
                      ),
                    ],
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

                  if (_isChannelPartner && !_selectedVisitorType.toUpperCase().startsWith('VISITOR_')) ...[
                    if (_isStrictExistingCp || _channelPartners.isNotEmpty) ...[
                      Text(
                        _isStrictExistingCp
                            ? 'SELECT EXISTING $_selectedVisitorType *'
                            : 'CHANNEL PARTNER (AUTO-FETCH FROM NB HUB)',
                        style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
                      ),
                      const SizedBox(height: 6),
                      NbSearchableDropdown<ChannelPartnerOption>(
                        key: ValueKey('cp-picker-${_activePartnerRole ?? "all"}-${_selectedChannelPartner?.id ?? "none"}'),
                        items: _filteredPartners,
                        value: _selectedChannelPartner,
                        hint: _isStrictExistingCp
                            ? 'Select existing $_selectedVisitorType (required)…'
                            : 'Search existing ${_activePartnerRole ?? "Channel Partner"}...',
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
                  ],
                  _buildToMeetAndAvailableSelectors(p),
                  const SizedBox(height: 8),

                  if (_needsCompanyClient) ...[
                    Text('COMPANY NAME *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _companyCtrl,
                      style: GoogleFonts.inter(color: p.textPrimary),
                      onChanged: (_) => _scheduleMultiFieldLookup(),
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
                    if (_isChannelPartner && _needsCompanyClient) ...[
                      const SizedBox(height: 8),
                      Text(
                        _activeWorkflow.createsLeadOnCheckIn
                            ? 'CLIENT PHONE (FOR LEAD & NB HUB SYNC)'
                            : 'CLIENT PHONE (FOR DUPLICATE CHECK)',
                        style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: _clientPhoneCtrl,
                        keyboardType: TextInputType.phone,
                        style: GoogleFonts.inter(color: p.textPrimary),
                        decoration: _inputDecoration(p, hint: 'Optional customer 10-digit mobile', prefixIcon: Icons.phone_forwarded_rounded),
                      ),
                    ],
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
                  Text('REMARKS (OPTIONAL)', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _remarksCtrl,
                    maxLines: 2,
                    style: GoogleFonts.inter(color: p.textPrimary),
                    decoration: _inputDecoration(p, hint: 'Optional notes or remarks', prefixIcon: Icons.notes_rounded),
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
                            : const Icon(Icons.check_circle_outline_rounded, size: 20),
                        label: Text(
                          _submittingCheckIn ? 'Processing…' : 'Check In',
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

  Widget _buildToMeetAndAvailableSelectors(_VmsPalette p) {
    final bool assignsStaff = _activeWorkflow.requiresAssignedStaff || _isCpCustomerType;
    final toMeetEmp = assignsStaff ? (_assignedToEmployee ?? _selectedHost) : _selectedHost;
    final bool isRevisitLocked = assignsStaff &&
        _returningProfile != null &&
        (_returningProfile!.totalVisits > 0 || _returningProfile!.crmLeadId != null) &&
        toMeetEmp != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              assignsStaff ? 'ASSIGNED STAFF (PRIMARY SALES) *' : 'TO MEET *',
              style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
            ),
            if (isRevisitLocked) ...[
              const SizedBox(width: 6),
              Icon(Icons.lock_outline_rounded, size: 13, color: p.gold),
              const SizedBox(width: 4),
              Text(
                'Locked on revisit',
                style: GoogleFonts.inter(fontSize: 10.5, color: p.textMuted),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        if (isRevisitLocked)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.gold.withValues(alpha: 0.6)),
            ),
            child: Row(
              children: [
                Icon(Icons.badge_outlined, size: 18, color: p.gold),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        toMeetEmp.fullName,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        '${toMeetEmp.designationName ?? "Employee"} • #${toMeetEmp.employeeCode ?? toMeetEmp.employeeId} (Only CP Admin can transfer)',
                        style: GoogleFonts.inter(fontSize: 11, color: p.textMuted),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.lock_rounded, size: 16, color: p.textMuted),
              ],
            ),
          )
        else
          NbSearchableDropdown<EmployeeNameOption>(
            key: ValueKey('to-meet-${toMeetEmp?.employeeId ?? "none"}'),
            items: _employees,
            value: toMeetEmp,
            hint: 'Tap to choose To Meet...',
            prefixIcon: Icons.badge_outlined,
            dropdownColor: p.card,
            itemLabel: (e) => e.fullName,
            itemSubtitle: (e) => '${e.designationName ?? "Employee"} • #${e.employeeCode ?? e.employeeId}',
            onChanged: (val) {
              setState(() {
                final prevId = (_assignedToEmployee ?? _selectedHost)?.employeeId;
                _selectedHost = val;
                _assignedToEmployee = val;
                if (_currentlyHandledByEmployee == null ||
                    _currentlyHandledByEmployee?.employeeId == prevId) {
                  _currentlyHandledByEmployee = val;
                }
              });
            },
            decoration: _inputDecoration(
              p,
              hint: 'Tap to choose To Meet...',
              prefixIcon: Icons.badge_outlined,
            ).copyWith(
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: toMeetEmp != null ? p.gold : p.border),
              ),
            ),
          ),
        const SizedBox(height: 8),
        Text(
          'AVAILABLE SALES PERSON (HANDLED BY) *',
          style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold),
        ),
        const SizedBox(height: 6),
        NbSearchableDropdown<EmployeeNameOption>(
          key: ValueKey('available-sales-${_currentlyHandledByEmployee?.employeeId ?? "none"}'),
          items: _employees,
          value: _currentlyHandledByEmployee ?? toMeetEmp,
          hint: 'Auto-filled from To Meet (change if unavailable)...',
          prefixIcon: Icons.support_agent_rounded,
          dropdownColor: p.card,
          itemLabel: (e) => e.fullName,
          itemSubtitle: (e) => '${e.designationName ?? "Employee"} • #${e.employeeCode ?? e.employeeId}',
          onChanged: (val) {
            setState(() => _currentlyHandledByEmployee = val);
          },
          decoration: _inputDecoration(
            p,
            hint: 'Auto-filled from To Meet (change if unavailable)...',
            prefixIcon: Icons.support_agent_rounded,
          ).copyWith(
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(
                color: (_currentlyHandledByEmployee ?? toMeetEmp) != null ? p.gold : p.border,
              ),
            ),
          ),
        ),
      ],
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
                  _buildLedgerTabButton(p, 'Checked In (${_stats.inBuilding})', _VmsLedgerTab.checkedIn, Icons.how_to_reg_rounded, p.green),
                  _buildLedgerTabButton(p, 'Expected (${_stats.expectedToday})', _VmsLedgerTab.expected, Icons.upcoming_rounded, p.amber),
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
      if (_activeTab == _VmsLedgerTab.checkedIn && !v.isCheckedIn) return false;
      if (_activeTab == _VmsLedgerTab.expected && !v.isExpected) return false;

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
    final badgeColor = visitor.isExpected ? p.amber : p.green;
    final badgeLabel = visitor.isExpected ? 'EXPECTED' : 'CHECKED IN';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: p.border,
          width: 1.0,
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
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          visitor.visitorName,
                          style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 15, color: p.textPrimary),
                        ),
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
                        if (visitor.isNewCp)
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
                        if (visitor.isTest)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.redAccent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
                            ),
                            child: Text(
                              'TEST (EXCLUDED FROM EXPORT)',
                              style: GoogleFonts.inter(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.redAccent),
                            ),
                          ),
                        InkWell(
                          onTap: () async {
                            try {
                              await _visitorRepo.updateVisitor(visitor.id, {'isTest': !visitor.isTest});
                              if (!mounted) return;
                              _showToast(visitor.isTest ? 'Unmarked as test entry' : 'Marked as test entry (excluded from exports)');
                              await _refreshData(silent: true);
                            } catch (e) {
                              if (!mounted) return;
                              _showToast('Failed: $e', isError: true);
                            }
                          },
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: p.border),
                            ),
                            child: Text(
                              visitor.isTest ? 'Unmark Test' : 'Mark Test',
                              style: GoogleFonts.inter(fontSize: 9.5, fontWeight: FontWeight.w600, color: p.textMuted),
                            ),
                          ),
                        ),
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
                          ? 'Expected: ${DateFormat('dd MMM · $kVisitorStaffTimePattern').format((visitor.expectedAt ?? visitor.checkInTime).toLocal())}'
                          : 'Checked in: ${DateFormat('dd MMM · $kVisitorStaffTimePattern').format(visitor.checkInTime.toLocal())}',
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
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      visitor.isExpected ? Icons.schedule_rounded : Icons.check_circle_outline_rounded,
                      size: 13,
                      color: badgeColor,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      badgeLabel,
                      style: GoogleFonts.spaceMono(
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        color: badgeColor,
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
              if (visitor.isExpected && visitor.entryCode != null && visitor.entryCode!.isNotEmpty)
                Tooltip(
                  message: 'Copy entry code',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: visitor.entryCode!));
                      _showToast('Entry code ${visitor.entryCode} copied');
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: p.gold.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.gold.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            visitor.entryCode!,
                            style: GoogleFonts.spaceMono(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: p.gold,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.copy_rounded, size: 13, color: p.gold),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (visitor.comments.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: p.card.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final c in visitor.comments.take(3))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: RichText(
                        text: TextSpan(
                          style: GoogleFonts.inter(fontSize: 11.5, color: p.textPrimary),
                          children: [
                            TextSpan(
                              text: '${(c['by'] ?? 'User').toString().trim()}: ',
                              style: TextStyle(fontWeight: FontWeight.w700, color: p.gold),
                            ),
                            TextSpan(text: (c['text'] ?? '').toString()),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: () => _showAddVisitorCommentDialog(visitor),
                icon: const Icon(Icons.chat_bubble_outline_rounded, size: 14),
                label: Text(
                  visitor.comments.isEmpty ? 'Comment' : 'Comment (${visitor.comments.length})',
                  style: const TextStyle(fontSize: 11),
                ),
              ),
              if (visitor.isExpected && _canCheckIn)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: p.gold,
                    foregroundColor: p.onGold,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    minimumSize: const Size(0, 32),
                  ),
                  onPressed: () => _checkInExpectedVisitor(visitor),
                  icon: const Icon(Icons.check_circle_outline_rounded, size: 14),
                  label: const Text('Check In', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                ),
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
  Future<void> _showPreRegisterDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final companyCtrl = TextEditingController();
    final clientCtrl = TextEditingController();
    String visitorType = 'CLIENT';
    String purpose = 'BUSINESS_MEETING';
    EmployeeNameOption? host = _selectedHost;
    DateTime scheduledAt = DateTime.now().add(const Duration(hours: 1));
    bool submitting = false;
    String? dlgError;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlgState) {
            final p = _VmsPalette.of(ctx);
            final upperType = visitorType.toUpperCase();
            final needsCc = upperType == 'CHANNEL_PARTNER' ||
                upperType == 'DSA' ||
                upperType == 'VISITOR_CP' ||
                upperType == 'CP';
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
                      if (dlgError != null) ...[
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: p.red.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.red.withValues(alpha: 0.45)),
                          ),
                          child: Text(dlgError!, style: GoogleFonts.inter(color: p.red, fontSize: 12, fontWeight: FontWeight.w600)),
                        ),
                      ],
                      Text('VISITOR NAME *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                      const SizedBox(height: 6),
                      TextField(controller: nameCtrl, style: GoogleFonts.inter(color: p.textPrimary), decoration: _inputDecoration(p, hint: 'Full Name', prefixIcon: Icons.person_rounded)),
                      const SizedBox(height: 12),
                      Text('WHATSAPP MOBILE *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                      const SizedBox(height: 6),
                      TextField(
                        controller: phoneCtrl,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(10),
                        ],
                        style: GoogleFonts.inter(color: p.textPrimary),
                        decoration: _inputDecoration(p, hint: '10-digit mobile number', prefixIcon: Icons.phone_android_rounded),
                      ),
                      const SizedBox(height: 12),
                      Text('DATE & TIME (Asia/Kolkata) *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: p.gold)),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final today = DateUtils.dateOnly(DateTime.now());
                                final d = await showDatePicker(
                                  context: ctx,
                                  initialDate: scheduledAt.isBefore(today) ? today : scheduledAt,
                                  firstDate: today,
                                  lastDate: today.add(const Duration(days: 365)),
                                );
                                if (d == null) return;
                                setDlgState(() {
                                  dlgError = null;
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
                  onPressed: submitting ? null : () => Navigator.pop(ctx),
                  child: Text('Cancel', style: GoogleFonts.inter(color: p.textMuted)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: p.gold, foregroundColor: p.onGold),
                  onPressed: submitting
                      ? null
                      : () async {
                          final rawDigits = phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
                          final phoneDigits = rawDigits.length >= 10 ? rawDigits.substring(rawDigits.length - 10) : rawDigits;
                          if (nameCtrl.text.trim().isEmpty) {
                            setDlgState(() => dlgError = 'Visitor name is required.');
                            return;
                          }
                          if (phoneDigits.length != 10) {
                            setDlgState(() => dlgError = 'Enter a 10-digit mobile number.');
                            return;
                          }
                          if (!RegExp(r'^[6-9]\d{9}$').hasMatch(phoneDigits)) {
                            setDlgState(() => dlgError = 'Enter a valid 10-digit Indian mobile number (starting with 6–9).');
                            return;
                          }
                          if (host == null || host!.employeeId == null) {
                            setDlgState(() => dlgError = 'Please select who the visitor is meeting (To meet).');
                            return;
                          }
                          if (needsCc && (companyCtrl.text.trim().isEmpty || clientCtrl.text.trim().isEmpty)) {
                            setDlgState(() => dlgError = 'Company and Client name are required for CP / DSA.');
                            return;
                          }
                          if (scheduledAt.isBefore(DateTime.now().subtract(const Duration(minutes: 1)))) {
                            setDlgState(() => dlgError = 'Please choose a scheduled date and time in the future.');
                            return;
                          }
                          setDlgState(() {
                            submitting = true;
                            dlgError = null;
                          });
                          try {
                            final created = await _visitorRepo.preRegister({
                              'visitorName': nameCtrl.text.trim(),
                              'phoneNumber': phoneDigits,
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
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (!mounted) return;
                            final code = created.entryCode ?? '';
                            _showToast(
                              code.isNotEmpty
                                  ? 'Scheduled ${created.visitorName}. Code $code sent (or stubbed if WhatsApp not configured).'
                                  : 'Scheduled ${created.visitorName}.',
                            );
                            _refreshData(silent: true);
                          } catch (e) {
                            if (ctx.mounted) {
                              setDlgState(() {
                                submitting = false;
                                dlgError = e.toString().replaceFirst('Exception: ', '');
                              });
                            }
                          }
                        },
                  child: Text(submitting ? 'Scheduling…' : 'Schedule & Send Code', style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      nameCtrl.dispose();
      phoneCtrl.dispose();
      companyCtrl.dispose();
      clientCtrl.dispose();
    }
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
    final now = DateTime.now();
    DateTime scheduledAt = visitor.expectedAt?.toLocal() ?? now.add(const Duration(hours: 1));
    if (scheduledAt.isBefore(now)) {
      scheduledAt = now.add(const Duration(hours: 1));
    }
    final p = _VmsPalette.of(context);
    bool saving = false;
    String? dlgError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: p.card,
          title: Text('Reschedule ${visitor.visitorName}', style: GoogleFonts.inter(color: p.textPrimary)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dlgError != null) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.red.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.red.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    dlgError!,
                    style: GoogleFonts.inter(color: p.red, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                      ),
                      onPressed: saving
                          ? null
                          : () async {
                              final today = DateUtils.dateOnly(DateTime.now());
                              final d = await showDatePicker(
                                context: ctx,
                                initialDate: scheduledAt.isBefore(today) ? today : scheduledAt,
                                firstDate: today,
                                lastDate: today.add(const Duration(days: 365)),
                              );
                              if (d == null) return;
                              setDlg(() {
                                dlgError = null;
                                scheduledAt = DateTime(d.year, d.month, d.day, scheduledAt.hour, scheduledAt.minute);
                              });
                            },
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(DateFormat('dd MMM yyyy').format(scheduledAt)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                      ),
                      onPressed: saving
                          ? null
                          : () async {
                              final t = await showTimePicker(context: ctx, initialTime: TimeOfDay.fromDateTime(scheduledAt));
                              if (t == null) return;
                              setDlg(() {
                                dlgError = null;
                                scheduledAt = DateTime(scheduledAt.year, scheduledAt.month, scheduledAt.day, t.hour, t.minute);
                              });
                            },
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(DateFormat('hh:mm a').format(scheduledAt)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: p.gold, foregroundColor: p.onGold),
              onPressed: saving
                  ? null
                  : () async {
                      if (scheduledAt.isBefore(DateTime.now().subtract(const Duration(minutes: 1)))) {
                        setDlg(() => dlgError = 'Please choose a scheduled date and time in the future.');
                        return;
                      }
                      setDlg(() {
                        saving = true;
                        dlgError = null;
                      });
                      try {
                        final updated = await _visitorRepo.rescheduleVisitor(
                          visitor.id,
                          expectedAt: scheduledAt.toUtc().toIso8601String(),
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (!mounted) return;
                        final code = updated.entryCode ?? '';
                        _showToast(code.isNotEmpty
                            ? 'Rescheduled — new code $code'
                            : 'Rescheduled — new code sent');
                        _refreshData(silent: true);
                      } catch (e) {
                        if (ctx.mounted) {
                          setDlg(() {
                            saving = false;
                            dlgError = e.toString().replaceFirst('Exception: ', '');
                          });
                        }
                      }
                    },
              child: saving
                  ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: p.onGold))
                  : const Text('Reschedule'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddVisitorCommentDialog(VisitorLog visitor) async {
    final p = _VmsPalette.of(context);
    final ctrl = TextEditingController();
    bool saving = false;
    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (dlgCtx, setDlg) => AlertDialog(
          backgroundColor: p.surface,
          title: Text('Add Comment — ${visitor.visitorName}', style: TextStyle(color: p.textPrimary, fontSize: 16)),
          content: TextField(
            controller: ctrl,
            maxLines: 3,
            enabled: !saving,
            style: TextStyle(color: p.textPrimary, fontSize: 13),
            decoration: _inputDecoration(p, hint: 'Write a comment...', prefixIcon: Icons.chat_bubble_outline_rounded),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dlgCtx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: p.gold, foregroundColor: p.onGold),
              onPressed: saving
                  ? null
                  : () async {
                      final text = ctrl.text.trim();
                      if (text.isEmpty) return;
                      setDlg(() => saving = true);
                      try {
                        await _visitorRepo.addVisitorComment(visitor.id, text);
                        if (!dlgCtx.mounted) return;
                        Navigator.pop(dlgCtx);
                        await _refreshData();
                      } catch (e) {
                        setDlg(() => saving = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(e.toString())),
                          );
                        }
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Post Comment'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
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
    bool saving = false;
    String? dlgError;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlgState) {
            final upperType = visitorType.toUpperCase();
            final needsCc = upperType == 'CHANNEL_PARTNER' ||
                upperType == 'DSA' ||
                upperType == 'VISITOR_CP' ||
                upperType == 'CP';
            return AlertDialog(
              backgroundColor: p.card,
              title: Text('Edit visitor', style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: p.textPrimary)),
              content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (dlgError != null) ...[
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: p.red.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.red.withValues(alpha: 0.45)),
                          ),
                          child: Text(dlgError!, style: GoogleFonts.inter(color: p.red, fontSize: 12, fontWeight: FontWeight.w600)),
                        ),
                      ],
                      TextField(controller: nameCtrl, decoration: _inputDecoration(p, hint: 'Name *', prefixIcon: Icons.person_rounded)),
                      const SizedBox(height: 10),
                      TextField(
                        controller: phoneCtrl,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(10),
                        ],
                        decoration: _inputDecoration(p, hint: 'Mobile *', prefixIcon: Icons.phone_android_rounded),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: companyCtrl,
                        decoration: _inputDecoration(p, hint: needsCc ? 'Company *' : 'Company', prefixIcon: Icons.business_rounded),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: clientCtrl,
                        decoration: _inputDecoration(p, hint: needsCc ? 'Client name *' : 'Client name', prefixIcon: Icons.handshake_outlined),
                      ),
                      const SizedBox(height: 10),
                      TextField(controller: purposeCtrl, decoration: _inputDecoration(p, hint: 'Purpose *', prefixIcon: Icons.assignment_outlined)),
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
                        onChanged: (v) => setDlgState(() => visitorType = v),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(onPressed: saving ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: p.gold, foregroundColor: p.onGold),
                  onPressed: saving
                      ? null
                      : () async {
                          final rawDigits = phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
                          final phoneDigits = rawDigits.length >= 10 ? rawDigits.substring(rawDigits.length - 10) : rawDigits;
                          if (nameCtrl.text.trim().isEmpty) {
                            setDlgState(() => dlgError = 'Visitor name is required.');
                            return;
                          }
                          if (phoneDigits.length != 10) {
                            setDlgState(() => dlgError = 'Enter a 10-digit mobile number.');
                            return;
                          }
                          if (!RegExp(r'^[6-9]\d{9}$').hasMatch(phoneDigits)) {
                            setDlgState(() => dlgError = 'Enter a valid 10-digit Indian mobile number (starting with 6–9).');
                            return;
                          }
                          if (purposeCtrl.text.trim().isEmpty) {
                            setDlgState(() => dlgError = 'Purpose is required.');
                            return;
                          }
                          if (needsCc && (companyCtrl.text.trim().isEmpty || clientCtrl.text.trim().isEmpty)) {
                            setDlgState(() => dlgError = 'Company and Client name are required for CP / DSA.');
                            return;
                          }
                          setDlgState(() {
                            saving = true;
                            dlgError = null;
                          });
                          try {
                            await _visitorRepo.updateVisitor(visitor.id, {
                              'visitorName': nameCtrl.text.trim(),
                              'phoneNumber': phoneDigits,
                              'companyName': companyCtrl.text.trim().isEmpty ? null : companyCtrl.text.trim(),
                              'clientName': clientCtrl.text.trim().isEmpty ? null : clientCtrl.text.trim(),
                              'purpose': purposeCtrl.text.trim(),
                              'remarks': remarksCtrl.text.trim().isEmpty ? null : remarksCtrl.text.trim(),
                              'visitorType': visitorType,
                            });
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) {
                              _showToast('Visitor updated');
                              _refreshData(silent: true);
                            }
                          } catch (e) {
                            if (ctx.mounted) {
                              setDlgState(() {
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
    } finally {
      nameCtrl.dispose();
      phoneCtrl.dispose();
      companyCtrl.dispose();
      clientCtrl.dispose();
      purposeCtrl.dispose();
      remarksCtrl.dispose();
    }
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
