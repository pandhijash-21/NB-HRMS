import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../core/router/app_back_button.dart';
import '../../../../core/services/form_draft_service.dart';
import '../../../../core/widgets/form_draft_banner.dart';
import '../../../../core/widgets/mobile_input_formatter.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../data/crm_repository.dart';
import '../../domain/crm_models.dart';
import '../../domain/hub_partner_model.dart';
import '../bloc/crm_leads_bloc.dart';
import '../widgets/crm_scope_selector.dart';

class CrmVisitorDeskScreen extends StatelessWidget {
  const CrmVisitorDeskScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<CrmLeadsBloc>(
      create: (ctx) => CrmLeadsBloc(
        crmRepository: ctx.read<CrmRepository>(),
      )..add(const CrmLeadsLoadRequested()),
      child: const _CrmVisitorDeskView(),
    );
  }
}

class _CrmVisitorDeskView extends StatefulWidget {
  const _CrmVisitorDeskView();

  @override
  State<_CrmVisitorDeskView> createState() => _CrmVisitorDeskViewState();
}

class _CrmVisitorDeskViewState extends State<_CrmVisitorDeskView> {
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _cpNameController = TextEditingController();
  final TextEditingController _refNameController = TextEditingController();
  final TextEditingController _remarksController = TextEditingController(text: 'Visitor checked in at site reception.');

  bool _isLookingUp = false;
  bool _showAllVisited = false;
  bool _hasLookedUp = false;
  Map<String, dynamic>? _lookupData;
  String? _lookupError;

  int? _selectedSalesId;
  String _selectedLeadSource = 'Walk IN';
  String _selectedRefType = 'B2B';
  DateTime? _draftTime;

  List<HubPartner> _registeredCps = [];
  bool _loadingCps = false;
  String? _selectedNewCpId;
  bool _enableCpTransfer = false;
  bool _reassignAssignedTo = false;
  String? _transferToCpId;
  final TextEditingController _transferRemarksController = TextEditingController();

  static const String _draftKey = 'crm_visitor_desk';

  @override
  void initState() {
    super.initState();
    _phoneController.addListener(_autoSaveDraft);
    _nameController.addListener(_autoSaveDraft);
    _cpNameController.addListener(_autoSaveDraft);
    _refNameController.addListener(_autoSaveDraft);
    _remarksController.addListener(_autoSaveDraft);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreDraftIfAny();
      _loadRegisteredCps();
    });
  }

  Future<void> _loadRegisteredCps() async {
    if (_loadingCps) return;
    setState(() => _loadingCps = true);
    try {
      final list = await context.read<CrmRepository>().getHubPartners();
      if (mounted) {
        setState(() {
          _registeredCps = list;
          _loadingCps = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingCps = false);
    }
  }

  void _autoSaveDraft({bool immediate = false}) {
    if (!mounted) return;
    FormDraftService.instance.autoSave(
      formId: _draftKey,
      data: {
        'phone': _phoneController.text,
        'name': _nameController.text,
        'cpName': _cpNameController.text,
        'refName': _refNameController.text,
        'remarks': _remarksController.text,
        'leadSource': _selectedLeadSource,
        'refType': _selectedRefType,
        'selectedSalesId': _selectedSalesId,
      },
      immediate: immediate,
    );
  }

  Future<void> _restoreDraftIfAny() async {
    final draft = await FormDraftService.instance.loadDraftInfo(_draftKey);
    if (draft != null && mounted) {
      final d = draft.data;
      setState(() {
        _draftTime = draft.savedAt;
        if (d['phone'] != null) _phoneController.text = d['phone'].toString();
        if (d['name'] != null) _nameController.text = d['name'].toString();
        if (d['cpName'] != null) _cpNameController.text = d['cpName'].toString();
        if (d['refName'] != null) _refNameController.text = d['refName'].toString();
        if (d['remarks'] != null) _remarksController.text = d['remarks'].toString();
        if (d['leadSource'] != null) _selectedLeadSource = d['leadSource'].toString();
        if (d['refType'] != null) _selectedRefType = d['refType'].toString();
        if (d['selectedSalesId'] != null) _selectedSalesId = int.tryParse(d['selectedSalesId'].toString());
      });
      if (_phoneController.text.trim().length == 10) {
        _handleLookup(context);
      }
    }
  }

  Future<void> _discardDraft() async {
    await FormDraftService.instance.clearDraft(_draftKey);
    if (!mounted) return;
    setState(() {
      _draftTime = null;
      _phoneController.clear();
      _nameController.clear();
      _cpNameController.clear();
      _refNameController.clear();
      _remarksController.text = 'Visitor checked in at site reception.';
      _selectedLeadSource = 'Walk IN';
      _selectedRefType = 'B2B';
      _selectedSalesId = null;
    });
    _resetLookup();
  }

  @override
  void dispose() {
    _autoSaveDraft(immediate: true);
    _phoneController.dispose();
    _nameController.dispose();
    _cpNameController.dispose();
    _refNameController.dispose();
    _remarksController.dispose();
    _transferRemarksController.dispose();
    super.dispose();
  }

  void _resetLookup() {
    setState(() {
      _hasLookedUp = false;
      _lookupData = null;
      _lookupError = null;
      _selectedSalesId = null;
      _selectedNewCpId = null;
      _enableCpTransfer = false;
      _transferToCpId = null;
      _transferRemarksController.clear();
      _nameController.clear();
      _cpNameController.clear();
      _refNameController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E1B18) : Colors.white;
    final borderColor = isDark ? const Color(0xFF3E3830) : const Color(0xFFE2E8F0);
    final textMuted = isDark ? const Color(0xFFB3ADA0) : const Color(0xFF64748B);
    const primaryColor = Color(0xFFD97706); // Warm Reception / Front Desk amber

    return BlocConsumer<CrmLeadsBloc, CrmLeadsState>(
      listener: (context, state) {
        if (state.actionSuccessMessage != null) {
          FormDraftService.instance.clearDraft(_draftKey);
          setState(() => _draftTime = null);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.actionSuccessMessage!),
              backgroundColor: const Color(0xFF16A34A),
            ),
          );
          _resetLookup();
          _phoneController.clear();
        } else if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(state.errorMessage!), backgroundColor: Colors.redAccent),
          );
        }
      },
      builder: (context, state) {
        final authState = context.watch<AuthBloc>().state;
        final currentUser = authState.user;
        final userRole = currentUser?.role.toUpperCase() ?? '';
        final userEmployeeId = currentUser?.employeeId;
        final isAdmin = [
          'ADMIN',
          'SUPER_ADMIN',
          'SUPERADMIN',
          'SYSTEM_ADMIN',
          'SYSTEMADMIN',
          'ITADMIN',
          'IT_ADMIN',
        ].contains(userRole);
        final isDesignatedDeskEmployee = userEmployeeId != null &&
            state.settings?.siteVisitDeskEmployeeId != null &&
            userEmployeeId == state.settings!.siteVisitDeskEmployeeId;
        final hasAccess = isAdmin || isDesignatedDeskEmployee;

        // Today's (or All) Visited Leads
        final now = DateTime.now();
        final todayVisitedLeads = state.leads.where((l) {
          if (l.status != CrmStatus.siteVisitDone) return false;
          if (_showAllVisited) return true;
          final visitDate = l.visitedAt ?? l.updatedAt;
          return visitDate.year == now.year && visitDate.month == now.month && visitDate.day == now.day;
        }).toList();

        return PopScope(
          canPop: true,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) _autoSaveDraft(immediate: true);
          },
          child: Scaffold(
          appBar: AppBar(
            leading: const AppBackButton(fallbackLocation: '/crm/pre-sales'),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Site Reception & Visitor Desk',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                ),
                Text(
                  'Verify scheduled appointments, register walk-ins, and assign Sales Representatives',
                  style: TextStyle(fontSize: 12, color: textMuted, fontWeight: FontWeight.normal),
                ),
              ],
            ),
            actions: [
              const CrmScopeSelectorWidget(),
              const SizedBox(width: 8),
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'Refresh Desk',
                onPressed: () => context.read<CrmLeadsBloc>().add(const CrmLeadsLoadRequested()),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: (state.status.isLoading && state.salesUsers.isEmpty)
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 60),
                    child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFFC5A059)),
                  ),
                )
              : SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Access Banner if not authorized
                if (!hasAccess) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.red.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.gpp_bad_rounded, color: Colors.red, size: 24),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Front Desk Registration Restricted',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.red),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                state.settings?.siteVisitDeskEmployeeId != null
                                    ? 'Only System Admins or the Designated Site Visit Desk In-Charge (Employee #${state.settings!.siteVisitDeskEmployeeId}) can register visitors and assign sales representatives.'
                                    : 'No Site Visit Desk In-Charge has been designated in CRM Settings. Only System Administrators are authorized to register visitors and assign leads.',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Desk In-Charge Info Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: primaryColor.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: primaryColor.withValues(alpha: 0.18),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.badge_rounded, color: primaryColor, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'DESIGNATED SITE VISIT DESK IN-CHARGE',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: primaryColor),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              state.settings?.siteVisitDeskEmployeeId != null
                                  ? 'Employee ID #${state.settings!.siteVisitDeskEmployeeId} (Configured in CRM Settings)'
                                  : 'Not specifically designated (System Administrators have full front-desk authority)',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Main Visitor Check-In Interactive Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: borderColor),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF2563EB).withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.person_search_rounded, color: Color(0xFF2563EB), size: 22),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Visitor Arrival Lookup',
                                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  'Enter visitor mobile number to verify schedule and check in at site',
                                  style: TextStyle(fontSize: 12, color: Colors.grey),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (_draftTime != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: FormDraftBanner(
                            savedAt: _draftTime!,
                            onDiscard: _discardDraft,
                          ),
                        ),
                      const SizedBox(height: 18),

                      // Mobile Lookup Row
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _phoneController,
                              keyboardType: TextInputType.phone,
                              inputFormatters: mobileInputFormatters,
                              decoration: InputDecoration(
                                hintText: '10-digit mobile number',
                                prefixIcon: buildMobilePrefix(isDark: isDark),
                                prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              onChanged: (_) {
                                if (_hasLookedUp) _resetLookup();
                              },
                              onSubmitted: (_) => _handleLookup(context),
                            ),
                          ),
                          const SizedBox(width: 12),
                          ElevatedButton.icon(
                            icon: _isLookingUp
                                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                : const Icon(Icons.search_rounded, size: 18),
                            label: const Text('Verify & Lookup'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            onPressed: _isLookingUp ? null : () => _handleLookup(context),
                          ),
                        ],
                      ),
                      if (_lookupError != null) ...[
                        const SizedBox(height: 8),
                        Text(_lookupError!, style: const TextStyle(fontSize: 13, color: Colors.redAccent)),
                      ],

                      // Results & Check-in section
                      if (_hasLookedUp) ...[
                        const SizedBox(height: 24),
                        const Divider(),
                        const SizedBox(height: 16),
                        _buildLookupResultContent(context, state, isDark, primaryColor, textMuted),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 30),

                // Table of Today's / All Checked-In Visitors
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _showAllVisited
                          ? "All Site Visited Clients (${todayVisitedLeads.length})"
                          : "Today's Visited Clients (${todayVisitedLeads.length})",
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SegmentedButton<bool>(
                          style: const ButtonStyle(
                            visualDensity: VisualDensity.compact,
                            padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
                          ),
                          segments: const [
                            ButtonSegment(value: false, label: Text('Today', style: TextStyle(fontSize: 12))),
                            ButtonSegment(value: true, label: Text('All Visits', style: TextStyle(fontSize: 12))),
                          ],
                          selected: {_showAllVisited},
                          onSelectionChanged: (s) => setState(() => _showAllVisited = s.first),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          DateFormat('dd MMMM yyyy').format(now),
                          style: TextStyle(fontSize: 13, color: textMuted, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (todayVisitedLeads.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: borderColor),
                    ),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(Icons.event_available_outlined, size: 40, color: textMuted),
                          const SizedBox(height: 10),
                          const Text('No Visitors Checked-In Yet Today', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          const SizedBox(height: 4),
                          Text('Use the lookup box above when a visitor arrives at the reception.', style: TextStyle(color: textMuted, fontSize: 13)),
                        ],
                      ),
                    ),
                  )
                else
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: borderColor),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowColor: WidgetStateProperty.all(
                          isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF1F5F9),
                        ),
                        columns: const [
                          DataColumn(label: Text('#', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Visitor Name', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Mobile', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Assigned Sales Rep', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Handled By & Remarks', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Visit Time', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Lead Source', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('CP Name / Firm', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(label: Text('History', style: TextStyle(fontWeight: FontWeight.bold))),
                        ],
                        rows: List.generate(todayVisitedLeads.length, (i) {
                          final lead = todayVisitedLeads[i];
                          final visitTime = lead.visitedAt ?? lead.updatedAt;
                          final cpName = (lead.channelPartnerName ??
                                  lead.customFields['channel_partner']?.toString() ??
                                  '')
                              .trim();
                          final company = (lead.customFields['companyName']?.toString() ?? '').trim();
                          final cpDisplay = cpName.isNotEmpty
                              ? (company.isNotEmpty && company.toLowerCase() != cpName.toLowerCase()
                                  ? '$cpName ($company)'
                                  : cpName)
                              : (company.isNotEmpty ? company : '-');
                          final handledBy = (lead.customFields['currentlyHandledByName']?.toString() ?? '').trim();
                          final remark = (lead.customFields['remarks']?.toString() ?? '').trim();
                          final handledSummary = [
                            if (handledBy.isNotEmpty) handledBy,
                            if (remark.isNotEmpty) remark,
                          ].join(' • ');

                          return DataRow(
                            cells: [
                              DataCell(Text('${i + 1}')),
                              DataCell(Text(lead.name.isNotEmpty ? lead.name : 'Client', style: const TextStyle(fontWeight: FontWeight.w600))),
                              DataCell(Text(lead.phone.isNotEmpty ? '+91 ${lead.phone}' : '-')),
                              DataCell(
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.badge_outlined, size: 14, color: Color(0xFF2563EB)),
                                    const SizedBox(width: 6),
                                    Text(lead.assignedToName ?? 'Assigned Rep', style: const TextStyle(fontWeight: FontWeight.w600)),
                                  ],
                                ),
                              ),
                              DataCell(
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 220),
                                  child: Text(
                                    handledSummary.isNotEmpty ? handledSummary : '-',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ),
                              DataCell(Text(DateFormat('hh:mm a').format(visitTime))),
                              DataCell(Text(lead.leadSource ?? 'Walk IN')),
                              DataCell(
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 180),
                                  child: Text(
                                    cpDisplay,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: cpDisplay != '-' ? FontWeight.w600 : FontWeight.normal,
                                    ),
                                  ),
                                ),
                              ),
                              DataCell(
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF10B981).withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.4)),
                                  ),
                                  child: Text(lead.visitCountBadge, style: const TextStyle(color: Color(0xFF047857), fontWeight: FontWeight.bold, fontSize: 12)),
                                ),
                              ),
                              DataCell(
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.history_rounded, size: 15),
                                  label: const Text('History', style: TextStyle(fontSize: 12)),
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  ),
                                  onPressed: () => _showFullLeadHistoryDialog(context, lead),
                                ),
                              ),
                            ],
                          );
                        }),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

  Future<void> _handleLookup(BuildContext context) async {
    final authUser = context.read<AuthBloc>().state.user;
    final role = authUser?.role.toUpperCase() ?? '';
    final isAdminUser = ['ADMIN', 'SUPER_ADMIN', 'SYSTEM_ADMIN'].contains(role);
    final deskId = context.read<CrmLeadsBloc>().state.settings?.siteVisitDeskEmployeeId;
    final isDeskUser = deskId != null && authUser?.employeeId == deskId;
    if (!isAdminUser && !isDeskUser) {
      setState(() => _lookupError = 'Only System Admins or the designated Site Visit Desk In-Charge can look up numbers.');
      return;
    }
    final digits = cleanMobile10(_phoneController.text);
    if (digits.length != 10) {
      setState(() => _lookupError = 'Please enter a valid 10-digit mobile number.');
      return;
    }

    setState(() {
      _isLookingUp = true;
      _lookupError = null;
    });

    try {
      final repo = context.read<CrmRepository>();
      final res = await repo.visitorLookup(digits);
      setState(() {
        _isLookingUp = false;
        _hasLookedUp = true;
        _lookupData = res;
        if (res['exists'] == true && res['lead'] != null) {
          final l = res['lead'] as Map<String, dynamic>;
          _nameController.text = l['name']?.toString() ?? '';
          final telecaller = res['handledByTelecaller'] as Map<String, dynamic>?;
          final telecallerId = (telecaller?['id'] as num?)?.toInt() ?? (l['telecallerId'] as num?)?.toInt();
          final prevMgr = res['previousSalesManager'] as Map<String, dynamic>?;
          final salesIds = context
              .read<CrmLeadsBloc>()
              .state
              .salesUsers
              .map((u) => u.employeeId)
              .whereType<int>()
              .toSet();
          // Prefer the telecaller who handled the lead (site visit assign to them);
          // fall back to previous sales manager. Reception can change if they're absent.
          if (telecallerId != null && salesIds.contains(telecallerId)) {
            _selectedSalesId = telecallerId;
          } else if (prevMgr != null && prevMgr['id'] != null && salesIds.contains((prevMgr['id'] as num).toInt())) {
            _selectedSalesId = (prevMgr['id'] as num).toInt();
          } else if (l['assignedToId'] != null && salesIds.contains((l['assignedToId'] as num).toInt())) {
            _selectedSalesId = (l['assignedToId'] as num).toInt();
          }
        }
      });
    } catch (err) {
      setState(() {
        _isLookingUp = false;
        _lookupError = 'Lookup failed: $err';
      });
    }
  }

  Widget _buildLookupResultContent(
    BuildContext context,
    CrmLeadsState state,
    bool isDark,
    Color primaryColor,
    Color textMuted,
  ) {
    final exists = _lookupData?['exists'] == true;
    final isScheduledToday = _lookupData?['isScheduledToday'] == true;
    final lead = _lookupData?['lead'] as Map<String, dynamic>?;
    final salesUsers = state.salesUsers;

    final pastVisitCount = (_lookupData?['pastVisitCount'] as num?)?.toInt() ?? 0;
    final pastWording = _lookupData?['pastVisitWording']?.toString() ??
        (pastVisitCount == 1 ? 'once' : pastVisitCount == 2 ? 'twice' : pastVisitCount == 3 ? 'thrice' : '$pastVisitCount times');
    final nextVisitNumber = (_lookupData?['nextVisitNumber'] as num?)?.toInt() ?? (pastVisitCount + 1);
    final nextWording = _lookupData?['nextVisitWording']?.toString() ??
        (nextVisitNumber == 1 ? 'once' : nextVisitNumber == 2 ? 'twice' : nextVisitNumber == 3 ? 'thrice' : '$nextVisitNumber times');
    final prevMgr = _lookupData?['previousSalesManager'] as Map<String, dynamic>?;
    final prevMgrName = prevMgr?['fullName']?.toString() ?? lead?['assignedTo']?['generalInfo']?['fullName']?.toString();
    final prevMgrId = (prevMgr?['id'] as num?)?.toInt() ?? (lead?['assignedToId'] as num?)?.toInt();
    final handledBy = _lookupData?['handledByTelecaller'] as Map<String, dynamic>?;
    final telecallerName = handledBy?['fullName']?.toString() ??
        lead?['telecaller']?['generalInfo']?['fullName']?.toString() ??
        lead?['telecallerName']?.toString();
    final telecallerId = (handledBy?['id'] as num?)?.toInt() ?? (lead?['telecallerId'] as num?)?.toInt();

    final authState = context.watch<AuthBloc>().state;
    final currentUser = authState.user;
    final userRole = currentUser?.role.toUpperCase() ?? '';
    final userEmployeeId = currentUser?.employeeId;
    final isAdmin = ['ADMIN', 'SUPER_ADMIN', 'SYSTEM_ADMIN'].contains(userRole);
    final isDesignatedDeskEmployee = userEmployeeId != null &&
        state.settings?.siteVisitDeskEmployeeId != null &&
        userEmployeeId == state.settings!.siteVisitDeskEmployeeId;
    final hasAccess = isAdmin || isDesignatedDeskEmployee;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (exists && lead != null) ...[
          // BRANCH A: EXISTING LEAD FOUND
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: pastVisitCount > 0
                  ? const Color(0xFFD97706).withValues(alpha: 0.1)
                  : (isScheduledToday
                      ? const Color(0xFF16A34A).withValues(alpha: 0.1)
                      : const Color(0xFF2563EB).withValues(alpha: 0.1)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: pastVisitCount > 0
                    ? const Color(0xFFD97706).withValues(alpha: 0.35)
                    : (isScheduledToday
                        ? const Color(0xFF16A34A).withValues(alpha: 0.35)
                        : const Color(0xFF2563EB).withValues(alpha: 0.35)),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      pastVisitCount > 0
                          ? Icons.repeat_rounded
                          : (isScheduledToday ? Icons.check_circle_rounded : Icons.info_outline_rounded),
                      size: 22,
                      color: pastVisitCount > 0
                          ? const Color(0xFFD97706)
                          : (isScheduledToday ? const Color(0xFF16A34A) : const Color(0xFF2563EB)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        pastVisitCount > 0
                            ? 'Repeat Visitor — Site visit done $pastWording previously ($pastVisitCount past visit${pastVisitCount > 1 ? "s" : ""})'
                            : (isScheduledToday
                                ? 'Scheduled Site Visit Confirmed for Today!'
                                : 'First-time visit for this client at site reception.'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: pastVisitCount > 0
                              ? const Color(0xFFB45309)
                              : (isScheduledToday ? const Color(0xFF15803D) : const Color(0xFF1D4ED8)),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: pastVisitCount > 0
                            ? const Color(0xFFD97706).withValues(alpha: 0.18)
                            : const Color(0xFF16A34A).withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'This Visit: #$nextVisitNumber ($nextWording)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: pastVisitCount > 0 ? const Color(0xFFB45309) : const Color(0xFF15803D),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Visitor: ${lead['name'] ?? 'Unnamed'} • ${lead['phone'] ?? _phoneController.text}',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                if (lead['campaign'] != null && lead['campaign']['name'] != null) ...[
                  const SizedBox(height: 4),
                  Text('Campaign: ${lead['campaign']['name']}', style: TextStyle(fontSize: 13, color: textMuted)),
                ],
                if (telecallerName != null && telecallerName.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.black26 : const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF2563EB).withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.headset_mic_rounded, size: 18, color: Color(0xFF2563EB)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '$telecallerName talked to this lead',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF1D4ED8)),
                          ),
                        ),
                        if (telecallerId != null &&
                            salesUsers.any((u) => u.employeeId == telecallerId) &&
                            _selectedSalesId != telecallerId)
                          TextButton.icon(
                            icon: const Icon(Icons.person_add_alt_1_rounded, size: 14),
                            label: const Text('Assign them', style: TextStyle(fontSize: 12)),
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFF2563EB),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => setState(() => _selectedSalesId = telecallerId),
                          )
                        else if (telecallerId != null && _selectedSalesId == telecallerId)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF2563EB).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              '✓ Assigned to them',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF1D4ED8)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                if (prevMgrName != null && prevMgrName.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.black26 : Colors.white.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.person_pin_rounded, size: 18, color: Color(0xFFD97706)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Previous Sales Manager: $prevMgrName',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (prevMgrId != null && _selectedSalesId != prevMgrId)
                          TextButton.icon(
                            icon: const Icon(Icons.check_rounded, size: 14),
                            label: const Text('Keep Same Manager', style: TextStyle(fontSize: 12)),
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFFD97706),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () {
                              setState(() => _selectedSalesId = prevMgrId);
                            },
                          )
                        else if (prevMgrId != null && _selectedSalesId == prevMgrId)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF16A34A).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              '✓ Same Manager Selected',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF16A34A)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          // Channel Partner Ownership & Transfer Option for Existing Lead
          const SizedBox(height: 12),
          Builder(
            builder: (context) {
              final currentCpName = lead['channelPartnerName']?.toString() ??
                  (lead['customFields'] is Map ? lead['customFields']['channel_partner']?.toString() : null);
              final currentCpId = lead['hubPartnerId']?.toString();
              final cpTransfers = lead['cpTransfers'] is List ? lead['cpTransfers'] as List : const [];
              final availableTargetCps = _registeredCps
                  .where((cp) =>
                      (currentCpId == null || cp.id != currentCpId) &&
                      (currentCpName == null || cp.displayName.toLowerCase() != currentCpName.toLowerCase()))
                  .toList();

              return Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF8B5CF6).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF8B5CF6).withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.handshake_outlined, size: 18, color: Color(0xFF7C3AED)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            currentCpName != null && currentCpName.isNotEmpty
                                ? 'Current Channel Partner: $currentCpName'
                                : 'Channel Partner: Direct / Walk-In (No CP assigned)',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (cpTransfers.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF7C3AED).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${cpTransfers.length} transfer${cpTransfers.length == 1 ? '' : 's'}',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF7C3AED)),
                            ),
                          ),
                      ],
                    ),
                    if (cpTransfers.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Last Transfer: ${cpTransfers.first['fromCpName'] ?? 'Direct'} -> ${cpTransfers.first['toCpName'] ?? ''}',
                        style: TextStyle(fontSize: 11.5, color: isDark ? const Color(0xFFC4B5FD) : const Color(0xFF5B21B6)),
                      ),
                    ],
                    const SizedBox(height: 8),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: _enableCpTransfer,
                      activeThumbColor: const Color(0xFF7C3AED),
                      title: const Text(
                        'Customer arrived with a different Registered CP? Transfer Lead',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      onChanged: (val) => setState(() {
                        _enableCpTransfer = val;
                        if (!val) _transferToCpId = null;
                      }),
                    ),
                    if (_enableCpTransfer) ...[
                      const SizedBox(height: 8),
                      NbDropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: availableTargetCps.any((c) => c.id == _transferToCpId) ? _transferToCpId : null,
                        decoration: InputDecoration(
                          labelText: 'Select Registered Target CP *',
                          hintText: _loadingCps ? 'Loading registered CPs...' : 'Choose registered CP from NB Hub',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          isDense: true,
                        ),
                        items: availableTargetCps
                            .map((cp) => DropdownMenuItem<String>(
                                  value: cp.id,
                                  child: Text(
                                    '${cp.displayName}${cp.companyOrFirmName != null && cp.companyOrFirmName!.isNotEmpty ? ' (${cp.companyOrFirmName})' : ''}${cp.phone != null && cp.phone!.isNotEmpty ? ' • ${cp.phone}' : ''}',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                ))
                            .toList(),
                        onChanged: (val) => setState(() => _transferToCpId = val),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _transferRemarksController,
                        decoration: InputDecoration(
                          labelText: 'CP Transfer Reason / Remarks (Optional)',
                          hintText: 'e.g., Customer visited reception with new CP',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          isDense: true,
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ] else ...[
          // BRANCH B: NEW VISITOR REGISTRATION
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFD97706).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.3)),
            ),
            child: const Row(
              children: [
                Icon(Icons.person_add_rounded, size: 20, color: Color(0xFFD97706)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'New Visitor Registration — No previous lead found for this number. Enter visitor details below.',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFFB45309)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          const Text('Visitor Full Name *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TextField(
            controller: _nameController,
            decoration: InputDecoration(
              hintText: 'Enter full name',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              isDense: true,
            ),
          ),
          const SizedBox(height: 14),

          // Lead Source
          const Text('Lead Source *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          NbDropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _selectedLeadSource,
            decoration: InputDecoration(
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              isDense: true,
            ),
            items: (state.settings?.leadSources ?? ['Walk IN', 'Channel Partner', 'Reference'])
                .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                .toList(),
            onChanged: (val) {
              if (val != null) {
                setState(() => _selectedLeadSource = val);
                _autoSaveDraft();
              }
            },
          ),

          if (_selectedLeadSource == 'Channel Partner') ...[
            const SizedBox(height: 14),
            const Text('Registered Channel Partner (NB Hub) *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            if (_registeredCps.isNotEmpty) ...[
              NbDropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _registeredCps.any((c) => c.id == _selectedNewCpId) ? _selectedNewCpId : null,
                decoration: InputDecoration(
                  hintText: 'Select registered CP from NB Hub',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  isDense: true,
                ),
                items: _registeredCps
                    .map((cp) => DropdownMenuItem<String>(
                          value: cp.id,
                          child: Text(
                            '${cp.displayName}${cp.companyOrFirmName != null && cp.companyOrFirmName!.isNotEmpty ? ' (${cp.companyOrFirmName})' : ''}${cp.phone != null && cp.phone!.isNotEmpty ? ' • ${cp.phone}' : ''}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ))
                    .toList(),
                onChanged: (val) {
                  setState(() {
                    _selectedNewCpId = val;
                    final cp = _registeredCps.where((c) => c.id == val).firstOrNull;
                    if (cp != null) {
                      _cpNameController.text = cp.displayName;
                    }
                  });
                  _autoSaveDraft();
                },
              ),
              const SizedBox(height: 8),
            ],
            TextField(
              controller: _cpNameController,
              decoration: InputDecoration(
                hintText: 'Channel Partner Name',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                isDense: true,
              ),
            ),
          ],

          if (_selectedLeadSource == 'Reference') ...[
            const SizedBox(height: 14),
            const Text('Reference Category *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            NbDropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _selectedRefType,
              decoration: InputDecoration(
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                isDense: true,
              ),
              items: (state.settings?.referenceTypes ?? ['B2B', 'Employee', 'Other Client'])
                  .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                  .toList(),
              onChanged: (val) {
                if (val != null) {
                  setState(() => _selectedRefType = val);
                  _autoSaveDraft();
                }
              },
            ),
            const SizedBox(height: 14),
            const Text('Referrer Name *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            TextField(
              controller: _refNameController,
              decoration: InputDecoration(
                hintText: 'Enter referrer name',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                isDense: true,
              ),
            ),
          ],
        ],

        const SizedBox(height: 18),

        // Assign Sales Representative (All HRMS employees)
        const Text(
          'Assign Sales Representative *',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFFD97706)),
        ),
        const SizedBox(height: 6),
        Text(
          telecallerName != null && telecallerName.isNotEmpty
              ? 'Defaults to $telecallerName (who handled this lead). Change if they are absent.'
              : 'Select the Sales Manager / Representative who is attending this visitor at the site.',
          style: TextStyle(fontSize: 12, color: textMuted),
        ),
        const SizedBox(height: 8),
        NbDropdownButtonFormField<int?>(
          key: ValueKey('visitor-sales-$_selectedSalesId'),
          isExpanded: true,
          initialValue: _selectedSalesId,
          hint: const Text('Select Sales Representative (from HRMS employees)'),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.badge_outlined, size: 20),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            isDense: true,
          ),
          items: salesUsers.map((u) {
            final label = u.designation != null && u.designation!.isNotEmpty
                ? '${u.fullName} (${u.designation})'
                : u.fullName;
            return DropdownMenuItem<int?>(
              value: u.employeeId,
              child: Text(label, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
            );
          }).toList(),
          onChanged: (val) {
            setState(() => _selectedSalesId = val);
            _autoSaveDraft();
          },
        ),
        if (exists) ...[
          const SizedBox(height: 6),
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text(
              'Also change Assigned To (lead owner)',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
            ),
            subtitle: const Text(
              'Leave unchecked to only update Handled By for this visit.',
              style: TextStyle(fontSize: 11),
            ),
            value: _reassignAssignedTo,
            onChanged: (v) => setState(() => _reassignAssignedTo = v ?? false),
          ),
        ],
        const SizedBox(height: 16),

        const Text('Reception Notes (Optional)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        TextField(
          controller: _remarksController,
          maxLines: 2,
          decoration: InputDecoration(
            hintText: 'Notes for the sales rep...',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            isDense: true,
          ),
        ),
        const SizedBox(height: 20),

        // Submit Button
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            icon: const Icon(Icons.how_to_reg_rounded, size: 20),
            label: Text(
              exists
                  ? (pastVisitCount > 0
                      ? 'Confirm Visit #$nextVisitNumber ($nextWording) & Mark Site Done'
                      : 'Confirm Check-In & Mark Site Done')
                  : 'Register Visitor & Mark Site Done',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF16A34A),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: !hasAccess
                ? null
                : () {
                    final digits = cleanMobile10(_phoneController.text);
              if (_selectedSalesId == null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Please select an Assigned Sales Representative.')),
                );
                return;
              }

              if (!exists) {
                final name = _nameController.text.trim();
                if (name.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter Visitor Full Name.')),
                  );
                  return;
                }
                if (_selectedLeadSource == 'Channel Partner' && _cpNameController.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter Channel Partner Name.')),
                  );
                  return;
                }
                if (_selectedLeadSource == 'Reference' && _refNameController.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please enter Referrer Name.')),
                  );
                  return;
                }

                context.read<CrmLeadsBloc>().add(
                      CrmLeadsVisitorCheckinSubmitted({
                        'phone': digits,
                        'name': name,
                        'leadSource': _selectedLeadSource,
                        'channelPartnerName': _cpNameController.text.trim(),
                        if (_selectedNewCpId != null) 'hubPartnerId': _selectedNewCpId,
                        'referenceType': _selectedLeadSource == 'Reference' ? _selectedRefType : null,
                        'referenceName': _refNameController.text.trim(),
                        'assignedToId': _selectedSalesId,
                        'remarks': _remarksController.text.trim(),
                      }),
                    );
              } else {
                if (_enableCpTransfer && (_transferToCpId == null || _transferToCpId!.isEmpty)) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please select a Registered Target Channel Partner to transfer this lead.')),
                  );
                  return;
                }
                final targetCp = _transferToCpId != null
                    ? _registeredCps.where((c) => c.id == _transferToCpId).firstOrNull
                    : null;
                final combinedRemarks = [
                  _remarksController.text.trim(),
                  if (_enableCpTransfer && _transferRemarksController.text.trim().isNotEmpty)
                    'CP Transfer: ${_transferRemarksController.text.trim()}',
                ].where((e) => e.isNotEmpty).join(' | ');

                context.read<CrmLeadsBloc>().add(
                      CrmLeadsVisitorCheckinSubmitted({
                        'leadId': lead!['id'],
                        'phone': digits,
                        'assignedToId': _selectedSalesId,
                        'reassignAssignedTo': _reassignAssignedTo,
                        'remarks': combinedRemarks,
                        if (_enableCpTransfer && targetCp != null) 'transferToCpId': targetCp.id,
                        if (_enableCpTransfer && targetCp != null) 'transferToCpName': targetCp.displayName,
                      }),
                    );
              }
            },
          ),
        ),
      ],
    );
  }

  void _showFullLeadHistoryDialog(BuildContext context, CrmLead lead) {
    final custom = lead.customFields;
    final siteVisits = custom['siteVisits'] is List ? custom['siteVisits'] as List : const [];
    final cpHistory = custom['cpHistory'] is List ? custom['cpHistory'] as List : const [];
    final transferHistory = custom['transferHistory'] is List ? custom['transferHistory'] as List : const [];
    final events = custom['events'] is List ? custom['events'] as List : const [];
    final cpName = (lead.channelPartnerName ?? custom['channel_partner']?.toString() ?? '').trim();
    final handledBy = (custom['currentlyHandledByName']?.toString() ?? '').trim();
    final remarks = (custom['remarks']?.toString() ?? '').trim();

    Widget sectionTitle(String title, IconData icon, Color color) => Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Text(
                title,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: color),
              ),
            ],
          ),
        );

    String fmtIso(dynamic raw) {
      final dt = DateTime.tryParse(raw?.toString() ?? '');
      if (dt == null) return raw?.toString() ?? '';
      return DateFormat('dd MMM yyyy · hh:mm a').format(dt.toLocal());
    }

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.history_rounded, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Lead History — ${lead.name.isNotEmpty ? lead.name : lead.phone}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Mobile: +91 ${lead.phone} • Status: ${lead.status}', style: const TextStyle(fontSize: 12.5)),
                Text(
                  'Source: ${lead.leadSource ?? "Walk IN"}${cpName.isNotEmpty ? " • Current CP: $cpName" : ""}',
                  style: const TextStyle(fontSize: 12.5),
                ),
                Text(
                  'Primary Sales (To Meet): ${lead.assignedToName ?? "Unassigned"}'
                  '${handledBy.isNotEmpty ? " • Handled By: $handledBy" : ""}',
                  style: const TextStyle(fontSize: 12.5),
                ),
                if (remarks.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Remarks: $remarks', style: const TextStyle(fontSize: 12)),
                  ),

                sectionTitle('Site Visits (${siteVisits.length})', Icons.location_on_outlined, const Color(0xFF0D9488)),
                if (siteVisits.isEmpty)
                  const Text('No site visit history recorded.', style: TextStyle(fontSize: 12, color: Colors.grey))
                else
                  ...siteVisits.reversed.map((v) {
                    final m = v is Map ? v : const {};
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        'Visit #${m['visitNumber'] ?? '-'} • ${fmtIso(m['visitedAt'])}\n'
                        'Handled by: ${m['salesRepName'] ?? '-'}${m['remarks'] != null ? ' • ${m['remarks']}' : ''}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    );
                  }),

                sectionTitle('CP Transfer History (${cpHistory.length})', Icons.swap_horiz_rounded, const Color(0xFF7C3AED)),
                if (cpHistory.isEmpty)
                  const Text('No CP transfers recorded.', style: TextStyle(fontSize: 12, color: Colors.grey))
                else
                  ...cpHistory.reversed.map((c) {
                    final m = c is Map ? c : const {};
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '${m['fromCpName'] ?? 'Direct'} → ${m['toCpName'] ?? '-'} • ${fmtIso(m['transferredAt'])}\n'
                        'By: ${m['transferredByName'] ?? 'Desk / Admin'}${m['remarks'] != null ? ' • ${m['remarks']}' : ''}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    );
                  }),

                sectionTitle('Sales Rep Transfers (${transferHistory.length})', Icons.person_outline, const Color(0xFF2563EB)),
                if (transferHistory.isEmpty)
                  const Text('No sales rep transfers recorded.', style: TextStyle(fontSize: 12, color: Colors.grey))
                else
                  ...transferHistory.reversed.map((t) {
                    final m = t is Map ? t : const {};
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '${m['fromName'] ?? 'Unassigned'} → ${m['toName'] ?? '-'} • ${fmtIso(m['transferredAt'])}\n'
                        'By: ${m['transferredByName'] ?? 'Admin'}${m['remarks'] != null ? ' • ${m['remarks']}' : ''}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    );
                  }),

                if (events.isNotEmpty) ...[
                  sectionTitle('Activity Events (${events.length})', Icons.timeline_rounded, const Color(0xFFD97706)),
                  ...events.reversed.map((ev) {
                    final m = ev is Map ? ev : const {};
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '${m['type'] ?? 'EVENT'} • ${fmtIso(m['timestamp'])} • ${m['by'] ?? ''}',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
        ],
      ),
    );
  }
}
