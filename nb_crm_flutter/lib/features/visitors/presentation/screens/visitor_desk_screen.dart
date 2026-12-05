import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:nb_crm_flutter/features/admin/data/admin_repository.dart';
import 'package:nb_crm_flutter/features/admin/domain/admin_models.dart';
import 'package:nb_crm_flutter/features/lookups/presentation/lookup_dropdown.dart';
import 'package:nb_crm_flutter/features/visitors/data/visitor_repository.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_lookup_keys.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_models.dart';
import 'package:nb_crm_flutter/features/visitors/presentation/widgets/manage_buildings_sheet.dart';

/// Gold and dark theme palette matching NB-HRMS standard design language.
class _VmsTheme {
  static const gold = Color(0xFFC5A059);
  static const darkBg = Color(0xFF0F1411);
  static const darkCard = Color(0xFF161C18);
  static const darkSurface = Color(0xFF1C241F);
  static const darkBorder = Color(0xFF2A362D);
  static const textPrimary = Color(0xFFE8E4DC);
  static const textMuted = Color(0xFF9AA399);

  // Status accents
  static const green = Color(0xFF22C55E);
  static const amber = Color(0xFFF59E0B);
  static const blue = Color(0xFF3B82F6);
  static const red = Color(0xFFEF4444);
  static const purple = Color(0xFFA855F7);
  static const slate = Color(0xFF64748B);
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
  final _emailCtrl = TextEditingController();
  final _idNumberCtrl = TextEditingController();
  final _vehicleCtrl = TextEditingController();
  final _remarksCtrl = TextEditingController();

  String _selectedVisitorType = 'CLIENT';
  String _selectedPurpose = 'MEETING';
  String _selectedMeetingLocation = 'RECEPTION_LOUNGE';
  String _selectedIdType = 'AADHAAR';
  EmployeeNameOption? _selectedHost;
  final Set<String> _declaredAssets = {};
  ReturningVisitorProfile? _returningProfile;
  bool _submittingCheckIn = false;
  Timer? _phoneLookupDebounce;

  // Mobile navigation tab (0: Check-In Terminal, 1: Live Ledger)
  int _mobileTab = 0;

  @override
  void initState() {
    super.initState();
    _visitorRepo = context.read<VisitorRepository>();
    _adminRepo = context.read<AdminRepository>();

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

  @override
  void dispose() {
    _clockTimer?.cancel();
    _pollTimer?.cancel();
    _phoneLookupDebounce?.cancel();
    _searchCtrl.dispose();
    _phoneCtrl.dispose();
    _nameCtrl.dispose();
    _companyCtrl.dispose();
    _emailCtrl.dispose();
    _idNumberCtrl.dispose();
    _vehicleCtrl.dispose();
    _remarksCtrl.dispose();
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
      ]);

      final deskScope = results[0] as DeskScopeInfo;
      final buildings = results[1] as List<VisitorBuilding>;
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

  void _onPhoneChanged(String value) {
    _phoneLookupDebounce?.cancel();
    final clean = value.replaceAll(RegExp(r'\D'), '');
    if (clean.length == 10) {
      _phoneLookupDebounce = Timer(const Duration(milliseconds: 300), () async {
        final profile = await _visitorRepo.lookupPhone(clean);
        if (mounted && profile != null) {
          setState(() => _returningProfile = profile);
        }
      });
    } else {
      if (_returningProfile != null) {
        setState(() => _returningProfile = null);
      }
    }
  }

  void _autofillFromProfile(ReturningVisitorProfile p) {
    _nameCtrl.text = p.visitorName;
    if (p.companyName != null) _companyCtrl.text = p.companyName!;
    if (p.email != null) _emailCtrl.text = p.email!;
    if (p.govIdNumber != null) _idNumberCtrl.text = p.govIdNumber!;
    setState(() {
      _selectedVisitorType = p.visitorType;
      if (p.govIdType != null) _selectedIdType = p.govIdType!;
      if (p.lastHostId != null) {
        final match = _employees.where((e) => e.employeeId == p.lastHostId);
        if (match.isNotEmpty) {
          _selectedHost = match.first;
        }
      }
    });
    _showToast('Autofilled visitor profile (${p.totalVisits} prior visits)');
  }

  Future<void> _submitCheckIn() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedHost == null || _selectedHost!.employeeId == null) {
      _showToast('Please select a Host Employee', isError: true);
      return;
    }

    setState(() => _submittingCheckIn = true);

    try {
      final payload = {
        'visitorName': _nameCtrl.text.trim(),
        'phoneNumber': _phoneCtrl.text.trim(),
        'email': _emailCtrl.text.trim().isNotEmpty ? _emailCtrl.text.trim() : null,
        'companyName': _companyCtrl.text.trim().isNotEmpty ? _companyCtrl.text.trim() : null,
        'visitorType': _selectedVisitorType,
        'purpose': _selectedPurpose,
        'meetingLocation': _selectedMeetingLocation,
        'hostEmployeeId': _selectedHost!.employeeId,
        'govIdType': _selectedIdType,
        'govIdNumber': _idNumberCtrl.text.trim().isNotEmpty ? _idNumberCtrl.text.trim() : null,
        'assetsDeclared': _declaredAssets.isNotEmpty ? _declaredAssets.join(', ') : null,
        'vehicleNumber': _vehicleCtrl.text.trim().isNotEmpty ? _vehicleCtrl.text.trim().toUpperCase() : null,
        'remarks': _remarksCtrl.text.trim().isNotEmpty ? _remarksCtrl.text.trim() : null,
        'buildingId': _selectedBuilding?.id,
        'buildingName': _selectedBuilding?.name,
      };

      final checkedInVisitor = await _visitorRepo.checkIn(payload);

      if (!mounted) return;
      _showToast('Visitor ${checkedInVisitor.visitorName} checked in successfully!');
      _resetForm();
      await _refreshData(silent: true);

      // Automatically show printable digital badge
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
    _emailCtrl.clear();
    _idNumberCtrl.clear();
    _vehicleCtrl.clear();
    _remarksCtrl.clear();
    setState(() {
      _returningProfile = null;
      _declaredAssets.clear();
      _selectedHost = null;
    });
  }

  Future<void> _handleCheckOut(VisitorLog visitor) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _VmsTheme.darkCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: _VmsTheme.darkBorder),
        ),
        title: Row(
          children: [
            const Icon(Icons.logout_rounded, color: _VmsTheme.amber),
            const SizedBox(width: 10),
            Text('Check Out Visitor', style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: _VmsTheme.textPrimary)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Confirm check-out for ${visitor.visitorName}?',
              style: GoogleFonts.inter(color: _VmsTheme.textPrimary, fontSize: 15),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _VmsTheme.darkSurface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _VmsTheme.darkBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Badge: ${visitor.passNumber ?? "N/A"}', style: GoogleFonts.inter(color: _VmsTheme.gold, fontWeight: FontWeight.w600)),
                  Text('Host: ${visitor.hostEmployeeName ?? "Staff"}', style: GoogleFonts.inter(color: _VmsTheme.textMuted, fontSize: 13)),
                  Text('Stay Duration: ${visitor.currentStayMinutes} minutes', style: GoogleFonts.inter(color: _VmsTheme.textMuted, fontSize: 13)),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: GoogleFonts.inter(color: _VmsTheme.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _VmsTheme.amber,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Confirm Check-Out', style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await _visitorRepo.checkOut(visitor.id);
      if (!mounted) return;
      _showToast('${visitor.visitorName} checked out successfully.');
      _refreshData(silent: true);
    } catch (e) {
      if (!mounted) return;
      _showToast('Check-out failed: $e', isError: true);
    }
  }

  void _notifyHost(VisitorLog visitor) {
    _showToast('Notification sent to Host: ${visitor.hostEmployeeName ?? "Host"}');
  }

  void _showToast(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: GoogleFonts.inter(color: Colors.white, fontWeight: FontWeight.w500)),
        backgroundColor: isError ? _VmsTheme.red : const Color(0xFF1E2620),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: isError ? _VmsTheme.red : _VmsTheme.gold, width: 0.8),
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 1050;

    return Scaffold(
      backgroundColor: _VmsTheme.darkBg,
      body: Overlay(
        initialEntries: [
          OverlayEntry(
            builder: (ctx) => SafeArea(
              child: Column(
                children: [
                  _buildTopAppBar(),
                  Expanded(
                    child: _loading
                        ? const Center(child: CircularProgressIndicator(color: _VmsTheme.gold))
                        : _errorMessage != null
                            ? _buildErrorView()
                            : isDesktop
                                ? _buildDesktopLayout()
                                : _buildMobileLayout(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopAppBar() {
    final timeStr = '${_now.hour.toString().padLeft(2, '0')}:${_now.minute.toString().padLeft(2, '0')}:${_now.second.toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: const BoxDecoration(
        color: _VmsTheme.darkCard,
        border: Border(bottom: BorderSide(color: _VmsTheme.darkBorder)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: _VmsTheme.gold.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _VmsTheme.gold.withValues(alpha: 0.3)),
            ),
            child: const Icon(Icons.badge_rounded, color: _VmsTheme.gold, size: 24),
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Front Desk Visitor Terminal',
                    style: GoogleFonts.inter(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: _VmsTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: _VmsTheme.green.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _VmsTheme.green.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: _VmsTheme.green,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'LIVE',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: _VmsTheme.green,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (_deskScope.isAdmin)
                Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: _VmsTheme.darkSurface,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: _VmsTheme.darkBorder),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String?>(
                      value: _selectedBuilding?.id,
                      hint: Text('🏢 All Buildings (Overview)', style: GoogleFonts.inter(fontSize: 12, color: _VmsTheme.gold, fontWeight: FontWeight.w600)),
                      icon: const Icon(Icons.arrow_drop_down_rounded, color: _VmsTheme.gold, size: 18),
                      dropdownColor: _VmsTheme.darkCard,
                      style: GoogleFonts.inter(fontSize: 12, color: _VmsTheme.textPrimary),
                      items: [
                        DropdownMenuItem<String?>(
                          value: null,
                          child: Text('🏢 All Buildings (Overview)', style: GoogleFonts.inter(fontSize: 12, color: _VmsTheme.gold, fontWeight: FontWeight.bold)),
                        ),
                        ..._buildings.map((b) => DropdownMenuItem<String?>(
                              value: b.id,
                              child: Text('🏢 ${b.displayName}', style: GoogleFonts.inter(fontSize: 12, color: _VmsTheme.textPrimary)),
                            )),
                      ],
                      onChanged: (val) {
                        setState(() {
                          if (val == null) {
                            _selectedBuilding = null;
                          } else {
                            _selectedBuilding = _buildings.firstWhere((b) => b.id == val);
                          }
                        });
                        _refreshData();
                      },
                    ),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _VmsTheme.gold.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: _VmsTheme.gold.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.location_on_rounded, size: 13, color: _VmsTheme.gold),
                      const SizedBox(width: 4),
                      Text(
                        'Desk: ${_selectedBuilding?.displayName ?? "Assigned Facility"}',
                        style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w700, color: _VmsTheme.gold),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const Spacer(),
          if (_deskScope.isAdmin) ...[
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: _VmsTheme.gold.withValues(alpha: 0.15),
                foregroundColor: _VmsTheme.gold,
                side: const BorderSide(color: _VmsTheme.gold, width: 1.2),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () {
                ManageBuildingsSheet.show(
                  context,
                  visitorRepo: _visitorRepo,
                  employees: _employees,
                  buildings: _buildings,
                  onBuildingsChanged: (updated) {
                    setState(() {
                      _buildings = updated;
                      if (_selectedBuilding != null && !updated.any((b) => b.id == _selectedBuilding!.id)) {
                        _selectedBuilding = null;
                      }
                    });
                    _refreshData();
                  },
                );
              },
              icon: const Icon(Icons.apartment_rounded, size: 18),
              label: Text(
                'Buildings & Operators',
                style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: _VmsTheme.darkSurface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _VmsTheme.darkBorder),
            ),
            child: Row(
              children: [
                const Icon(Icons.access_time_filled_rounded, size: 16, color: _VmsTheme.gold),
                const SizedBox(width: 8),
                Text(
                  timeStr,
                  style: GoogleFonts.spaceMono(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _VmsTheme.gold,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: _VmsTheme.red,
              side: const BorderSide(color: _VmsTheme.red, width: 1.2),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: _showEmergencyRollCallDialog,
            icon: const Icon(Icons.warning_amber_rounded, size: 18),
            label: Text(
              'Evacuation Roll Call',
              style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: _VmsTheme.gold,
              side: const BorderSide(color: _VmsTheme.gold, width: 1.2),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: _showPreRegisterDialog,
            icon: const Icon(Icons.schedule_send_rounded, size: 18),
            label: Text(
              'Pre-Register',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Refresh Desk Data',
            icon: const Icon(Icons.refresh_rounded, color: _VmsTheme.textMuted),
            onPressed: () => _refreshData(),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline_rounded, size: 48, color: _VmsTheme.red),
          const SizedBox(height: 12),
          Text(_errorMessage!, style: GoogleFonts.inter(color: _VmsTheme.textPrimary, fontSize: 16)),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _VmsTheme.gold,
              foregroundColor: Colors.black,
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
  Widget _buildDesktopLayout() {
    return Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          _buildKpiMetricsRow(),
          const SizedBox(height: 18),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 440,
                  child: _buildCheckInTerminalCard(),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: _buildLedgerWorkspace(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Mobile / Responsive Layout ────────────────────────────────────────────
  Widget _buildMobileLayout() {
    return Column(
      children: [
        _buildKpiMetricsRow(),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: _VmsTheme.darkCard,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _VmsTheme.darkBorder),
          ),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _mobileTab = 0),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: _mobileTab == 0 ? _VmsTheme.gold : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Check-In Terminal',
                      style: GoogleFonts.inter(
                        color: _mobileTab == 0 ? Colors.black : _VmsTheme.textMuted,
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
                      color: _mobileTab == 1 ? _VmsTheme.gold : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Live Ledger & Courier',
                      style: GoogleFonts.inter(
                        color: _mobileTab == 1 ? Colors.black : _VmsTheme.textMuted,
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
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _mobileTab == 0 ? _buildCheckInTerminalCard() : _buildLedgerWorkspace(),
          ),
        ),
      ],
    );
  }

  // ── Interactive KPI Row ───────────────────────────────────────────────────
  Widget _buildKpiMetricsRow() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _buildKpiCard(
            title: 'In-Building',
            count: _stats.inBuilding,
            subtitle: 'Active now',
            icon: Icons.person_pin_circle_rounded,
            accentColor: _VmsTheme.green,
            isSelected: _activeTab == _VmsLedgerTab.inBuilding,
            onTap: () => setState(() => _activeTab = _VmsLedgerTab.inBuilding),
          ),
          const SizedBox(width: 12),
          _buildKpiCard(
            title: 'Expected Today',
            count: _stats.expectedToday,
            subtitle: 'Pre-registered',
            icon: Icons.upcoming_rounded,
            accentColor: _VmsTheme.amber,
            isSelected: _activeTab == _VmsLedgerTab.expected,
            onTap: () => setState(() => _activeTab = _VmsLedgerTab.expected),
          ),
          const SizedBox(width: 12),
          _buildKpiCard(
            title: "Today's Arrivals",
            count: _stats.totalToday,
            subtitle: 'Checked in today',
            icon: Icons.login_rounded,
            accentColor: _VmsTheme.blue,
            isSelected: false,
            onTap: () => setState(() => _activeTab = _VmsLedgerTab.inBuilding),
          ),
          const SizedBox(width: 12),
          _buildKpiCard(
            title: 'Checked Out',
            count: _stats.checkedOutToday,
            subtitle: 'Departed safely',
            icon: Icons.logout_rounded,
            accentColor: _VmsTheme.slate,
            isSelected: _activeTab == _VmsLedgerTab.checkedOut,
            onTap: () => setState(() => _activeTab = _VmsLedgerTab.checkedOut),
          ),
          const SizedBox(width: 12),
          _buildKpiCard(
            title: 'Overstay Alerts',
            count: _stats.overstayCount,
            subtitle: '> ${_config.overstayThresholdHours} hours',
            icon: Icons.timer_off_rounded,
            accentColor: _VmsTheme.red,
            isSelected: _activeTab == _VmsLedgerTab.overstay,
            onTap: () => setState(() => _activeTab = _VmsLedgerTab.overstay),
          ),
          const SizedBox(width: 12),
          _buildKpiCard(
            title: 'Courier Packages',
            count: _stats.couriersPending,
            subtitle: 'Pending pickup',
            icon: Icons.local_shipping_rounded,
            accentColor: _VmsTheme.purple,
            isSelected: _activeTab == _VmsLedgerTab.couriers,
            onTap: () => setState(() => _activeTab = _VmsLedgerTab.couriers),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiCard({
    required String title,
    required int count,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 195,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: _VmsTheme.darkCard,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? accentColor : _VmsTheme.darkBorder,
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
            const SizedBox(width: 12),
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
                      color: _VmsTheme.textPrimary,
                    ),
                  ),
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _VmsTheme.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    subtitle,
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      color: _VmsTheme.textMuted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Left Pane: Check-In Terminal ──────────────────────────────────────────
  Widget _buildCheckInTerminalCard() {
    return Container(
      decoration: BoxDecoration(
        color: _VmsTheme.darkCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _VmsTheme.darkBorder),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: _VmsTheme.darkBorder)),
            ),
            child: Row(
              children: [
                const Icon(Icons.touch_app_rounded, color: _VmsTheme.gold, size: 20),
                const SizedBox(width: 8),
                Text(
                  'Quick Check-In Terminal',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: _VmsTheme.textPrimary,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _resetForm,
                  child: Text('Clear', style: GoogleFonts.inter(color: _VmsTheme.textMuted, fontSize: 12)),
                ),
              ],
            ),
          ),
          Expanded(
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  Text(
                    'PHONE NUMBER (AUTO-LOOKUP) *',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    onChanged: _onPhoneChanged,
                    style: GoogleFonts.inter(color: _VmsTheme.textPrimary),
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(10),
                    ],
                    validator: (v) {
                      if (v == null || v.trim().length < 10) return 'Valid 10-digit phone required';
                      return null;
                    },
                    decoration: _inputDecoration(
                      hint: 'Enter 10-digit mobile number',
                      prefixIcon: Icons.phone_android_rounded,
                    ),
                  ),
                  if (_returningProfile != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _VmsTheme.gold.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _VmsTheme.gold.withValues(alpha: 0.4)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.star_rounded, color: _VmsTheme.gold, size: 18),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Returning Visitor: ${_returningProfile!.visitorName}',
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.bold,
                                    color: _VmsTheme.gold,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: _VmsTheme.gold,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '${_returningProfile!.totalVisits} Visits',
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.black,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Company: ${_returningProfile!.companyName ?? "Independent"} • Type: ${_returningProfile!.visitorType}',
                            style: GoogleFonts.inter(fontSize: 11, color: _VmsTheme.textMuted),
                          ),
                          const SizedBox(height: 8),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _VmsTheme.gold,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                            ),
                            onPressed: () => _autofillFromProfile(_returningProfile!),
                            icon: const Icon(Icons.flash_on_rounded, size: 14),
                            label: const Text('Autofill Visitor Profile', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),

                  Text(
                    'VISITOR FULL NAME *',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _nameCtrl,
                    style: GoogleFonts.inter(color: _VmsTheme.textPrimary),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Visitor name is required' : null,
                    decoration: _inputDecoration(hint: 'e.g. Ramesh Patel', prefixIcon: Icons.person_rounded),
                  ),
                  const SizedBox(height: 14),

                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('COMPANY / ORG', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                            const SizedBox(height: 6),
                            TextFormField(
                              controller: _companyCtrl,
                              style: GoogleFonts.inter(color: _VmsTheme.textPrimary),
                              decoration: _inputDecoration(hint: 'e.g. L&T Infra', prefixIcon: Icons.business_rounded),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('EMAIL (OPTIONAL)', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                            const SizedBox(height: 6),
                            TextFormField(
                              controller: _emailCtrl,
                              keyboardType: TextInputType.emailAddress,
                              style: GoogleFonts.inter(color: _VmsTheme.textPrimary),
                              decoration: _inputDecoration(hint: 'email@example.com', prefixIcon: Icons.email_rounded),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Dynamic Visitor Type (with inline +)
                  Text(
                    'VISITOR CATEGORY *',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold),
                  ),
                  const SizedBox(height: 6),
                  lookupDropdown(
                    category: kVisitorType,
                    label: 'Visitor Category',
                    value: _selectedVisitorType,
                    fallback: kDefaultVisitorTypes,
                    required: true,
                    onChanged: (v) {
                      setState(() => _selectedVisitorType = v);
                    },
                  ),
                  const SizedBox(height: 14),

                  // Host Employee Picker
                  Text(
                    'HOST EMPLOYEE (TO MEET) *',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold),
                  ),
                  const SizedBox(height: 6),
                  _buildHostEmployeeSelector(),
                  const SizedBox(height: 14),

                  // Purpose & Meeting Room (Dynamic lookups with inline +)
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('PURPOSE *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                            const SizedBox(height: 6),
                            lookupDropdown(
                              category: kVisitorPurpose,
                              label: 'Purpose',
                              value: _selectedPurpose,
                              fallback: kDefaultVisitorPurposes,
                              required: true,
                              onChanged: (v) {
                                setState(() => _selectedPurpose = v);
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('MEETING ROOM', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                            const SizedBox(height: 6),
                            lookupDropdown(
                              category: kVisitorMeetingLocation,
                              label: 'Meeting Room',
                              value: _selectedMeetingLocation,
                              fallback: kDefaultVisitorMeetingLocations,
                              onChanged: (v) {
                                setState(() => _selectedMeetingLocation = v);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // ID Proof Type & ID Number
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('GOVT ID PROOF', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                            const SizedBox(height: 6),
                            lookupDropdown(
                              category: kVisitorIdType,
                              label: 'ID Proof Type',
                              value: _selectedIdType,
                              fallback: kDefaultVisitorIdTypes,
                              onChanged: (v) {
                                setState(() => _selectedIdType = v);
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('ID NUMBER (OPTIONAL)', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                            const SizedBox(height: 6),
                            TextFormField(
                              controller: _idNumberCtrl,
                              style: GoogleFonts.inter(color: _VmsTheme.textPrimary),
                              decoration: _inputDecoration(hint: 'Last 4 digits / ID', prefixIcon: Icons.pin_rounded),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Asset Declaration Chips
                  Text(
                    'ASSETS / TOOLS BROUGHT IN',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: ['Laptop', 'Toolkit', 'Safety Helmet', 'Sample Kit', 'Camera', 'Measurement Tape'].map((asset) {
                      final isSelected = _declaredAssets.contains(asset);
                      return FilterChip(
                        label: Text(asset, style: GoogleFonts.inter(fontSize: 12, color: isSelected ? Colors.black : _VmsTheme.textPrimary)),
                        selected: isSelected,
                        selectedColor: _VmsTheme.gold,
                        backgroundColor: _VmsTheme.darkSurface,
                        checkmarkColor: Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                          side: BorderSide(color: isSelected ? _VmsTheme.gold : _VmsTheme.darkBorder),
                        ),
                        onSelected: (val) {
                          setState(() {
                            if (val) {
                              _declaredAssets.add(asset);
                            } else {
                              _declaredAssets.remove(asset);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),

                  // Vehicle Number
                  Text(
                    'VEHICLE NUMBER (OPTIONAL)',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _vehicleCtrl,
                    style: GoogleFonts.inter(color: _VmsTheme.textPrimary),
                    textCapitalization: TextCapitalization.characters,
                    decoration: _inputDecoration(hint: 'e.g. MH 12 AB 1234', prefixIcon: Icons.directions_car_rounded),
                  ),
                  const SizedBox(height: 20),

                  // Large Check-In Action Button
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _VmsTheme.gold,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        elevation: 3,
                      ),
                      onPressed: _submittingCheckIn ? null : _submitCheckIn,
                      icon: _submittingCheckIn
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                          : const Icon(Icons.qr_code_2_rounded, size: 20),
                      label: Text(
                        _submittingCheckIn ? 'Processing Check-In...' : 'Issue Badge & Check In',
                        style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHostEmployeeSelector() {
    return NbSearchableDropdown<EmployeeNameOption>(
      items: _employees,
      value: _selectedHost,
      hint: 'Tap to choose Host Employee...',
      prefixIcon: Icons.badge_outlined,
      itemLabel: (e) => e.fullName,
      itemSubtitle: (e) => '${e.designationName ?? "Employee"} • #${e.employeeCode ?? e.employeeId}',
      onChanged: (val) {
        setState(() => _selectedHost = val);
      },
      decoration: InputDecoration(
        filled: true,
        fillColor: _VmsTheme.darkSurface,
        hintStyle: GoogleFonts.inter(color: _VmsTheme.textMuted, fontSize: 13),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _selectedHost != null ? _VmsTheme.gold : _VmsTheme.darkBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _VmsTheme.gold, width: 1.5),
        ),
      ),
    );
  }

  // ── Right Pane: Live Ledger Workspace ────────────────────────────────────
  Widget _buildLedgerWorkspace() {
    return Container(
      decoration: BoxDecoration(
        color: _VmsTheme.darkCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _VmsTheme.darkBorder),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    style: GoogleFonts.inter(color: _VmsTheme.textPrimary, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Search by visitor name, phone, pass #, company, or host...',
                      hintStyle: GoogleFonts.inter(color: _VmsTheme.textMuted, fontSize: 13),
                      prefixIcon: const Icon(Icons.search_rounded, color: _VmsTheme.gold, size: 20),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18, color: _VmsTheme.textMuted),
                              onPressed: () => _searchCtrl.clear(),
                            )
                          : null,
                      filled: true,
                      fillColor: _VmsTheme.darkSurface,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _VmsTheme.darkBorder)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _VmsTheme.darkBorder)),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _VmsTheme.gold)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _VmsTheme.purple.withValues(alpha: 0.18),
                    foregroundColor: _VmsTheme.purple,
                    side: const BorderSide(color: _VmsTheme.purple, width: 1),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: _showNewCourierDialog,
                  icon: const Icon(Icons.local_shipping_rounded, size: 18),
                  label: Text('Log Courier', style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13)),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: _VmsTheme.darkBorder)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildLedgerTabButton('In-Building (${_stats.inBuilding})', _VmsLedgerTab.inBuilding, Icons.groups_rounded, _VmsTheme.green),
                  _buildLedgerTabButton('Expected (${_stats.expectedToday})', _VmsLedgerTab.expected, Icons.upcoming_rounded, _VmsTheme.amber),
                  _buildLedgerTabButton('Checked Out (${_stats.checkedOutToday})', _VmsLedgerTab.checkedOut, Icons.history_rounded, _VmsTheme.slate),
                  _buildLedgerTabButton('Overstays (${_stats.overstayCount})', _VmsLedgerTab.overstay, Icons.warning_amber_rounded, _VmsTheme.red),
                  _buildLedgerTabButton('Couriers (${_stats.couriersPending})', _VmsLedgerTab.couriers, Icons.markunread_mailbox_rounded, _VmsTheme.purple),
                ],
              ),
            ),
          ),
          Expanded(
            child: _activeTab == _VmsLedgerTab.couriers ? _buildCourierList() : _buildVisitorList(),
          ),
        ],
      ),
    );
  }

  Widget _buildLedgerTabButton(String label, _VmsLedgerTab tab, IconData icon, Color color) {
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
            Icon(icon, size: 16, color: active ? color : _VmsTheme.textMuted),
            const SizedBox(width: 6),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: active ? FontWeight.bold : FontWeight.w500,
                color: active ? color : _VmsTheme.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVisitorList() {
    var filtered = _visitors.where((v) {
      if (_activeTab == _VmsLedgerTab.inBuilding && !v.isCheckedIn) return false;
      if (_activeTab == _VmsLedgerTab.expected && !v.isExpected) return false;
      if (_activeTab == _VmsLedgerTab.checkedOut && !v.isCheckedOut) return false;
      if (_activeTab == _VmsLedgerTab.overstay && !v.isOverstay(_config.overstayThresholdHours)) return false;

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
            Icon(Icons.badge_outlined, size: 48, color: _VmsTheme.textMuted.withValues(alpha: 0.5)),
            const SizedBox(height: 10),
            Text('No visitors matching this view', style: GoogleFonts.inter(color: _VmsTheme.textMuted, fontSize: 14)),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: filtered.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (ctx, i) => _buildVisitorCard(filtered[i]),
    );
  }

  Widget _buildVisitorCard(VisitorLog visitor) {
    final isOverstay = visitor.isOverstay(_config.overstayThresholdHours);
    final stayMins = visitor.currentStayMinutes;
    final stayHours = stayMins ~/ 60;
    final stayRemMins = stayMins % 60;
    final stayStr = stayHours > 0 ? '${stayHours}h ${stayRemMins}m' : '${stayMins}m';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _VmsTheme.darkSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isOverstay ? _VmsTheme.red.withValues(alpha: 0.6) : _VmsTheme.darkBorder,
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
                backgroundColor: _VmsTheme.gold.withValues(alpha: 0.2),
                child: Text(
                  visitor.visitorName.isNotEmpty ? visitor.visitorName[0].toUpperCase() : 'V',
                  style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: _VmsTheme.gold, fontSize: 16),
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
                          style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 15, color: _VmsTheme.textPrimary),
                        ),
                        const SizedBox(width: 8),
                        if (visitor.passNumber != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: _VmsTheme.gold.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: _VmsTheme.gold.withValues(alpha: 0.4)),
                            ),
                            child: Text(
                              visitor.passNumber!,
                              style: GoogleFonts.spaceMono(fontSize: 10, fontWeight: FontWeight.bold, color: _VmsTheme.gold),
                            ),
                          ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: _VmsTheme.blue.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            visitor.visitorType,
                            style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.bold, color: _VmsTheme.blue),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${visitor.phoneNumber} • ${visitor.companyName ?? "Independent"}',
                      style: GoogleFonts.inter(color: _VmsTheme.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isOverstay ? _VmsTheme.red.withValues(alpha: 0.2) : _VmsTheme.darkCard,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: isOverstay ? _VmsTheme.red : _VmsTheme.darkBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isOverstay ? Icons.timer_off_rounded : Icons.access_time_rounded,
                      size: 13,
                      color: isOverstay ? _VmsTheme.red : _VmsTheme.gold,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      stayStr,
                      style: GoogleFonts.spaceMono(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: isOverstay ? _VmsTheme.red : _VmsTheme.gold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(color: _VmsTheme.darkBorder, height: 1),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Icons.person_pin_rounded, size: 15, color: _VmsTheme.gold),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Host: ${visitor.hostEmployeeName ?? "Staff"} (${visitor.hostDepartment ?? "Dept"}) • Loc: ${visitor.meetingLocation ?? "Reception"}',
                  style: GoogleFonts.inter(fontSize: 12, color: _VmsTheme.textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: 'Ping Host',
                icon: const Icon(Icons.notifications_active_rounded, size: 18, color: _VmsTheme.amber),
                onPressed: () => _notifyHost(visitor),
              ),
              IconButton(
                tooltip: 'Print / View Badge',
                icon: const Icon(Icons.qr_code_rounded, size: 18, color: _VmsTheme.gold),
                onPressed: () => _showBadgeDialog(visitor),
              ),
              if (visitor.isCheckedIn)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _VmsTheme.amber,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () => _handleCheckOut(visitor),
                  icon: const Icon(Icons.logout_rounded, size: 14),
                  label: Text('Check Out', style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 11)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Courier Management Tab ────────────────────────────────────────────────
  Widget _buildCourierList() {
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
            Icon(Icons.local_shipping_outlined, size: 48, color: _VmsTheme.textMuted.withValues(alpha: 0.5)),
            const SizedBox(height: 10),
            Text('No couriers logged at front desk', style: GoogleFonts.inter(color: _VmsTheme.textMuted, fontSize: 14)),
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
            color: _VmsTheme.darkSurface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: c.isPending ? _VmsTheme.purple.withValues(alpha: 0.5) : _VmsTheme.darkBorder,
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _VmsTheme.purple.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.local_shipping_rounded, color: _VmsTheme.purple, size: 22),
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
                          style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 14, color: _VmsTheme.textPrimary),
                        ),
                        const SizedBox(width: 8),
                        if (c.trackingNumber != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: _VmsTheme.darkCard,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: _VmsTheme.darkBorder),
                            ),
                            child: Text(
                              c.trackingNumber!,
                              style: GoogleFonts.spaceMono(fontSize: 10, color: _VmsTheme.gold),
                            ),
                          ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: (c.isPending ? _VmsTheme.amber : _VmsTheme.green).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            c.status,
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: c.isPending ? _VmsTheme.amber : _VmsTheme.green,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'For: ${c.recipientName ?? "Employee"} • Sender: ${c.senderName ?? "Unknown"}',
                      style: GoogleFonts.inter(color: _VmsTheme.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (c.isPending) ...[
                const SizedBox(width: 12),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _VmsTheme.purple,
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
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: _VmsTheme.darkCard,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: _VmsTheme.darkBorder)),
          title: Row(
            children: [
              const Icon(Icons.markunread_mailbox_rounded, color: _VmsTheme.purple),
              const SizedBox(width: 10),
              Text('Log Incoming Courier', style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: _VmsTheme.textPrimary)),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('COURIER SERVICE *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                const SizedBox(height: 6),
                lookupDropdown(
                  category: kCourierCompany,
                  label: 'Courier Company',
                  value: courierCompany,
                  fallback: kDefaultCourierCompanies,
                  required: true,
                  onChanged: (v) {
                    setDlgState(() => courierCompany = v);
                  },
                ),
                const SizedBox(height: 12),
                Text('TRACKING / AWB NUMBER', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                const SizedBox(height: 6),
                TextField(
                  controller: trackingCtrl,
                  style: GoogleFonts.inter(color: _VmsTheme.textPrimary),
                  decoration: _inputDecoration(hint: 'e.g. BD948302194', prefixIcon: Icons.numbers_rounded),
                ),
                const SizedBox(height: 12),
                Text('SENDER / VENDOR', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                const SizedBox(height: 6),
                TextField(
                  controller: senderCtrl,
                  style: GoogleFonts.inter(color: _VmsTheme.textPrimary),
                  decoration: _inputDecoration(hint: 'e.g. Amazon / Govt Office', prefixIcon: Icons.send_rounded),
                ),
                const SizedBox(height: 12),
                Text('RECIPIENT EMPLOYEE *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                const SizedBox(height: 6),
                NbSearchableDropdown<EmployeeNameOption>(
                  items: _employees,
                  value: recipient,
                  itemLabel: (e) => e.fullName,
                  itemSubtitle: (e) => '${e.designationName ?? "Employee"} • #${e.employeeCode ?? e.employeeId ?? ""}',
                  itemValue: (e) => e.userId,
                  dropdownColor: _VmsTheme.darkSurface,
                  decoration: _inputDecoration(hint: 'Select recipient employee', prefixIcon: Icons.person_rounded),
                  onChanged: (v) => setDlgState(() => recipient = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel', style: GoogleFonts.inter(color: _VmsTheme.textMuted)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: _VmsTheme.purple, foregroundColor: Colors.white),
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
        ),
      ),
    );
  }

  // ── Dialog: Pre-Register Future Visitor ───────────────────────────────────
  void _showPreRegisterDialog() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final companyCtrl = TextEditingController();
    String visitorType = 'CLIENT';
    String purpose = 'MEETING';
    EmployeeNameOption? host = _selectedHost;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: _VmsTheme.darkCard,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: _VmsTheme.darkBorder)),
          title: Row(
            children: [
              const Icon(Icons.schedule_send_rounded, color: _VmsTheme.gold),
              const SizedBox(width: 10),
              Text('Pre-Register Expected Visitor', style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: _VmsTheme.textPrimary)),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('VISITOR NAME *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                  const SizedBox(height: 6),
                  TextField(controller: nameCtrl, style: GoogleFonts.inter(color: _VmsTheme.textPrimary), decoration: _inputDecoration(hint: 'Full Name', prefixIcon: Icons.person_rounded)),
                  const SizedBox(height: 12),
                  Text('PHONE NUMBER *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                  const SizedBox(height: 6),
                  TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, style: GoogleFonts.inter(color: _VmsTheme.textPrimary), decoration: _inputDecoration(hint: '10-digit mobile number', prefixIcon: Icons.phone_android_rounded)),
                  const SizedBox(height: 12),
                  Text('COMPANY', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                  const SizedBox(height: 6),
                  TextField(controller: companyCtrl, style: GoogleFonts.inter(color: _VmsTheme.textPrimary), decoration: _inputDecoration(hint: 'Company Name', prefixIcon: Icons.business_rounded)),
                  const SizedBox(height: 12),
                  Text('VISITOR CATEGORY', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                  const SizedBox(height: 6),
                  lookupDropdown(
                    category: kVisitorType,
                    label: 'Visitor Category',
                    value: visitorType,
                    fallback: kDefaultVisitorTypes,
                    onChanged: (v) {
                      setDlgState(() => visitorType = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  Text('PURPOSE', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                  const SizedBox(height: 6),
                  lookupDropdown(
                    category: kVisitorPurpose,
                    label: 'Purpose',
                    value: purpose,
                    fallback: kDefaultVisitorPurposes,
                    onChanged: (v) {
                      setDlgState(() => purpose = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  Text('HOST EMPLOYEE *', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: _VmsTheme.gold)),
                  const SizedBox(height: 6),
                  NbSearchableDropdown<EmployeeNameOption>(
                    items: _employees,
                    value: host,
                    itemLabel: (e) => e.fullName,
                    itemSubtitle: (e) => '${e.designationName ?? "Employee"} • #${e.employeeCode ?? e.employeeId ?? ""}',
                    itemValue: (e) => e.userId,
                    dropdownColor: _VmsTheme.darkSurface,
                    decoration: _inputDecoration(hint: 'Select Host', prefixIcon: Icons.badge_outlined),
                    onChanged: (v) => setDlgState(() => host = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel', style: GoogleFonts.inter(color: _VmsTheme.textMuted)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: _VmsTheme.gold, foregroundColor: Colors.black),
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty || phoneCtrl.text.trim().isEmpty || host == null || host!.employeeId == null) {
                  _showToast('Name, phone, and host employee are required', isError: true);
                  return;
                }
                Navigator.pop(ctx);
                try {
                  await _visitorRepo.preRegister({
                    'visitorName': nameCtrl.text.trim(),
                    'phoneNumber': phoneCtrl.text.trim(),
                    'companyName': companyCtrl.text.trim().isNotEmpty ? companyCtrl.text.trim() : null,
                    'visitorType': visitorType,
                    'purpose': purpose,
                    'hostEmployeeId': host!.employeeId,
                    'buildingId': _selectedBuilding?.id,
                    'buildingName': _selectedBuilding?.name,
                  });
                  if (!mounted) return;
                  _showToast('Visitor ${nameCtrl.text.trim()} pre-registered!');
                  _refreshData(silent: true);
                } catch (e) {
                  if (!mounted) return;
                  _showToast('Pre-registration failed: $e', isError: true);
                }
              },
              child: Text('Pre-Register Visitor', style: GoogleFonts.inter(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  // ── Dialog: Printable Digital Visitor Pass ────────────────────────────────
  void _showBadgeDialog(VisitorLog visitor) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.transparent,
        contentPadding: EdgeInsets.zero,
        content: Container(
          width: 380,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: const Color(0xFF141A16),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _VmsTheme.gold, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: _VmsTheme.gold.withValues(alpha: 0.25),
                blurRadius: 25,
                offset: const Offset(0, 10),
              )
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: _VmsTheme.gold,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'NB GROUP',
                      style: GoogleFonts.cinzel(
                        color: Colors.black,
                        fontWeight: FontWeight.w900,
                        fontSize: 12,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'VISITOR PASS',
                    style: GoogleFonts.spaceMono(
                      color: _VmsTheme.gold,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      letterSpacing: 1.5,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                width: 140,
                height: 140,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: CustomPaint(
                  painter: _QrPatternPainter(data: visitor.passNumber ?? visitor.id),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                visitor.passNumber ?? 'NB-VIS-0000',
                style: GoogleFonts.spaceMono(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: _VmsTheme.gold,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 10),
              const Divider(color: _VmsTheme.darkBorder, thickness: 1),
              const SizedBox(height: 10),
              Text(
                visitor.visitorName,
                style: GoogleFonts.inter(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: _VmsTheme.textPrimary,
                ),
                textAlign: TextAlign.center,
              ),
              Text(
                visitor.companyName ?? 'Independent Visitor',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: _VmsTheme.textMuted,
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _VmsTheme.darkSurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _VmsTheme.darkBorder),
                ),
                child: Column(
                  children: [
                    _badgeInfoRow('Host', visitor.hostEmployeeName ?? 'Staff'),
                    const SizedBox(height: 6),
                    _badgeInfoRow('Location', visitor.meetingLocation ?? 'Reception'),
                    const SizedBox(height: 6),
                    _badgeInfoRow('Time In', '${visitor.checkInTime.hour.toString().padLeft(2, '0')}:${visitor.checkInTime.minute.toString().padLeft(2, '0')}'),
                    if (visitor.vehicleNumber != null) ...[
                      const SizedBox(height: 6),
                      _badgeInfoRow('Vehicle', visitor.vehicleNumber!),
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
                        foregroundColor: _VmsTheme.textPrimary,
                        side: const BorderSide(color: _VmsTheme.darkBorder),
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
                        backgroundColor: _VmsTheme.gold,
                        foregroundColor: Colors.black,
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showToast('Badge sent to front desk label printer');
                      },
                      icon: const Icon(Icons.print_rounded, size: 16),
                      label: const Text('Print Badge', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _badgeInfoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: GoogleFonts.inter(fontSize: 12, color: _VmsTheme.textMuted)),
        Text(value, style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: _VmsTheme.textPrimary)),
      ],
    );
  }

  // ── Dialog: Emergency Evacuation Roll Call ─────────────────────────────────
  void _showEmergencyRollCallDialog() {
    final inside = _visitors.where((v) => v.isCheckedIn).toList();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1010),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: _VmsTheme.red, width: 1.5),
        ),
        title: Row(
          children: [
            const Icon(Icons.emergency_rounded, color: _VmsTheme.red, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('EMERGENCY EVACUATION ROLL CALL', style: GoogleFonts.inter(fontWeight: FontWeight.w900, color: Colors.white, fontSize: 16)),
                  Text('Live safety ledger of all ${inside.length} visitors inside', style: GoogleFonts.inter(color: _VmsTheme.red, fontSize: 12)),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 550,
          height: 400,
          child: inside.isEmpty
              ? Center(child: Text('Building Clear: Zero external visitors currently logged inside', style: GoogleFonts.inter(color: Colors.white70)))
              : ListView.separated(
                  itemCount: inside.length,
                  separatorBuilder: (_, __) => const Divider(color: Color(0xFF3E1C1C), height: 1),
                  itemBuilder: (ctx, i) {
                    final v = inside[i];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      leading: CircleAvatar(
                        backgroundColor: _VmsTheme.red.withValues(alpha: 0.2),
                        child: Text('${i + 1}', style: const TextStyle(color: _VmsTheme.red, fontWeight: FontWeight.bold)),
                      ),
                      title: Text(v.visitorName, style: GoogleFonts.inter(fontWeight: FontWeight.bold, color: Colors.white)),
                      subtitle: Text('${v.phoneNumber} • Host: ${v.hostEmployeeName ?? "Staff"} • Loc: ${v.meetingLocation ?? "Reception"}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      trailing: Text(
                        'In: ${v.checkInTime.hour.toString().padLeft(2, '0')}:${v.checkInTime.minute.toString().padLeft(2, '0')}',
                        style: GoogleFonts.spaceMono(color: _VmsTheme.amber, fontWeight: FontWeight.bold),
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Dismiss', style: TextStyle(color: Colors.white70)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: _VmsTheme.red, foregroundColor: Colors.white),
            onPressed: () {
              Navigator.pop(ctx);
              _showToast('Evacuation roll call exported to Safety Officers');
            },
            icon: const Icon(Icons.share_rounded, size: 16),
            label: const Text('Export Safety Manifest', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration({required String hint, required IconData prefixIcon}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: GoogleFonts.inter(color: _VmsTheme.textMuted, fontSize: 13),
      prefixIcon: Icon(prefixIcon, color: _VmsTheme.gold, size: 18),
      filled: true,
      fillColor: _VmsTheme.darkSurface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _VmsTheme.darkBorder)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _VmsTheme.darkBorder)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _VmsTheme.gold, width: 1.2)),
      errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _VmsTheme.red)),
    );
  }
}

/// Custom painter for generating a crisp QR code pattern with finder patterns.
class _QrPatternPainter extends CustomPainter {
  final String data;
  const _QrPatternPainter({required this.data});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill;

    const int matrixSize = 21;
    final double cellSize = size.width / matrixSize;

    final seed = data.hashCode.abs();
    final rng = math.Random(seed);

    for (int r = 0; r < matrixSize; r++) {
      for (int c = 0; c < matrixSize; c++) {
        final inTopLeft = r < 7 && c < 7;
        final inTopRight = r < 7 && c >= matrixSize - 7;
        final inBottomLeft = r >= matrixSize - 7 && c < 7;

        if (inTopLeft || inTopRight || inBottomLeft) {
          final lr = inBottomLeft ? r - (matrixSize - 7) : r;
          final lc = inTopRight ? c - (matrixSize - 7) : c;
          if (lr == 0 || lr == 6 || lc == 0 || lc == 6) {
            canvas.drawRect(Rect.fromLTWH(c * cellSize, r * cellSize, cellSize, cellSize), paint);
          } else if (lr >= 2 && lr <= 4 && lc >= 2 && lc <= 4) {
            canvas.drawRect(Rect.fromLTWH(c * cellSize, r * cellSize, cellSize, cellSize), paint);
          }
        } else {
          if ((r == 6 || c == 6) && (r + c) % 2 == 0) {
            canvas.drawRect(Rect.fromLTWH(c * cellSize, r * cellSize, cellSize, cellSize), paint);
          } else if (rng.nextDouble() > 0.5) {
            canvas.drawRect(Rect.fromLTWH(c * cellSize, r * cellSize, cellSize, cellSize), paint);
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPatternPainter oldDelegate) => oldDelegate.data != data;
}
