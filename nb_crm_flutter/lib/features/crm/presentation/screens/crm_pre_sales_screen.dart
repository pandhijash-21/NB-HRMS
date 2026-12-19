import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/bloc/load_status.dart';
import '../../../../core/network/api_envelope.dart';
import '../../../../core/router/app_back_button.dart';
import '../../../../core/services/form_draft_service.dart';
import '../../../../core/tour/models/tour_models.dart';
import '../../../../core/tour/widgets/tour_target.dart';
import '../../../../core/utils/open_url.dart';
import '../../../../core/widgets/click_to_call_dial_dialog.dart';
import '../../../../core/widgets/form_draft_banner.dart';
import '../../../../core/widgets/mobile_input_formatter.dart';
import '../../../auth/presentation/bloc/auth_bloc.dart';
import '../../../auth/domain/permissions.dart';
import '../../data/crm_repository.dart';
import '../../domain/crm_models.dart';
import '../widgets/crm_commissions_sheet.dart';
import '../bloc/crm_leads_bloc.dart';
import '../utils/crm_lead_flow_campaigns.dart';
import '../widgets/crm_audio_player_dialog.dart';
import '../widgets/crm_nineance_dialer_panel.dart';
import '../widgets/crm_scope_selector.dart';
import '../widgets/crm_telecaller_status_dialog.dart';
import '../widgets/crm_send_whatsapp_dialog.dart';


class CrmPreSalesScreen extends StatelessWidget {
  const CrmPreSalesScreen({
    super.key,
    this.focusLeadId,
    this.initialScope,
    this.initialTabIndex,
    this.initialStatusFilter,
    this.initialFlowFilter,
    this.initialCallStatus,
  });

  /// From notification deep-link: `/crm/pre-sales?leadId=...&scope=...`
  final String? focusLeadId;
  final String? initialScope;
  final int? initialTabIndex;
  final String? initialStatusFilter;
  final String? initialFlowFilter;
  final String? initialCallStatus;

  @override
  Widget build(BuildContext context) {
    final repo = context.read<CrmRepository>();
    final scope = initialScope?.trim();
    if (scope != null && scope.isNotEmpty) {
      repo.setScope(scope);
    }
    return BlocProvider<CrmLeadsBloc>(
      create: (ctx) => CrmLeadsBloc(
        crmRepository: ctx.read<CrmRepository>(),
      )..add(const CrmLeadsLoadRequested()),
      child: _CrmPreSalesView(
        focusLeadId: focusLeadId,
        initialTabIndex: initialTabIndex,
        initialStatusFilter: initialStatusFilter,
        initialFlowFilter: initialFlowFilter,
        initialCallStatus: initialCallStatus,
      ),
    );
  }
}

class _CrmPreSalesView extends StatefulWidget {
  const _CrmPreSalesView({
    this.focusLeadId,
    this.initialTabIndex,
    this.initialStatusFilter,
    this.initialFlowFilter,
    this.initialCallStatus,
  });

  final String? focusLeadId;
  final int? initialTabIndex;
  final String? initialStatusFilter;
  final String? initialFlowFilter;
  final String? initialCallStatus;

  @override
  State<_CrmPreSalesView> createState() => _CrmPreSalesViewState();
}

class _CrmPreSalesViewState extends State<_CrmPreSalesView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _horizontalScrollController = ScrollController();

  // Call Recording Filters
  final TextEditingController _recordingSearchController = TextEditingController();

  Timer? _idleTimer;
  Timer? _heartbeatTimer;
  DateTime _lastInteractionTime = DateTime.now();
  bool _isOnBreak = false;
  bool _numberMaskingEnabled = false;
  /// Admin-only multi-select for bulk transfer.
  final Set<String> _bulkTransferSelectedIds = {};

  /// UI pagination over filtered leads (unlimited total; page through locally).
  int _leadsPage = 0;
  int _leadsPageSize = 50;
  String _leadsPageFilterKey = '';
  String? _focusLeadId;
  bool _focusLeadHandled = false;
  bool _isFullScreenActive = false;
  bool? _cardViewPreference;

  @override
  void initState() {
    super.initState();
    _focusLeadId = widget.focusLeadId?.trim();
    if (_focusLeadId != null && _focusLeadId!.isEmpty) _focusLeadId = null;
    final initialTab = (widget.initialTabIndex != null && widget.initialTabIndex! >= 0 && widget.initialTabIndex! < 4)
        ? widget.initialTabIndex!
        : 0;
    _tabController = TabController(length: 4, vsync: this, initialIndex: initialTab);
    _tabController.addListener(_onTabChanged);
    CrmRepository.crmScopeNotifier.addListener(_onScopeChanged);
    _setupInactivityTracker();
    _loadNumberMaskingSetting();
    // Notification or route filter deep-linking
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final bloc = context.read<CrmLeadsBloc>();
      if (_focusLeadId != null) {
        bloc.add(const CrmLeadsLeadFlowFilterChanged('ALL', clearCampaign: true));
        bloc.add(const CrmLeadsStatusFilterChanged('ALL'));
        bloc.add(const CrmLeadsDateFilterChanged(datePreset: 'all'));
        bloc.add(const CrmLeadsFlowCampaignPicked(null));
      } else {
        if (widget.initialFlowFilter != null && widget.initialFlowFilter!.isNotEmpty) {
          bloc.add(CrmLeadsLeadFlowFilterChanged(widget.initialFlowFilter!));
        }
        if (widget.initialStatusFilter != null && widget.initialStatusFilter!.isNotEmpty) {
          bloc.add(CrmLeadsStatusFilterChanged(widget.initialStatusFilter!));
        }
        if (widget.initialCallStatus != null && widget.initialCallStatus!.isNotEmpty) {
          bloc.add(CrmLeadsCallLogsFilterChanged(callStatus: widget.initialCallStatus));
        }
      }
    });
  }

  Future<void> _loadNumberMaskingSetting() async {
    try {
      final settings = await context.read<CrmRepository>().getSettings();
      if (mounted) setState(() => _numberMaskingEnabled = settings.numberMaskingEnabled);
    } catch (_) {}
  }

  bool _showFullPhoneNumbers() {
    final auth = context.read<AuthBloc>().state;
    return !_numberMaskingEnabled ||
        Permissions.canViewFullPhoneNumbers(auth.permissions, auth.user?.role);
  }

  String _displayPhone(String? phone) =>
      displayCrmPhone(phone, showFull: _showFullPhoneNumbers());

  void _onTabChanged() {
    if (_tabController.indexIsChanging) return;
    // Lazily load call recordings only when that tab is opened.
    if (_tabController.index == 2 && mounted) {
      final bloc = context.read<CrmLeadsBloc>();
      if (bloc.state.callLogs.isEmpty) {
        bloc.add(const CrmLeadsCallLogsFilterChanged());
      }
    }
  }

  bool _isTelecallerUser() {
    if (!mounted) return false;
    final authState = context.read<AuthBloc>().state;
    final role = authState.user?.role;
    if (Permissions.isAdmin(role)) return false;
    if (authState.user?.employeeId == null) return false;
    final r = (role ?? '').toUpperCase();
    if (r.contains('ACCOUNT') ||
        r.contains('PANTRY') ||
        r.contains('DRIVER') ||
        r.contains('HOUSEKEEPING') ||
        r.contains('STORE') ||
        r.contains('PURCHASE') ||
        r.contains('LEGAL') ||
        r.contains('CEO') ||
        r.contains('DIRECTOR')) {
      return false;
    }
    return true;
  }

  void _setupInactivityTracker() {
    if (!_isTelecallerUser()) {
      _heartbeatTimer?.cancel();
      _idleTimer?.cancel();
      if (_isOnBreak) {
        setState(() => _isOnBreak = false);
      }
      return;
    }
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (!_isOnBreak && mounted && _isTelecallerUser()) {
        context.read<CrmRepository>().reportTelecallerActivity('ACTIVE').catchError((_) => <String, dynamic>{});
      }
    });
    _onUserInteraction();
  }

  void _onUserInteraction() {
    if (!_isTelecallerUser()) return;
    final now = DateTime.now();
    _idleTimer?.cancel();

    if (_isOnBreak) {
      if (mounted) {
        setState(() => _isOnBreak = false);
      }
      context.read<CrmRepository>().reportTelecallerActivity('ACTIVE').then((_) {
        if (mounted) {
          context.read<CrmLeadsBloc>().add(const CrmLeadsLoadRequested());
        }
      }).catchError((_) {});
    } else if (now.difference(_lastInteractionTime).inSeconds > 45) {
      context.read<CrmRepository>().reportTelecallerActivity('ACTIVE').catchError((_) => <String, dynamic>{});
    }

    _lastInteractionTime = now;

    // Start 5-minute inactivity timer
    _idleTimer = Timer(const Duration(minutes: 5), () {
      if (mounted && !_isOnBreak && _isTelecallerUser()) {
        setState(() => _isOnBreak = true);
        context.read<CrmRepository>().reportTelecallerActivity('ON_BREAK').catchError((_) => <String, dynamic>{});
      }
    });
  }

  void _onScopeChanged() {
    if (mounted) {
      setState(() {});
      _loadNumberMaskingSetting();
      context.read<CrmLeadsBloc>().add(const CrmLeadsLoadRequested());
    }
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _heartbeatTimer?.cancel();
    CrmRepository.crmScopeNotifier.removeListener(_onScopeChanged);
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _searchController.dispose();
    _horizontalScrollController.dispose();
    _recordingSearchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E1B18) : Colors.white;
    final borderColor = isDark
        ? const Color(0xFFC5A059).withValues(alpha: 0.18)
        : const Color(0xFFE2E8F0);
    final textMuted = isDark ? Colors.white.withValues(alpha: 0.6) : const Color(0xFF64748B);
    final primaryGold = isDark ? const Color(0xFFC5A059) : const Color(0xFF2563EB);

    final authState = context.watch<AuthBloc>().state;

    return BlocConsumer<CrmLeadsBloc, CrmLeadsState>(
      listener: (context, state) {
        if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.errorMessage!),
              backgroundColor: Colors.red,
            ),
          );
        } else if (state.actionSuccessMessage != null &&
            state.actionSuccessMessage!.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.actionSuccessMessage!),
              backgroundColor: Colors.green,
              duration: const Duration(seconds: 2),
            ),
          );
        }
        if (!_focusLeadHandled &&
            _focusLeadId != null &&
            state.status == LoadStatus.success) {
          _focusLeadHandled = true;
          final hit = state.leads.where((l) => l.id == _focusLeadId).toList();
          if (hit.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Notified lead is not in your current Pre-Sales view (wrong scope, Waiting List-only, or already in Bin). Check scope / Waiting List.',
                ),
                duration: Duration(seconds: 5),
              ),
            );
          } else {
            final lead = hit.first;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Opened lead: ${lead.name.isNotEmpty ? lead.name : lead.phone}'),
                duration: const Duration(seconds: 3),
              ),
            );
          }
        }
      },
      builder: (context, state) {
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _onUserInteraction(),
          onPointerMove: (_) => _onUserInteraction(),
          child: Focus(
            onKeyEvent: (_, __) {
              _onUserInteraction();
              return KeyEventResult.ignored;
            },
            child: Scaffold(
              backgroundColor: isDark ? const Color(0xFF141210) : const Color(0xFFF8FAFC),
              appBar: AppBar(
                title: const Text('Pre-Sales Management'),
                leading: const AppBackButton(fallbackLocation: '/crm/dashboard'),
                backgroundColor: isDark ? const Color(0xFF1A1816) : Colors.white,
                elevation: 0,
                scrolledUnderElevation: 0,
                bottom: PreferredSize(
                  preferredSize: const Size.fromHeight(48),
                  child: TourTarget(
                    id: TourIds.step('crm.pre_sales', 2),
                    child: TourTarget(
                      id: TourIds.step('crm.pre_sales', 3),
                      child: TabBar(
                        controller: _tabController,
                        isScrollable: true,
                        tabs: const [
                          Tab(text: 'Leads & Inquiries'),
                          Tab(text: 'Follow-ups & Scheduled Calls'),
                          Tab(text: 'Call Recordings'),
                          Tab(text: 'Pipeline & Deals'),
                        ],
                      ),
                    ),
                  ),
                ),
                actions: [
                  if (Permissions.isAdmin(authState.user?.role) ||
                      ['ADMIN', 'SUPER_ADMIN', 'SYSTEM_ADMIN'].contains(authState.user?.role.toUpperCase() ?? ''))
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: OutlinedButton.icon(
                        onPressed: () => showTelecallerStatusDialog(
                          context,
                          onDispatched: () {
                            context.read<CrmLeadsBloc>().add(const CrmLeadsRefreshRequested());
                          },
                        ),
                        icon: const Icon(Icons.people_alt_rounded, size: 16),
                        label: const Text('Telecaller Activity'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: primaryGold,
                          side: BorderSide(color: primaryGold.withValues(alpha: 0.5)),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                        ),
                      ),
                    ),
                  CrmScopeSelectorWidget(
                    onScopeChanged: () {
                      setState(() {});
                      context.read<CrmLeadsBloc>().add(const CrmLeadsLoadRequested());
                    },
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: 'My Commissions & Approvals',
                    icon: const Icon(Icons.percent_rounded),
                    onPressed: () => CrmCommissionsSheet.show(context),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Focus Mode (Full Screen)',
                    icon: const Icon(Icons.fullscreen_rounded),
                    onPressed: _openFullScreenFocusMode,
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Refresh',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: () {
                      context.read<CrmLeadsBloc>().add(const CrmLeadsRefreshRequested());
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ),
              body: Column(
                children: [
                  if (!_isFullScreenActive)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: CrmNineanceDialerPanel(
                        onIncomingLead: (leadId) {
                          // Refresh leads so inbound match is visible
                          context.read<CrmLeadsBloc>().add(const CrmLeadsLoadRequested());
                        },
                      ),
                    ),
                  if (_isOnBreak && _isTelecallerUser())
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      color: const Color(0xFFD97706),
                      child: Row(
                        children: [
                          const Icon(Icons.coffee_rounded, color: Colors.white, size: 20),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Status: On Break (Inactive for 5 minutes)',
                                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                                Text(
                                  'New lead assignment is paused. Move mouse, scroll, or tap anywhere to resume active status.',
                                  style: TextStyle(color: Colors.white, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            onPressed: _onUserInteraction,
                            icon: const Icon(Icons.play_arrow_rounded, size: 16),
                            label: const Text('Resume Active'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: const Color(0xFFB45309),
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      physics: const NeverScrollableScrollPhysics(), // Disables swipe gesture conflicts / carousel effect
                      children: [
                        _buildLeadsTableTab(context, state, authState, isDark, cardBg, borderColor, textMuted, primaryGold),
                        _buildFollowUpsTab(context, state, isDark, cardBg, borderColor, textMuted, primaryGold),
                        _buildCallRecordingsTab(context, state, isDark, cardBg, borderColor, textMuted, primaryGold),
                        _buildPipelineTab(isDark, cardBg, borderColor, textMuted),
                      ],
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

  void _openFullScreenFocusMode() async {
    setState(() => _isFullScreenActive = true);
    final bloc = context.read<CrmLeadsBloc>();
    final auth = context.read<AuthBloc>();
    final repo = context.read<CrmRepository>();

    await Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        opaque: true,
        pageBuilder: (fullscreenContext, animation, secondaryAnimation) {
          return MultiBlocProvider(
            providers: [
              BlocProvider.value(value: bloc),
              BlocProvider.value(value: auth),
            ],
            child: RepositoryProvider.value(
              value: repo,
              child: _CrmPreSalesFullScreenStation(
                parentState: this,
              ),
            ),
          );
        },
      ),
    );
    if (mounted) {
      setState(() => _isFullScreenActive = false);
    }
  }

  // ---------------------------------------------------------------------------
  // TAB 1: Leads & Inquiries with Dynamic Columns & Telecaller Lock Rules
  // ---------------------------------------------------------------------------
  Widget _buildLeadsTableTab(
    BuildContext context,
    CrmLeadsState state,
    AuthState authState,
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color textMuted,
    Color primaryColor,
  ) {
    final projects = state.projects;
    final selectedProjectId = state.selectedProjectId;
    final campaigns = state.campaigns;
    final selectedCampaignId = state.selectedCampaignId;
    final columns = state.columns.where((c) {
      if (!c.isVisibleInTable || !c.isActive) return false;
      final k = c.columnKey.toLowerCase().replaceAll(' ', '_');
      return !['flow', 'lead_flow', 'source', 'lead_source', 'leadsource'].contains(k);
    }).toList();
    final leads = state.leads;
    final salesUsers = state.salesUsers;

    final currentUser = authState.user;
    final userRole = currentUser?.role.toUpperCase() ?? '';
    final userEmployeeId = currentUser?.employeeId;
    final userName = (currentUser?.name ?? '').toUpperCase();
    final userUsername = (currentUser?.username ?? '').toUpperCase();
    final isItAdminEmp1 = userEmployeeId == 1 &&
        (userRole.contains('ITADMIN') ||
         userRole.contains('ADMIN') ||
         userName.contains('ITADMIN') ||
         userUsername.contains('ITADMIN') ||
         userUsername == '1');
    final canTransfer = Permissions.canTransferLeads(authState.permissions, authState.user?.role);
    final roleCompact = userRole.replaceAll(RegExp(r'[\s_-]+'), '');
    final isAdmin = Permissions.isAdmin(authState.user?.role) ||
        isItAdminEmp1 ||
        const ['ADMIN', 'SUPERADMIN', 'SUPER_ADMIN', 'SYSTEMADMIN', 'SYSTEM_ADMIN', 'ITADMIN']
            .any((r) => userRole == r || roleCompact == r.replaceAll('_', ''));
    final canWrite = Permissions.canWriteCrmPreSales(authState.permissions, authState.user?.role);
    final repo = context.read<CrmRepository>();
    final isFinserve = repo.scope == 'NB_FINSERVE';

    final excelAssignedIds = state.settings?.excelAssignedTelecallerIds ?? [];
    final metaAssignedIds = state.settings?.webhookAssignedTelecallerIds ?? [];
    final googleAssignedIds = state.settings?.googleAssignedTelecallerIds ?? [];

    final isExcelAssigned = userEmployeeId != null && excelAssignedIds.contains(userEmployeeId);
    final isMetaAssigned = userEmployeeId != null && metaAssignedIds.contains(userEmployeeId);
    final isGoogleAssigned = userEmployeeId != null && googleAssignedIds.contains(userEmployeeId);
    final isAdsDesk = isMetaAssigned || isGoogleAssigned;

    final isOnlyExcel = !isAdmin && isExcelAssigned && !isAdsDesk;
    final isOnlyWebhook = !isAdmin && isAdsDesk && !isExcelAssigned;
    final effectiveFlow = isOnlyExcel ? 'EXCEL' : (isOnlyWebhook ? 'WEBHOOK' : state.leadFlowFilter);

    final filteredLeads = leads.where((l) {
      // Always keep the deep-linked lead visible (from notification).
      if (_focusLeadId != null && l.id == _focusLeadId) return true;
      if (l.scope != repo.scope) return false;
      if (selectedCampaignId != null && l.campaignId != selectedCampaignId) {
        return false;
      }
      // Waiting list is admin-only
      if (!isAdmin && l.isWaitingList) return false;
      if (state.statusFilter == 'WL') {
        if (!isAdmin) return false;
        return l.isWaitingList;
      }
      if (state.fromDate != null) {
        final start = DateTime(state.fromDate!.year, state.fromDate!.month, state.fromDate!.day);
        if (l.createdAt.isBefore(start)) return false;
      }
      if (state.toDate != null) {
        final end = DateTime(state.toDate!.year, state.toDate!.month, state.toDate!.day, 23, 59, 59, 999);
        if (l.createdAt.isAfter(end)) return false;
      }
      // Leads allocated to this employee must always be visible (notifications deep-link here).
      if (!isAdmin && userEmployeeId != null) {
        final personallyMine = l.assignedToId == userEmployeeId || l.telecallerId == userEmployeeId;
        if (personallyMine) return true;
        final campaignMine = l.campaignId != null &&
            state.campaigns.any(
              (c) => c.id == l.campaignId && c.assignedTelecallerIds.contains(userEmployeeId),
            );
        if (campaignMine) {
          if (effectiveFlow == 'ALL') return true;
          if (effectiveFlow == 'EXCEL') {
            return !l.isManual && (l.leadSource == 'EXCEL' || l.customFields['isExcelImport'] == true);
          }
          if (effectiveFlow == 'MANUAL') return l.isManual;
          if (effectiveFlow == 'WEBHOOK') {
            return !l.isManual &&
                (l.leadSource == 'WEBHOOK' || l.leadSource == 'META' || l.leadSource == 'GOOGLE');
          }
        return true;
        }
      }
      if (effectiveFlow == 'EXCEL') {
        return !l.isManual && (l.leadSource == 'EXCEL' || l.customFields['isExcelImport'] == true);
      } else if (effectiveFlow == 'MANUAL') {
        return l.isManual;
      } else if (effectiveFlow == 'WEBHOOK') {
        // Desk-scoped: Meta pool sees META+WEBHOOK; Google pool sees GOOGLE; both see both.
        if (!isAdmin && isAdsDesk) {
          final allowMeta = isMetaAssigned && (l.leadSource == 'META' || l.leadSource == 'WEBHOOK');
          final allowGoogle = isGoogleAssigned && l.leadSource == 'GOOGLE';
          return !l.isManual && (allowMeta || allowGoogle);
        }
        return (l.leadSource == 'WEBHOOK' || l.leadSource == 'META' || l.leadSource == 'GOOGLE') && !l.isManual;
      }
      return true;
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildPreSalesToolbarCard(
            context: context,
            state: state,
            isAdmin: isAdmin,
            canWrite: canWrite,
            userEmployeeId: userEmployeeId,
            isExcelAssigned: isExcelAssigned,
            isMetaAssigned: isMetaAssigned,
            isGoogleAssigned: isGoogleAssigned,
            isOnlyExcel: isOnlyExcel,
            isOnlyWebhook: isOnlyWebhook,
            effectiveFlow: effectiveFlow,
            leads: leads,
            filteredLeads: filteredLeads,
            salesUsers: salesUsers,
            isDark: isDark,
            cardBg: cardBg,
            borderColor: borderColor,
            textMuted: textMuted,
            primaryColor: primaryColor,
            isItAdminEmp1: isItAdminEmp1,
          ),
          const SizedBox(height: 12),
          if (isAdmin && _bulkTransferSelectedIds.isNotEmpty) ...[
          Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF6366F1).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.checklist_rounded, size: 18, color: Color(0xFF6366F1)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${_bulkTransferSelectedIds.length} lead${_bulkTransferSelectedIds.length == 1 ? '' : 's'} selected for bulk transfer',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF6366F1),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _bulkTransferSelectedIds.clear()),
                    child: const Text('Clear'),
                  ),
                  const SizedBox(width: 4),
                  FilledButton.icon(
                    onPressed: () => _showBulkTransferLeadsModal(
                      context,
                      filteredLeads
                          .where((l) => _bulkTransferSelectedIds.contains(l.id))
                          .toList(),
                      salesUsers,
                    ),
                    icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                    label: const Text('Transfer Selected'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF6366F1),
                      foregroundColor: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => _bulkDeleteSelectedLeads(context),
                    icon: const Icon(Icons.delete_outline_rounded, size: 16),
                    label: Text('Delete ${_bulkTransferSelectedIds.length}'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (isOnlyExcel) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF16A34A).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF16A34A).withValues(alpha: 0.3)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.table_chart_rounded, size: 18, color: Color(0xFF16A34A)),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Excel Leads Desk — You are assigned to handle Excel / Manual leads.',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF16A34A)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ] else if (isOnlyWebhook) ...[
            Builder(
              builder: (_) {
                final googleOnly = isGoogleAssigned && !isMetaAssigned;
                final metaOnly = isMetaAssigned && !isGoogleAssigned;
                final accent = googleOnly ? const Color(0xFFEA4335) : const Color(0xFF2563EB);
                final label = googleOnly
                    ? 'Google Ads Desk — You handle Google campaign leads.'
                    : metaOnly
                        ? 'Meta Ads Desk — You handle Meta / website webhook leads.'
                        : 'Ads Desk — You handle Meta and Google campaign leads.';
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: accent.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        googleOnly ? Icons.search_rounded : Icons.campaign_rounded,
                        size: 18,
                        color: accent,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: accent),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
          ],
          _buildLeadsTableAndPagination(
            context: context,
            filteredLeads: filteredLeads,
            columns: columns,
            salesUsers: salesUsers,
            isAdmin: isAdmin,
            canWrite: canWrite,
            canTransfer: canTransfer,
            isFinserve: isFinserve,
            userEmployeeId: userEmployeeId,
            isDark: isDark,
            cardBg: cardBg,
            borderColor: borderColor,
            textMuted: textMuted,
            primaryColor: primaryColor,
          ),
        ],
      ),
    );
  }


  Widget _buildPreSalesToolbarCard({
    required BuildContext context,
    required CrmLeadsState state,
    required bool isAdmin,
    required bool canWrite,
    required int? userEmployeeId,
    required bool isExcelAssigned,
    required bool isMetaAssigned,
    required bool isGoogleAssigned,
    required bool isOnlyExcel,
    required bool isOnlyWebhook,
    required String effectiveFlow,
    required List<CrmLead> leads,
    required List<CrmLead> filteredLeads,
    required List<CrmSalesUser> salesUsers,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color textMuted,
    required Color primaryColor,
    bool isItAdminEmp1 = false,
  }) {
    final projects = state.projects;
    final selectedProjectId = state.selectedProjectId;
    final campaigns = state.campaigns;
    final selectedCampaignId = state.selectedCampaignId;

    return Container(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
            ),
      clipBehavior: Clip.antiAlias,
            child: LayoutBuilder(
              builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 980;
          final waitingCount = leads.where((l) => l.isWaitingList).length;
          final fieldFill = isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF8FAFC);
          final fieldRadius = BorderRadius.circular(10);

          InputDecoration filterDecoration({required Widget prefixIcon, String? hint}) {
            return InputDecoration(
              prefixIcon: prefixIcon,
              hintText: hint,
              isDense: true,
              filled: true,
              fillColor: fieldFill,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              border: OutlineInputBorder(borderRadius: fieldRadius, borderSide: BorderSide(color: borderColor)),
              enabledBorder: OutlineInputBorder(borderRadius: fieldRadius, borderSide: BorderSide(color: borderColor)),
              focusedBorder: OutlineInputBorder(
                borderRadius: fieldRadius,
                borderSide: BorderSide(color: primaryColor, width: 1.4),
              ),
            );
          }

          ButtonStyle secondaryOutlineStyle() {
            return OutlinedButton.styleFrom(
              foregroundColor: isDark ? Colors.white70 : const Color(0xFF334155),
              side: BorderSide(color: borderColor),
              backgroundColor: isDark ? Colors.white.withValues(alpha: 0.03) : Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              visualDensity: VisualDensity.compact,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            );
          }

                Widget buildProjectSelector() {
                  final effectiveSelectedId = (selectedProjectId != null && projects.any((p) => p.id == selectedProjectId))
                      ? selectedProjectId
                      : 'ALL';

                  return NbDropdownButtonFormField<String>(
              key: ValueKey('project-$effectiveSelectedId-${projects.length}'),
                    isExpanded: true,
                    initialValue: effectiveSelectedId,
              decoration: filterDecoration(
                      prefixIcon: Icon(Icons.apartment_rounded, size: 18, color: primaryColor),
                hint: 'Project',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: 'ALL',
                        child: Text('All Projects', overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      ),
                      ...projects.map((p) => DropdownMenuItem(
                            value: p.id,
                            child: Text(
                              p.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                            ),
                          )),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        final newProjId = val == 'ALL' ? null : val;
                        context.read<CrmLeadsBloc>().add(CrmLeadsProjectSelected(newProjId));
                      }
                    },
                  );
                }

                Widget buildCampaignSelector() {
                  const allValue = 'ALL';
                  final hasValidSelection = selectedCampaignId != null &&
                      campaigns.any((c) => c.id == selectedCampaignId);
                  final effectiveSelectedId =
                      hasValidSelection ? selectedCampaignId : allValue;

                  return NbDropdownButtonFormField<String>(
              key: ValueKey('campaign-$effectiveSelectedId-${campaigns.length}'),
                    isExpanded: true,
                    initialValue: effectiveSelectedId,
              decoration: filterDecoration(
                      prefixIcon: Icon(Icons.campaign_rounded, size: 18, color: primaryColor),
                hint: 'Campaign',
                    ),
                    items: [
                      DropdownMenuItem(
                        value: allValue,
                        child: Text(
                    campaigns.isEmpty ? '0 Campaigns' : 'All Campaigns (${campaigns.length})',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                      ),
                      ...campaigns.map((c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(
                        c.binLeadsCount > 0
                            ? '${c.name} (${c.activeLeadsCount} active · ${c.totalLeadsCount} tot)'
                            : '${c.name} (${c.leadsCount})',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                            ),
                          )),
                    ],
                    onChanged: (val) {
                      if (val == null) return;
                      final newCampId = val == allValue ? null : val;
                      context.read<CrmLeadsBloc>().add(CrmLeadsCampaignSelected(newCampId));
                    },
                  );
                }

                Widget buildSearchField() {
                  return TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                prefixIcon: Icon(Icons.search_rounded, size: 18, color: textMuted),
                      hintText: 'Search name or phone...',
                hintStyle: TextStyle(fontSize: 13, color: textMuted),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 16),
                        onPressed: () {
                          _searchController.clear();
                          context.read<CrmLeadsBloc>().add(const CrmLeadsSearchChanged(''));
                          setState(() {});
                        },
                      )
                    : null,
                      isDense: true,
                filled: true,
                fillColor: fieldFill,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                border: OutlineInputBorder(borderRadius: fieldRadius, borderSide: BorderSide(color: borderColor)),
                enabledBorder: OutlineInputBorder(borderRadius: fieldRadius, borderSide: BorderSide(color: borderColor)),
                focusedBorder: OutlineInputBorder(
                  borderRadius: fieldRadius,
                  borderSide: BorderSide(color: primaryColor, width: 1.4),
                ),
                    ),
                    onChanged: (val) {
                      context.read<CrmLeadsBloc>().add(CrmLeadsSearchChanged(val.trim()));
                setState(() {});
                    },
                  );
                }

                Widget buildStatusFilter() {
            final statusValue =
                (!isAdmin && state.statusFilter == 'WL') ? 'ALL' : state.statusFilter;
                  return NbDropdownButtonFormField<String>(
                    isExpanded: true,
              initialValue: statusValue,
                    dropdownColor: isDark ? const Color(0xFF1E1B18) : Colors.white,
              decoration: filterDecoration(
                prefixIcon: Icon(Icons.filter_list_rounded, size: 18, color: primaryColor),
                hint: 'Status',
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'ALL',
                  child: Text('All Statuses', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: isDark ? Colors.white : const Color(0xFF1E293B))),
                      ),
                if (isAdmin)
                      DropdownMenuItem(
                        value: 'WL',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFFD97706), shape: BoxShape.circle)),
                        const SizedBox(width: 6),
                        Text('Waiting List (WL)', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309))),
                          ],
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'NOT_STARTED',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 8, height: 8, decoration: BoxDecoration(color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B), shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Text('Not started', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white : const Color(0xFF1E293B))),
                          ],
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'CNR',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFFF59E0B), shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Text('CNR', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white : const Color(0xFF1E293B))),
                          ],
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'ASSIGNED',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFF6366F1), shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Text('Assigned', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white : const Color(0xFF1E293B))),
                          ],
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'SCHEDULED_VISIT',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFF2563EB), shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Text('Scheduled Visit', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white : const Color(0xFF1E293B))),
                          ],
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'SITE_VISIT_DONE',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFF10B981), shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Text('Site Done', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white : const Color(0xFF1E293B))),
                          ],
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'NOT_INTERESTED',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFFEF4444), shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Text('Not interested', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white : const Color(0xFF1E293B))),
                          ],
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'FOLLOW_UP',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 8, height: 8, decoration: BoxDecoration(color: isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C), shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Text('Follow up', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white : const Color(0xFF1E293B))),
                          ],
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'INTERESTED',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 8, height: 8, decoration: BoxDecoration(color: isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A), shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Text('Interested', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white : const Color(0xFF1E293B))),
                          ],
                        ),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        context.read<CrmLeadsBloc>().add(CrmLeadsStatusFilterChanged(val));
                      }
                    },
                  );
                }

                Widget buildDateFilterBar() {
                  final hasDateFilter = state.fromDate != null || state.toDate != null;
                  final dateFormat = DateFormat('dd MMM yyyy');

                  String dateRangeLabel;
                  if (state.fromDate != null && state.toDate != null) {
                    if (DateUtils.isSameDay(state.fromDate!, state.toDate!)) {
                      dateRangeLabel = dateFormat.format(state.fromDate!);
                    } else {
                      dateRangeLabel = '${dateFormat.format(state.fromDate!)} - ${dateFormat.format(state.toDate!)}';
                    }
                  } else if (state.fromDate != null) {
                    dateRangeLabel = 'From ${dateFormat.format(state.fromDate!)}';
                  } else if (state.toDate != null) {
                    dateRangeLabel = 'Until ${dateFormat.format(state.toDate!)}';
                  } else {
                    dateRangeLabel = 'Custom Dates';
                  }

                  void setPreset(String preset) {
                    final now = DateTime.now();
                    DateTime? from;
                    DateTime? to;
                    if (preset == 'today') {
                      from = DateTime(now.year, now.month, now.day);
                      to = DateTime(now.year, now.month, now.day);
                    } else if (preset == 'yesterday') {
                      final y = now.subtract(const Duration(days: 1));
                      from = DateTime(y.year, y.month, y.day);
                      to = DateTime(y.year, y.month, y.day);
                    } else if (preset == 'this_week') {
                      final startOfWeek = now.subtract(Duration(days: now.weekday - 1));
                      from = DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day);
                      to = DateTime(now.year, now.month, now.day);
                    } else if (preset == 'this_month') {
                      from = DateTime(now.year, now.month, 1);
                      to = DateTime(now.year, now.month, now.day);
                    } else if (preset == 'all') {
                      from = null;
                      to = null;
                    }
                    context.read<CrmLeadsBloc>().add(CrmLeadsDateFilterChanged(
                      fromDate: from,
                      toDate: to,
                      datePreset: preset,
                    ));
                  }

                  Future<void> pickCustomRange() async {
                    final bloc = context.read<CrmLeadsBloc>();
                    final initialRange = (state.fromDate != null && state.toDate != null)
                        ? DateTimeRange(start: state.fromDate!, end: state.toDate!)
                        : DateTimeRange(
                            start: DateTime.now().subtract(const Duration(days: 7)),
                            end: DateTime.now(),
                          );
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                      initialDateRange: initialRange,
                      builder: (ctx, child) {
                        return Theme(
                          data: Theme.of(ctx).copyWith(
                            colorScheme: Theme.of(ctx).colorScheme.copyWith(
                              primary: primaryColor,
                              onPrimary: Colors.white,
                            ),
                          ),
                          child: child!,
                        );
                      },
                    );
                    if (picked != null) {
                      bloc.add(CrmLeadsDateFilterChanged(
                        fromDate: picked.start,
                        toDate: picked.end,
                        datePreset: 'custom',
                      ));
                    }
                  }

                  Widget presetChip(String label, bool isSelected, VoidCallback onTap) {
                    return InkWell(
                      onTap: onTap,
                borderRadius: BorderRadius.circular(20),
                      child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? primaryColor
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSelected
                          ? primaryColor
                          : (isDark ? Colors.white24 : const Color(0xFFCBD5E1)),
                    ),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 11,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                            color: isSelected
                                ? Colors.white
                                : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569)),
                          ),
                        ),
                      ),
                    );
                  }

            return Wrap(
              spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                    Icon(Icons.calendar_month_rounded, size: 14, color: hasDateFilter ? primaryColor : textMuted),
                    const SizedBox(width: 4),
                            Text(
                      'Date',
                              style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                                color: hasDateFilter ? primaryColor : (isDark ? Colors.white70 : const Color(0xFF334155)),
                              ),
                            ),
                          ],
                        ),
                        presetChip('All', state.datePreset == 'all' && !hasDateFilter, () => setPreset('all')),
                        presetChip('Today', state.datePreset == 'today', () => setPreset('today')),
                        presetChip('Yesterday', state.datePreset == 'yesterday', () => setPreset('yesterday')),
                        presetChip('This Week', state.datePreset == 'this_week', () => setPreset('this_week')),
                        presetChip('This Month', state.datePreset == 'this_month', () => setPreset('this_month')),
                        InkWell(
                          onTap: pickCustomRange,
                  borderRadius: BorderRadius.circular(20),
                          child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: state.datePreset == 'custom' || hasDateFilter
                          ? primaryColor.withValues(alpha: 0.12)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: state.datePreset == 'custom' || hasDateFilter
                                    ? primaryColor
                            : (isDark ? Colors.white24 : const Color(0xFFCBD5E1)),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                        Icon(Icons.date_range_rounded, size: 12, color: hasDateFilter ? primaryColor : textMuted),
                        const SizedBox(width: 4),
                                Text(
                                  dateRangeLabel,
                                  style: TextStyle(
                            fontSize: 11,
                            fontWeight: hasDateFilter ? FontWeight.w700 : FontWeight.w500,
                                    color: hasDateFilter ? primaryColor : (isDark ? Colors.white : const Color(0xFF1E293B)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (hasDateFilter)
                          IconButton(
                    tooltip: 'Clear date filter',
                    icon: const Icon(Icons.close_rounded, size: 15),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                            onPressed: () => setPreset('all'),
                          ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                    color: (hasDateFilter ? primaryColor : const Color(0xFF64748B)).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                    '${filteredLeads.length} leads',
                            style: TextStyle(
                              fontSize: 11,
                      fontWeight: FontWeight.w700,
                              color: hasDateFilter ? primaryColor : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
                            ),
                          ),
                        ),
                      ],
                  );
                }

          Widget buildActionsRow() {
                  if (!canWrite) return const SizedBox.shrink();
            return Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                if (isAdmin && !isOnlyWebhook)
                  OutlinedButton.icon(
                                  onPressed: () => _handleExcelImport(context),
                    icon: const Icon(Icons.upload_file_rounded, size: 15),
                    label: const Text('Import', style: TextStyle(fontSize: 12)),
                    style: secondaryOutlineStyle(),
                  ),
                if (isAdmin)
                  OutlinedButton.icon(
                    onPressed: () => _handleExportExcel(context, filteredLeads, state),
                    icon: const Icon(Icons.file_download_outlined, size: 15),
                    label: const Text('Export', style: TextStyle(fontSize: 12)),
                    style: secondaryOutlineStyle(),
                  ),
                if (isAdmin)
                  OutlinedButton.icon(
                    onPressed: () => _handleDistributeLeads(context),
                    icon: const Icon(Icons.bolt_rounded, size: 15),
                    label: Text('Distribute ($waitingCount)', style: const TextStyle(fontSize: 12)),
                    style: secondaryOutlineStyle(),
                  ),
                PopupMenuButton<String>(
                  tooltip: 'More actions',
                  offset: const Offset(0, 38),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  onSelected: (value) {
                    if (value == 'headers') {
                      _showManageHeadersDialog(context, primaryColor);
                    } else if (value == 'merge') {
                      _showMergeColumnsDialog(context, primaryColor);
                    } else if (value == 'clean') {
                      _handleCleanCrmData(context);
                    } else if (value == 'revert_excel') {
                      _showRevertExcelImportDialog(context);
                    }
                  },
                  itemBuilder: (ctx) => [
                    const PopupMenuItem(
                      value: 'headers',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.view_column_rounded, size: 20, color: Color(0xFF0284C7)),
                        title: Text('Manage Headers / Columns'),
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'merge',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.call_merge_rounded, size: 20),
                        title: Text('Merge Columns'),
                      ),
                    ),
                    if (isAdmin)
                      const PopupMenuItem(
                        value: 'revert_excel',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.undo_rounded, size: 20, color: Color(0xFFEA580C)),
                          title: Text('Revert Excel Upload'),
                        ),
                      ),
                    if (isItAdminEmp1)
                      const PopupMenuItem(
                        value: 'clean',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.delete_sweep_rounded, size: 20, color: Color(0xFFDC2626)),
                          title: Text('Clean CRM Data', style: TextStyle(color: Color(0xFFDC2626))),
                              ),
                            ),
                          ],
                  child: Container(
                    height: 36,
                    width: 36,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: borderColor),
                      color: isDark ? Colors.white.withValues(alpha: 0.03) : Colors.white,
                    ),
                    child: Icon(Icons.more_horiz_rounded, size: 18, color: isDark ? Colors.white70 : const Color(0xFF475569)),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _showAddLeadDialog(context, state.columns),
                  icon: const Icon(Icons.person_add_rounded, size: 15),
                  label: const Text('Add Lead', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  style: FilledButton.styleFrom(
                    backgroundColor: primaryColor,
                                foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    visualDensity: VisualDensity.compact,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                      ],
                    );
                  }

          Widget buildLeadFlowChips() {
            return Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                    Icon(Icons.alt_route_rounded, size: 15, color: primaryColor),
                    const SizedBox(width: 4),
                    Text(
                      'Flow',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white70 : const Color(0xFF475569),
                      ),
                    ),
                  ],
                ),
                if (!isOnlyExcel && !isOnlyWebhook)
                  ChoiceChip(
                    label: Text('All (${leads.length})'),
                    selected: effectiveFlow == 'ALL',
                    selectedColor: primaryColor.withValues(alpha: 0.18),
                    side: BorderSide(
                      color: effectiveFlow == 'ALL' ? primaryColor : borderColor,
                    ),
                    labelStyle: TextStyle(
                      fontSize: 11,
                      fontWeight: effectiveFlow == 'ALL' ? FontWeight.w700 : FontWeight.w500,
                      color: effectiveFlow == 'ALL'
                          ? primaryColor
                          : (isDark ? Colors.white70 : const Color(0xFF334155)),
                    ),
                    onSelected: (val) {
                      if (val) {
                        _selectLeadFlow(
                          context,
                          state,
                          'ALL',
                          isAdmin: isAdmin,
                          userEmployeeId: userEmployeeId,
                          isExcelAssigned: isExcelAssigned,
                          isMetaAssigned: isMetaAssigned,
                          isGoogleAssigned: isGoogleAssigned,
                        );
                      }
                    },
                  ),
                if (!isOnlyWebhook)
                  ChoiceChip(
                    avatar: Icon(
                      Icons.table_chart_rounded,
                      size: 13,
                      color: effectiveFlow == 'EXCEL' ? primaryColor : const Color(0xFF16A34A),
                    ),
                    label: Text('Excel (${leads.where(isExcelLead).length})'),
                    selected: effectiveFlow == 'EXCEL',
                    selectedColor: primaryColor.withValues(alpha: 0.18),
                    side: BorderSide(
                      color: effectiveFlow == 'EXCEL' ? primaryColor : borderColor,
                    ),
                    labelStyle: TextStyle(
                      fontSize: 11,
                      fontWeight: effectiveFlow == 'EXCEL' ? FontWeight.w700 : FontWeight.w500,
                      color: effectiveFlow == 'EXCEL'
                          ? primaryColor
                          : (isDark ? Colors.white70 : const Color(0xFF334155)),
                    ),
                    onSelected: (val) {
                      if (val) {
                        _selectLeadFlow(
                          context,
                          state,
                          'EXCEL',
                          isAdmin: isAdmin,
                          userEmployeeId: userEmployeeId,
                          isExcelAssigned: isExcelAssigned,
                          isMetaAssigned: isMetaAssigned,
                          isGoogleAssigned: isGoogleAssigned,
                        );
                      }
                    },
                  ),
                if (!isOnlyWebhook)
                  ChoiceChip(
                    avatar: Icon(
                      Icons.edit_note_rounded,
                      size: 13,
                      color: effectiveFlow == 'MANUAL' ? primaryColor : const Color(0xFF8B5CF6),
                    ),
                    label: Text('Manual (${leads.where((l) => l.isManual).length})'),
                    selected: effectiveFlow == 'MANUAL',
                    selectedColor: primaryColor.withValues(alpha: 0.18),
                    side: BorderSide(
                      color: effectiveFlow == 'MANUAL' ? primaryColor : borderColor,
                    ),
                    labelStyle: TextStyle(
                      fontSize: 11,
                      fontWeight: effectiveFlow == 'MANUAL' ? FontWeight.w700 : FontWeight.w500,
                      color: effectiveFlow == 'MANUAL'
                          ? primaryColor
                          : (isDark ? Colors.white70 : const Color(0xFF334155)),
                    ),
                    onSelected: (val) {
                      if (val) {
                        _selectLeadFlow(
                          context,
                          state,
                          'MANUAL',
                          isAdmin: isAdmin,
                          userEmployeeId: userEmployeeId,
                          isExcelAssigned: isExcelAssigned,
                          isMetaAssigned: isMetaAssigned,
                          isGoogleAssigned: isGoogleAssigned,
                        );
                      }
                    },
                  ),
                if (!isOnlyExcel)
                  ChoiceChip(
                    avatar: Icon(
                      Icons.campaign_rounded,
                      size: 13,
                      color: effectiveFlow == 'WEBHOOK' ? primaryColor : const Color(0xFF0891B2),
                    ),
                    label: Text('Ads (${leads.where(isAdsLead).length})'),
                    selected: effectiveFlow == 'WEBHOOK',
                    selectedColor: primaryColor.withValues(alpha: 0.18),
                    side: BorderSide(
                      color: effectiveFlow == 'WEBHOOK' ? primaryColor : borderColor,
                    ),
                    labelStyle: TextStyle(
                      fontSize: 11,
                      fontWeight: effectiveFlow == 'WEBHOOK' ? FontWeight.w700 : FontWeight.w500,
                      color: effectiveFlow == 'WEBHOOK'
                          ? primaryColor
                          : (isDark ? Colors.white70 : const Color(0xFF334155)),
                    ),
                    onSelected: (val) {
                      if (val) {
                        _selectLeadFlow(
                          context,
                          state,
                          'WEBHOOK',
                          isAdmin: isAdmin,
                          userEmployeeId: userEmployeeId,
                          isExcelAssigned: isExcelAssigned,
                          isMetaAssigned: isMetaAssigned,
                          isGoogleAssigned: isGoogleAssigned,
                        );
                      }
                    },
                  ),
                if (isAdmin)
                  ChoiceChip(
                    avatar: Icon(
                      Icons.hourglass_top_rounded,
                      size: 13,
                      color: state.statusFilter == 'WL' ? primaryColor : const Color(0xFFD97706),
                    ),
                    label: Text('Waiting (${leads.where((l) => l.isWaitingList).length})'),
                    selected: state.statusFilter == 'WL',
                    selectedColor: primaryColor.withValues(alpha: 0.18),
                    side: BorderSide(
                      color: state.statusFilter == 'WL' ? primaryColor : borderColor,
                    ),
                    labelStyle: TextStyle(
                      fontSize: 11,
                      fontWeight: state.statusFilter == 'WL' ? FontWeight.w700 : FontWeight.w500,
                      color: state.statusFilter == 'WL'
                          ? primaryColor
                          : (isDark ? Colors.white70 : const Color(0xFF334155)),
                    ),
                    onSelected: (val) {
                      context.read<CrmLeadsBloc>().add(CrmLeadsStatusFilterChanged(val ? 'WL' : 'ALL'));
                    },
                  ),
                    ],
                  );
                }

          Widget buildViewModeToggle() {
            final isMobileScreen = MediaQuery.sizeOf(context).width < 700;
            final isCard = isMobileScreen
                ? (_cardViewPreference ?? true)
                : (_cardViewPreference ?? false);
            return Tooltip(
              message: isCard ? 'Switch to Table View' : 'Switch to Cards View',
              child: OutlinedButton.icon(
                onPressed: () {
                  setState(() {
                    _cardViewPreference = !isCard;
                  });
                },
                icon: Icon(isCard ? Icons.table_chart_rounded : Icons.view_agenda_rounded, size: 16),
                label: Text(isCard ? 'Table' : 'Cards', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                style: secondaryOutlineStyle(),
              ),
            );
          }

          Widget buildFullScreenButton() {
            return Tooltip(
              message: 'Enter Full Screen Focus Mode (Dialer & Leads Table only)',
              child: OutlinedButton.icon(
                onPressed: _openFullScreenFocusMode,
                icon: const Icon(Icons.fullscreen_rounded, size: 16),
                label: const Text('Full Screen', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: primaryColor,
                  side: BorderSide(color: primaryColor.withValues(alpha: 0.5)),
                  backgroundColor: primaryColor.withValues(alpha: 0.06),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  visualDensity: VisualDensity.compact,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            );
          }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                child: isNarrow
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                          Row(
                            children: [
                              Expanded(child: buildSearchField()),
                              const SizedBox(width: 8),
                              buildViewModeToggle(),
                              const SizedBox(width: 8),
                              buildFullScreenButton(),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                children: [
                              Expanded(child: buildProjectSelector()),
                              const SizedBox(width: 8),
                              Expanded(child: buildCampaignSelector()),
                            ],
                          ),
                          if (canWrite) ...[
                            const SizedBox(height: 8),
                            buildActionsRow(),
                          ],
                        ],
                      )
                    : Row(
                children: [
                          Expanded(flex: 3, child: buildSearchField()),
                          const SizedBox(width: 8),
                          Expanded(flex: 2, child: buildProjectSelector()),
                          const SizedBox(width: 8),
                          Expanded(flex: 2, child: buildCampaignSelector()),
                          const SizedBox(width: 10),
                          if (canWrite) buildActionsRow(),
                          const SizedBox(width: 8),
                          buildViewModeToggle(),
                          const SizedBox(width: 8),
                          buildFullScreenButton(),
                        ],
                      ),
              ),
              Divider(height: 1, thickness: 1, color: borderColor.withValues(alpha: 0.6)),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                children: [
                    buildLeadFlowChips(),
                    SizedBox(
                      width: 155,
                      child: buildStatusFilter(),
                    ),
                    buildDateFilterBar(),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }


  Widget _buildLeadsTableAndPagination({
    required BuildContext context,
    required List<CrmLead> filteredLeads,
    required List<CrmColumnConfig> columns,
    required List<CrmSalesUser> salesUsers,
    required bool isAdmin,
    required bool canWrite,
    required bool canTransfer,
    required bool isFinserve,
    required int? userEmployeeId,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color textMuted,
    required Color primaryColor,
    ScrollController? horizontalController,
    VoidCallback? onStateUpdated,
    bool? isCardView,
  }) {
    final authState = context.read<AuthBloc>().state;
    final state = context.read<CrmLeadsBloc>().state;
    if (state.status.isLoading && filteredLeads.isEmpty) {
      return const Center(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFFC5A059)),
              ),
      );
    }
    if (state.status.isFailure && filteredLeads.isEmpty) {
      return Center(
        child: Text('Error loading leads: ${state.errorMessage}', style: const TextStyle(color: Colors.red)),
      );
    }
    if (filteredLeads.isEmpty) {
      return Container(
              width: double.infinity,
              padding: const EdgeInsets.all(40),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor),
              ),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.assignment_late_outlined, size: 48, color: textMuted),
                    const SizedBox(height: 12),
              Text(
                'No Pre-Sales Leads Found in this Flow',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : const Color(0xFF1E293B),
                ),
              ),
                    const SizedBox(height: 6),
              Text(
                'Try clearing filters or adding new leads.',
                style: TextStyle(fontSize: 13, color: textMuted),
              ),
                  ],
                ),
              ),
      );
    }

    final totalPages = (filteredLeads.length / _leadsPageSize).ceil().clamp(1, 999999);
    if (_leadsPage >= totalPages) _leadsPage = totalPages - 1;

    final isMobile = MediaQuery.sizeOf(context).width < 700;
    final effectiveIsCardView = isCardView ??
        (isMobile ? (_cardViewPreference ?? true) : (_cardViewPreference ?? false));

    if (effectiveIsCardView) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildLeadsCardList(
            context: context,
            filteredLeads: filteredLeads,
            columns: columns,
            salesUsers: salesUsers,
            isAdmin: isAdmin,
            canWrite: canWrite,
            canTransfer: canTransfer,
            isFinserve: isFinserve,
            userEmployeeId: userEmployeeId,
            isDark: isDark,
            cardBg: cardBg,
            borderColor: borderColor,
            textMuted: textMuted,
            primaryColor: primaryColor,
            onStateUpdated: onStateUpdated,
          ),
          const SizedBox(height: 10),
          _buildLeadsPaginationBar(
            total: filteredLeads.length,
            isDark: isDark,
            borderColor: borderColor,
            cardBg: cardBg,
            textMuted: textMuted,
            primaryColor: primaryColor,
            onPageChanged: onStateUpdated,
          ),
        ],
      );
    }

    final scrollCtrl = horizontalController ?? _horizontalScrollController;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
            RepaintBoundary(
              child: Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderColor),
                ),
                child: Scrollbar(
                  controller: scrollCtrl,
                  thumbVisibility: true,
                  trackVisibility: true,
                  child: SingleChildScrollView(
                    controller: scrollCtrl,
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      headingRowColor: WidgetStateProperty.all(
                        isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF1F5F9),
                      ),
                      horizontalMargin: 16,
                      columnSpacing: 20,
                      dataRowMinHeight: 48,
                      dataRowMaxHeight: 66,
                      columns: [
                        if (isAdmin)
                          DataColumn(
                            label: Checkbox(
                              tristate: true,
                              value: filteredLeads.isEmpty
                                  ? false
                                  : (filteredLeads.every((l) => _bulkTransferSelectedIds.contains(l.id))
                                      ? true
                                      : (filteredLeads.any((l) => _bulkTransferSelectedIds.contains(l.id))
                                          ? null
                                          : false)),
                              onChanged: (val) {
                                setState(() {
                                  if (val == true) {
                                    _bulkTransferSelectedIds.addAll(filteredLeads.map((l) => l.id));
                                  } else {
                                    for (final l in filteredLeads) {
                                      _bulkTransferSelectedIds.remove(l.id);
                                    }
                                  }
                                });
                              },
                            ),
                          ),
                        const DataColumn(label: Text('#', style: TextStyle(fontWeight: FontWeight.bold))),
                        const DataColumn(label: Text('Flow', style: TextStyle(fontWeight: FontWeight.bold))),
                        const DataColumn(label: Text('Source', style: TextStyle(fontWeight: FontWeight.bold))),
                        const DataColumn(
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.calendar_today_rounded, size: 14),
                              SizedBox(width: 4),
                              Text('Date Added', style: TextStyle(fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                        const DataColumn(
                          label: Row(
                            children: [
                              Icon(Icons.phone_in_talk_rounded, size: 16, color: Color(0xFF16A34A)),
                              SizedBox(width: 6),
                              Text('Call', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF16A34A))),
                            ],
                          ),
                        ),
                        const DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('Allocated To', style: TextStyle(fontWeight: FontWeight.bold)),
                              const SizedBox(width: 4),
                              Tooltip(
                                message: 'Allocated To: Telecaller responsible for calling, qualification, and follow-ups. Click transfer button to re-allocate.',
                                child: Icon(Icons.info_outline_rounded, size: 15, color: textMuted),
                              ),
                            ],
                          ),
                        ),
                        DataColumn(
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(isFinserve ? 'Assigned Manager' : 'Assigned To', style: const TextStyle(fontWeight: FontWeight.bold)),
                              const SizedBox(width: 4),
                              Tooltip(
                                message: isFinserve
                                    ? 'Assigned Manager: Loan Officer / Sales Manager assigned for branch meeting, document processing, and closing.'
                                    : 'Assigned To: Sales Representative assigned by Visitor Desk when visitor visits site.',
                                child: Icon(Icons.info_outline_rounded, size: 15, color: textMuted),
                              ),
                            ],
                          ),
                        ),
                        ...columns.map((c) {
                          String labelText = c.label;
                          if (isFinserve) {
                            final lower = c.label.toLowerCase();
                            final keyLower = c.columnKey.toLowerCase();
                            if (lower.contains('requirement') || lower.contains('project') || keyLower.contains('loan')) {
                              labelText = 'Type of Loan';
                            } else if (lower == 'budget' || keyLower == 'budget') {
                              labelText = 'Amount';
                            }
                          }
                          return DataColumn(label: Text(labelText, style: const TextStyle(fontWeight: FontWeight.bold)));
                        }),
                        const DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.bold))),
                      ],
                      rows: List.generate(() {
                        final totalPages =
                            (filteredLeads.length / _leadsPageSize).ceil().clamp(1, 999999);
                        final page = _leadsPage.clamp(0, totalPages - 1);
                        final start = page * _leadsPageSize;
                        final end = (start + _leadsPageSize).clamp(0, filteredLeads.length);
                        return end > start ? end - start : 0;
                      }(), (index) {
                        final pageStart = _leadsPage * _leadsPageSize;
                        final lead = filteredLeads[pageStart + index];
                        final displayIndex = pageStart + index;

                        // Telecaller Limitation:
                        // Once a sales representative is assigned (assignedToId != null),
                        // telecallers can SEE the lead in their table, but the lead is strictly BLOCKED for telecallers
                        // (no editing, no status change, no transfer, no telecalling).
                        // Only Admins or the assigned Sales Representative themselves can alter the lead.
                        final isAssignedToSales = lead.assignedToId != null;
                        final isAssignedSalesRep = userEmployeeId != null && userEmployeeId == lead.assignedToId;
                        final isBooked = lead.status == CrmStatus.bookingConfirmed || lead.proposals.any((p) => p.isBooked);
                        final isBlockedForTelecaller = (isAssignedToSales && !isAdmin && !isAssignedSalesRep) || isBooked;
                        final canAlterLead = canWrite && !isBlockedForTelecaller && !isBooked;

                        final isBulkSelected = _bulkTransferSelectedIds.contains(lead.id);
                        final isFocusLead = _focusLeadId != null && lead.id == _focusLeadId;
                        return DataRow(
                          color: isFocusLead
                              ? WidgetStateProperty.all(
                                  const Color(0xFF0EA5E9).withValues(alpha: isDark ? 0.22 : 0.12),
                                )
                              : isAdmin && isBulkSelected
                              ? WidgetStateProperty.all(
                                  const Color(0xFF6366F1).withValues(alpha: isDark ? 0.12 : 0.06),
                                )
                              : null,
                          cells: [
                            if (isAdmin)
                              DataCell(
                                Checkbox(
                                  value: isBulkSelected,
                                  onChanged: (val) {
                                    setState(() {
                                      if (val == true) {
                                        _bulkTransferSelectedIds.add(lead.id);
                                      } else {
                                        _bulkTransferSelectedIds.remove(lead.id);
                                      }
                                    });
                                  },
                                ),
                              ),
                            DataCell(Text('${displayIndex + 1}')),
                            DataCell(
                              (!lead.isManual && lead.leadSource == 'META')
                                  ? Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF2563EB).withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text('⚡ Meta', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF2563EB))),
                                    )
                                  : (!lead.isManual && lead.leadSource == 'GOOGLE')
                                      ? Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFEA4335).withValues(alpha: 0.12),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: const Text('🔍 Google', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFEA4335))),
                                    )
                                  : (!lead.isManual && lead.leadSource == 'WEBHOOK')
                                      ? Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF0891B2).withValues(alpha: 0.12),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: const Text('⚡ Webhook', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF0891B2))),
                                        )
                                      : (!lead.isManual && (lead.leadSource == 'EXCEL' || lead.leadSource == null || lead.customFields['isExcelImport'] == true))
                                          ? Tooltip(
                                              message: lead.createdByName != null && lead.createdByName!.trim().isNotEmpty
                                                  ? 'Excel import by ${lead.createdByName}'
                                                  : 'Imported from Excel',
                                              child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF16A34A).withValues(alpha: 0.12),
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                                child: Column(
                                                  mainAxisSize: MainAxisSize.min,
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    const Text('📊 Excel', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF16A34A))),
                                                    if (lead.createdByName != null && lead.createdByName!.trim().isNotEmpty) ...[
                                                      const SizedBox(height: 2),
                                                      Text(
                                                        'by ${lead.createdByName!.trim()}',
                                                        style: TextStyle(
                                                          fontSize: 10,
                                                          fontWeight: FontWeight.w600,
                                                          color: isDark ? const Color(0xFF86EFAC) : const Color(0xFF15803D),
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                            )
                                          : Tooltip(
                                              message: lead.createdByName != null && lead.createdByName!.isNotEmpty
                                                  ? 'Manually added by ${lead.createdByName}'
                                                  : 'Manually added lead',
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF8B5CF6).withValues(alpha: 0.12),
                                                  borderRadius: BorderRadius.circular(6),
                                                  border: Border.all(color: const Color(0xFF8B5CF6).withValues(alpha: 0.3)),
                                                ),
                                                child: Column(
                                                  mainAxisSize: MainAxisSize.min,
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    const Row(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        Text('✍️ Manual', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF8B5CF6))),
                                                      ],
                                                    ),
                                                    if (lead.createdByName != null && lead.createdByName!.trim().isNotEmpty) ...[
                                                      const SizedBox(height: 2),
                                                      Text(
                                                        lead.createdByName!.trim(),
                                                        style: TextStyle(
                                                          fontSize: 10,
                                                          fontWeight: FontWeight.w600,
                                                          color: isDark ? const Color(0xFFC4B5FD) : const Color(0xFF6D28D9),
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                            ),
                            ),

                            // Source Column (Business Acquisition Source)
                            DataCell(
                              Builder(
                                builder: (context) {
                                  final cpName = lead.channelPartnerName ?? lead.customFields['channelPartnerName']?.toString();
                                  final refName = lead.referenceName ?? lead.customFields['referenceName']?.toString();
                                  final refType = lead.referenceType ?? lead.customFields['referenceType']?.toString() ?? 'Ref';
                                  final explicitSource = lead.customFields['Source']?.toString() ??
                                      lead.customFields['source']?.toString() ??
                                      lead.customFields['lead_source_type']?.toString() ??
                                      lead.customFields['leadSource']?.toString() ??
                                      lead.customFields['lead_source']?.toString();

                                  if (cpName != null && cpName.trim().isNotEmpty) {
                                    return Wrap(
                                      spacing: 4,
                                      runSpacing: 4,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        Tooltip(
                                          message: 'Channel Partner: $cpName',
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              '🤝 CP: $cpName',
                                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFD97706)),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ),
                                        if (lead.isDuplicateLead)
                                          _buildDuplicateBadgeWithAction(context, lead),
                                        if (lead.isTransferredLead)
                                          _buildTransferredBadge(),
                                      ],
                                    );
                                  }
                                  if (lead.isDuplicateLead || lead.isTransferredLead) {
                                    return Wrap(
                                      spacing: 4,
                                      runSpacing: 4,
                                      children: [
                                        if (lead.isDuplicateLead) _buildDuplicateBadgeWithAction(context, lead),
                                        if (lead.isTransferredLead) _buildTransferredBadge(),
                                      ],
                                    );
                                  }
                                  if (refName != null && refName.trim().isNotEmpty) {
                                    return Tooltip(
                                      message: '$refType Reference: $refName',
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFEC4899).withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          '👥 $refType: $refName',
                                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFDB2777)),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    );
                                  }
                                  final displaySource = (explicitSource != null &&
                                          explicitSource.trim().isNotEmpty &&
                                          !['MANUAL', 'EXCEL', 'WEBHOOK', 'META', 'GOOGLE'].contains(explicitSource.trim().toUpperCase()))
                                      ? explicitSource.trim()
                                      : (lead.isManual
                                          ? 'Walk IN'
                                          : (lead.leadSource == 'META'
                                              ? 'Meta Ads'
                                              : (lead.leadSource == 'GOOGLE'
                                                  ? 'Google Ads'
                                                  : (lead.leadSource == 'WEBHOOK' ? 'Webhook' : 'Excel Import'))));

                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.05),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      displaySource,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),

                            // Date Added Column
                            DataCell(
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    DateFormat('dd MMM yyyy').format(lead.createdAt.toLocal()),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: isDark ? Colors.white : const Color(0xFF1E293B),
                                    ),
                                  ),
                                  Text(
                                    DateFormat('hh:mm a').format(lead.createdAt.toLocal()),
                                    style: TextStyle(fontSize: 10, color: textMuted),
                                  ),
                                ],
                              ),
                            ),

                            // 9ance Click-to-Call
                            DataCell(
                              IconButton(
                                tooltip: isBlockedForTelecaller
                                    ? 'Lead is handed over to Sales (${lead.assignedToName ?? "Sales Rep"}) — Telecalling is blocked.'
                                    : 'Click-to-Call via 9ance',
                                icon: Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: isBlockedForTelecaller
                                        ? Colors.grey.withValues(alpha: 0.15)
                                        : const Color(0xFF16A34A).withValues(alpha: 0.15),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    isBlockedForTelecaller ? Icons.phone_disabled_rounded : Icons.phone_in_talk_rounded,
                                    color: isBlockedForTelecaller ? Colors.grey : const Color(0xFF16A34A),
                                    size: 18,
                                  ),
                                ),
                                onPressed: isBlockedForTelecaller
                                    ? () {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text('Lead is assigned to Sales (${lead.assignedToName ?? "Sales Rep"}). Telecalling is blocked for telecallers.'),
                                            backgroundColor: Colors.amber.shade900,
                                          ),
                                        );
                                      }
                                    : () => _handleNineanceCallAndFollowUp(context, lead),
                              ),
                            ),

                            // Status Column (Default NOT_STARTED, or ASSIGNED when Visitor Desk assigns)
                            DataCell(
                              _buildStatusDropdown(context, lead, canAlterLead, salesUsers),
                            ),

                            // Allocated To Column (Telecaller with Transfer button & History Info Icon)
                            DataCell(
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Tooltip(
                                    message: 'View Lead History & Previous Assignees',
                                    child: InkWell(
                                      onTap: () => _showDuplicateLeadHistoryModal(context, lead, isDark: isDark),
                                      borderRadius: BorderRadius.circular(10),
                                      child: Container(
                                        padding: const EdgeInsets.all(2.5),
                                        margin: const EdgeInsets.only(right: 5),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF6366F1).withValues(alpha: isDark ? 0.25 : 0.12),
                                          shape: BoxShape.circle,
                                          border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.4), width: 0.8),
                                        ),
                                        child: const Icon(Icons.info_outline_rounded, size: 12.5, color: Color(0xFF6366F1)),
                                      ),
                                    ),
                                  ),
                              (lead.telecallerName != null && lead.telecallerName!.isNotEmpty)
                                  ? InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: (isAdmin || (canAlterLead && canTransfer && userEmployeeId != null && userEmployeeId == lead.telecallerId))
                                          ? () => _showTransferLeadModal(context, lead, salesUsers)
                                          : null,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF16A34A).withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: const Color(0xFF16A34A).withValues(alpha: 0.3)),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.headset_mic_rounded, size: 12, color: Color(0xFF16A34A)),
                                            const SizedBox(width: 4),
                                            Text(
                                              lead.telecallerName!,
                                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF16A34A)),
                                            ),
                                            if (isAdmin || (canTransfer && userEmployeeId != null && userEmployeeId == lead.telecallerId)) ...[
                                              const SizedBox(width: 6),
                                              Tooltip(
                                                message: 'Transfer this lead to another telecaller',
                                                child: Container(
                                                  padding: const EdgeInsets.all(2),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFF16A34A).withValues(alpha: 0.2),
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: const Icon(Icons.swap_horiz_rounded, size: 12, color: Color(0xFF16A34A)),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    )
                                  : InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: isAdmin ? () => _showTransferLeadModal(context, lead, salesUsers) : null,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFD97706).withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.3)),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.hourglass_top_rounded, size: 12, color: Color(0xFFD97706)),
                                            const SizedBox(width: 4),
                                            const Text(
                                              'Waiting List (WL)',
                                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFD97706)),
                                            ),
                                            if (isAdmin) ...[
                                              const SizedBox(width: 4),
                                              const Icon(Icons.swap_horiz_rounded, size: 12, color: Color(0xFFD97706)),
                                            ],
                                          ],
                                        ),
                                      ),
                                        ),
                                ],
                                    ),
                            ),

                            // Assigned To Column (Sales Representative / Finserve Manager)
                            DataCell(
                              isFinserve
                                  ? InkWell(
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: canAlterLead ? () => _showAssignSalesManagerModal(context, lead, salesUsers) : null,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                        decoration: BoxDecoration(
                                          color: lead.assignedToId != null
                                              ? const Color(0xFF2563EB).withValues(alpha: 0.12)
                                              : (isDark ? Colors.white.withValues(alpha: 0.06) : Colors.grey.withValues(alpha: 0.12)),
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(
                                            color: lead.assignedToId != null
                                                ? const Color(0xFF2563EB).withValues(alpha: 0.35)
                                                : (isDark ? Colors.white12 : Colors.grey.withValues(alpha: 0.25)),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              lead.assignedToId != null ? Icons.person_rounded : Icons.person_add_outlined,
                                              size: 13,
                                              color: lead.assignedToId != null ? const Color(0xFF2563EB) : (isDark ? Colors.white70 : Colors.grey.shade700),
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              lead.assignedToName ?? 'Assign Manager',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: lead.assignedToId != null ? const Color(0xFF2563EB) : (isDark ? Colors.white70 : Colors.grey.shade700),
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            Icon(
                                              Icons.arrow_drop_down_rounded,
                                              size: 16,
                                              color: lead.assignedToId != null ? const Color(0xFF2563EB) : (isDark ? Colors.white70 : Colors.grey.shade700),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  : (lead.assignedToName != null && lead.assignedToName!.isNotEmpty)
                                      ? Tooltip(
                                          message: 'Assigned to Sales Representative by Visitor Desk',
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF2563EB).withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(6),
                                              border: Border.all(color: const Color(0xFF2563EB).withValues(alpha: 0.35)),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(Icons.badge_rounded, size: 12, color: Color(0xFF2563EB)),
                                                const SizedBox(width: 4),
                                                Text(
                                                  lead.assignedToName!,
                                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF2563EB)),
                                                ),
                                              ],
                                            ),
                                          ),
                                        )
                                      : Tooltip(
                                          message: 'Awaiting client visit at Visitor Desk',
                                          child: Text('—', style: TextStyle(color: textMuted)),
                                        ),
                            ),

                            // Dynamic Columns (Honoring column visibility)
                            ...columns.map((c) {
                              String cellValue = '';
                              final keyLower = c.columnKey.toLowerCase().replaceAll(' ', '_');
                              final labelLower = c.label.toLowerCase();
                              if (keyLower == 'client_name' || keyLower == 'name' || keyLower == 'customer_name') {
                                cellValue = lead.name.isNotEmpty ? lead.name : (lead.customFields[c.columnKey]?.toString() ?? '');
                              } else if (keyLower == 'phone' || keyLower == 'mobile' || keyLower == 'contact' || keyLower == 'phone_number') {
                                cellValue = lead.phone.isNotEmpty
                                    ? _displayPhone(lead.phone)
                                    : _displayPhone(lead.customFields[c.columnKey]?.toString() ?? '');
                              } else if (isFinserve && (keyLower.contains('loan') || keyLower == 'project_type' || labelLower.contains('requirement') || labelLower.contains('project'))) {
                                cellValue = lead.customFields['Loan_Type']?.toString() ??
                                    lead.customFields['loan_type']?.toString() ??
                                    lead.customFields['Project_Type']?.toString() ??
                                    lead.customFields['project_type']?.toString() ??
                                    (lead.customFields[c.columnKey]?.toString() ?? '-');
                              } else if (isFinserve && (keyLower == 'budget' || keyLower == 'amount' || labelLower == 'budget' || labelLower == 'amount')) {
                                cellValue = lead.customFields['Amount']?.toString() ??
                                    lead.customFields['amount']?.toString() ??
                                    lead.customFields['Budget']?.toString() ??
                                    lead.customFields['budget']?.toString() ??
                                    (lead.customFields[c.columnKey]?.toString() ?? '-');
                              } else if (
                                keyLower == 'notes' ||
                                keyLower == 'remarks' ||
                                keyLower == 'remark' ||
                                keyLower == 'comments' ||
                                keyLower == 'comment' ||
                                labelLower.contains('remark') ||
                                labelLower.contains('note')
                              ) {
                                cellValue = lead.customFields['Notes']?.toString() ??
                                    lead.customFields['Remarks']?.toString() ??
                                    lead.customFields['remarks']?.toString() ??
                                    lead.customFields['Comments']?.toString() ??
                                    lead.customFields['comments']?.toString() ??
                                    lead.customFields['Remark']?.toString() ??
                                    lead.customFields[c.columnKey]?.toString() ??
                                    lead.customFields[c.columnKey.toLowerCase()]?.toString() ??
                                    '-';
                              } else {
                                cellValue = lead.customFields[c.columnKey]?.toString() ??
                                    lead.customFields[c.columnKey.toLowerCase()]?.toString() ??
                                    '-';
                              }

                              final isNameCol = keyLower == 'client_name' || keyLower == 'name' || keyLower == 'customer_name';
                              return DataCell(
                                isNameCol
                                    ? Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Tooltip(
                                            message: 'View Complete Lead History & Previous Assignees',
                                            child: InkWell(
                                              onTap: () => _showDuplicateLeadHistoryModal(context, lead, isDark: isDark),
                                              borderRadius: BorderRadius.circular(10),
                                              child: Container(
                                                padding: const EdgeInsets.all(2.5),
                                                margin: const EdgeInsets.only(right: 6),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF6366F1).withValues(alpha: isDark ? 0.25 : 0.12),
                                                  shape: BoxShape.circle,
                                                  border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.4), width: 0.8),
                                                ),
                                                child: const Icon(Icons.info_outline_rounded, size: 12.5, color: Color(0xFF6366F1)),
                                              ),
                                            ),
                                          ),
                                Text(
                                            cellValue.isEmpty ? '-' : cellValue,
                                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                          ),
                                        ],
                                      )
                                    : Text(
                                  cellValue.isEmpty ? '-' : cellValue,
                                  style: TextStyle(
                                    fontSize: 13,
                                          fontWeight: FontWeight.normal,
                                  ),
                                ),
                              );
                            }),

                            // Actions (Edit / Delete to Bin)
                            DataCell(
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (isFinserve) ...[
                                    IconButton(
                                      icon: const Icon(Icons.assignment_turned_in_outlined, size: 18, color: Color(0xFF10B981)),
                                      tooltip: 'Loan Documents Checklist',
                                      onPressed: () => _showLeadDocsModal(
                                        context,
                                        lead,
                                        context.read<CrmLeadsBloc>().state.settings,
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 18, color: Color(0xFF2563EB)),
                                      tooltip: lead.assignedToName != null ? 'Reassign Sales Manager (${lead.assignedToName})' : 'Assign to Sales Manager',
                                      onPressed: () => _showAssignSalesManagerModal(context, lead, salesUsers),
                                    ),
                                  ],
                                  if ((isAdmin || !isBlockedForTelecaller) && canTransfer)
                                    IconButton(
                                      icon: const Icon(Icons.swap_horiz_rounded, size: 18, color: Color(0xFF6366F1)),
                                      tooltip: 'Transfer Lead to another Telecaller',
                                      onPressed: () => _showTransferLeadModal(context, lead, salesUsers),
                                    ),
                                  if (isAdmin ||
                                      canWrite ||
                                      canTransfer ||
                                      Permissions.canViewFullPhoneNumbers(authState.permissions, authState.user?.role) ||
                                      (userEmployeeId != null &&
                                          (lead.telecallerId == userEmployeeId || lead.assignedToId == userEmployeeId)))
                                    IconButton(
                                      icon: const Icon(Icons.info_outline_rounded, size: 18, color: Color(0xFF0EA5E9)),
                                      tooltip: 'Lead timeline & full details',
                                      onPressed: () => _showLeadInfoDialog(
                                        context,
                                        lead,
                                        isAdmin: isAdmin,
                                      ),
                                    ),
                                  IconButton(
                                    icon: const Icon(Icons.chat_bubble_rounded, size: 18, color: Color(0xFF22C55E)),
                                    tooltip: 'Send WhatsApp Template (BotBiz)',
                                    onPressed: () => showSendWhatsappDialog(context, lead: lead),
                                  ),
                                  if (canAlterLead)
                                    IconButton(
                                      icon: const Icon(Icons.event_repeat_rounded, size: 18, color: Color(0xFFEA580C)),
                                      tooltip: lead.latestFollowUp != null ? 'Edit Scheduled Follow-up' : 'Schedule Follow-up',
                                      onPressed: () => _showFollowUpSchedulingModal(context, lead),
                                    ),
                                  IconButton(
                                    icon: Icon(
                                      canAlterLead ? Icons.edit_outlined : Icons.lock_outline_rounded,
                                      size: 18,
                                      color: canAlterLead ? null : Colors.amber.shade700,
                                    ),
                                    tooltip: canAlterLead
                                        ? 'Edit Lead Details'
                                        : 'Assigned to Sales: ${lead.assignedToName ?? "Sales Rep"} (Blocked for Telecallers - View Only)',
                                    onPressed: () => _showEditLeadDialog(
                                      context,
                                      lead,
                                      columns,
                                      salesUsers,
                                      isReadOnly: !canAlterLead,
                                    ),
                                  ),
                                  if (canAlterLead && (isAdmin || !isBlockedForTelecaller)) ...[
                                    IconButton(
                                      icon: const Icon(Icons.call_merge_rounded, size: 18, color: Color(0xFF0284C7)),
                                      tooltip: 'Merge duplicate lead',
                                      onPressed: () => _showMergeLeadModal(context, lead),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                                      tooltip: 'Move to Bin',
                                      onPressed: () => _confirmMoveToBin(context, lead),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        );
                      }),
                    ),
                  ),
                ),
              ),
            ),
        const SizedBox(height: 10),
        _buildLeadsPaginationBar(
          total: filteredLeads.length,
          isDark: isDark,
          borderColor: borderColor,
          cardBg: cardBg,
          textMuted: textMuted,
          primaryColor: primaryColor,
          onPageChanged: onStateUpdated,
        ),
      ],
    );
  }


  Widget _buildLeadsPaginationBar({
    required int total,
    required bool isDark,
    required Color borderColor,
    required Color cardBg,
    required Color textMuted,
    required Color primaryColor,
    VoidCallback? onPageChanged,
  }) {
    final totalPages = (total / _leadsPageSize).ceil().clamp(1, 999999);
    final page = _leadsPage.clamp(0, totalPages - 1);
    final start = total == 0 ? 0 : page * _leadsPageSize + 1;
    final end = ((page + 1) * _leadsPageSize).clamp(0, total);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Text(
            'Showing $start–$end of $total',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textMuted),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Rows', style: TextStyle(fontSize: 12, color: textMuted)),
              const SizedBox(width: 6),
              DropdownButtonHideUnderline(
                child: NbDropdownButton<int>(
                  value: _leadsPageSize,
                  isDense: true,
                  items: const [25, 50, 100, 200]
                      .map((n) => DropdownMenuItem(value: n, child: Text('$n')))
                      .toList(),
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() {
                      _leadsPageSize = v;
                      _leadsPage = 0;
                    });
                    onPageChanged?.call();
                  },
                ),
              ),
              IconButton(
                tooltip: 'Previous page',
                onPressed: page <= 0
                    ? null
                    : () {
                        setState(() => _leadsPage = page - 1);
                        onPageChanged?.call();
                      },
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Text(
                'Page ${page + 1} / $totalPages',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: primaryColor),
              ),
              IconButton(
                tooltip: 'Next page',
                onPressed: page >= totalPages - 1
                    ? null
                    : () {
                        setState(() => _leadsPage = page + 1);
                        onPageChanged?.call();
                      },
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Mobile / Adaptive Leads Card List View
  // ---------------------------------------------------------------------------
  Widget _buildLeadsCardList({
    required BuildContext context,
    required List<CrmLead> filteredLeads,
    required List<CrmColumnConfig> columns,
    required List<CrmSalesUser> salesUsers,
    required bool isAdmin,
    required bool canWrite,
    required bool canTransfer,
    required bool isFinserve,
    required int? userEmployeeId,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color textMuted,
    required Color primaryColor,
    VoidCallback? onStateUpdated,
  }) {
    final authState = context.read<AuthBloc>().state;
    final totalPages = (filteredLeads.length / _leadsPageSize).ceil().clamp(1, 999999);
    final page = _leadsPage.clamp(0, totalPages - 1);
    final start = page * _leadsPageSize;
    final end = (start + _leadsPageSize).clamp(0, filteredLeads.length);
    final pagedLeads = filteredLeads.sublist(start, end);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isAdmin)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                children: [
                  Checkbox(
                    tristate: true,
                    value: filteredLeads.isEmpty
                        ? false
                        : (filteredLeads.every((l) => _bulkTransferSelectedIds.contains(l.id))
                            ? true
                            : (filteredLeads.any((l) => _bulkTransferSelectedIds.contains(l.id))
                                ? null
                                : false)),
                    onChanged: (val) {
                      setState(() {
                        if (val == true) {
                          _bulkTransferSelectedIds.addAll(filteredLeads.map((l) => l.id));
                        } else {
                          for (final l in filteredLeads) {
                            _bulkTransferSelectedIds.remove(l.id);
                          }
                        }
                      });
                      onStateUpdated?.call();
                    },
                  ),
                  Text(
                    _bulkTransferSelectedIds.isEmpty
                        ? 'Select all for transfer'
                        : '${_bulkTransferSelectedIds.length} leads selected',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _bulkTransferSelectedIds.isNotEmpty ? primaryColor : textMuted,
                    ),
                  ),
                  if (_bulkTransferSelectedIds.isNotEmpty) ...[
                    const Spacer(),
                    TextButton(
                      onPressed: () {
                        setState(() => _bulkTransferSelectedIds.clear());
                        onStateUpdated?.call();
                      },
                      child: const Text('Clear', style: TextStyle(fontSize: 11)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ...List.generate(pagedLeads.length, (i) {
          final lead = pagedLeads[i];
          final displayIndex = start + i;

          final isAssignedToSales = lead.assignedToId != null;
          final isAssignedSalesRep = userEmployeeId != null && userEmployeeId == lead.assignedToId;
          final isBooked = lead.status == CrmStatus.bookingConfirmed || lead.proposals.any((p) => p.isBooked);
          final isBlockedForTelecaller = (isAssignedToSales && !isAdmin && !isAssignedSalesRep) || isBooked;
          final canAlterLead = canWrite && !isBlockedForTelecaller && !isBooked;

          final isBulkSelected = _bulkTransferSelectedIds.contains(lead.id);
          final isFocusLead = _focusLeadId != null && lead.id == _focusLeadId;

          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isFocusLead
                    ? const Color(0xFF0EA5E9)
                    : isBulkSelected
                        ? primaryColor
                        : borderColor,
                width: isFocusLead || isBulkSelected ? 1.6 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _showLeadInfoDialog(context, lead, isAdmin: isAdmin),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Row 1: Checkbox (if admin), Index, Name, Status Dropdown
                      Row(
                        children: [
                          if (isAdmin) ...[
                            SizedBox(
                              width: 24,
                              height: 24,
                              child: Checkbox(
                                value: isBulkSelected,
                                onChanged: (val) {
                                  setState(() {
                                    if (val == true) {
                                      _bulkTransferSelectedIds.add(lead.id);
                                    } else {
                                      _bulkTransferSelectedIds.remove(lead.id);
                                    }
                                  });
                                  onStateUpdated?.call();
                                },
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '#${displayIndex + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: textMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Tooltip(
                            message: 'View Lead History & Previous Assignees',
                            child: InkWell(
                              onTap: () => _showDuplicateLeadHistoryModal(context, lead, isDark: isDark),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.all(2.5),
                                margin: const EdgeInsets.only(right: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF6366F1).withValues(alpha: isDark ? 0.25 : 0.12),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.4), width: 0.8),
                                ),
                                child: const Icon(Icons.info_outline_rounded, size: 13, color: Color(0xFF6366F1)),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              lead.name.trim().isNotEmpty ? lead.name : 'Unknown Client',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.bold,
                                color: isDark ? Colors.white : const Color(0xFF0F172A),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          _buildStatusDropdown(context, lead, canAlterLead, salesUsers),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (lead.isDuplicateLead || lead.isTransferredLead) ...[
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (lead.isDuplicateLead) _buildDuplicateBadgeWithAction(context, lead),
                            if (lead.isTransferredLead) _buildTransferredBadge(),
                          ],
                        ),
                        const SizedBox(height: 8),
                      ],

                      // Row 2: Phone number container with 1-Tap Call & WhatsApp
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white.withValues(alpha: 0.03) : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: borderColor.withValues(alpha: 0.6)),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.phone_rounded, size: 14, color: textMuted),
                            const SizedBox(width: 6),
                            Expanded(
                              child: SelectableText(
                                lead.phone.isNotEmpty ? _displayPhone(lead.phone) : 'No phone number',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: lead.phone.isNotEmpty
                                      ? (isDark ? Colors.white : const Color(0xFF1E293B))
                                      : textMuted,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Send WhatsApp',
                              icon: const Icon(Icons.chat_bubble_rounded, size: 17, color: Color(0xFF22C55E)),
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.all(4),
                              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                              onPressed: () => showSendWhatsappDialog(context, lead: lead),
                            ),
                            const SizedBox(width: 4),
                            FilledButton.icon(
                              onPressed: isBlockedForTelecaller
                                  ? () {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text('Lead is assigned to Sales (${lead.assignedToName ?? "Sales Rep"}). Telecalling is blocked for telecallers.'),
                                          backgroundColor: Colors.amber.shade900,
                                        ),
                                      );
                                    }
                                  : () => _handleNineanceCallAndFollowUp(context, lead),
                              icon: Icon(
                                isBlockedForTelecaller ? Icons.phone_disabled_rounded : Icons.phone_in_talk_rounded,
                                size: 14,
                              ),
                              label: const Text('Call', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5)),
                              style: FilledButton.styleFrom(
                                backgroundColor: isBlockedForTelecaller ? Colors.grey : const Color(0xFF16A34A),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                visualDensity: VisualDensity.compact,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Row 3: Tags (Flow, Source, Date)
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (!lead.isManual && lead.leadSource == 'META')
                            _buildTagPill('⚡ Meta', const Color(0xFF2563EB))
                          else if (!lead.isManual && lead.leadSource == 'GOOGLE')
                            _buildTagPill('🔍 Google', const Color(0xFFEA4335))
                          else if (lead.isManual)
                            _buildTagPill('✏️ Manual', const Color(0xFF8B5CF6))
                          else
                            _buildTagPill('📊 Excel', const Color(0xFF16A34A)),
                          if (lead.leadSource != null && lead.leadSource!.isNotEmpty && lead.leadSource != 'META' && lead.leadSource != 'GOOGLE')
                            _buildTagPill(lead.leadSource!, const Color(0xFF0891B2)),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.calendar_today_rounded, size: 11, color: textMuted),
                              const SizedBox(width: 3),
                              Text(
                                '${DateFormat("dd MMM yyyy").format(lead.createdAt.toLocal())} • ${DateFormat("hh:mm a").format(lead.createdAt.toLocal())}',
                                style: TextStyle(fontSize: 10.5, color: textMuted),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),

                      // Row 4: Telecaller allocation & Sales Rep
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: (isAdmin || (canAlterLead && canTransfer && userEmployeeId != null && userEmployeeId == lead.telecallerId))
                                  ? () => _showTransferLeadModal(context, lead, salesUsers)
                                  : null,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
                                decoration: BoxDecoration(
                                  color: (lead.telecallerName != null && lead.telecallerName!.isNotEmpty)
                                      ? const Color(0xFF16A34A).withValues(alpha: 0.1)
                                      : const Color(0xFFD97706).withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: (lead.telecallerName != null && lead.telecallerName!.isNotEmpty)
                                        ? const Color(0xFF16A34A).withValues(alpha: 0.3)
                                        : const Color(0xFFD97706).withValues(alpha: 0.3),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Tooltip(
                                      message: 'View Lead History & Previous Assignees',
                                      child: InkWell(
                                        onTap: () => _showDuplicateLeadHistoryModal(context, lead, isDark: isDark),
                                        borderRadius: BorderRadius.circular(10),
                                        child: Container(
                                          padding: const EdgeInsets.all(2),
                                          margin: const EdgeInsets.only(right: 4),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF6366F1).withValues(alpha: isDark ? 0.25 : 0.12),
                                            shape: BoxShape.circle,
                                            border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.4), width: 0.8),
                                          ),
                                          child: const Icon(Icons.info_outline_rounded, size: 11, color: Color(0xFF6366F1)),
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      (lead.telecallerName != null && lead.telecallerName!.isNotEmpty)
                                          ? Icons.headset_mic_rounded
                                          : Icons.hourglass_top_rounded,
                                      size: 12,
                                      color: (lead.telecallerName != null && lead.telecallerName!.isNotEmpty)
                                          ? const Color(0xFF16A34A)
                                          : const Color(0xFFD97706),
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        (lead.telecallerName != null && lead.telecallerName!.isNotEmpty)
                                            ? lead.telecallerName!
                                            : 'Waiting List (WL)',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: (lead.telecallerName != null && lead.telecallerName!.isNotEmpty)
                                              ? const Color(0xFF16A34A)
                                              : const Color(0xFFD97706),
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (isAdmin || (canTransfer && userEmployeeId != null && userEmployeeId == lead.telecallerId))
                                      const Icon(Icons.swap_horiz_rounded, size: 12, color: Color(0xFF16A34A)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (lead.assignedToName != null && lead.assignedToName!.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
                              decoration: BoxDecoration(
                                color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: const Color(0xFF2563EB).withValues(alpha: 0.3)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.badge_rounded, size: 12, color: Color(0xFF2563EB)),
                                  const SizedBox(width: 4),
                                  Text(
                                    lead.assignedToName!,
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF2563EB)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),

                      // Custom Info / Project / Budget Snippet
                      ..._buildLeadCustomInfoSnippet(lead, isDark, textMuted),

                      const SizedBox(height: 6),
                      Divider(height: 1, color: borderColor.withValues(alpha: 0.4)),
                      const SizedBox(height: 2),

                      // Row 5: Action Buttons footer
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (isAdmin ||
                              canWrite ||
                              canTransfer ||
                              Permissions.canViewFullPhoneNumbers(authState.permissions, authState.user?.role) ||
                              (userEmployeeId != null &&
                                  (lead.telecallerId == userEmployeeId || lead.assignedToId == userEmployeeId)))
                            TextButton.icon(
                              onPressed: () => _showLeadInfoDialog(context, lead, isAdmin: isAdmin),
                              icon: const Icon(Icons.info_outline_rounded, size: 14, color: Color(0xFF0EA5E9)),
                              label: const Text('Details', style: TextStyle(fontSize: 11, color: Color(0xFF0EA5E9))),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              ),
                            ),
                          if (canAlterLead)
                            TextButton.icon(
                              onPressed: () => _showFollowUpSchedulingModal(context, lead),
                              icon: const Icon(Icons.event_repeat_rounded, size: 14, color: Color(0xFFEA580C)),
                              label: const Text('Follow-up', style: TextStyle(fontSize: 11, color: Color(0xFFEA580C))),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              ),
                            ),
                          IconButton(
                            tooltip: canAlterLead ? 'Edit Lead' : 'View Only',
                            icon: Icon(
                              canAlterLead ? Icons.edit_outlined : Icons.lock_outline_rounded,
                              size: 15,
                              color: canAlterLead ? textMuted : Colors.amber.shade700,
                            ),
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.all(4),
                            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                            onPressed: () => _showEditLeadDialog(
                              context,
                              lead,
                              columns,
                              salesUsers,
                              isReadOnly: !canAlterLead,
                            ),
                          ),
                          if (canAlterLead && (isAdmin || !isBlockedForTelecaller))
                            PopupMenuButton<String>(
                              tooltip: 'More actions',
                              icon: Icon(Icons.more_vert_rounded, size: 15, color: textMuted),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                              onSelected: (val) {
                                if (val == 'merge') {
                                  _showMergeLeadModal(context, lead);
                                } else if (val == 'bin') {
                                  _confirmMoveToBin(context, lead);
                                }
                              },
                              itemBuilder: (ctx) => [
                                const PopupMenuItem(
                                  value: 'merge',
                                  child: Row(
                                    children: [
                                      Icon(Icons.call_merge_rounded, size: 16, color: Color(0xFF0284C7)),
                                      SizedBox(width: 8),
                                      Text('Merge duplicate lead', style: TextStyle(fontSize: 12)),
                                    ],
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'bin',
                                  child: Row(
                                    children: [
                                      Icon(Icons.delete_outline_rounded, size: 16, color: Colors.redAccent),
                                      SizedBox(width: 8),
                                      Text('Move to Bin', style: TextStyle(fontSize: 12, color: Colors.redAccent)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildTagPill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }

  List<Widget> _buildLeadCustomInfoSnippet(CrmLead lead, bool isDark, Color textMuted) {
    final chips = <Widget>[];
    final project = lead.customFields['Project']?.toString() ?? lead.customFields['project']?.toString();
    if (project != null && project.isNotEmpty && project != '-') {
      chips.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
          decoration: BoxDecoration(
            color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.apartment_rounded, size: 11, color: textMuted),
              const SizedBox(width: 3),
              Text(project, style: TextStyle(fontSize: 10.5, color: textMuted, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      );
    }

    final budget = lead.customFields['Budget']?.toString() ?? lead.customFields['budget']?.toString() ?? lead.customFields['Amount']?.toString();
    if (budget != null && budget.isNotEmpty && budget != '-') {
      chips.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
          decoration: BoxDecoration(
            color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.currency_rupee_rounded, size: 11, color: textMuted),
              const SizedBox(width: 2),
              Text(budget, style: TextStyle(fontSize: 10.5, color: textMuted, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      );
    }

    final remark = lead.customFields['Remarks']?.toString() ?? lead.customFields['remarks']?.toString() ?? lead.customFields['Notes']?.toString() ?? lead.customFields['notes']?.toString();
    if (remark != null && remark.isNotEmpty && remark != '-') {
      chips.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
          decoration: BoxDecoration(
            color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.chat_bubble_outline_rounded, size: 11, color: textMuted),
              const SizedBox(width: 3),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(remark, style: TextStyle(fontSize: 10.5, color: textMuted), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      );
    }

    if (chips.isEmpty) return const [];
    return [
      const SizedBox(height: 5),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: chips,
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Status Dropdown with Modal Triggers (With Telecaller Lock)
  // ---------------------------------------------------------------------------
  Widget _buildStatusDropdown(
    BuildContext context,
    CrmLead lead,
    bool canAlter,
    List<CrmSalesUser> salesUsers,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Color badgeBg;
    Color badgeFg;
    Color badgeBorder;

    switch (lead.status) {
      case CrmStatus.notStarted:
        badgeBg = isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF1F5F9);
        badgeFg = isDark ? const Color(0xFFE2E8F0) : const Color(0xFF475569);
        badgeBorder = isDark ? Colors.white.withValues(alpha: 0.20) : const Color(0xFFCBD5E1);
        break;
      case CrmStatus.assigned:
        badgeBg = const Color(0xFF6366F1).withValues(alpha: isDark ? 0.22 : 0.12);
        badgeFg = isDark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5);
        badgeBorder = const Color(0xFF6366F1).withValues(alpha: isDark ? 0.45 : 0.35);
        break;
      case CrmStatus.cnr:
        badgeBg = const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.22 : 0.12);
        badgeFg = isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
        badgeBorder = const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.45 : 0.35);
        break;
      case CrmStatus.scheduledVisit:
        badgeBg = const Color(0xFF2563EB).withValues(alpha: isDark ? 0.22 : 0.12);
        badgeFg = isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8);
        badgeBorder = const Color(0xFF2563EB).withValues(alpha: isDark ? 0.45 : 0.35);
        break;
      case CrmStatus.notInterested:
        badgeBg = const Color(0xFFEF4444).withValues(alpha: isDark ? 0.22 : 0.12);
        badgeFg = isDark ? const Color(0xFFF87171) : const Color(0xFFB91C1C);
        badgeBorder = const Color(0xFFEF4444).withValues(alpha: isDark ? 0.45 : 0.35);
        break;
      case CrmStatus.siteVisitDone:
        badgeBg = const Color(0xFF10B981).withValues(alpha: isDark ? 0.22 : 0.12);
        badgeFg = isDark ? const Color(0xFF34D399) : const Color(0xFF047857);
        badgeBorder = const Color(0xFF10B981).withValues(alpha: isDark ? 0.45 : 0.35);
        break;
      case CrmStatus.followUp:
        badgeBg = const Color(0xFFEA580C).withValues(alpha: isDark ? 0.22 : 0.12);
        badgeFg = isDark ? const Color(0xFFFB923C) : const Color(0xFFC2410C);
        badgeBorder = const Color(0xFFEA580C).withValues(alpha: isDark ? 0.45 : 0.35);
        break;
      case CrmStatus.interested:
        badgeBg = const Color(0xFF16A34A).withValues(alpha: isDark ? 0.22 : 0.12);
        badgeFg = isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
        badgeBorder = const Color(0xFF16A34A).withValues(alpha: isDark ? 0.45 : 0.35);
        break;
      case CrmStatus.proposalSent:
        badgeBg = const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.22 : 0.12);
        badgeFg = isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
        badgeBorder = const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.45 : 0.35);
        break;
      case CrmStatus.bookingConfirmed:
        badgeBg = const Color(0xFF16A34A).withValues(alpha: isDark ? 0.22 : 0.12);
        badgeFg = isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
        badgeBorder = const Color(0xFF16A34A).withValues(alpha: isDark ? 0.45 : 0.35);
        break;
      case CrmStatus.rejected:
        badgeBg = const Color(0xFFEF4444).withValues(alpha: isDark ? 0.22 : 0.12);
        badgeFg = isDark ? const Color(0xFFF87171) : const Color(0xFFB91C1C);
        badgeBorder = const Color(0xFFEF4444).withValues(alpha: isDark ? 0.45 : 0.35);
        break;
    }

    // If lead is booked or telecaller cannot alter this assigned lead, render locked badge
    final isLeadBooked = lead.status == CrmStatus.bookingConfirmed || lead.proposals.any((p) => p.isBooked);
    if (!canAlter || isLeadBooked) {
      final tooltipMsg = isLeadBooked
          ? 'Booking Confirmed — Lead is finalized and locked against all modifications.'
          : 'Lead is assigned to ${lead.assignedToName ?? "Sales Rep"} — Telecallers have view-only access.';
      return Tooltip(
        message: tooltipMsg,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: badgeBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: badgeBorder, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_rounded, size: 13, color: badgeFg),
              const SizedBox(width: 5),
              Text(
                lead.status.displayName,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: badgeFg),
              ),
            ],
          ),
        ),
      );
    }

    final isFinserve = CrmRepository.crmScopeNotifier.value == 'NB_FINSERVE';

    // Telecaller statuses:
    // In Finserve CRM: Not started, CNR, Follow Up, Not Interested, Assigned
    // In Real Estate CRM: Not started, CNR, Schedule A Visit, Not Interested
    final dropdownItems = isFinserve
        ? <CrmStatus>[
            CrmStatus.notStarted,
            CrmStatus.cnr,
            CrmStatus.followUp,
            CrmStatus.notInterested,
            CrmStatus.assigned,
          ]
        : <CrmStatus>[
            CrmStatus.notStarted,
            CrmStatus.cnr,
            CrmStatus.followUp,
            CrmStatus.scheduledVisit,
            CrmStatus.notInterested,
          ];
    if (!dropdownItems.contains(lead.status)) {
      dropdownItems.add(lead.status);
    }

    final hasFollowUp = lead.status == CrmStatus.followUp;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: badgeBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: badgeBorder, width: 1),
          ),
          child: DropdownButtonHideUnderline(
            child: NbDropdownButton<CrmStatus>(
              value: lead.status,
              isDense: true,
              dropdownColor: isDark ? const Color(0xFF1E1B18) : Colors.white,
              borderRadius: BorderRadius.circular(10),
              icon: Icon(Icons.arrow_drop_down_rounded, size: 18, color: badgeFg),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: badgeFg),
              selectedItemBuilder: (BuildContext ctx) {
                return dropdownItems.map((s) {
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      s.displayName,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: badgeFg),
                    ),
                  );
                }).toList();
              },
              items: dropdownItems.map((s) {
                Color dotColor;
                switch (s) {
                  case CrmStatus.notStarted:
                    dotColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
                    break;
                  case CrmStatus.assigned:
                    dotColor = const Color(0xFF6366F1);
                    break;
                  case CrmStatus.cnr:
                    dotColor = const Color(0xFFF59E0B);
                    break;
                  case CrmStatus.scheduledVisit:
                    dotColor = const Color(0xFF2563EB);
                    break;
                  case CrmStatus.notInterested:
                    dotColor = const Color(0xFFEF4444);
                    break;
                  case CrmStatus.siteVisitDone:
                    dotColor = const Color(0xFF10B981);
                    break;
                  case CrmStatus.followUp:
                    dotColor = isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C);
                    break;
                  case CrmStatus.interested:
                    dotColor = isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A);
                    break;
                  case CrmStatus.proposalSent:
                    dotColor = const Color(0xFFF59E0B);
                    break;
                  case CrmStatus.bookingConfirmed:
                    dotColor = const Color(0xFF16A34A);
                    break;
                  case CrmStatus.rejected:
                    dotColor = const Color(0xFFEF4444);
                    break;
                }
                return DropdownMenuItem<CrmStatus>(
                  value: s,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: dotColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        s.displayName,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white : const Color(0xFF1E293B),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
              onChanged: (newStatus) {
                if (newStatus == null || newStatus == lead.status) return;

                if (newStatus == CrmStatus.cnr) {
                  _showCnrModal(context, lead, context.read<CrmLeadsBloc>().state.settings);
                } else if (newStatus == CrmStatus.followUp) {
                  _showFollowUpSchedulingModal(context, lead);
                } else if (newStatus == CrmStatus.notInterested) {
                  _showNotInterestedModal(context, lead, context.read<CrmLeadsBloc>().state.settings);
                } else if (newStatus == CrmStatus.assigned) {
                  if (lead.assignedToId != null) {
                    _updateLeadStatus(lead.id, 'ASSIGNED');
                  } else {
                    _showAssignSalesManagerModal(context, lead, salesUsers);
                  }
                } else if (newStatus == CrmStatus.scheduledVisit) {
                  _showScheduleVisitModal(context, lead);
                } else if (newStatus == CrmStatus.notStarted) {
                  _updateLeadStatus(lead.id, 'NOT_STARTED');
                } else if (newStatus == CrmStatus.interested) {
                  _showInterestedSalesAssignmentModal(context, lead);
                }
              },
            ),
          ),
        ),
        if (hasFollowUp) ...[
          const SizedBox(height: 3),
          InkWell(
            onTap: canAlter ? () => _showFollowUpSchedulingModal(context, lead) : null,
            borderRadius: BorderRadius.circular(5),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFFEA580C).withValues(alpha: isDark ? 0.20 : 0.12),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: const Color(0xFFEA580C).withValues(alpha: 0.35)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.alarm_rounded, size: 11, color: Color(0xFFEA580C)),
                  const SizedBox(width: 4),
                  Text(
                    lead.latestFollowUp != null
                        ? '${DateFormat("dd MMM").format(lead.latestFollowUp!.scheduledDate.toLocal())} • ${lead.latestFollowUp!.scheduledTime}'
                        : 'Set Date & Time',
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFEA580C)),
                  ),
                  if (canAlter) ...[
                    const SizedBox(width: 4),
                    const Icon(Icons.edit_rounded, size: 10, color: Color(0xFFEA580C)),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 2: Follow-ups & Scheduled Calls
  // ---------------------------------------------------------------------------

  Widget _buildFollowUpsTab(
    BuildContext context,
    CrmLeadsState state,
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color textMuted,
    Color primaryColor,
  ) {
    final followUps = state.followUps;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                'Scheduled Follow-ups & Calls',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : const Color(0xFF1E293B),
                ),
              ),
              Wrap(
                spacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('Today', style: TextStyle(fontSize: 12)),
                    selected: state.followUpFilter == 'today',
                    onSelected: (val) => context.read<CrmLeadsBloc>().add(const CrmLeadsFollowUpFilterChanged('today')),
                  ),
                  ChoiceChip(
                    label: const Text('Upcoming', style: TextStyle(fontSize: 12)),
                    selected: state.followUpFilter == 'upcoming',
                    onSelected: (val) => context.read<CrmLeadsBloc>().add(const CrmLeadsFollowUpFilterChanged('upcoming')),
                  ),
                  ChoiceChip(
                    label: const Text('All', style: TextStyle(fontSize: 12)),
                    selected: state.followUpFilter == 'all',
                    onSelected: (val) => context.read<CrmLeadsBloc>().add(const CrmLeadsFollowUpFilterChanged('all')),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (state.status.isLoading && followUps.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFFC5A059)),
              ),
            )
          else if (followUps.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(40),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor),
              ),
              child: Center(
                child: Column(
                  children: [
                    const Icon(Icons.event_available_rounded, size: 48, color: Colors.grey),
                    const SizedBox(height: 12),
                    Text('No follow-ups scheduled for this period.', style: TextStyle(color: textMuted)),
                  ],
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: followUps.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final f = followUps[index];
                final dateStr = '${f.scheduledDate.day}/${f.scheduledDate.month}/${f.scheduledDate.year}';

                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEA580C).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.schedule_rounded, color: Color(0xFFEA580C), size: 24),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  f.leadName ?? 'Lead Follow-up',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: isDark ? Colors.white : const Color(0xFF1E293B),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.blue.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '$dateStr at ${f.scheduledTime}',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.blue),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            if (f.leadPhone != null) ...[
                              Text('Phone: ${_displayPhone(f.leadPhone)}', style: TextStyle(fontSize: 13, color: textMuted)),
                              const SizedBox(height: 2),
                            ],
                            if (f.remarks != null && f.remarks!.isNotEmpty)
                              Text('Notes: ${f.remarks}', style: TextStyle(fontSize: 13, color: textMuted)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      IconButton(
                        tooltip: 'Click-to-Call',
                        icon: const Icon(Icons.phone_in_talk_rounded, color: Color(0xFF16A34A)),
                        onPressed: () async {
                          final dial = await showClickToCallDialDialog(
                            context,
                            phone: f.leadPhone ?? '',
                            leadName: f.leadName,
                          );
                          if (dial == null || !context.mounted) return;
                          context.read<CrmLeadsBloc>().add(
                                CrmLeadsClickToCallRequested(f.leadId, customerNumber: dial),
                              );
                        },
                      ),
                      IconButton(
                        tooltip: 'Reschedule Follow-up',
                        icon: const Icon(Icons.edit_calendar_rounded, color: Color(0xFFEA580C)),
                        onPressed: () {
                          final matchingLead = state.leads.firstWhere(
                            (l) => l.id == f.leadId,
                            orElse: () => CrmLead(
                              id: f.leadId,
                              scope: CrmRepository.crmScopeNotifier.value,
                              phone: f.leadPhone ?? '',
                              name: f.leadName ?? '',
                              status: CrmStatus.followUp,
                              latestFollowUp: f,
                              createdAt: DateTime.now(),
                              updatedAt: DateTime.now(),
                            ),
                          );
                          _showFollowUpSchedulingModal(context, matchingLead);
                        },
                      ),
                      IconButton(
                        tooltip: 'Mark Complete',
                        icon: const Icon(Icons.check_circle_outline_rounded, color: Colors.green),
                        onPressed: () {
                          context.read<CrmLeadsBloc>().add(CrmLeadsFollowUpCompleted(f.id, remarks: 'Completed'));
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 3: Call Recordings & Telephony Logs (9ance Cloud Telephony)
  // ---------------------------------------------------------------------------
  Widget _buildCallRecordingsTab(
    BuildContext context,
    CrmLeadsState state,
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color textMuted,
    Color primaryColor,
  ) {
    final logs = state.callLogs;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section Header & Refresh
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF16A34A).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.graphic_eq_rounded, size: 20, color: Color(0xFF16A34A)),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Call Recordings & Telephony Logs',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: isDark ? Colors.white : const Color(0xFF1E293B),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Track all incoming and outgoing 9ance calls, talk durations, and listen to audio recordings.',
                    style: TextStyle(fontSize: 13, color: textMuted),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: state.isActing
                        ? null
                        : () => context.read<CrmLeadsBloc>().add(const CrmLeadsCallLogsSyncRequested()),
                    icon: state.isActing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cloud_sync_rounded, size: 18),
                    label: Text(state.isActing ? 'Syncing…' : 'Sync from 9ance'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: primaryColor,
                      side: BorderSide(color: primaryColor),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
              ),
              IconButton.filledTonal(
                icon: const Icon(Icons.refresh_rounded, size: 18),
                tooltip: 'Reload Call Logs',
                    onPressed: () =>
                        context.read<CrmLeadsBloc>().add(const CrmLeadsCallLogsFilterChanged()),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Filters Toolbar
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Date Filter Pills
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Date Filter:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textMuted)),
                    _buildRecordingFilterChip(context, state, 'All Calls', 'all', isDark),
                    _buildRecordingFilterChip(context, state, "Today's Calls", 'today', isDark),
                    _buildRecordingFilterChip(context, state, 'Yesterday', 'yesterday', isDark),
                    _buildRecordingFilterChip(context, state, 'This Week', 'this_week', isDark),
                    _buildRecordingFilterChip(context, state, 'This Month', 'this_month', isDark),
                  ],
                ),
                const SizedBox(height: 14),

                // Secondary Filters (Agent, Status, Audio-Only, Search)
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    // Agent Dropdown
                    Container(
                      constraints: const BoxConstraints(maxWidth: 260),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.black26 : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: borderColor),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: NbDropdownButton<String>(
                          value: () {
                            final current = state.callRecordingFilterAgent;
                            if (current == 'ALL') return 'ALL';
                            if (state.callRecordingAgents.contains(current)) return current;
                            return 'ALL';
                          }(),
                          isExpanded: true,
                          dropdownColor: cardBg,
                          hint: const Text('All Agents', style: TextStyle(fontSize: 13)),
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark ? Colors.white : const Color(0xFF1E293B),
                          ),
                          items: [
                            const DropdownMenuItem(value: 'ALL', child: Text('All Agents')),
                            ...state.callRecordingAgents.map(
                              (a) => DropdownMenuItem(
                                value: a,
                                child: Text(a, overflow: TextOverflow.ellipsis),
                              ),
                            ),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              context.read<CrmLeadsBloc>().add(CrmLeadsCallLogsFilterChanged(agent: val));
                            }
                          },
                        ),
                      ),
                    ),

                    // Status Dropdown
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.black26 : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: borderColor),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: NbDropdownButton<String>(
                          value: state.callRecordingFilterStatus,
                          dropdownColor: cardBg,
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark ? Colors.white : const Color(0xFF1E293B),
                          ),
                          items: const [
                            DropdownMenuItem(value: 'ALL', child: Text('All Dispositions')),
                            DropdownMenuItem(value: 'ANSWERED', child: Text('Answered / Completed')),
                            DropdownMenuItem(value: 'MISSED', child: Text('Missed Calls')),
                            DropdownMenuItem(value: 'BUSY', child: Text('Busy Calls')),
                            DropdownMenuItem(value: 'FAILED', child: Text('Failed / Error')),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              context.read<CrmLeadsBloc>().add(CrmLeadsCallLogsFilterChanged(callStatus: val));
                            }
                          },
                        ),
                      ),
                    ),

                    // Audio Only Filter Pill
                    FilterChip(
                      selected: state.callRecordingsOnlyWithAudio,
                      label: const Text('🎙️ Audio Recordings Only'),
                      onSelected: (val) => context.read<CrmLeadsBloc>().add(CrmLeadsCallLogsFilterChanged(hasRecording: val)),
                    ),

                    // Search Field
                    SizedBox(
                      width: 280,
                      child: TextField(
                        controller: _recordingSearchController,
                        style: const TextStyle(fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'Search number or lead...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 18),
                          suffixIcon: _recordingSearchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded, size: 16),
                                  onPressed: () {
                                    _recordingSearchController.clear();
                                    context.read<CrmLeadsBloc>().add(const CrmLeadsCallLogsFilterChanged(search: ''));
                                  },
                                )
                              : null,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          isDense: true,
                        ),
                        onChanged: (val) => context.read<CrmLeadsBloc>().add(CrmLeadsCallLogsFilterChanged(search: val.trim())),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Logs Content
          if (state.status.isLoading && logs.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFFC5A059)),
              ),
            )
          else if (logs.isEmpty)
            Center(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(40),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.phone_missed_rounded, size: 48, color: textMuted),
                    const SizedBox(height: 12),
                    Text(
                      'No Call Recordings or Logs Found',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : const Color(0xFF1E293B),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Try adjusting the date filter or placing a call from Pre-Sales.',
                      style: TextStyle(fontSize: 13, color: textMuted),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            // Summary Stats
            Builder(
              builder: (context) {
                final answeredCount = logs.where((l) => ['ANSWERED', 'ANSWER', 'COMPLETED', 'SUCCESS'].contains(l.callStatus.toUpperCase())).length;
                final totalSeconds = logs.fold<int>(0, (sum, l) => sum + l.duration);
                final totalMinutes = (totalSeconds / 60).toStringAsFixed(1);

                return Column(
                children: [
                  // Analytics Strip
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF24201D) : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: borderColor),
                    ),
                    child: Wrap(
                      spacing: 20,
                      runSpacing: 6,
                      children: [
                        Text('Total Calls: ${logs.length}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: isDark ? Colors.white : const Color(0xFF1E293B))),
                        Text('Answered: $answeredCount', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF16A34A))),
                        Text('Total Talk Time: $totalMinutes mins', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF0284C7))),
                      ],
                    ),
                  ),

                  // Call Logs List
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: logs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final log = logs[index];
                      final isAnswered = ['ANSWERED', 'ANSWER', 'COMPLETED', 'SUCCESS'].contains(log.callStatus.toUpperCase());
                      final isInitiated = log.callStatus.toUpperCase() == 'INITIATED';
                      final isMissed = log.callStatus.contains('MISSED') || log.callStatus.contains('NOANSWER');
                      final isBusy = log.callStatus.contains('BUSY');
                      // Playable via stored URL or 9ance proxy when provider callId is known
                      final hasAudio = (log.recordingUrl != null && log.recordingUrl!.isNotEmpty) ||
                          (log.callId != null && log.callId!.isNotEmpty);

                      final Color statusColor;
                      final IconData statusIcon;
                      final String statusLabel;

                      if (isAnswered) {
                        statusColor = const Color(0xFF16A34A);
                        statusIcon = Icons.phone_in_talk_rounded;
                        statusLabel = 'ANSWERED';
                      } else if (isInitiated) {
                        statusColor = const Color(0xFF0284C7);
                        statusIcon = Icons.ring_volume_rounded;
                        statusLabel = 'INITIATED (DIALING)';
                      } else if (isMissed) {
                        statusColor = const Color(0xFFF59E0B);
                        statusIcon = Icons.phone_missed_rounded;
                        statusLabel = 'MISSED';
                      } else if (isBusy) {
                        statusColor = const Color(0xFFEA580C);
                        statusIcon = Icons.phone_disabled_rounded;
                        statusLabel = 'BUSY';
                      } else {
                        statusColor = const Color(0xFFDC2626);
                        statusIcon = Icons.error_outline_rounded;
                        statusLabel = log.callStatus;
                      }

                      return Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderColor),
                        ),
                        child: Row(
                          children: [
                            // Status Icon
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                statusIcon,
                                color: statusColor,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 14),

                            // Main Details
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    spacing: 8,
                                    runSpacing: 4,
                                    children: [
                                      SelectableText(
                                        log.customerNumber ?? 'Unknown Customer',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          fontFamily: 'monospace',
                                          color: isDark ? Colors.white : const Color(0xFF1E293B),
                                        ),
                                      ),
                                      if (log.leadName != null)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF0284C7).withValues(alpha: 0.12),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            log.leadName!,
                                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF0284C7)),
                                          ),
                                        ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: statusColor.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          statusLabel,
                                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: statusColor),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 16,
                                    runSpacing: 4,
                                    children: [
                                      Text(
                                        'Agent: ${log.agentNumber ?? 'N/A'}',
                                        style: TextStyle(fontSize: 12, color: textMuted),
                                      ),
                                      Text(
                                        'DID: ${log.did ?? 'General'}',
                                        style: TextStyle(fontSize: 12, color: textMuted),
                                      ),
                                      Text(
                                        isInitiated && log.duration == 0
                                            ? 'Status: Dialing...'
                                            : 'Duration: ${_formatDuration(log.duration)}',
                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: isDark ? Colors.white70 : const Color(0xFF334155)),
                                      ),
                                      Text(
                                        _formatDateTime(log.callTime),
                                        style: TextStyle(fontSize: 12, color: textMuted),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),

                            // Action Buttons
                            if (hasAudio)
                              ElevatedButton.icon(
                                onPressed: () => _showRecordingPlayerModal(context, log),
                                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                                label: const Text('Play Audio'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF16A34A),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                              )
                            else
                              InkWell(
                                onTap: () => _showRecordingPlayerModal(context, log),
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: isDark ? Colors.white10 : Colors.black12,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.add_link_rounded, size: 14, color: textMuted),
                                      const SizedBox(width: 4),
                                      Text('Attach Audio', style: TextStyle(fontSize: 11, color: textMuted)),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ],
      ],
    ),
  );
}

  Widget _buildRecordingFilterChip(
    BuildContext context,
    CrmLeadsState state,
    String label,
    String value,
    bool isDark,
  ) {
    final isSelected = state.callRecordingFilterDate == value;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (selected) {
        if (selected) {
          context.read<CrmLeadsBloc>().add(CrmLeadsCallLogsFilterChanged(dateFilter: value));
        }
      },
    );
  }

  void _showRecordingPlayerModal(BuildContext context, CrmCallLog log) {
    CrmAudioPlayerDialog.show(context, log);
  }

  String _formatDuration(int seconds) {
    if (seconds <= 0) return '0s';
    final mins = seconds ~/ 60;
    final secs = seconds % 60;
    if (mins == 0) return '${secs}s';
    return '${mins}m ${secs.toString().padLeft(2, '0')}s';
  }

  String _formatDateTime(DateTime dt) {
    final local = dt.toLocal();
    final months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final day = local.day.toString().padLeft(2, '0');
    final month = months[local.month - 1];
    final year = local.year;
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final ampm = local.hour >= 12 ? 'PM' : 'AM';
    final minute = local.minute.toString().padLeft(2, '0');
    return '$day $month $year, $hour:$minute $ampm';
  }

  // ---------------------------------------------------------------------------
  // TAB 4: Pipeline & Deals
  // ---------------------------------------------------------------------------
  Widget _buildPipelineTab(bool isDark, Color cardBg, Color borderColor, Color textMuted) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.view_kanban_outlined, size: 54, color: textMuted),
          const SizedBox(height: 12),
          Text('Pipeline Kanban Board', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: isDark ? Colors.white : const Color(0xFF1E293B))),
          const SizedBox(height: 4),
          Text('Deals categorized by stages (Discovery, Site Visit, Negotiation, Won).', style: TextStyle(fontSize: 13, color: textMuted)),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 9ance Call & Automatic Follow-Up Trigger
  // ---------------------------------------------------------------------------
  Future<void> _handleNineanceCallAndFollowUp(BuildContext context, CrmLead lead) async {
    final dial = await showClickToCallDialDialog(
      context,
      phone: lead.phone,
      leadName: lead.name.isNotEmpty ? lead.name : null,
      countryCode: lead.customFields?['countryCode']?.toString() ??
          lead.customFields?['CountryCode']?.toString() ??
          lead.customFields?['isd']?.toString(),
    );
    if (dial == null || !mounted) return;

    try {
      final callRes = await context.read<CrmRepository>().clickToCall(
            lead.id,
            customerNumber: dial,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(callRes['message']?.toString() ?? 'Initiated call to $dial'),
            backgroundColor: const Color(0xFF16A34A),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (_) {}

    if (mounted) {
      _showFollowUpSchedulingModal(context, lead);
    }
  }

  // ---------------------------------------------------------------------------
  // Modal: Follow-up Scheduling (Date, Time, Remarks)
  // ---------------------------------------------------------------------------
  void _showFollowUpSchedulingModal(BuildContext context, CrmLead lead) {
    final now = DateTime.now();
    DateTime selectedDate = lead.latestFollowUp?.scheduledDate != null
        ? lead.latestFollowUp!.scheduledDate.toLocal()
        : DateTime(now.year, now.month, now.day + 1);

    TimeOfDay selectedTime = const TimeOfDay(hour: 11, minute: 0);
    if (lead.latestFollowUp?.scheduledTime != null) {
      final str = lead.latestFollowUp!.scheduledTime.trim();
      final isPm = str.toUpperCase().contains('PM');
      final isAm = str.toUpperCase().contains('AM');
      final clean = str.replaceAll(RegExp(r'[^\d:]'), '');
      final parts = clean.split(':');
      if (parts.length >= 2) {
        int h = int.tryParse(parts[0]) ?? 11;
        final m = int.tryParse(parts[1]) ?? 0;
        if (isPm && h < 12) h += 12;
        if (isAm && h == 12) h = 0;
        selectedTime = TimeOfDay(hour: h, minute: m);
      }
    }

    final initialRemark = (lead.latestFollowUp?.remarks != null && lead.latestFollowUp!.remarks!.isNotEmpty)
        ? lead.latestFollowUp!.remarks!
        : 'Client asked to call back';
    final remarksCtrl = TextEditingController(text: initialRemark);
    int? remindBeforeMinutes = lead.latestFollowUp?.remindBeforeMinutes ?? 10;
    const reminderOptions = <(int?, String)>[
      (null, 'No reminder'),
      (0, 'At time'),
      (5, '5 min before'),
      (10, '10 min before'),
      (15, '15 min before'),
      (30, '30 min before'),
      (60, '1 hr before'),
    ];

    showDialog(
      context: context,
      builder: (dialogCtx) {
        final isDark = Theme.of(dialogCtx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEA580C).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.schedule_rounded, color: Color(0xFFEA580C), size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Schedule Follow-up Call',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        lead.name.isNotEmpty ? lead.name : 'Lead ${_displayPhone(lead.phone)}',
                        style: TextStyle(fontSize: 13, color: isDark ? Colors.white70 : const Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 460),
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (lead.latestFollowUp != null) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.orange.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.orange.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.history_rounded, size: 16, color: Colors.orange),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Current Follow-up: ${DateFormat("dd MMM yyyy").format(lead.latestFollowUp!.scheduledDate.toLocal())} at ${lead.latestFollowUp!.scheduledTime}. Updating here will reschedule the active follow-up.',
                                style: const TextStyle(fontSize: 12, color: Colors.orange),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    Text(
                      'Client Contact: ${lead.phone.isNotEmpty ? _displayPhone(lead.phone) : "No phone"}',
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    const SizedBox(height: 14),

                    // Quick Date Chips
                    Row(
                      children: [
                        const Text('Follow-up Date *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        const Spacer(),
                        InkWell(
                          onTap: () => setModalState(() => selectedDate = DateTime(now.year, now.month, now.day)),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: (selectedDate.year == now.year && selectedDate.month == now.month && selectedDate.day == now.day)
                                  ? const Color(0xFFEA580C)
                                  : (isDark ? Colors.white12 : Colors.grey.shade200),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'Today',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: (selectedDate.year == now.year && selectedDate.month == now.month && selectedDate.day == now.day)
                                    ? Colors.white
                                    : (isDark ? Colors.white70 : Colors.black87),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () => setModalState(() => selectedDate = DateTime(now.year, now.month, now.day + 1)),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: (selectedDate.year == now.year && selectedDate.month == now.month && selectedDate.day == now.day + 1)
                                  ? const Color(0xFFEA580C)
                                  : (isDark ? Colors.white12 : Colors.grey.shade200),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'Tomorrow',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: (selectedDate.year == now.year && selectedDate.month == now.month && selectedDate.day == now.day + 1)
                                    ? Colors.white
                                    : (isDark ? Colors.white70 : Colors.black87),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () => setModalState(() => selectedDate = DateTime(now.year, now.month, now.day + 2)),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: (selectedDate.year == now.year && selectedDate.month == now.month && selectedDate.day == now.day + 2)
                                  ? const Color(0xFFEA580C)
                                  : (isDark ? Colors.white12 : Colors.grey.shade200),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '+2 Days',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: (selectedDate.year == now.year && selectedDate.month == now.month && selectedDate.day == now.day + 2)
                                    ? Colors.white
                                    : (isDark ? Colors.white70 : Colors.black87),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: () async {
                        final effectiveFirstDate = selectedDate.isBefore(DateTime.now().subtract(const Duration(days: 30)))
                            ? selectedDate
                            : DateTime.now().subtract(const Duration(days: 30));
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: selectedDate,
                          firstDate: effectiveFirstDate,
                          lastDate: DateTime.now().add(const Duration(days: 365)),
                        );
                        if (picked != null) {
                          setModalState(() => selectedDate = picked);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade400),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              DateFormat('dd MMM yyyy (EEEE)').format(selectedDate),
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const Icon(Icons.calendar_today_rounded, size: 18, color: Color(0xFFEA580C)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Quick Time Chips
                    Row(
                      children: [
                        const Text('Follow-up Time *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        const Spacer(),
                        InkWell(
                          onTap: () => setModalState(() => selectedTime = const TimeOfDay(hour: 11, minute: 0)),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: isDark ? Colors.white12 : Colors.grey.shade200,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text('11:00 AM', style: TextStyle(fontSize: 11)),
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () => setModalState(() => selectedTime = const TimeOfDay(hour: 15, minute: 0)),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: isDark ? Colors.white12 : Colors.grey.shade200,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text('03:00 PM', style: TextStyle(fontSize: 11)),
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () => setModalState(() => selectedTime = const TimeOfDay(hour: 17, minute: 30)),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: isDark ? Colors.white12 : Colors.grey.shade200,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text('05:30 PM', style: TextStyle(fontSize: 11)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: selectedTime,
                        );
                        if (picked != null) {
                          setModalState(() => selectedTime = picked);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade400),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(selectedTime.format(context), style: const TextStyle(fontWeight: FontWeight.w600)),
                            const Icon(Icons.access_time_rounded, size: 18, color: Color(0xFFEA580C)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    const Text('Remind Me Before', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final opt in reminderOptions)
                          ChoiceChip(
                            label: Text(opt.$2, style: const TextStyle(fontSize: 11.5)),
                            selected: remindBeforeMinutes == opt.$1,
                            selectedColor: const Color(0xFFEA580C).withValues(alpha: 0.2),
                            onSelected: (_) => setModalState(() => remindBeforeMinutes = opt.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Remarks & Quick Note Chips
                    const Text('Call Notes / Remarks *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        'Call back requested',
                        'Discuss project details',
                        'Send brochure & follow up',
                        'Busy, call back later',
                      ].map((note) {
                        return ActionChip(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          label: Text(note, style: const TextStyle(fontSize: 11)),
                          onPressed: () {
                            setModalState(() => remarksCtrl.text = note);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: remarksCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        hintText: 'Enter discussion notes, client feedback, or callback requirements...',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEA580C),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                icon: const Icon(Icons.check_rounded, size: 18),
                onPressed: () async {
                  Navigator.pop(dialogCtx);
                  final dateIso = '${selectedDate.year.toString().padLeft(4, "0")}-${selectedDate.month.toString().padLeft(2, "0")}-${selectedDate.day.toString().padLeft(2, "0")}';
                  final timeFormatted = selectedTime.format(context);
                  final remarkText = remarksCtrl.text.trim().isNotEmpty
                      ? remarksCtrl.text.trim()
                      : 'Client requested follow-up';

                  _updateLeadStatus(
                    lead.id,
                    'FOLLOW_UP',
                    scheduledDate: dateIso,
                    scheduledTime: timeFormatted,
                    remindBeforeMinutes: remindBeforeMinutes,
                    includeRemindBefore: true,
                    remarks: remarkText,
                  );

                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Follow-up scheduled for ${lead.name.isNotEmpty ? lead.name : "client"} on ${DateFormat("dd MMM yyyy").format(selectedDate)} at $timeFormatted'),
                      backgroundColor: const Color(0xFFEA580C),
                      duration: const Duration(seconds: 3),
                    ),
                  );
                },
                label: const Text('Save & Schedule', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Modal: Manage Headers & Customize Columns
  // ---------------------------------------------------------------------------
  void _showManageHeadersDialog(BuildContext context, Color primaryColor) {
    final state = context.read<CrmLeadsBloc>().state;
    final repo = context.read<CrmRepository>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E1B18) : Colors.white;
    final borderColor = isDark ? const Color(0xFFC5A059).withValues(alpha: 0.18) : const Color(0xFFE2E8F0);
    final textMuted = isDark ? Colors.white.withValues(alpha: 0.6) : const Color(0xFF64748B);

    final columns = List<CrmColumnConfig>.from(state.columns);
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            backgroundColor: cardBg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                Icon(Icons.view_column_rounded, color: primaryColor, size: 22),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Manage Headers & Columns', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(dialogCtx).pop();
                    context.push('/crm/pre-sales/headers');
                  },
                  icon: const Icon(Icons.open_in_new_rounded, size: 14),
                  label: const Text('Full Manager', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                ),
              ],
            ),
            content: SizedBox(
              width: 520,
              height: 420,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Toggle visibility switch to show or hide headers in the Pre-Sales table. Edit or delete custom columns anytime.',
                    style: TextStyle(fontSize: 12, color: textMuted),
                  ),
                  const SizedBox(height: 12),
                  if (columns.isEmpty)
                    Center(child: Text('No columns configured.', style: TextStyle(color: textMuted)))
                  else
                    Expanded(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: columns.length,
                        separatorBuilder: (_, __) => Divider(height: 1, color: borderColor.withValues(alpha: 0.5)),
                        itemBuilder: (c, idx) {
                          final col = columns[idx];
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            col.label,
                                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                          ),
                                          if (col.isSystem) ...[
                                            const SizedBox(width: 6),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: Colors.grey.withValues(alpha: 0.15),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: const Text('System', style: TextStyle(fontSize: 10, color: Colors.grey)),
                                            ),
                                          ],
                                        ],
                                      ),
                                      Text(
                                        'Key: ${col.columnKey} • Type: ${col.dataType}',
                                        style: TextStyle(fontSize: 11, color: textMuted),
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.edit_outlined, size: 18),
                                      tooltip: 'Rename Column',
                                      onPressed: isSaving ? null : () => _showEditColumnDialog(ctx, col, setDialogState, repo, primaryColor),
                                    ),
                                    if (!col.isSystem)
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                                        tooltip: 'Delete Column',
                                        onPressed: isSaving ? null : () async {
                                          final confirm = await showDialog<bool>(
                                            context: ctx,
                                            builder: (alertCtx) => AlertDialog(
                                              title: const Text('Delete Column?'),
                                              content: Text('Are you sure you want to delete "${col.label}"? Existing lead data in this column will be removed.'),
                                              actions: [
                                                TextButton(onPressed: () => Navigator.pop(alertCtx, false), child: const Text('Cancel')),
                                                FilledButton(
                                                  onPressed: () => Navigator.pop(alertCtx, true),
                                                  style: FilledButton.styleFrom(backgroundColor: Colors.red),
                                                  child: const Text('Delete'),
                                                ),
                                              ],
                                            ),
                                          );
                                          if (confirm == true) {
                                            setDialogState(() => isSaving = true);
                                            try {
                                              await repo.deleteColumn(col.id);
                                              columns.removeAt(idx);
                                              if (context.mounted) {
                                                context.read<CrmLeadsBloc>().add(const CrmLeadsRefreshRequested());
                                              }
                                            } catch (e) {
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  SnackBar(content: Text('Failed to delete: $e'), backgroundColor: Colors.red),
                                                );
                                              }
                                            } finally {
                                              setDialogState(() => isSaving = false);
                                            }
                                          }
                                        },
                                      ),
                                    Tooltip(
                                      message: col.isVisibleInTable ? 'Visible in Table' : 'Hidden from Table',
                                      child: Switch(
                                        value: col.isVisibleInTable,
                                        activeThumbColor: primaryColor,
                                        onChanged: isSaving ? null : (val) async {
                                          setDialogState(() => isSaving = true);
                                          try {
                                            final updated = await repo.toggleColumnVisibility(col.id, val);
                                            final cIdx = columns.indexWhere((c) => c.id == col.id);
                                            if (cIdx >= 0) columns[cIdx] = updated;
                                            if (context.mounted) {
                                              context.read<CrmLeadsBloc>().add(const CrmLeadsRefreshRequested());
                                            }
                                          } catch (e) {
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                SnackBar(content: Text('Failed to toggle visibility: $e'), backgroundColor: Colors.red),
                                              );
                                            }
                                          } finally {
                                            setDialogState(() => isSaving = false);
                                          }
                                        },
                                      ),
                                    ),
                                  ],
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
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showEditColumnDialog(
    BuildContext context,
    CrmColumnConfig col,
    StateSetter parentSetState,
    CrmRepository repo,
    Color primaryColor,
  ) {
    final labelCtrl = TextEditingController(text: col.label);
    showDialog(
      context: context,
      builder: (editCtx) => AlertDialog(
        title: Text('Rename Column: ${col.label}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Column Header Name', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            TextField(
              controller: labelCtrl,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(editCtx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final newLabel = labelCtrl.text.trim();
              if (newLabel.isEmpty) return;
              Navigator.pop(editCtx);
              try {
                await repo.updateColumn(col.id, {'label': newLabel});
                if (context.mounted) {
                  context.read<CrmLeadsBloc>().add(const CrmLeadsRefreshRequested());
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Failed to rename: $e'), backgroundColor: Colors.red),
                  );
                }
              }
            },
            style: FilledButton.styleFrom(backgroundColor: primaryColor),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Modal: Merge Columns
  // ---------------------------------------------------------------------------
  void _showMergeColumnsDialog(BuildContext context, Color primaryColor) {
    final cols = context.read<CrmLeadsBloc>().state.columns;
    if (cols.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('At least 2 columns are required to perform a merge.')),
      );
      return;
    }

    String sourceKey = cols[0].columnKey;
    String targetKey = cols[1].columnKey;
    String retainedLabel = cols[1].label;
    final labelCtrl = TextEditingController(text: retainedLabel);

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Merge Columns'),
          content: SingleChildScrollView(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 460),
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: primaryColor.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: primaryColor.withValues(alpha: 0.2)),
                    ),
                    child: Text(
                      'Merge two columns that have the same meaning (e.g. "client_name" into "Name"). All existing lead data from Source will be transferred to Target, and Source column will be removed.',
                      style: TextStyle(fontSize: 12, color: primaryColor),
                    ),
                  ),
                  const SizedBox(height: 16),

                  const Text('Source Column (To be merged & removed) *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  NbDropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: sourceKey,
                    items: cols
                        .map((c) => DropdownMenuItem(
                              value: c.columnKey,
                              child: Text('${c.label} (${c.columnKey})', overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() => sourceKey = val);
                      }
                    },
                    decoration: const InputDecoration(border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 14),

                  const Text('Target Column (To keep & store data) *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  NbDropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: targetKey,
                    items: cols
                        .map((c) => DropdownMenuItem(
                              value: c.columnKey,
                              child: Text('${c.label} (${c.columnKey})', overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() {
                          targetKey = val;
                          final match = cols.firstWhere((c) => c.columnKey == val);
                          retainedLabel = match.label;
                          labelCtrl.text = match.label;
                        });
                      }
                    },
                    decoration: const InputDecoration(border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 14),

                  const Text('Final Retained Header Label *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: labelCtrl,
                    decoration: const InputDecoration(
                      hintText: 'e.g. Client Name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: primaryColor, foregroundColor: Colors.white),
              onPressed: () async {
                if (sourceKey == targetKey) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Source and Target columns cannot be the same')),
                  );
                  return;
                }

                Navigator.pop(dialogCtx);
                context.read<CrmLeadsBloc>().add(
                      CrmLeadsColumnsMerged(
                        sourceKey: sourceKey,
                        targetKey: targetKey,
                        targetLabel: labelCtrl.text.trim(),
                      ),
                    );
              },
              child: const Text('Confirm & Merge'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Modal: Assign Sales Manager (Finserve CRM)
  // ---------------------------------------------------------------------------
  void _showAssignSalesManagerModal(
    BuildContext context,
    CrmLead lead,
    List<CrmSalesUser> salesUsers,
  ) {
    final uniqueUsers = <int, CrmSalesUser>{};
    for (final u in salesUsers) {
      uniqueUsers[u.employeeId] = u;
    }
    if (lead.assignedToId != null && !uniqueUsers.containsKey(lead.assignedToId)) {
      uniqueUsers[lead.assignedToId!] = CrmSalesUser(
        employeeId: lead.assignedToId!,
        fullName: lead.assignedToName ?? 'Employee #${lead.assignedToId}',
        designation: 'Sales Manager',
      );
    }

    int? selectedManagerId = lead.assignedToId;

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return AlertDialog(
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2563EB).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.person_add_alt_1_rounded, color: Color(0xFF2563EB), size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Assign Sales Manager',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: Container(
              constraints: const BoxConstraints(maxWidth: 460),
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Info banner
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2563EB).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF2563EB).withValues(alpha: 0.2)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.info_outline_rounded, color: Color(0xFF2563EB), size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Telecallers can assign or reassign this lead to a Sales Manager for finance advisory & loan closure.',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? Colors.white70 : const Color(0xFF1E293B),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Client details summary
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.grey.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.person_outline_rounded, size: 16, color: Colors.grey),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  lead.name.isNotEmpty ? lead.name : 'Client Name Not Set',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Icon(Icons.phone_outlined, size: 16, color: Colors.grey),
                              const SizedBox(width: 8),
                              Text(
                                lead.phone.isNotEmpty ? '+91 ${_displayPhone(lead.phone)}' : 'No phone',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    const Text(
                      'Select Sales Manager *',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    if (uniqueUsers.isEmpty)
                      const Text('Loading sales managers from HRMS...', style: TextStyle(fontSize: 12, color: Colors.grey))
                    else
                      NbDropdownButtonFormField<int?>(
                        isExpanded: true,
                        initialValue: selectedManagerId,
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.badge_outlined, size: 20),
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('Unassigned (None)', style: TextStyle(color: Colors.grey)),
                          ),
                          ...uniqueUsers.values.map((u) {
                            final label = u.designation != null && u.designation!.isNotEmpty
                                ? '${u.fullName} (${u.designation})'
                                : u.fullName;
                            return DropdownMenuItem<int?>(
                              value: u.employeeId,
                              child: Text(label, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis),
                            );
                          }),
                        ],
                        onChanged: (val) => setModalState(() => selectedManagerId = val),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  Navigator.pop(dialogCtx);
                  context.read<CrmLeadsBloc>().add(
                        CrmLeadsLeadUpdated(
                          lead.id,
                          {
                            'assignedToId': selectedManagerId,
                            if (selectedManagerId != null) 'status': 'ASSIGNED',
                          },
                        ),
                      );
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        selectedManagerId != null
                            ? 'Lead assigned to ${uniqueUsers[selectedManagerId]?.fullName ?? "Sales Manager"}'
                            : 'Lead unassigned',
                      ),
                      backgroundColor: const Color(0xFF16A34A),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
                child: const Text('Confirm Assignment'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Modal: Interested Status with HRMS Sales User Assignment
  // ---------------------------------------------------------------------------
  void _showInterestedSalesAssignmentModal(BuildContext context, CrmLead lead) {
    DateTime selectedDate = DateTime.now().add(const Duration(days: 1));
    TimeOfDay selectedTime = const TimeOfDay(hour: 14, minute: 0);
    final remarksCtrl = TextEditingController();
    final isFinserve = CrmRepository.crmScopeNotifier.value == 'NB_FINSERVE';

    final salesUsers = context.read<CrmLeadsBloc>().state.salesUsers;
    final uniqueUsers = <int, CrmSalesUser>{};
    for (final u in salesUsers) {
      uniqueUsers[u.employeeId] = u;
    }
    if (lead.assignedToId != null && !uniqueUsers.containsKey(lead.assignedToId)) {
      uniqueUsers[lead.assignedToId!] = CrmSalesUser(
        employeeId: lead.assignedToId!,
        fullName: lead.assignedToName ?? 'Employee #${lead.assignedToId}',
        designation: isFinserve ? 'Sales Manager' : 'Sales',
      );
    }

    int? selectedEmployeeId = (lead.assignedToId != null && uniqueUsers.containsKey(lead.assignedToId))
        ? lead.assignedToId
        : (uniqueUsers.isNotEmpty ? uniqueUsers.keys.first : null);

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.thumb_up_rounded, color: Color(0xFF16A34A)),
              const SizedBox(width: 10),
              Expanded(child: Text('Interested Client: ${lead.name}')),
            ],
          ),
          content: Container(
            constraints: const BoxConstraints(maxWidth: 460),
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isFinserve ? const Color(0xFF2563EB).withValues(alpha: 0.08) : Colors.blue.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline_rounded, color: isFinserve ? const Color(0xFF2563EB) : Colors.blue, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isFinserve
                                ? 'Assigning to a Sales Manager routes the lead for financial consultation. Telecallers retain full ability to manage and reassign.'
                                : 'Assigning to a Sales Representative will hand over the deal. Telecallers will have view-only access thereafter.',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Sales User Dropdown from HRMS
                  Text(
                    isFinserve ? 'Assign Sales Manager (HRMS) *' : 'Assign Sales Representative (HRMS) *',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  if (uniqueUsers.isEmpty)
                    Text(
                      isFinserve ? 'Loading sales managers...' : 'Loading sales representatives...',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    )
                  else
                    NbDropdownButtonFormField<int?>(
                      isExpanded: true,
                      initialValue: selectedEmployeeId,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.badge_outlined, size: 20),
                        border: OutlineInputBorder(),
                      ),
                      items: uniqueUsers.values.map((u) {
                        final label = u.designation != null && u.designation!.isNotEmpty
                            ? '${u.fullName} (${u.designation})'
                            : u.fullName;
                        return DropdownMenuItem<int?>(
                          value: u.employeeId,
                          child: Text(label, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (val) => setModalState(() => selectedEmployeeId = val),
                    ),
                  const SizedBox(height: 14),

                  // Meeting / Call Date
                  const Text('Sales Call / Meeting Date *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: selectedDate,
                        firstDate: DateTime.now(),
                        lastDate: DateTime.now().add(const Duration(days: 365)),
                      );
                      if (picked != null) {
                        setModalState(() => selectedDate = picked);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade400),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('${selectedDate.day}/${selectedDate.month}/${selectedDate.year}'),
                          const Icon(Icons.calendar_today_rounded, size: 18),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Meeting / Call Time
                  const Text('Meeting / Call Time *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: selectedTime,
                      );
                      if (picked != null) {
                        setModalState(() => selectedTime = picked);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade400),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(selectedTime.format(context)),
                          const Icon(Icons.access_time_rounded, size: 18),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Handover Notes
                  const Text('Handover Remarks / Client Preferences', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: remarksCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      hintText: 'Budget, preferred unit size, location preferences, visit schedule...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(dialogCtx);
                final dateIso = selectedDate.toIso8601String().split('T').first;
                final timeFormatted = selectedTime.format(context);

                _updateLeadStatus(
                  lead.id,
                  'INTERESTED',
                  scheduledDate: dateIso,
                  scheduledTime: timeFormatted,
                  remarks: remarksCtrl.text.trim(),
                  assignedToId: selectedEmployeeId,
                );
              },
              child: Text(isFinserve ? 'Assign Sales Manager' : 'Assign & Schedule Meeting'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Excel File Picker & Import Handler
  // ---------------------------------------------------------------------------
  Future<void> _handleExcelImport(BuildContext context) async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xlsx', 'xls', 'csv'],
        withData: true,
      );

      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      if (file.bytes == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not read file data. Please try another file.')),
          );
        }
        return;
      }

      final leadsState = context.read<CrmLeadsBloc>().state;
      _showExcelImportDialog(
        context: context,
        file: file,
        campaigns: leadsState.campaigns,
        salesUsers: leadsState.salesUsers,
        defaultCampaignId: leadsState.selectedCampaignId,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to import Excel: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Excel Lead Export Handler (Admin Only)
  // ---------------------------------------------------------------------------
  Future<void> _handleExportExcel(
    BuildContext context,
    List<CrmLead> leadsToExport,
    CrmLeadsState state,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final borderColor = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final cardBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
    final textMuted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    bool includeFollowUps = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: borderColor),
            ),
            title: const Row(
              children: [
                Icon(Icons.file_download_outlined, size: 20),
                SizedBox(width: 8),
                Text('Export Leads to Excel', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Export ${leadsToExport.length} leads matching current filters to an Excel (.xlsx) file.',
                    style: TextStyle(fontSize: 13, color: textMuted),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: borderColor),
                    ),
                    child: CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: includeFollowUps,
                      activeColor: const Color(0xFF16A34A),
                      onChanged: (val) => setDialogState(() => includeFollowUps = val ?? false),
                      title: const Text(
                        'Include Scheduled Follow-ups',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Exports Followup Date, Time, Remarks & Status in standardized format so that re-importing this file automatically restores and schedules follow-ups.',
                        style: TextStyle(fontSize: 11, color: textMuted),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(dialogCtx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
                icon: const Icon(Icons.file_download_outlined, size: 16),
                label: const Text('Export Now'),
                onPressed: () => Navigator.pop(dialogCtx, true),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed != true) return;

    try {
      messenger.showSnackBar(
        const SnackBar(
          content: Row(
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              ),
              SizedBox(width: 12),
              Text('Generating Excel export...'),
            ],
          ),
          duration: Duration(seconds: 2),
        ),
      );

      final repo = context.read<CrmRepository>();
      final bytes = await repo.exportLeadsExcel(
        projectId: state.selectedProjectId,
        campaignId: state.selectedCampaignId,
        status: state.statusFilter == 'ALL' ? null : state.statusFilter,
        leadFlow: state.leadFlowFilter == 'ALL' ? null : state.leadFlowFilter,
        search: state.search.isEmpty ? null : state.search,
        fromDate: state.fromDate,
        toDate: state.toDate,
        includeFollowUps: includeFollowUps,
      );

      final dateTag = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
      final fileName = 'crm_leads_$dateTag.xlsx';

      await downloadBytes(
        bytes,
        fileName,
        mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );

      messenger.showSnackBar(
        SnackBar(
          content: Text('Successfully exported ${leadsToExport.length} leads to $fileName${includeFollowUps ? ' (with follow-ups)' : ''}'),
          backgroundColor: const Color(0xFF16A34A),
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to export Excel: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Dialog: Interactive Lead Import Studio (Preview, Header Mapping & Allocation)
  // ---------------------------------------------------------------------------
  void _showExcelImportDialog({
    required BuildContext context,
    required PlatformFile file,
    required List<CrmCampaign> campaigns,
    required List<CrmSalesUser> salesUsers,
    required String? defaultCampaignId,
  }) {
    String? selectedCampaignId = defaultCampaignId ?? (campaigns.isNotEmpty ? campaigns.first.id : null);
    String? selectedSheet;
    List<String> sheetNames = [];
    bool isLoadingPreview = true;
    String? previewError;
    Map<String, dynamic>? destinationInfo;
    List<Map<String, dynamic>> detectedHeaders = [];
    Set<String> selectedHeaders = {};
    List<Map<String, dynamic>> duplicatesList = [];
    Map<int, String> duplicateDecisions = {}; // rowNumber -> 'SKIP' | 'UPDATE' | 'KEEP'
    int duplicateCount = 0;
    List<Map<String, dynamic>> previewRows = [];
    int totalRows = 0;
    int validRowsCount = 0;

    int currentStep = 1; // 1: Destination, 2: Preview & Headers, 3: Allocation
    int previewSubTab = 0; // 0: Headers, 1: Duplicates, 2: Follow-ups, 3: Sample Rows
    int duplicateFilterIndex = 0; // 0: All, 1: Target Campaign, 2: Other Campaign / Sheet

    // Follow-up scheduling state
    bool scheduleFollowUps = true;
    Map<String, dynamic>? followUpInfo;
    List<Map<String, dynamic>> followUpList = [];

    String assignmentMode = 'ROUND_ROBIN';
    int? specificTelecallerId;
    List<int> multiSelectedTelecallerIds = [];
    bool skipDuplicates = true;
    bool hasInitiated = false;
    bool isFullScreen = false;
    String duplicateSortMode = 'ROW_ASC';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final borderColor = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
          final cardBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
          final textMuted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
          final primaryGreen = const Color(0xFF16A34A);

          Future<void> runPreview(String? campId, String? sheet) async {
            setModalState(() {
              isLoadingPreview = true;
              previewError = null;
            });
            try {
              final repo = context.read<CrmRepository>();
              final res = await repo.previewExcelImport(
                file.bytes!,
                file.name,
                campaignId: campId,
                sheetName: sheet,
              );
              if (!ctx.mounted) return;
              setModalState(() {
                isLoadingPreview = false;
                sheetNames = List<String>.from(res['sheetNames'] ?? []);
                selectedSheet = res['activeSheet']?.toString() ??
                    (sheetNames.isNotEmpty ? sheetNames.first : null);
                totalRows = (res['totalRows'] as num?)?.toInt() ?? 0;
                validRowsCount = (res['validRowsCount'] as num?)?.toInt() ?? 0;
                destinationInfo = res['destination'] is Map ? Map<String, dynamic>.from(res['destination']) : null;
                if (res['headers'] is List) {
                  detectedHeaders = (res['headers'] as List)
                      .map((h) => Map<String, dynamic>.from(h as Map))
                      .toList();
                  if (selectedHeaders.isEmpty) {
                    selectedHeaders = detectedHeaders
                        .map((h) => h['header']?.toString() ?? '')
                        .where((h) => h.isNotEmpty)
                        .toSet();
                  }
                }
                final dups = res['duplicates'] is Map ? Map<String, dynamic>.from(res['duplicates']) : {};
                duplicateCount = (dups['duplicateCount'] as num?)?.toInt() ?? 0;
                if (dups['duplicateList'] is List) {
                  duplicatesList = (dups['duplicateList'] as List)
                      .map((d) => Map<String, dynamic>.from(d as Map))
                      .toList();
                  for (final d in duplicatesList) {
                    final r = (d['rowNumber'] as num?)?.toInt() ?? 0;
                    if (r > 0 && !duplicateDecisions.containsKey(r)) {
                      duplicateDecisions[r] = 'SKIP'; // default to skip
                    }
                  }
                }
                if (res['previewRows'] is List) {
                  previewRows = (res['previewRows'] as List)
                      .map((r) => Map<String, dynamic>.from(r as Map))
                      .toList();
                }
                if (res['followUpInfo'] is Map) {
                  followUpInfo = Map<String, dynamic>.from(res['followUpInfo']);
                  if (followUpInfo?['previewList'] is List) {
                    followUpList = (followUpInfo!['previewList'] as List)
                        .map((f) => Map<String, dynamic>.from(f as Map))
                        .toList();
                  }
                }
              });
            } catch (e) {
              if (!ctx.mounted) return;
              setModalState(() {
                isLoadingPreview = false;
                previewError = e.toString();
              });
            }
          }

          if (!hasInitiated) {
            hasInitiated = true;
            Future.microtask(() => runPreview(selectedCampaignId, selectedSheet));
          }

          final selectedEmployees =
              salesUsers.where((u) => multiSelectedTelecallerIds.contains(u.employeeId)).toList();

          final screenWidth = MediaQuery.of(context).size.width;
          final screenHeight = MediaQuery.of(context).size.height;
          // Make dialog spacious and large on desktop so all comparison fields and controls are clearly visible
          final dialogWidth = isFullScreen
              ? screenWidth
              : (screenWidth > 1400
                  ? (screenWidth * 0.94).clamp(1120.0, 1440.0)
                  : (screenWidth > 900 ? (screenWidth * 0.95).clamp(900.0, 1280.0) : (screenWidth * 0.98)));
          final dialogHeight = isFullScreen
              ? screenHeight
              : (screenHeight * 0.94).clamp(580.0, 980.0);

          return Dialog(
            backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(isFullScreen ? 0 : 12),
              side: isFullScreen ? BorderSide.none : BorderSide(color: borderColor),
            ),
            insetPadding: isFullScreen
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            child: SizedBox(
              width: dialogWidth,
              height: dialogHeight,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                  // Header
                Container(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: borderColor)),
                      color: isDark ? const Color(0xFF1E293B).withValues(alpha: 0.5) : const Color(0xFFF8FAFC),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                              const Text(
                                'Lead Import Studio',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 2),
                      Text(
                                '${file.name} • ${(file.size / 1024).toStringAsFixed(1)} KB',
                                style: TextStyle(fontSize: 12, color: textMuted),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                        IconButton(
                          icon: Icon(
                            isFullScreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                            size: 22,
                            color: isFullScreen ? const Color(0xFF2563EB) : null,
                          ),
                          splashRadius: 18,
                          onPressed: () => setModalState(() => isFullScreen = !isFullScreen),
                          tooltip: isFullScreen ? 'Exit Full Screen' : 'Full Screen (Maximize)',
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          icon: const Icon(Icons.close, size: 20),
                          splashRadius: 18,
                          onPressed: () => Navigator.pop(dialogCtx),
                          tooltip: 'Close',
                        ),
                      ],
                    ),
                  ),

                  // Stepper Navigation Bar
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: borderColor)),
                    ),
              child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildStepIndicator(
                            stepNumber: 1,
                            title: 'Destination & Sheet',
                            isActive: currentStep == 1,
                            isPassed: currentStep > 1,
                            onTap: () {
                              if (!isLoadingPreview) setModalState(() => currentStep = 1);
                            },
                            isDark: isDark,
                            primaryColor: primaryGreen,
                          ),
                          Container(
                            width: 24,
                            height: 1,
                            color: borderColor,
                            margin: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          _buildStepIndicator(
                            stepNumber: 2,
                            title: 'Preview & Headers',
                            isActive: currentStep == 2,
                            isPassed: currentStep > 2,
                            onTap: () {
                              if (!isLoadingPreview && previewError == null) setModalState(() => currentStep = 2);
                            },
                            isDark: isDark,
                            primaryColor: primaryGreen,
                          ),
                          Container(
                            width: 24,
                            height: 1,
                            color: borderColor,
                            margin: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          _buildStepIndicator(
                            stepNumber: 3,
                            title: 'Allocation & Finalize',
                            isActive: currentStep == 3,
                            isPassed: false,
                            onTap: () {
                              if (!isLoadingPreview && previewError == null) setModalState(() => currentStep = 3);
                            },
                            isDark: isDark,
                            primaryColor: primaryGreen,
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Body Content
                  Expanded(
                    child: isLoadingPreview
                        ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                                SizedBox(
                                  width: 28,
                                  height: 28,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: primaryGreen,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                const Text(
                                  'Analyzing workbook structure & checking duplicates...',
                                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Reading sheets, extracting headers, and verifying phone uniqueness',
                                  style: TextStyle(fontSize: 12, color: textMuted),
                                ),
                              ],
                            ),
                          )
                        : (previewError != null
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Inspection Error: $previewError',
                                        style: const TextStyle(color: Colors.red, fontSize: 13),
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 12),
                                      OutlinedButton(
                                        onPressed: () => runPreview(selectedCampaignId, selectedSheet),
                                        child: const Text('Retry Analysis'),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : _buildImportStudioStepContent(
                                currentStep: currentStep,
                                previewSubTab: previewSubTab,
                                setModalState: setModalState,
                                isDark: isDark,
                                cardBg: cardBg,
                                borderColor: borderColor,
                                textMuted: textMuted,
                                primaryGreen: primaryGreen,
                                campaigns: campaigns,
                                selectedCampaignId: selectedCampaignId,
                                sheetNames: sheetNames,
                                selectedSheet: selectedSheet,
                                destinationInfo: destinationInfo,
                                totalRows: totalRows,
                                validRowsCount: validRowsCount,
                                duplicateCount: duplicateCount,
                                detectedHeaders: detectedHeaders,
                                selectedHeaders: selectedHeaders,
                                duplicatesList: duplicatesList,
                                duplicateDecisions: duplicateDecisions,
                                duplicateFilterIndex: duplicateFilterIndex,
                                onDuplicateFilterChanged: (idx) => setModalState(() => duplicateFilterIndex = idx),
                                isFullScreen: isFullScreen,
                                onToggleFullScreen: () => setModalState(() => isFullScreen = !isFullScreen),
                                duplicateSortMode: duplicateSortMode,
                                onDuplicateSortChanged: (mode) => setModalState(() => duplicateSortMode = mode),
                                previewRows: previewRows,
                                skipDuplicates: skipDuplicates,
                                assignmentMode: assignmentMode,
                                salesUsers: salesUsers,
                                multiSelectedTelecallerIds: multiSelectedTelecallerIds,
                                selectedEmployees: selectedEmployees,
                                specificTelecallerId: specificTelecallerId,
                                onAssignmentModeChanged: (mode) => setModalState(() => assignmentMode = mode),
                                onSpecificTelecallerChanged: (id) => setModalState(() => specificTelecallerId = id),
                                onMultiSelectedTelecallerIdsChanged: (ids) => setModalState(() => multiSelectedTelecallerIds = ids),
                                onCampaignChanged: (newCamp) {
                                  setModalState(() => selectedCampaignId = newCamp);
                                  runPreview(newCamp, selectedSheet);
                                },
                                onSheetChanged: (newSheet) {
                                  setModalState(() => selectedSheet = newSheet);
                                  runPreview(selectedCampaignId, newSheet);
                                },
                                followUpList: followUpList,
                                scheduleFollowUps: scheduleFollowUps,
                                onScheduleFollowUpsChanged: (val) {
                                  setModalState(() {
                                    scheduleFollowUps = val;
                                    if (scheduleFollowUps && followUpList.isNotEmpty) {
                                      previewSubTab = 2;
                                    }
                                  });
                                },
                                onPreviewSubTabChanged: (val) {
                                  setModalState(() => previewSubTab = val);
                                },
                                context: context,
                              )),
                  ),

                  // Bottom Action Footer
                    Container(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: borderColor)),
                      color: isDark ? const Color(0xFF1E293B).withValues(alpha: 0.3) : const Color(0xFFF8FAFC),
                      ),
                      child: Row(
                        children: [
                        if (currentStep > 1)
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              side: BorderSide(color: borderColor),
                            ),
                            onPressed: () => setModalState(() => currentStep--),
                            child: const Text('Back'),
                          )
                        else
                          TextButton(
                            onPressed: () => Navigator.pop(dialogCtx),
                            child: const Text('Cancel'),
                          ),
                        const Spacer(),
                        if (currentStep < 3)
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: primaryGreen,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                            ),
                            onPressed: isLoadingPreview || previewError != null
                                ? null
                                : () => setModalState(() => currentStep++),
                            child: Text(
                              currentStep == 1 ? 'Preview Headers & Duplicates' : 'Proceed to Allocation',
                            ),
                          )
                        else
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: primaryGreen,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
                            ),
                            onPressed: () {
                              if (assignmentMode == 'ROUND_ROBIN' && multiSelectedTelecallerIds.isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Please select at least one telecaller for round-robin assignment'),
                                  ),
                                );
                                return;
                              }
                              final targetSpecificId = specificTelecallerId;
                              if (assignmentMode == 'SPECIFIC' && targetSpecificId == null) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Please select a specific telecaller'),
                                  ),
                                );
                                return;
                              }

                              final excludedRows = duplicatesList
                                  .where((d) => (duplicateDecisions[(d['rowNumber'] as num?)?.toInt() ?? 0] ?? 'SKIP') == 'SKIP')
                                  .map((d) => (d['rowNumber'] as num).toInt())
                                  .toList();
                              final updateRows = duplicatesList
                                  .where((d) => (duplicateDecisions[(d['rowNumber'] as num?)?.toInt() ?? 0] ?? 'SKIP') == 'UPDATE')
                                  .map((d) => (d['rowNumber'] as num).toInt())
                                  .toList();
                              final keepRows = duplicatesList
                                  .where((d) => (duplicateDecisions[(d['rowNumber'] as num?)?.toInt() ?? 0] ?? 'SKIP') == 'KEEP')
                                  .map((d) => (d['rowNumber'] as num).toInt())
                                  .toList();

                              Navigator.pop(dialogCtx);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Importing ${selectedHeaders.length} columns from "${selectedSheet ?? file.name}" (${updateRows.length} updating, ${keepRows.length} new duplicates, ${excludedRows.length} skipped)...',
                                  ),
                                ),
                              );

                              context.read<CrmLeadsBloc>().add(
                                    CrmLeadsExcelImported(
                                      file.bytes!,
                              file.name,
                                      campaignId: selectedCampaignId,
                                      sheetName: selectedSheet,
                                      selectedHeaders: selectedHeaders.toList(),
                                      assignmentMode: assignmentMode,
                                      telecallerId: assignmentMode == 'SPECIFIC' ? specificTelecallerId : null,
                                      assignedTelecallerIds:
                                          assignmentMode == 'ROUND_ROBIN' ? multiSelectedTelecallerIds : null,
                                      skipDuplicates: skipDuplicates,
                                      excludedRowNumbers: excludedRows,
                                      keepRowNumbers: keepRows,
                                      updateRowNumbers: updateRows,
                                      scheduleFollowUps: scheduleFollowUps,
                                      customFollowUps: scheduleFollowUps ? followUpList : null,
                                    ),
                                  );
                            },
                            child: const Text(
                              'Confirm & Import Leads',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildStepIndicator({
    required int stepNumber,
    required String title,
    required bool isActive,
    required bool isPassed,
    required VoidCallback onTap,
    required bool isDark,
    required Color primaryColor,
  }) {
    final textColor = isActive
        ? (isDark ? Colors.white : Colors.black87)
        : (isPassed ? primaryColor : (isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)));

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isActive
                    ? primaryColor
                    : (isPassed ? primaryColor.withValues(alpha: 0.15) : Colors.transparent),
                border: Border.all(
                  color: isActive || isPassed ? primaryColor : (isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1)),
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                '$stepNumber',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: isActive ? Colors.white : (isPassed ? primaryColor : (isDark ? Colors.white70 : Colors.black54)),
                ),
              ),
            ),
            const SizedBox(width: 8),
                          Text(
              title,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                color: textColor,
              ),
                          ),
                        ],
                      ),
      ),
    );
  }

  Widget _buildImportStudioStepContent({
    required int currentStep,
    required int previewSubTab,
    required void Function(void Function()) setModalState,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color textMuted,
    required Color primaryGreen,
    required List<CrmCampaign> campaigns,
    required String? selectedCampaignId,
    required List<String> sheetNames,
    required String? selectedSheet,
    required Map<String, dynamic>? destinationInfo,
    required int totalRows,
    required int validRowsCount,
    required int duplicateCount,
    required List<Map<String, dynamic>> detectedHeaders,
    required Set<String> selectedHeaders,
    required List<Map<String, dynamic>> duplicatesList,
    required Map<int, String> duplicateDecisions,
    required int duplicateFilterIndex,
    required void Function(int) onDuplicateFilterChanged,
    required bool isFullScreen,
    required VoidCallback onToggleFullScreen,
    required String duplicateSortMode,
    required void Function(String) onDuplicateSortChanged,
    required List<Map<String, dynamic>> previewRows,
    required bool skipDuplicates,
    required String assignmentMode,
    required List<CrmSalesUser> salesUsers,
    required List<int> multiSelectedTelecallerIds,
    required List<CrmSalesUser> selectedEmployees,
    required int? specificTelecallerId,
    required void Function(String) onAssignmentModeChanged,
    required void Function(int?) onSpecificTelecallerChanged,
    required void Function(List<int>) onMultiSelectedTelecallerIdsChanged,
    required void Function(String?) onCampaignChanged,
    required void Function(String?) onSheetChanged,
    required List<Map<String, dynamic>> followUpList,
    required bool scheduleFollowUps,
    required void Function(bool) onScheduleFollowUpsChanged,
    required void Function(int) onPreviewSubTabChanged,
    required BuildContext context,
  }) {
    if (currentStep == 1) {
      // Step 1: Destination & Sheet Selection
      return SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Import Destination Details',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Verify which campaign and worksheet these leads will be placed into.',
              style: TextStyle(fontSize: 12, color: textMuted),
                    ),
                    const SizedBox(height: 16),

            // Sheet selector
            if (sheetNames.length > 1) ...[
              const Text('Excel Sheet / Tab *', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              NbDropdownButtonFormField<String>(
                isExpanded: true,
                value: selectedSheet,
                decoration: InputDecoration(
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  isDense: true,
                ),
                items: sheetNames.map((s) {
                  return DropdownMenuItem<String>(
                    value: s,
                    child: Text(s, overflow: TextOverflow.ellipsis),
                  );
                }).toList(),
                onChanged: onSheetChanged,
              ),
              const SizedBox(height: 16),
            ],

            // Campaign selector
            const Text('Target Campaign *', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    NbDropdownButtonFormField<String?>(
                      isExpanded: true,
              value: selectedCampaignId,
              decoration: InputDecoration(
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        isDense: true,
                      ),
                      items: campaigns.map((c) {
                        return DropdownMenuItem<String?>(
                          value: c.id,
                          child: Text('${c.name} (${c.code})', overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
              onChanged: onCampaignChanged,
                    ),
                    const SizedBox(height: 20),

            // Destination Summary Box
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                    const Text(
                    'Target Scope Summary',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _buildDetailField(
                          'Target Campaign',
                          destinationInfo?['campaignName']?.toString() ?? 'Pre-Sales',
                          textMuted,
                        ),
                      ),
                      Expanded(
                        child: _buildDetailField(
                          'Project',
                          destinationInfo?['projectName']?.toString() ?? 'NB Infra Projects',
                          textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _buildDetailField(
                          'Active Sheet',
                          selectedSheet ?? 'Default Sheet',
                          textMuted,
                        ),
                      ),
                      Expanded(
                        child: _buildDetailField(
                          'Detected Records',
                          '$totalRows rows in sheet',
                          textMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Click "Preview Headers & Duplicates" below to inspect duplicate records, select/unselect columns, and preview sample rows before final import.',
              style: TextStyle(fontSize: 12, color: textMuted),
            ),
          ],
        ),
      );
    }

    if (currentStep == 2) {
      // Step 2: Preview & Headers Configuration
      return Column(
        children: [
          // Stat chips row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: cardBg,
              border: Border(bottom: BorderSide(color: borderColor)),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                _buildMetricChip('Total Rows', '$totalRows', isDark),
                _buildMetricChip('Valid Leads', '$validRowsCount', isDark),
                _buildMetricChip(
                  'Duplicates',
                  '$duplicateCount',
                  isDark,
                  highlight: duplicateCount > 0,
                ),
                _buildMetricChip(
                  'Headers Selected',
                  '${selectedHeaders.length} of ${detectedHeaders.length}',
                  isDark,
                ),
                if (followUpList.isNotEmpty)
                  _buildMetricChip(
                    'Follow-ups Detected',
                    '${followUpList.length}',
                    isDark,
                    highlight: true,
                  ),
              ],
            ),
          ),

          // Follow-up Detection & Strategy Switcher Banner
          if (followUpList.isNotEmpty)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: scheduleFollowUps
                    ? primaryGreen.withValues(alpha: isDark ? 0.12 : 0.07)
                    : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: scheduleFollowUps ? primaryGreen.withValues(alpha: 0.35) : borderColor,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Follow-ups Detected in Sheet (${followUpList.length} leads)',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: scheduleFollowUps ? primaryGreen : (isDark ? Colors.white : Colors.black87),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: primaryGreen.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '${followUpList.where((f) => f['enabled'] != false).length} to schedule',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: primaryGreen,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          scheduleFollowUps
                              ? 'Follow-ups will be scheduled directly into CRM for assigned telecallers with reminder date, time & remarks.'
                              : 'Follow-up date/time will be kept as plain text columns in lead records without scheduling CRM reminders.',
                          style: TextStyle(fontSize: 11, color: textMuted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment<bool>(
                        value: true,
                        label: Text('Schedule in CRM', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                      ),
                      ButtonSegment<bool>(
                        value: false,
                        label: Text('Text Only', style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                    selected: {scheduleFollowUps},
                    onSelectionChanged: (Set<bool> val) {
                      onScheduleFollowUpsChanged(val.first);
                    },
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ],
              ),
            ),

          // Sub-tabs bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: borderColor)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildSubTabButton(
                    title: 'Column Headers (${detectedHeaders.length})',
                    isSelected: previewSubTab == 0,
                    onTap: () => onPreviewSubTabChanged(0),
                    primaryColor: primaryGreen,
                  ),
                  const SizedBox(width: 8),
                  _buildSubTabButton(
                    title: 'Duplicate Leads ($duplicateCount)',
                    isSelected: previewSubTab == 1,
                    onTap: () => onPreviewSubTabChanged(1),
                    primaryColor: primaryGreen,
                  ),
                  if (followUpList.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    _buildSubTabButton(
                      title: 'Follow-ups Preview (${followUpList.length})',
                      isSelected: previewSubTab == 2,
                      onTap: () => onPreviewSubTabChanged(2),
                      primaryColor: primaryGreen,
                    ),
                  ],
                  const SizedBox(width: 8),
                  _buildSubTabButton(
                    title: 'Data Rows Preview (${previewRows.length})',
                    isSelected: previewSubTab == 3 || (followUpList.isEmpty && previewSubTab == 2),
                    onTap: () => onPreviewSubTabChanged(followUpList.isNotEmpty ? 3 : 2),
                    primaryColor: primaryGreen,
                  ),
                ],
              ),
            ),
          ),

          // Sub-tab content
          Expanded(
            child: previewSubTab == 0
                ? _buildHeadersTab(
                    detectedHeaders: detectedHeaders,
                    selectedHeaders: selectedHeaders,
                    setModalState: setModalState,
                    textMuted: textMuted,
                    borderColor: borderColor,
                    isDark: isDark,
                  )
                : (previewSubTab == 1
                    ? _buildDuplicatesTab(
                        duplicatesList: duplicatesList,
                        duplicateDecisions: duplicateDecisions,
                        skipDuplicates: skipDuplicates,
                        setModalState: setModalState,
                        textMuted: textMuted,
                        borderColor: borderColor,
                        isDark: isDark,
                        context: context,
                        filterIndex: duplicateFilterIndex,
                        onFilterChanged: onDuplicateFilterChanged,
                        isFullScreen: isFullScreen,
                        onToggleFullScreen: onToggleFullScreen,
                        duplicateSortMode: duplicateSortMode,
                        onSortChanged: onDuplicateSortChanged,
                      )
                    : ((previewSubTab == 2 && followUpList.isNotEmpty)
                        ? _buildImportFollowUpsTab(
                            context: context,
                            followUpList: followUpList,
                            scheduleFollowUps: scheduleFollowUps,
                            setModalState: setModalState,
                            textMuted: textMuted,
                            borderColor: borderColor,
                            isDark: isDark,
                            primaryColor: primaryGreen,
                          )
                        : _buildRowsPreviewTab(
                            previewRows: previewRows,
                            detectedHeaders: detectedHeaders,
                            selectedHeaders: selectedHeaders,
                            borderColor: borderColor,
                            textMuted: textMuted,
                            isDark: isDark,
                          ))),
          ),
        ],
      );
    }

    // Step 3: Allocation & Finalize
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
                    const Text(
            'Telecaller Allocation Rule',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Choose how the incoming valid leads will be distributed among your pre-sales telecallers.',
            style: TextStyle(fontSize: 12, color: textMuted),
          ),
          const SizedBox(height: 12),

          // Allocation Radio 1: Round-Robin
                    RadioListTile<String>(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: 'ROUND_ROBIN',
                      groupValue: assignmentMode,
            title: const Text('Round-Robin distribution across selected telecallers',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            subtitle: Text('Evenly distribute leads among selected agents',
                style: TextStyle(fontSize: 11, color: textMuted)),
            onChanged: (val) => onAssignmentModeChanged(val ?? 'ROUND_ROBIN'),
                    ),

                    if (assignmentMode == 'ROUND_ROBIN') ...[
                      Padding(
                        padding: const EdgeInsets.only(left: 32, bottom: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            InkWell(
                              onTap: () => _showTelecallerMultiSelectDialog(
                                context: context,
                                salesUsers: salesUsers,
                                initialSelected: multiSelectedTelecallerIds,
                      onConfirm: (updated) => onMultiSelectedTelecallerIdsChanged(updated),
                              ),
                              child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                decoration: BoxDecoration(
                        border: Border.all(color: borderColor),
                        borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        multiSelectedTelecallerIds.isEmpty
                                  ? 'Select telecallers for round-robin...'
                                            : '${multiSelectedTelecallerIds.length} telecaller(s) selected (Click to modify)',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                fontWeight: multiSelectedTelecallerIds.isEmpty
                                    ? FontWeight.normal
                                    : FontWeight.bold,
                                        ),
                                      ),
                                    ),
                          const Text('Change', style: TextStyle(fontSize: 12, color: Color(0xFF2563EB))),
                                  ],
                                ),
                              ),
                            ),
                            if (selectedEmployees.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: selectedEmployees.map((emp) {
                                  return Chip(
                                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                                    label: Text(emp.fullName, style: const TextStyle(fontSize: 11)),
                                    deleteIcon: const Icon(Icons.close, size: 14),
                          onDeleted: () {
                            final updated = List<int>.from(multiSelectedTelecallerIds)..remove(emp.employeeId);
                            onMultiSelectedTelecallerIdsChanged(updated);
                          },
                                  );
                                }).toList(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],

          // Allocation Radio 2: Specific Telecaller
                    RadioListTile<String>(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: 'SPECIFIC',
                      groupValue: assignmentMode,
            title: const Text('Allocate all leads to one specific telecaller',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            subtitle: Text('Directly assign every row in this batch to a chosen telecaller',
                style: TextStyle(fontSize: 11, color: textMuted)),
            onChanged: (val) => onAssignmentModeChanged(val ?? 'SPECIFIC'),
                    ),

                    if (assignmentMode == 'SPECIFIC') ...[
                      Padding(
                        padding: const EdgeInsets.only(left: 32, bottom: 8),
                        child: NbDropdownButtonFormField<int?>(
                          isExpanded: true,
                value: specificTelecallerId,
                decoration: InputDecoration(
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            isDense: true,
                            hintText: 'Choose specific telecaller...',
                          ),
                          items: salesUsers.map((u) {
                            return DropdownMenuItem<int?>(
                              value: u.employeeId,
                              child: Text('${u.fullName} (#${u.employeeId})', overflow: TextOverflow.ellipsis),
                            );
                          }).toList(),
                onChanged: (val) => onSpecificTelecallerChanged(val),
                        ),
                      ),
                    ],

          // Allocation Radio 3: Unassigned / Waiting List
                    RadioListTile<String>(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: 'UNASSIGNED',
                      groupValue: assignmentMode,
            title: const Text('Leave in Waiting List (WL) / Auto-dispatch',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            subtitle: Text('Leads will enter unallocated pool or be dispatched when callers are available',
                style: TextStyle(fontSize: 11, color: textMuted)),
            onChanged: (val) => onAssignmentModeChanged(val ?? 'UNASSIGNED'),
          ),

                    const SizedBox(height: 12),
                    const Divider(),
          const SizedBox(height: 12),

          // Final Review Box
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Final Import Summary',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _buildDetailField(
                        'Destination Campaign',
                        destinationInfo?['campaignName']?.toString() ?? 'Default',
                        textMuted,
                      ),
                    ),
                    Expanded(
                      child: _buildDetailField(
                        'Sheet Name',
                        selectedSheet ?? 'Default',
                        textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Builder(
                  builder: (_) {
                    final keptDupsCount = duplicatesList.where((d) {
                      final r = (d['rowNumber'] as num?)?.toInt() ?? 0;
                      return (duplicateDecisions[r] ?? 'SKIP') == 'KEEP';
                    }).length;
                    final updatedDupsCount = duplicatesList.where((d) {
                      final r = (d['rowNumber'] as num?)?.toInt() ?? 0;
                      return (duplicateDecisions[r] ?? 'SKIP') == 'UPDATE';
                    }).length;
                    final skippedDupsCount = duplicatesList.length - keptDupsCount - updatedDupsCount;
                    return Row(
                      children: [
                        Expanded(
                          child: _buildDetailField(
                            'Headers to Import',
                            '${selectedHeaders.length} of ${detectedHeaders.length} columns selected',
                            textMuted,
                          ),
                        ),
                        Expanded(
                          child: _buildDetailField(
                            'Expected Leads to Import',
                            '${validRowsCount + keptDupsCount} leads to add, $updatedDupsCount to update ($skippedDupsCount skipped)',
                            textMuted,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                if (followUpList.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Builder(
                    builder: (_) {
                      final scheduledCount = followUpList.where((f) => f['enabled'] != false).length;
                      return _buildDetailField(
                        'Scheduled Follow-ups',
                        scheduleFollowUps
                            ? '$scheduledCount follow-ups to schedule in CRM (${followUpList.length - scheduledCount} skipped)'
                            : 'Kept as plain text columns only (CRM reminders disabled)',
                        textMuted,
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeadersTab({
    required List<Map<String, dynamic>> detectedHeaders,
    required Set<String> selectedHeaders,
    required void Function(void Function()) setModalState,
    required Color textMuted,
    required Color borderColor,
    required bool isDark,
  }) {
    return Column(
      children: [
        // Quick toggle buttons
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Text(
                'Select columns to import:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textMuted),
              ),
              const Spacer(),
              TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () {
                  setModalState(() {
                    selectedHeaders.clear();
                    selectedHeaders.addAll(
                      detectedHeaders
                          .map((h) => h['header']?.toString() ?? '')
                          .where((h) => h.isNotEmpty),
                    );
                  });
                },
                child: const Text('Select All', style: TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 8),
              TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () {
                  setModalState(() => selectedHeaders.clear());
                },
                child: const Text('Deselect All', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        const Divider(height: 1),

        // List of headers
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: detectedHeaders.length,
            separatorBuilder: (_, __) => Divider(height: 1, color: borderColor),
            itemBuilder: (ctx, idx) {
              final h = detectedHeaders[idx];
              final headerName = h['header']?.toString() ?? '';
              final isExisting = h['isExisting'] == true;
              final isPhone = h['isPhone'] == true;
              final isName = h['isName'] == true;
              final sampleValues = List<dynamic>.from(h['sampleValues'] ?? []);
              final isSelected = selectedHeaders.contains(headerName);

              return CheckboxListTile(
                      dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                value: isSelected,
                      activeColor: const Color(0xFF16A34A),
                onChanged: (val) {
                  setModalState(() {
                    if (val == true) {
                      selectedHeaders.add(headerName);
                    } else {
                      selectedHeaders.remove(headerName);
                    }
                  });
                },
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        headerName,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (isPhone || isName)
                      Container(
                        margin: const EdgeInsets.only(right: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF2563EB).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          isPhone ? 'Phone' : 'Lead Name',
                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF2563EB)),
                        ),
                      ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: isExisting
                            ? (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0))
                            : const Color(0xFF16A34A).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        isExisting ? 'Existing CRM Field' : 'New Column',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: isExisting
                              ? (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569))
                              : const Color(0xFF16A34A),
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: sampleValues.isNotEmpty
                    ? Text(
                        'Sample: ${sampleValues.join(', ')}',
                        style: TextStyle(fontSize: 11, color: textMuted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    : null,
              );
            },
          ),
        ),
      ],
    );
  }

  int _countExtraFieldsForDuplicate(Map<String, dynamic> dup) {
    final rowData = dup['rowData'] is Map ? Map<String, dynamic>.from(dup['rowData'] as Map) : <String, dynamic>{};
    final existingLead = dup['existingLead'] is Map ? Map<String, dynamic>.from(dup['existingLead'] as Map) : null;
    final existingCf = (existingLead != null && existingLead['customFields'] is Map)
        ? Map<String, dynamic>.from(existingLead['customFields'] as Map)
        : <String, dynamic>{};
    int count = 0;
    for (final e in rowData.entries) {
      final k = e.key.trim();
      final lower = k.toLowerCase();
      if (lower.contains('phone') ||
          lower.contains('mobile') ||
          lower.contains('name') ||
          lower.contains('email') ||
          lower.startsWith('empty') ||
          lower.startsWith('__empty')) {
        continue;
      }
      final val = e.value?.toString().trim();
      if (val == null || val.isEmpty || val == 'null') continue;

      final existingVal = existingCf[k] ?? existingCf[lower] ?? existingLead?[k];
      if (existingVal == null || existingVal.toString().trim().isEmpty) {
        count++;
      }
    }
    return count;
  }

  Widget _buildDuplicatesTab({
    required List<Map<String, dynamic>> duplicatesList,
    required Map<int, String> duplicateDecisions,
    required bool skipDuplicates,
    required void Function(void Function()) setModalState,
    required Color textMuted,
    required Color borderColor,
    required bool isDark,
    required BuildContext context,
    required int filterIndex,
    required void Function(int) onFilterChanged,
    required bool isFullScreen,
    required VoidCallback onToggleFullScreen,
    required String duplicateSortMode,
    required void Function(String) onSortChanged,
  }) {
    final totalCount = duplicatesList.length;
    final skipCount = duplicatesList.where((d) {
      final r = (d['rowNumber'] as num?)?.toInt() ?? 0;
      return (duplicateDecisions[r] ?? 'SKIP') == 'SKIP';
    }).length;
    final updateCount = duplicatesList.where((d) {
      final r = (d['rowNumber'] as num?)?.toInt() ?? 0;
      return (duplicateDecisions[r] ?? 'SKIP') == 'UPDATE';
    }).length;
    final keepCount = duplicatesList.where((d) {
      final r = (d['rowNumber'] as num?)?.toInt() ?? 0;
      return (duplicateDecisions[r] ?? 'SKIP') == 'KEEP';
    }).length;
    final sameCampCount = duplicatesList.where((d) => d['isSameCampaign'] == true).length;
    final otherCampCount = totalCount - sameCampCount;

    final displayedList = duplicatesList.where((d) {
      if (filterIndex == 1) return d['isSameCampaign'] == true;
      if (filterIndex == 2) return d['isSameCampaign'] != true;
      return true;
    }).toList();

    displayedList.sort((a, b) {
      final rA = (a['rowNumber'] as num?)?.toInt() ?? 0;
      final rB = (b['rowNumber'] as num?)?.toInt() ?? 0;
      switch (duplicateSortMode) {
        case 'ROW_DESC':
          return rB.compareTo(rA);
        case 'EXTRA_DATA_FIRST':
          final extraA = _countExtraFieldsForDuplicate(a);
          final extraB = _countExtraFieldsForDuplicate(b);
          if (extraA != extraB) return extraB.compareTo(extraA);
          return rA.compareTo(rB);
        case 'TARGET_FIRST':
          final isSameA = a['isSameCampaign'] == true ? 1 : 0;
          final isSameB = b['isSameCampaign'] == true ? 1 : 0;
          if (isSameA != isSameB) return isSameB.compareTo(isSameA);
          return rA.compareTo(rB);
        case 'NAME_ASC':
          final nameA = (a['rowData'] is Map ? (a['rowData']['name'] ?? a['rowData']['Name'] ?? '') : '').toString().toLowerCase();
          final nameB = (b['rowData'] is Map ? (b['rowData']['name'] ?? b['rowData']['Name'] ?? '') : '').toString().toLowerCase();
          final comp = nameA.compareTo(nameB);
          return comp != 0 ? comp : rA.compareTo(rB);
        case 'DECISION':
          final decA = duplicateDecisions[rA] ?? 'SKIP';
          final decB = duplicateDecisions[rB] ?? 'SKIP';
          final comp = decA.compareTo(decB);
          return comp != 0 ? comp : rA.compareTo(rB);
        case 'ROW_ASC':
        default:
          return rA.compareTo(rB);
      }
    });

    final screenWidth = MediaQuery.of(context).size.width;
    final isNarrowScreen = screenWidth < 900;

    return Column(
      children: [
        // Top Action & Filter Bar (Compact & Comprehensive)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B).withValues(alpha: 0.6) : const Color(0xFFF1F5F9),
            border: Border(bottom: BorderSide(color: borderColor)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top Row: Count & Bulk Actions
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '$totalCount duplicate leads identified',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                        if (sameCampCount > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDC2626).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: const Color(0xFFDC2626).withValues(alpha: 0.3)),
                            ),
                            child: Text(
                              '$sameCampCount in Target Campaign',
                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFFDC2626)),
                            ),
                          ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white.withValues(alpha: 0.06) : Colors.black.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '$skipCount Skip • $updateCount Merge Extra • $keepCount Import New',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: textMuted),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Bulk Action: Skip All
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      side: const BorderSide(color: Color(0xFFDC2626)),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.block_rounded, size: 14),
                    label: const Text('Skip All', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                    onPressed: () {
                      setModalState(() {
                        for (final d in duplicatesList) {
                          final r = (d['rowNumber'] as num?)?.toInt() ?? 0;
                          if (r > 0) duplicateDecisions[r] = 'SKIP';
                        }
                      });
                    },
                  ),
                  const SizedBox(width: 6),
                  // Bulk Action: Merge All (Add extra data to existing leads)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4F46E5),
                      side: const BorderSide(color: Color(0xFF4F46E5)),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.call_merge_rounded, size: 14),
                    label: const Text('Merge All', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                    onPressed: () {
                      setModalState(() {
                        for (final d in duplicatesList) {
                          final r = (d['rowNumber'] as num?)?.toInt() ?? 0;
                          if (r > 0) duplicateDecisions[r] = 'UPDATE';
                        }
                      });
                    },
                  ),
                  const SizedBox(width: 6),
                  // Bulk Action: Keep All
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF16A34A),
                      side: const BorderSide(color: Color(0xFF16A34A)),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.add_circle_outline_rounded, size: 14),
                    label: const Text('Keep All', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                    onPressed: () {
                      setModalState(() {
                        for (final d in duplicatesList) {
                          final r = (d['rowNumber'] as num?)?.toInt() ?? 0;
                          if (r > 0) duplicateDecisions[r] = 'KEEP';
                        }
                      });
                    },
                  ),
                  const SizedBox(width: 6),
                  // Full Screen Toggle Action Button
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isFullScreen ? const Color(0xFF2563EB) : (isDark ? Colors.white70 : const Color(0xFF475569)),
                      side: BorderSide(color: isFullScreen ? const Color(0xFF2563EB) : borderColor),
                      backgroundColor: isFullScreen ? const Color(0xFF2563EB).withValues(alpha: 0.1) : null,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: Icon(isFullScreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, size: 15),
                    label: Text(isFullScreen ? 'Exit Full Screen' : 'Full Screen', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                    onPressed: onToggleFullScreen,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              // Filter Chips & Sorting Row
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Filter Scope: ', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: textMuted)),
                        const SizedBox(width: 6),
                        _buildDuplicateFilterChip(
                          label: 'All Duplicates ($totalCount)',
                          isSelected: filterIndex == 0,
                          onTap: () => onFilterChanged(0),
                          isDark: isDark,
                        ),
                        const SizedBox(width: 6),
                        _buildDuplicateFilterChip(
                          label: 'Target Campaign Only ($sameCampCount)',
                          isSelected: filterIndex == 1,
                          onTap: () => onFilterChanged(1),
                          isDark: isDark,
                          accentColor: const Color(0xFFDC2626),
                        ),
                        const SizedBox(width: 6),
                        _buildDuplicateFilterChip(
                          label: 'Other Campaign / Sheet ($otherCampCount)',
                          isSelected: filterIndex == 2,
                          onTap: () => onFilterChanged(2),
                          isDark: isDark,
                          accentColor: const Color(0xFF2563EB),
                        ),
                      ],
                    ),
                  ),
                  // Sort By Selector
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      border: Border.all(color: borderColor),
                      borderRadius: BorderRadius.circular(6),
                      color: isDark ? const Color(0xFF0F172A) : Colors.white,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.sort_rounded, size: 15, color: Color(0xFF2563EB)),
                        const SizedBox(width: 4),
                        DropdownButtonHideUnderline(
                          child: NbDropdownButton<String>(
                            value: duplicateSortMode,
                            isDense: true,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                            items: const [
                              DropdownMenuItem(value: 'ROW_ASC', child: Text('Sort: Row (1 → N)')),
                              DropdownMenuItem(value: 'ROW_DESC', child: Text('Sort: Row (N → 1)')),
                              DropdownMenuItem(value: 'EXTRA_DATA_FIRST', child: Text('Sort: Extra Data First ✨')),
                              DropdownMenuItem(value: 'TARGET_FIRST', child: Text('Sort: Target Campaign First')),
                              DropdownMenuItem(value: 'DECISION', child: Text('Sort: Decision (Skip/Merge/Keep)')),
                              DropdownMenuItem(value: 'NAME_ASC', child: Text('Sort: Name (A-Z)')),
                            ],
                            onChanged: (val) {
                              if (val != null) onSortChanged(val);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Duplicates List
        Expanded(
          child: displayedList.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle_outline_rounded, size: 36, color: const Color(0xFF16A34A)),
                      const SizedBox(height: 8),
                      Text(
                        totalCount == 0 ? 'No Duplicates Found' : 'No duplicates match this filter',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        totalCount == 0
                            ? 'All leads in this sheet are brand new for this campaign.'
                            : 'Select another filter above to view duplicate entries.',
                        style: TextStyle(fontSize: 12, color: textMuted),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: displayedList.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (ctx, idx) {
                    final d = displayedList[idx];
                    final rowNum = (d['rowNumber'] as num?)?.toInt() ?? (idx + 1);
                    final name = d['name']?.toString() ?? 'Unnamed';
                    final phone = d['phone']?.toString() ?? '';
                    final email = d['email']?.toString() ?? '';
                    final isExistingInCrm = d['duplicateType'] == 'EXISTING_IN_CRM';
                    final isSameCampaign = d['isSameCampaign'] == true;
                    final existingLead = d['existingLead'] is Map ? Map<String, dynamic>.from(d['existingLead'] as Map) : null;
                    final incomingRow = d['incomingRow'] is Map ? Map<String, dynamic>.from(d['incomingRow'] as Map) : null;
                    final priorRow = d['priorRow'] is Map ? Map<String, dynamic>.from(d['priorRow'] as Map) : null;

                    final decision = duplicateDecisions[rowNum] ?? 'SKIP';

                    // Color Differentiation by Duplicate Match Type
                    Color cardBorderColor;
                    Color cardBgColor;
                    Color cardHeaderBgColor;

                    if (isSameCampaign) {
                      // 1. Target Campaign Duplicate: Rose / Red Theme
                      cardBorderColor = decision == 'UPDATE'
                          ? const Color(0xFF2563EB)
                          : (decision == 'KEEP' ? const Color(0xFF16A34A) : const Color(0xFFE11D48));
                      cardBgColor = isDark ? const Color(0xFF1C1315) : const Color(0xFFFFF9F9);
                      cardHeaderBgColor = isDark ? const Color(0xFF2E1418) : const Color(0xFFFFE4E6);
                    } else if (isExistingInCrm) {
                      // 2. Other Campaign Duplicate: Blue / Indigo Theme
                      cardBorderColor = decision == 'KEEP'
                          ? const Color(0xFF16A34A)
                          : (decision == 'UPDATE' ? const Color(0xFF2563EB) : const Color(0xFF3B82F6));
                      cardBgColor = isDark ? const Color(0xFF10192A) : const Color(0xFFF4F8FF);
                      cardHeaderBgColor = isDark ? const Color(0xFF172544) : const Color(0xFFDBEAFE);
                    } else {
                      // 3. Sheet Duplicate: Amber / Orange Theme
                      cardBorderColor = decision == 'KEEP'
                          ? const Color(0xFF16A34A)
                          : const Color(0xFFD97706);
                      cardBgColor = isDark ? const Color(0xFF20190E) : const Color(0xFFFFFDF5);
                      cardHeaderBgColor = isDark ? const Color(0xFF332512) : const Color(0xFFFEF3C7);
                    }

                    return Container(
                      decoration: BoxDecoration(
                        color: cardBgColor,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: cardBorderColor, width: decision != 'SKIP' ? 1.8 : 1.3),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Card Header: Row Number, Scope Badge, History Icon Button & Header Action Pills
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: cardHeaderBgColor,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(9)),
                              border: Border(bottom: BorderSide(color: cardBorderColor.withValues(alpha: 0.3))),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  'Row #$rowNum',
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      // Scope Tag
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                        decoration: BoxDecoration(
                                          color: isSameCampaign
                                              ? const Color(0xFFDC2626).withValues(alpha: 0.15)
                                              : (isExistingInCrm
                                                  ? const Color(0xFF2563EB).withValues(alpha: 0.15)
                                                  : const Color(0xFFD97706).withValues(alpha: 0.15)),
                                          borderRadius: BorderRadius.circular(4),
                                          border: Border.all(
                                            color: isSameCampaign
                                                ? const Color(0xFFDC2626).withValues(alpha: 0.4)
                                                : (isExistingInCrm
                                                    ? const Color(0xFF2563EB).withValues(alpha: 0.4)
                                                    : const Color(0xFFD97706).withValues(alpha: 0.4)),
                                            width: 0.8,
                                          ),
                                        ),
                                        child: Text(
                                          isSameCampaign
                                              ? '🚨 Duplicate in Target Campaign'
                                              : (isExistingInCrm
                                                  ? '🔄 Matches Lead in: ${existingLead?['campaignName'] ?? 'Other Campaign'}'
                                                  : '📑 Duplicate in Sheet (First at Row #${priorRow?['rowNumber'] ?? '?'})'),
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: isSameCampaign
                                                ? const Color(0xFFDC2626)
                                                : (isExistingInCrm ? const Color(0xFF2563EB) : const Color(0xFFD97706)),
                                          ),
                                        ),
                                      ),

                                      // Lead History Button in Header
                                      if (existingLead != null)
                                        InkWell(
                                          onTap: () => _showDuplicateLeadHistoryModal(context, existingLead, isDark: isDark),
                                          borderRadius: BorderRadius.circular(5),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF6366F1).withValues(alpha: isDark ? 0.3 : 0.15),
                                              borderRadius: BorderRadius.circular(5),
                                              border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.5)),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: const [
                                                Icon(Icons.manage_history_rounded, size: 13, color: Color(0xFF6366F1)),
                                                SizedBox(width: 4),
                                                Text(
                                                  'View History',
                                                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF6366F1)),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                // Header Quick Action Pills
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _buildHeaderActionPill(
                                      label: 'Skip',
                                      icon: Icons.block_rounded,
                                      isSelected: decision == 'SKIP',
                                      color: const Color(0xFFDC2626),
                                      onTap: () => setModalState(() => duplicateDecisions[rowNum] = 'SKIP'),
                                      isDark: isDark,
                                    ),
                                    const SizedBox(width: 4),
                                    if (isExistingInCrm && !isSameCampaign) ...[
                                      _buildHeaderActionPill(
                                        label: 'Move & Import',
                                        icon: Icons.drive_file_move_rounded,
                                        isSelected: decision == 'KEEP',
                                        color: const Color(0xFF16A34A),
                                        onTap: () => setModalState(() => duplicateDecisions[rowNum] = 'KEEP'),
                                        isDark: isDark,
                                      ),
                                      const SizedBox(width: 4),
                                      _buildHeaderActionPill(
                                        label: 'Merge Extra',
                                        icon: Icons.call_merge_rounded,
                                        isSelected: decision == 'UPDATE',
                                        color: const Color(0xFF4F46E5),
                                        onTap: () => setModalState(() => duplicateDecisions[rowNum] = 'UPDATE'),
                                        isDark: isDark,
                                      ),
                                    ] else ...[
                                      _buildHeaderActionPill(
                                        label: 'Merge Extra',
                                        icon: Icons.call_merge_rounded,
                                        isSelected: decision == 'UPDATE',
                                        color: const Color(0xFF4F46E5),
                                        onTap: () => setModalState(() => duplicateDecisions[rowNum] = 'UPDATE'),
                                        isDark: isDark,
                                      ),
                                      const SizedBox(width: 4),
                                      _buildHeaderActionPill(
                                        label: 'Import New',
                                        icon: Icons.add_circle_outline_rounded,
                                        isSelected: decision == 'KEEP',
                                        color: const Color(0xFF16A34A),
                                        onTap: () => setModalState(() => duplicateDecisions[rowNum] = 'KEEP'),
                                        isDark: isDark,
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),

                          // Card Comparison Body: CRM Details vs Incoming Excel Row
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: isNarrowScreen
                                ? Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      _buildCrmLeadDetailsBox(
                                        lead: existingLead,
                                        isSameCampaign: isSameCampaign,
                                        isDark: isDark,
                                        borderColor: borderColor,
                                        textMuted: textMuted,
                                        priorRow: priorRow,
                                        context: context,
                                      ),
                                      const SizedBox(height: 10),
                                      _buildIncomingRowDetailsBox(
                                        rowNumber: rowNum,
                                        incomingRow: incomingRow,
                                        existingLead: existingLead,
                                        fallbackName: name,
                                        fallbackPhone: phone,
                                        fallbackEmail: email,
                                        isDark: isDark,
                                        borderColor: borderColor,
                                        textMuted: textMuted,
                                      ),
                                    ],
                                  )
                                : Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: _buildCrmLeadDetailsBox(
                                          lead: existingLead,
                                          isSameCampaign: isSameCampaign,
                                          isDark: isDark,
                                          borderColor: borderColor,
                                          textMuted: textMuted,
                                          priorRow: priorRow,
                                          context: context,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: _buildIncomingRowDetailsBox(
                                          rowNumber: rowNum,
                                          incomingRow: incomingRow,
                                          existingLead: existingLead,
                                          fallbackName: name,
                                          fallbackPhone: phone,
                                          fallbackEmail: email,
                                          isDark: isDark,
                                          borderColor: borderColor,
                                          textMuted: textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),

                          // Card Explanatory Footer & Action Buttons Inside Card
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF0F172A).withValues(alpha: 0.3) : const Color(0xFFF8FAFC),
                              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(9)),
                              border: Border(top: BorderSide(color: borderColor)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Action Consequence Banner
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Row(
                                    children: [
                                      Icon(
                                        !isSameCampaign && isExistingInCrm && decision == 'KEEP'
                                            ? Icons.drive_file_move_rounded
                                            : (decision == 'UPDATE'
                                                ? Icons.call_merge_rounded
                                                : (decision == 'KEEP'
                                                    ? Icons.add_circle_outline_rounded
                                                    : Icons.info_outline_rounded)),
                                        size: 13,
                                        color: !isSameCampaign && isExistingInCrm && decision == 'KEEP'
                                            ? const Color(0xFF16A34A)
                                            : (decision == 'UPDATE'
                                                ? const Color(0xFF4F46E5)
                                                : (decision == 'KEEP' ? const Color(0xFF16A34A) : textMuted)),
                                      ),
                                      const SizedBox(width: 5),
                                      Expanded(
                                        child: Text(
                                          !isSameCampaign && isExistingInCrm
                                              ? (decision == 'KEEP'
                                                  ? 'Will import lead into current campaign and DELETE from "${existingLead?['campaignName'] ?? 'other campaign'}".'
                                                  : (decision == 'UPDATE'
                                                      ? '✨ Will merge extra data from Excel row #$rowNum into existing CRM lead in "${existingLead?['campaignName'] ?? 'CRM'}" without creating a duplicate.'
                                                      : 'Will skip row #$rowNum. Lead stays in "${existingLead?['campaignName'] ?? 'previous campaign'}" untouched.'))
                                              : (isSameCampaign
                                                  ? (decision == 'UPDATE'
                                                      ? '✨ Will merge extra data from Excel row #$rowNum into existing CRM lead (${existingLead?['phone'] ?? phone}) without creating a duplicate.'
                                                      : (decision == 'KEEP'
                                                          ? 'Will create a separate duplicate lead record in this campaign.'
                                                          : 'Will skip row #$rowNum. Existing CRM lead (${existingLead?['phone'] ?? phone}) remains untouched.'))
                                                  : (decision == 'KEEP'
                                                      ? 'Will import this row as an additional lead (along with Row #${priorRow?['rowNumber'] ?? '?'}).'
                                                      : 'Will skip row #$rowNum. Only the first occurrence at Row #${priorRow?['rowNumber'] ?? '?'} will be imported.')),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: decision != 'SKIP' ? FontWeight.w600 : FontWeight.normal,
                                            color: decision == 'UPDATE'
                                                ? const Color(0xFF4F46E5)
                                                : (decision == 'KEEP' ? const Color(0xFF16A34A) : textMuted),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                // Embedded Choice Buttons inside Card
                                Row(
                                  children: [
                                    if (isExistingInCrm && !isSameCampaign) ...[
                                      // Action 1: Skip Lead (Default)
                                      _buildDecisionChoiceButton(
                                        label: 'Skip Lead',
                                        subtitle: 'Keep in ${existingLead?['campaignName'] ?? 'other campaign'}',
                                        icon: Icons.block_rounded,
                                        isSelected: decision == 'SKIP',
                                        color: const Color(0xFFDC2626),
                                        onTap: () => setModalState(() => duplicateDecisions[rowNum] = 'SKIP'),
                                        isDark: isDark,
                                      ),
                                      const SizedBox(width: 8),
                                      // Action 2: Move & Import (Delete from other campaign, import here)
                                      _buildDecisionChoiceButton(
                                        label: 'Move to Current',
                                        subtitle: 'Delete from old & import here',
                                        icon: Icons.drive_file_move_rounded,
                                        isSelected: decision == 'KEEP',
                                        color: const Color(0xFF16A34A),
                                        onTap: () => setModalState(() => duplicateDecisions[rowNum] = 'KEEP'),
                                        isDark: isDark,
                                      ),
                                      const SizedBox(width: 8),
                                      // Action 3: Merge Extra Data into Existing Lead
                                      _buildDecisionChoiceButton(
                                        label: 'Merge Extra Data',
                                        subtitle: 'Add new Excel fields to lead',
                                        icon: Icons.call_merge_rounded,
                                        isSelected: decision == 'UPDATE',
                                        color: const Color(0xFF4F46E5),
                                        onTap: () => setModalState(() => duplicateDecisions[rowNum] = 'UPDATE'),
                                        isDark: isDark,
                                      ),
                                    ] else if (isSameCampaign) ...[
                                      // Action 1: Skip Lead (Default)
                                      _buildDecisionChoiceButton(
                                        label: 'Skip Lead',
                                        subtitle: 'Leave CRM lead unchanged',
                                        icon: Icons.block_rounded,
                                        isSelected: decision == 'SKIP',
                                        color: const Color(0xFFDC2626),
                                        onTap: () => setModalState(() => duplicateDecisions[rowNum] = 'SKIP'),
                                        isDark: isDark,
                                      ),
                                      const SizedBox(width: 8),
                                      // Action 2: Merge Extra Data
                                      _buildDecisionChoiceButton(
                                        label: 'Merge Extra Data',
                                        subtitle: 'Add new Excel fields to lead',
                                        icon: Icons.call_merge_rounded,
                                        isSelected: decision == 'UPDATE',
                                        color: const Color(0xFF4F46E5),
                                        onTap: () => setModalState(() => duplicateDecisions[rowNum] = 'UPDATE'),
                                        isDark: isDark,
                                      ),
                                      const SizedBox(width: 8),
                                      // Action 3: Import as New
                                      _buildDecisionChoiceButton(
                                        label: 'Import as New',
                                        subtitle: 'Add duplicate lead anyway',
                                        icon: Icons.add_circle_outline_rounded,
                                        isSelected: decision == 'KEEP',
                                        color: const Color(0xFF16A34A),
                                        onTap: () => setModalState(() => duplicateDecisions[rowNum] = 'KEEP'),
                                        isDark: isDark,
                                      ),
                                    ] else ...[
                                      // Sheet Duplicate
                                      _buildDecisionChoiceButton(
                                        label: 'Skip Duplicate',
                                        subtitle: 'Row #${priorRow?['rowNumber']} will be kept',
                                        icon: Icons.block_rounded,
                                        isSelected: decision == 'SKIP',
                                        color: const Color(0xFFDC2626),
                                        onTap: () => setModalState(() => duplicateDecisions[rowNum] = 'SKIP'),
                                        isDark: isDark,
                                      ),
                                      const SizedBox(width: 8),
                                      _buildDecisionChoiceButton(
                                        label: 'Import Both',
                                        subtitle: 'Import this row as well',
                                        icon: Icons.add_circle_outline_rounded,
                                        isSelected: decision == 'KEEP',
                                        color: const Color(0xFF16A34A),
                                        onTap: () => setModalState(() => duplicateDecisions[rowNum] = 'KEEP'),
                                        isDark: isDark,
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildHeaderActionPill({
    required String label,
    required IconData icon,
    required bool isSelected,
    required Color color,
    required VoidCallback onTap,
    required bool isDark,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? color : color.withValues(alpha: isDark ? 0.12 : 0.08),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSelected ? color : color.withValues(alpha: 0.3),
            width: isSelected ? 1.4 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: isSelected ? Colors.white : color,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                color: isSelected ? Colors.white : color,
              ),
            ),
            if (isSelected) ...[
              const SizedBox(width: 3),
              const Icon(Icons.check_rounded, size: 12, color: Colors.white),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDuplicateFilterChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    required bool isDark,
    Color? accentColor,
  }) {
    final activeColor = accentColor ?? const Color(0xFFC5A059);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected
              ? activeColor.withValues(alpha: isDark ? 0.25 : 0.15)
              : (isDark ? Colors.white.withValues(alpha: 0.05) : Colors.white),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? activeColor : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? activeColor : null,
          ),
        ),
      ),
    );
  }

  Widget _buildDecisionChoiceButton({
    required String label,
    required String subtitle,
    required IconData icon,
    required bool isSelected,
    required Color color,
    required VoidCallback onTap,
    required bool isDark,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected ? color.withValues(alpha: isDark ? 0.22 : 0.12) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected ? color : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
              width: isSelected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, size: 16, color: isSelected ? color : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B))),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                        color: isSelected ? color : null,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 9.5,
                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (isSelected)
                Icon(Icons.check_circle_rounded, size: 14, color: color),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCrmLeadDetailsBox({
    required Map<String, dynamic>? lead,
    required bool isSameCampaign,
    required bool isDark,
    required Color borderColor,
    required Color textMuted,
    required BuildContext context,
    Map<String, dynamic>? priorRow,
  }) {
    final bgColor = isDark ? const Color(0xFF1E1B18).withValues(alpha: 0.5) : const Color(0xFFF8FAFC);

    if (lead == null) {
      if (priorRow != null) {
        final priorRowData = priorRow['incomingRow'] is Map ? Map<String, dynamic>.from(priorRow['incomingRow'] as Map) : {};
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.copy_rounded, size: 14, color: Color(0xFFD97706)),
                  const SizedBox(width: 6),
                  Text(
                    'Prior Row #${priorRow['rowNumber']} in Excel Sheet',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFFD97706)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _buildLeadDataRow('Lead Name', priorRow['name']?.toString() ?? '', textMuted),
              ...priorRowData.entries
                  .where((e) {
                    final k = e.key.toLowerCase().trim();
                    return !k.contains('phone') && !k.contains('mobile') && !k.contains('name') && !k.startsWith('empty') && e.value != null && e.value.toString().trim().isNotEmpty;
                  })
                  .take(6)
                  .map((e) => _buildLeadDataRow(e.key, _formatExcelCellValue(e.key, e.value), textMuted)),
            ],
          ),
        );
      }
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: borderColor),
        ),
        child: Text('No existing CRM details found.', style: TextStyle(fontSize: 12, color: textMuted)),
      );
    }

    final customFields = lead['customFields'] is Map ? Map<String, dynamic>.from(lead['customFields'] as Map) : {};
    final followUp = lead['latestFollowUp'] is Map ? Map<String, dynamic>.from(lead['latestFollowUp'] as Map) : null;
    final statusStr = lead['status']?.toString() ?? 'NOT_STARTED';

    String? followUpDisplay;
    if (followUp != null) {
      final dateStr = followUp['scheduledDate']?.toString();
      final timeStr = followUp['scheduledTime']?.toString();
      final remarks = followUp['remarks']?.toString();
      String formattedDate = '';
      if (dateStr != null) {
        try {
          final dt = DateTime.tryParse(dateStr);
          if (dt != null) formattedDate = DateFormat('dd MMM yyyy').format(dt.toLocal());
        } catch (_) {}
      }
      followUpDisplay = '$formattedDate ${timeStr ?? ''}'.trim();
      if (remarks != null && remarks.isNotEmpty) {
        followUpDisplay += ' ("$remarks")';
      }
    }

    String? createdDisplay;
    final createdVal = lead['createdAt']?.toString();
    if (createdVal != null) {
      try {
        final dt = DateTime.tryParse(createdVal);
        if (dt != null) createdDisplay = DateFormat('dd MMM yyyy, hh:mm a').format(dt.toLocal());
      } catch (_) {}
    }

    String? lastCallDisplay;
    final lastCallVal = lead['lastCallAt']?.toString();
    if (lastCallVal != null) {
      try {
        final dt = DateTime.tryParse(lastCallVal);
        if (dt != null) lastCallDisplay = DateFormat('dd MMM yyyy, hh:mm a').format(dt.toLocal());
      } catch (_) {}
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isSameCampaign ? const Color(0xFFDC2626).withValues(alpha: 0.35) : borderColor,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with Status Badge & Lead History Action
          Row(
            children: [
              Icon(
                Icons.business_rounded,
                size: 15,
                color: isSameCampaign ? const Color(0xFFDC2626) : const Color(0xFF2563EB),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isSameCampaign ? 'Existing Lead in Target Campaign' : 'Existing Lead in CRM',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: isSameCampaign ? const Color(0xFFDC2626) : const Color(0xFF2563EB),
                  ),
                ),
              ),
              _buildStatusBadgeMini(statusStr, isDark),
            ],
          ),
          const SizedBox(height: 10),

          // Lead Name Row with (i) Icon right in front
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 145,
                  child: Text(
                    'Lead Name',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textMuted),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(
                    children: [
                      Tooltip(
                        message: 'View Complete Lead History & Previous Assignees',
                        child: InkWell(
                          onTap: () => _showDuplicateLeadHistoryModal(context, lead, isDark: isDark),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.all(2.5),
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFF6366F1).withValues(alpha: isDark ? 0.3 : 0.15),
                              shape: BoxShape.circle,
                              border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.5), width: 1),
                            ),
                            child: const Icon(Icons.info_outline_rounded, size: 13, color: Color(0xFF6366F1)),
                          ),
                        ),
                      ),
                      Flexible(
                        child: Text(
                          lead['name']?.toString() ?? 'Unnamed',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          _buildLeadDataRow('Phone Number', lead['phone']?.toString() ?? '', textMuted, isHighlighted: true),
          if (lead['email'] != null && lead['email'].toString().trim().isNotEmpty)
            _buildLeadDataRow('Email Address', lead['email'].toString().trim(), textMuted),

          _buildLeadDataRow(
            'Allocated To',
            lead['telecallerName']?.toString() ?? 'Unassigned',
            textMuted,
            isHighlighted: lead['telecallerName'] != null,
            highlightColor: const Color(0xFF16A34A),
            leadingWidget: Tooltip(
              message: 'View Complete Lead History & Previous Assignees',
              child: InkWell(
                onTap: () => _showDuplicateLeadHistoryModal(context, lead, isDark: isDark),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.all(2.5),
                  margin: const EdgeInsets.only(right: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF6366F1).withValues(alpha: isDark ? 0.3 : 0.15),
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.5), width: 1),
                  ),
                  child: const Icon(Icons.info_outline_rounded, size: 12.5, color: Color(0xFF6366F1)),
                ),
              ),
            ),
          ),
          if (lead['assignedToName'] != null && lead['assignedToName'].toString().trim().isNotEmpty)
            _buildLeadDataRow('Sales Agent', lead['assignedToName'].toString().trim(), textMuted),

          if (lead['campaignName'] != null)
            _buildLeadDataRow(
              'Campaign',
              '${lead['campaignName']}${lead['projectName'] != null ? ' (${lead['projectName']})' : ''}',
              textMuted,
            ),

          if (followUpDisplay != null && followUpDisplay.isNotEmpty)
            _buildLeadDataRow(
              'Scheduled Follow-up',
              followUpDisplay,
              textMuted,
              isHighlighted: true,
              highlightColor: const Color(0xFFEA580C),
            ),

          if (createdDisplay != null)
            _buildLeadDataRow('Date Added', createdDisplay, textMuted),

          if (lastCallDisplay != null)
            _buildLeadDataRow('Last Call', lastCallDisplay, textMuted),

          // Show only clean, high-value business fields (filtering out internal technical junk)
          ...['Requirement', 'Project', 'Budget', 'Location', 'City', 'Source', 'Notes', 'Remarks']
              .where((k) => customFields[k] != null && customFields[k].toString().trim().isNotEmpty)
              .map((k) => _buildLeadDataRow(k, _formatExcelCellValue(k, customFields[k]), textMuted)),
        ],
      ),
    );
  }

  Widget _buildIncomingRowDetailsBox({
    required int rowNumber,
    required Map<String, dynamic>? incomingRow,
    required Map<String, dynamic>? existingLead,
    required String fallbackName,
    required String fallbackPhone,
    required String fallbackEmail,
    required bool isDark,
    required Color borderColor,
    required Color textMuted,
  }) {
    final bgColor = isDark ? const Color(0xFF0F172A).withValues(alpha: 0.3) : const Color(0xFFF1F5F9);
    final rowData = incomingRow ?? {};

    final existingCf = (existingLead != null && existingLead['customFields'] is Map)
        ? Map<String, dynamic>.from(existingLead['customFields'] as Map)
        : <String, dynamic>{};

    // Identify which incoming Excel fields contain extra/new data not present in the existing lead
    final extraFields = <String>[];
    for (final e in rowData.entries) {
      final k = e.key.trim();
      final lower = k.toLowerCase();
      if (lower.contains('phone') ||
          lower.contains('mobile') ||
          lower.contains('name') ||
          lower.contains('email') ||
          lower.startsWith('empty') ||
          lower.startsWith('__empty')) {
        continue;
      }
      final val = e.value?.toString().trim();
      if (val == null || val.isEmpty || val == 'null') continue;

      final existingVal = existingCf[k] ?? existingCf[lower] ?? existingLead?[k];
      if (existingVal == null || existingVal.toString().trim().isEmpty) {
        extraFields.add(k);
      }
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.table_chart_rounded, size: 15, color: Color(0xFF16A34A)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Incoming Excel Row (#$rowNumber)',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF16A34A)),
                ),
              ),
              if (extraFields.isNotEmpty) ...[
                Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF4F46E5).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: const Color(0xFF4F46E5).withValues(alpha: 0.4), width: 0.8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.call_merge_rounded, size: 12, color: Color(0xFF4F46E5)),
                      const SizedBox(width: 3),
                      Text(
                        '+${extraFields.length} Extra Field${extraFields.length > 1 ? 's' : ''} to Merge',
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFF4F46E5)),
                      ),
                    ],
                  ),
                ),
              ],
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF16A34A).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'From Spreadsheet',
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF16A34A)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          if (rowData.isEmpty) ...[
            _buildLeadDataRow('Lead Name', fallbackName, textMuted, isHighlighted: true),
            _buildLeadDataRow('Phone Number', fallbackPhone, textMuted, isHighlighted: true),
            if (fallbackEmail.isNotEmpty) _buildLeadDataRow('Email Address', fallbackEmail, textMuted),
          ] else ...[
            _buildLeadDataRow(
              'Lead Name',
              fallbackName.isNotEmpty ? fallbackName : (rowData['Name']?.toString() ?? 'Unnamed'),
              textMuted,
              isHighlighted: true,
            ),
            _buildLeadDataRow(
              'Phone Number',
              fallbackPhone.isNotEmpty ? fallbackPhone : (rowData['Phone']?.toString() ?? ''),
              textMuted,
              isHighlighted: true,
            ),
            if (fallbackEmail.isNotEmpty || (rowData['Email'] != null && rowData['Email'].toString().isNotEmpty))
              _buildLeadDataRow(
                'Email Address',
                fallbackEmail.isNotEmpty ? fallbackEmail : rowData['Email'].toString(),
                textMuted,
              ),

            // Only show essential incoming columns, highlighting extra data that will be merged
            ...rowData.entries.where((e) {
              final k = e.key.toLowerCase().trim();
              if (k.contains('phone') || k.contains('mobile') || k.contains('name') || k.contains('email') || k.startsWith('empty') || k.startsWith('__empty')) {
                return false;
              }
              final val = e.value?.toString().trim();
              return val != null && val.isNotEmpty && val != 'null';
            }).take(6).map((e) {
              final formattedVal = _formatExcelCellValue(e.key, e.value);
              final isExtra = extraFields.contains(e.key.trim());
              return _buildLeadDataRow(
                e.key,
                formattedVal,
                textMuted,
                isHighlighted: isExtra,
                highlightColor: isExtra ? const Color(0xFF4F46E5) : null,
                suffixBadge: isExtra ? '✨ Extra Data' : null,
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildTransferredBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFF7C3AED).withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF7C3AED).withValues(alpha: 0.45)),
      ),
      child: const Text(
        '⇄ TRANSFERRED',
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFF7C3AED)),
      ),
    );
  }

  Widget _buildDuplicateBadgeWithAction(BuildContext context, CrmLead lead) {
    final dupOf = lead.customFields['duplicateOfLeadName']?.toString();
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Tooltip(
          message: dupOf != null && dupOf.isNotEmpty
              ? 'Duplicate of $dupOf (Visitor CP)'
              : 'Flagged as Duplicate Lead',
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFEF4444).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.45)),
            ),
            child: const Text(
              '⚠ DUPLICATE',
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFFDC2626)),
            ),
          ),
        ),
        InkWell(
          onTap: () => _markLeadUnique(context, lead),
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.45)),
            ),
            child: const Text(
              '✓ Mark Unique',
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF059669)),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _markLeadUnique(BuildContext context, CrmLead lead) async {
    try {
      await context.read<CrmRepository>().markLeadUnique(lead.id);
      if (!context.mounted) return;
      context.read<CrmLeadsBloc>().add(const CrmLeadsRefreshRequested());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Marked "${lead.name}" as unique (not duplicate)')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to mark unique: $e'), backgroundColor: Colors.red),
      );
    }
  }

  void _showDuplicateLeadHistoryModal(
    BuildContext context,
    dynamic leadInput, {
    required bool isDark,
  }) {
    final Map<String, dynamic> lead = leadInput is CrmLead
        ? {
            'id': leadInput.id,
            'name': leadInput.name,
            'phone': leadInput.phone,
            'email': leadInput.customFields['email']?.toString() ?? leadInput.customFields['Email']?.toString() ?? '',
            'status': leadInput.status.name,
            'campaignName': leadInput.campaignName ?? 'Campaign',
            'projectName': leadInput.customFields['project']?.toString() ?? leadInput.customFields['projectName']?.toString(),
            'telecallerName': leadInput.telecallerName,
            'assignedToName': leadInput.assignedToName,
            'leadSource': leadInput.leadSource,
            'createdAt': leadInput.createdAt.toIso8601String(),
            'customFields': leadInput.customFields,
            'leadEventHistory': leadInput.customFields['leadEventHistory'],
            'transferHistory': leadInput.customFields['transferHistory'],
            'followUps': leadInput.customFields['followUps'],
            'callLogs': leadInput.customFields['callLogs'],
          }
        : (leadInput is Map ? Map<String, dynamic>.from(leadInput) : <String, dynamic>{});

    final leadName = lead['name']?.toString() ?? 'Unnamed Lead';
    final phone = lead['phone']?.toString() ?? '';
    final email = lead['email']?.toString() ?? '';
    final status = lead['status']?.toString() ?? 'NOT_STARTED';
    final campaign = lead['campaignName']?.toString() ?? 'Campaign';
    final project = lead['projectName']?.toString();
    final telecaller = lead['telecallerName']?.toString();
    final sales = lead['assignedToName']?.toString();
    final createdVal = lead['createdAt']?.toString();
    final customFields = lead['customFields'] is Map ? Map<String, dynamic>.from(lead['customFields'] as Map) : {};

    // Gather all historical timeline events
    final timeline = <Map<String, dynamic>>[];

    // 1. Initial Creation Event
    DateTime? createdDt;
    if (createdVal != null) {
      createdDt = DateTime.tryParse(createdVal);
    }
    timeline.add({
      'time': createdDt ?? DateTime.fromMillisecondsSinceEpoch(0),
      'title': 'Lead Created in CRM',
      'subtitle': 'Campaign: $campaign${project != null ? ' ($project)' : ''}${lead['leadSource'] != null ? ' • Source: ${lead['leadSource']}' : ''}',
      'type': 'CREATION',
      'icon': Icons.fiber_new_rounded,
      'color': const Color(0xFF16A34A),
    });

    // 2. Lead Events from leadEventHistory
    final eventsRaw = lead['leadEventHistory'] ?? customFields['leadEventHistory'];
    if (eventsRaw is List) {
      for (final e in eventsRaw) {
        if (e is Map) {
          final dt = DateTime.tryParse(e['at']?.toString() ?? '');
          final typeStr = e['type']?.toString().toUpperCase() ?? '';
          final isComment = typeStr == 'COMMENT';
          final summary = e['summary']?.toString() ?? e['type']?.toString() ?? 'Event';
          final by = e['by']?.toString().trim();
          timeline.add({
            'time': dt ?? DateTime.fromMillisecondsSinceEpoch(0),
            'title': summary,
            'subtitle': (by != null && by.isNotEmpty)
                ? (isComment ? by : 'Logged by: $by')
                : null,
            'type': isComment ? 'COMMENT' : 'EVENT',
            'icon': isComment ? Icons.chat_bubble_outline_rounded : Icons.bolt_rounded,
            'color': isComment ? const Color(0xFFC5A059) : const Color(0xFF0EA5E9),
          });
        }
      }
    }

    // 3. Transfers and Previous Assignees from transferHistory & customFields
    final previousAssignees = <Map<String, dynamic>>[];
    final seenAssigneeNames = <String>{};

    final transfersRaw = lead['transferHistory'] ?? customFields['transferHistory'];
    if (transfersRaw is List) {
      for (final t in transfersRaw) {
        if (t is Map) {
          final dt = DateTime.tryParse(t['transferredAt']?.toString() ?? '');
          final fromName = t['fromName']?.toString()?.trim() ?? 'Unassigned';
          final toName = t['toName']?.toString()?.trim() ?? 'Unassigned';
          final remarks = t['remarks']?.toString();
          final by = t['transferredByName']?.toString() ?? t['transferredBy']?.toString();

          if (fromName.isNotEmpty &&
              fromName.toLowerCase() != 'unassigned' &&
              !fromName.toLowerCase().contains('waiting list')) {
            if (!seenAssigneeNames.contains(fromName.toLowerCase())) {
              seenAssigneeNames.add(fromName.toLowerCase());
              previousAssignees.add({
                'name': fromName,
                'role': 'Telecaller',
                'transferredTo': toName,
                'at': t['transferredAt']?.toString(),
                'by': by,
                'remarks': remarks,
              });
            }
          }

          timeline.add({
            'time': dt ?? DateTime.fromMillisecondsSinceEpoch(0),
            'title': 'Reassigned: $fromName → $toName',
            'subtitle': 'Previously handled by: $fromName${by != null && by.isNotEmpty ? ' • By: $by' : ''}${remarks != null && remarks.isNotEmpty ? ' • Note: "$remarks"' : ''}',
            'type': 'TRANSFER',
            'icon': Icons.swap_horiz_rounded,
            'color': const Color(0xFF8B5CF6),
          });
        }
      }
    }

    if (customFields['lastTransferredFrom'] != null) {
      final from = customFields['lastTransferredFrom'].toString().trim();
      if (from.isNotEmpty &&
          from.toLowerCase() != 'unassigned' &&
          !from.toLowerCase().contains('waiting list') &&
          !seenAssigneeNames.contains(from.toLowerCase())) {
        seenAssigneeNames.add(from.toLowerCase());
        previousAssignees.add({
          'name': from,
          'role': 'Telecaller',
          'transferredTo': telecaller,
          'at': customFields['lastTransferredAt']?.toString(),
        });
      }
    }

    if (customFields['previousTelecallerName'] != null) {
      final from = customFields['previousTelecallerName'].toString().trim();
      if (from.isNotEmpty &&
          from.toLowerCase() != 'unassigned' &&
          !from.toLowerCase().contains('waiting list') &&
          !seenAssigneeNames.contains(from.toLowerCase())) {
        seenAssigneeNames.add(from.toLowerCase());
        previousAssignees.add({
          'name': from,
          'role': 'Telecaller',
          'transferredTo': telecaller,
        });
      }
    }

    // 4. Follow-ups
    final followUpsRaw = lead['followUps'];
    if (followUpsRaw is List) {
      for (final f in followUpsRaw) {
        if (f is Map) {
          final dateStr = f['scheduledDate']?.toString();
          final timeStr = f['scheduledTime']?.toString();
          final remarks = f['remarks']?.toString();
          final fuStatus = f['status']?.toString() ?? 'PENDING';
          DateTime? dt;
          if (dateStr != null) {
            dt = DateTime.tryParse(dateStr);
          }
          final formattedDate = dt != null ? DateFormat('dd MMM yyyy').format(dt.toLocal()) : (dateStr ?? '');
          timeline.add({
            'time': dt ?? DateTime.fromMillisecondsSinceEpoch(0),
            'title': 'Follow-up Scheduled: $formattedDate ${timeStr ?? ''}'.trim(),
            'subtitle': 'Status: $fuStatus${remarks != null && remarks.isNotEmpty ? ' • Note: "$remarks"' : ''}',
            'type': 'FOLLOW_UP',
            'icon': Icons.event_note_rounded,
            'color': const Color(0xFFEA580C),
          });
        }
      }
    }

    // 5. Call Logs
    final callLogsRaw = lead['callLogs'];
    if (callLogsRaw is List) {
      for (final c in callLogsRaw) {
        if (c is Map) {
          final callTimeStr = c['callTime']?.toString();
          final duration = (c['duration'] as num?)?.toInt() ?? 0;
          final callStatus = c['callStatus']?.toString() ?? 'COMPLETED';
          final agentNumber = c['agentNumber']?.toString();
          DateTime? dt;
          if (callTimeStr != null) {
            dt = DateTime.tryParse(callTimeStr);
          }
          final mins = duration ~/ 60;
          final secs = duration % 60;
          final durationStr = duration > 0 ? '${mins > 0 ? '${mins}m ' : ''}${secs}s' : '0s';
          timeline.add({
            'time': dt ?? DateTime.fromMillisecondsSinceEpoch(0),
            'title': 'Phone Call ($callStatus) • $durationStr',
            'subtitle': agentNumber != null ? 'Agent: $agentNumber' : null,
            'type': 'CALL_LOG',
            'icon': Icons.phone_in_talk_rounded,
            'color': const Color(0xFF2563EB),
          });
        }
      }
    }

    // Sort timeline: newest first
    timeline.sort((a, b) => (b['time'] as DateTime).compareTo(a['time'] as DateTime));

    showDialog(
      context: context,
      builder: (ctx) {
        final screenWidth = MediaQuery.of(ctx).size.width;
        final dialogWidth = screenWidth < 680 ? screenWidth * 0.94 : 640.0;
        final borderColor = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
        final textMuted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

        return Dialog(
          backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: borderColor),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: dialogWidth,
              maxHeight: 620,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Modal Header
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B).withValues(alpha: 0.6) : const Color(0xFFF8FAFC),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
                    border: Border(bottom: BorderSide(color: borderColor)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF6366F1).withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.manage_history_rounded, size: 22, color: Color(0xFF6366F1)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    leadName,
                                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _buildStatusBadgeMini(status, isDark),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$phone${email.isNotEmpty ? ' • $email' : ''}',
                              style: TextStyle(fontSize: 12, color: textMuted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 20),
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),

                // Quick Summary Stats Bar
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B).withValues(alpha: 0.3) : const Color(0xFFF1F5F9),
                    border: Border(bottom: BorderSide(color: borderColor)),
                  ),
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 6,
                    children: [
                      _buildModalStatItem(Icons.campaign_rounded, 'Campaign', campaign, isDark),
                      _buildModalStatItem(
                        Icons.headset_mic_rounded,
                        'Allocated To',
                        (telecaller != null && telecaller.isNotEmpty) ? telecaller : 'Unassigned',
                        isDark,
                        accentColor: const Color(0xFF16A34A),
                      ),
                      if (previousAssignees.isNotEmpty)
                        _buildModalStatItem(
                          Icons.history_edu_rounded,
                          'Previously Assigned To',
                          previousAssignees.map((p) => p['name']).join(', '),
                          isDark,
                          accentColor: const Color(0xFF8B5CF6),
                        ),
                      if (sales != null && sales.isNotEmpty)
                        _buildModalStatItem(Icons.person_rounded, 'Sales Agent', sales, isDark),
                      _buildModalStatItem(Icons.history_rounded, 'Total Events', '${timeline.length}', isDark),
                    ],
                  ),
                ),

                // Telecaller Allocation & Assignment Journey Card
                Container(
                  margin: const EdgeInsets.fromLTRB(18, 10, 18, 4),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B5CF6).withValues(alpha: isDark ? 0.14 : 0.07),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: const Color(0xFF8B5CF6).withValues(alpha: isDark ? 0.35 : 0.22),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.manage_accounts_rounded, size: 16, color: Color(0xFF8B5CF6)),
                          const SizedBox(width: 6),
                          const Text(
                            'Telecaller Allocation & Assignment Journey',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF8B5CF6)),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF16A34A).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: const Color(0xFF16A34A).withValues(alpha: 0.3)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.check_circle_rounded, size: 11, color: Color(0xFF16A34A)),
                                const SizedBox(width: 3),
                                Text(
                                  'Current: ${telecaller ?? "Unassigned"}',
                                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF16A34A)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (previousAssignees.isNotEmpty) ...[
                        ...previousAssignees.map((pa) {
                          final atStr = pa['at'] != null ? DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.tryParse(pa['at'])?.toLocal() ?? DateTime.now()) : null;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.history_rounded, size: 14, color: Color(0xFF8B5CF6)),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: RichText(
                                    text: TextSpan(
                                      style: TextStyle(fontSize: 11.5, color: isDark ? Colors.white70 : const Color(0xFF334155)),
                                      children: [
                                        const TextSpan(text: 'Previously assigned to: ', style: TextStyle(fontWeight: FontWeight.w500)),
                                        TextSpan(text: '${pa['name']} ', style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF8B5CF6))),
                                        if (pa['transferredTo'] != null && pa['transferredTo'].toString().isNotEmpty) ...[
                                          const TextSpan(text: '→ reallocated to '),
                                          TextSpan(text: '${pa['transferredTo']} ', style: const TextStyle(fontWeight: FontWeight.w700)),
                                        ],
                                        if (atStr != null)
                                          TextSpan(text: 'on $atStr ', style: TextStyle(fontSize: 10.5, color: textMuted)),
                                        if (pa['by'] != null && pa['by'].toString().isNotEmpty)
                                          TextSpan(text: '(by ${pa['by']}) ', style: TextStyle(fontSize: 10.5, color: textMuted)),
                                        if (pa['remarks'] != null && pa['remarks'].toString().isNotEmpty)
                                          TextSpan(text: '• "${pa['remarks']}"', style: const TextStyle(fontStyle: FontStyle.italic, fontSize: 11)),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ] else ...[
                        Row(
                          children: [
                            const Icon(Icons.info_outline_rounded, size: 13, color: Colors.grey),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                telecaller != null && telecaller.isNotEmpty
                                    ? '$telecaller is the first and sole telecaller assigned to this lead (No prior reassignments).'
                                    : 'This lead has not yet been allocated to any telecaller.',
                                style: TextStyle(fontSize: 11.5, color: textMuted, fontStyle: FontStyle.italic),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),

                // Timeline List
                Expanded(
                  child: timeline.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.history_toggle_off_rounded, size: 36, color: textMuted),
                              const SizedBox(height: 8),
                              Text('No history records recorded yet', style: TextStyle(fontSize: 13, color: textMuted)),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                          itemCount: timeline.length,
                          itemBuilder: (context, i) {
                            final item = timeline[i];
                            final dt = item['time'] as DateTime;
                            final timeText = dt.millisecondsSinceEpoch > 0
                                ? DateFormat('dd MMM yyyy, hh:mm a').format(dt.toLocal())
                                : 'Initial';
                            final isLast = i == timeline.length - 1;
                            final color = item['color'] as Color;
                            final icon = item['icon'] as IconData;

                            return IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Left Column: Dot and Vertical Line
                                  Column(
                                    children: [
                                      Container(
                                        width: 26,
                                        height: 26,
                                        decoration: BoxDecoration(
                                          color: color.withValues(alpha: isDark ? 0.25 : 0.15),
                                          shape: BoxShape.circle,
                                          border: Border.all(color: color, width: 1.6),
                                        ),
                                        child: Icon(icon, size: 14, color: color),
                                      ),
                                      if (!isLast)
                                        Expanded(
                                          child: Container(
                                            width: 1.5,
                                            color: borderColor,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(width: 12),
                                  // Right Column: Event Content Card
                                  Expanded(
                                    child: Padding(
                                      padding: EdgeInsets.only(bottom: isLast ? 0 : 16),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: isDark ? const Color(0xFF1E293B).withValues(alpha: 0.5) : const Color(0xFFF8FAFC),
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: borderColor),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    item['title']?.toString() ?? '',
                                                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                                                  ),
                                                ),
                                                Text(
                                                  timeText,
                                                  style: TextStyle(fontSize: 10.5, color: textMuted, fontWeight: FontWeight.w500),
                                                ),
                                              ],
                                            ),
                                            if (item['subtitle'] != null && item['subtitle'].toString().isNotEmpty) ...[
                                              const SizedBox(height: 3),
                                              Text(
                                                item['subtitle'].toString(),
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),

                // Modal Footer (with quick Add Comment)
                Builder(
                  builder: (footerCtx) {
                    final leadIdStr = lead['id']?.toString() ?? '';
                    final commentCtrl = TextEditingController();
                    bool posting = false;
                    return StatefulBuilder(
                      builder: (sbCtx, setFooter) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1E293B).withValues(alpha: 0.4) : const Color(0xFFF8FAFC),
                          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(15)),
                          border: Border(top: BorderSide(color: borderColor)),
                        ),
                        child: Row(
                          children: [
                            if (leadIdStr.isNotEmpty) ...[
                              Expanded(
                                child: TextField(
                                  controller: commentCtrl,
                                  enabled: !posting,
                                  style: const TextStyle(fontSize: 12.5),
                                  decoration: InputDecoration(
                                    hintText: 'Add a comment...',
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: posting
                                    ? null
                                    : () async {
                                        final text = commentCtrl.text.trim();
                                        if (text.isEmpty) return;
                                        setFooter(() => posting = true);
                                        try {
                                          await context.read<CrmRepository>().addLeadComment(leadIdStr, text);
                                          commentCtrl.clear();
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              const SnackBar(content: Text('Comment added')),
                                            );
                                            Navigator.pop(context);
                                          }
                                        } catch (e) {
                                          setFooter(() => posting = false);
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(content: Text(e.toString())),
                                            );
                                          }
                                        }
                                      },
                                icon: const Icon(Icons.send_rounded, size: 14),
                                label: Text(posting ? 'Posting...' : 'Comment', style: const TextStyle(fontSize: 12)),
                              ),
                              const SizedBox(width: 8),
                            ],
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF6366F1),
                  foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Close', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                      ),
                    ],
                  ),
                ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildModalStatItem(IconData icon, String label, String value, bool isDark, {Color? accentColor}) {
    final effectiveColor = accentColor ?? const Color(0xFF6366F1);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: effectiveColor),
        const SizedBox(width: 4),
        Text('$label: ', style: TextStyle(fontSize: 11, color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B))),
        Text(value, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: accentColor)),
      ],
    );
  }

  String _formatExcelCellValue(String key, dynamic rawVal) {
    if (rawVal == null) return '';
    final str = rawVal.toString().trim();
    if (str.isEmpty) return '';

    // Check for Excel serial date number (e.g. 46298 -> 20 Nov 2026)
    final numVal = double.tryParse(str);
    final keyLower = key.toLowerCase();
    final isDateKey = keyLower.contains('date') || keyLower.contains('time') || keyLower.contains('created') || keyLower.contains('schedule');
    if (numVal != null && numVal >= 35000 && numVal <= 65000 && (isDateKey || (numVal == numVal.roundToDouble() && numVal > 40000))) {
      try {
        final excelEpoch = DateTime(1899, 12, 30);
        final date = excelEpoch.add(Duration(days: numVal.floor(), milliseconds: ((numVal % 1) * 86400000).round()));
        return DateFormat('dd MMM yyyy').format(date);
      } catch (_) {}
    }
    return str;
  }

  Widget _buildLeadDataRow(
    String label,
    String value,
    Color textMuted, {
    bool isHighlighted = false,
    Color? highlightColor,
    String? suffixBadge,
    Widget? leadingWidget,
  }) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 4.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 145, // Generous width so "Scheduled Follow-up" fits in full without truncation
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: textMuted,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                if (leadingWidget != null) leadingWidget,
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isHighlighted ? FontWeight.w700 : FontWeight.w500,
                    color: isHighlighted ? highlightColor : null,
                  ),
                ),
                if (suffixBadge != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: const Color(0xFF4F46E5).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: const Color(0xFF4F46E5).withValues(alpha: 0.4), width: 0.8),
                    ),
                    child: Text(
                      suffixBadge,
                      style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: Color(0xFF4F46E5)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBadgeMini(String statusStr, bool isDark) {
    Color bg;
    Color fg;
    String label;
    final s = statusStr.toUpperCase();
    if (s.contains('FOLLOW')) {
      bg = const Color(0xFFEA580C).withValues(alpha: 0.15);
      fg = const Color(0xFFEA580C);
      label = 'Follow Up';
    } else if (s.contains('INTERESTED') || s.contains('BOOKING') || s.contains('SITE')) {
      bg = const Color(0xFF16A34A).withValues(alpha: 0.15);
      fg = const Color(0xFF16A34A);
      label = s.contains('BOOKING') ? 'Booking Confirmed' : (s.contains('SITE') ? 'Site Done' : 'Interested');
    } else if (s.contains('VISIT') || s.contains('SCHEDULED')) {
      bg = const Color(0xFF2563EB).withValues(alpha: 0.15);
      fg = const Color(0xFF2563EB);
      label = 'Scheduled Visit';
    } else if (s.contains('ASSIGNED')) {
      bg = const Color(0xFF6366F1).withValues(alpha: 0.15);
      fg = const Color(0xFF6366F1);
      label = 'Assigned';
    } else if (s.contains('CNR')) {
      bg = const Color(0xFFF59E0B).withValues(alpha: 0.15);
      fg = const Color(0xFFF59E0B);
      label = 'CNR';
    } else if (s.contains('NOT_INT') || s.contains('REJECT')) {
      bg = const Color(0xFFEF4444).withValues(alpha: 0.15);
      fg = const Color(0xFFEF4444);
      label = s.contains('REJECT') ? 'Rejected' : 'Not Interested';
    } else {
      bg = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08);
      fg = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
      label = 'Not Started';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: fg)),
        ],
      ),
    );
  }

  Widget _buildImportFollowUpsTab({
    required BuildContext context,
    required List<Map<String, dynamic>> followUpList,
    required bool scheduleFollowUps,
    required void Function(void Function()) setModalState,
    required Color textMuted,
    required Color borderColor,
    required bool isDark,
    required Color primaryColor,
  }) {
    final scheduledCount = followUpList.where((f) => f['enabled'] != false).length;
    final skippedCount = followUpList.length - scheduledCount;

    return Column(
      children: [
        // Top Action Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B).withValues(alpha: 0.5) : const Color(0xFFF1F5F9),
            border: Border(bottom: BorderSide(color: borderColor)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${followUpList.length} follow-ups detected in sheet',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '$scheduledCount to Schedule • $skippedCount Skipped (Text Only)',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheduledCount > 0 ? primaryColor : textMuted,
                        fontWeight: scheduledCount > 0 ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
              // "Schedule All" Button
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryColor.withValues(alpha: 0.15),
                  foregroundColor: primaryColor,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  visualDensity: VisualDensity.compact,
                  side: BorderSide(color: primaryColor),
                ),
                icon: const Icon(Icons.check_rounded, size: 16),
                label: const Text('Schedule All', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                onPressed: () {
                  setModalState(() {
                    for (final f in followUpList) {
                      f['enabled'] = true;
                    }
                  });
                },
              ),
              const SizedBox(width: 8),
              // "Skip All" Button
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626).withValues(alpha: 0.12),
                  foregroundColor: const Color(0xFFDC2626),
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  visualDensity: VisualDensity.compact,
                  side: const BorderSide(color: Color(0xFFDC2626)),
                ),
                icon: const Icon(Icons.close_rounded, size: 16),
                label: const Text('Skip All', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                onPressed: () {
                  setModalState(() {
                    for (final f in followUpList) {
                      f['enabled'] = false;
                    }
                  });
                },
              ),
            ],
          ),
        ),

        // List of Follow-up Rows
        Expanded(
          child: followUpList.isEmpty
              ? Center(
                  child: Text(
                    'No follow-up dates detected in this sheet',
                    style: TextStyle(fontSize: 12, color: textMuted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: followUpList.length,
                  separatorBuilder: (_, __) => Divider(height: 1, color: borderColor),
                  itemBuilder: (ctx, idx) {
                    final item = followUpList[idx];
                    final isEnabled = item['enabled'] != false;
                    final rowNum = item['rowNumber'] ?? (idx + 1);
                    final leadName = item['leadName']?.toString() ?? 'Lead #$rowNum';
                    final phone = item['phone']?.toString() ?? '';
                    final dateStr = item['scheduledDate']?.toString() ?? '';
                    final timeStr = item['scheduledTime']?.toString() ?? '10:00';
                    final remarks = item['remarks']?.toString() ?? '';

                    return Container(
                      color: isEnabled
                          ? primaryColor.withValues(alpha: isDark ? 0.08 : 0.04)
                          : (isDark ? const Color(0xFF1E293B).withValues(alpha: 0.3) : const Color(0xFFF8FAFC)),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          // Lead details & row number
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'Row #$rowNum: ',
                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textMuted),
                                    ),
                                    Expanded(
                                      child: Text(
                                        phone.isNotEmpty ? '$leadName • $phone' : leadName,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          decoration: isEnabled ? null : TextDecoration.lineThrough,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: isEnabled
                                            ? primaryColor.withValues(alpha: 0.15)
                                            : const Color(0xFFDC2626).withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        isEnabled ? 'Will Schedule' : 'Text Only',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: isEnabled ? primaryColor : const Color(0xFFDC2626),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                // Inline editable remarks
                                InkWell(
                                  borderRadius: BorderRadius.circular(4),
                                  onTap: () async {
                                    final controller = TextEditingController(text: remarks);
                                    final newRemarks = await showDialog<String>(
                                      context: context,
                                      builder: (dCtx) => AlertDialog(
                                        title: Text('Edit Remarks (Row #$rowNum)', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                                        content: TextField(
                                          controller: controller,
                                          maxLines: 3,
                                          decoration: const InputDecoration(
                                            hintText: 'Enter follow-up notes/remarks...',
                                            border: OutlineInputBorder(),
                                          ),
                                        ),
                                        actions: [
                                          TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancel')),
                                          ElevatedButton(onPressed: () => Navigator.pop(dCtx, controller.text), child: const Text('Save')),
                                        ],
                                      ),
                                    );
                                    if (newRemarks != null) {
                                      setModalState(() {
                                        item['remarks'] = newRemarks.trim();
                                      });
                                    }
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 2),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.edit_note_outlined, size: 14, color: textMuted),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            remarks.isNotEmpty ? remarks : 'Add remarks...',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: remarks.isNotEmpty ? textMuted : primaryColor,
                                              fontStyle: remarks.isNotEmpty ? FontStyle.normal : FontStyle.italic,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),

                          // Date picker button
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () async {
                              DateTime initDate = DateTime.tryParse(dateStr) ?? DateTime.now();
                              if (initDate.isBefore(DateTime(2020))) initDate = DateTime.now();
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: initDate,
                                firstDate: DateTime(2020),
                                lastDate: DateTime(2035),
                              );
                              if (picked != null) {
                                setModalState(() {
                                  item['scheduledDate'] = DateFormat('yyyy-MM-dd').format(picked);
                                });
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF334155) : const Color(0xFFEEF2F6),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: borderColor),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.calendar_today_outlined, size: 13, color: primaryColor),
                                  const SizedBox(width: 4),
                                  Text(
                                    dateStr.isNotEmpty ? dateStr : 'Pick Date',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),

                          // Time picker button
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () async {
                              final parts = timeStr.split(':');
                              final initHour = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 10) : 10;
                              final initMin = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
                              final picked = await showTimePicker(
                                context: context,
                                initialTime: TimeOfDay(hour: initHour, minute: initMin),
                              );
                              if (picked != null) {
                                final h = picked.hour.toString().padLeft(2, '0');
                                final m = picked.minute.toString().padLeft(2, '0');
                                setModalState(() {
                                  item['scheduledTime'] = '$h:$m';
                                });
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF334155) : const Color(0xFFEEF2F6),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: borderColor),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.access_time_rounded, size: 13, color: primaryColor),
                                  const SizedBox(width: 4),
                                  Text(
                                    timeStr,
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),

                          // Right Tick: Keep / Schedule
                          Tooltip(
                            message: 'Schedule follow-up',
                            child: InkWell(
                              onTap: () => setModalState(() => item['enabled'] = true),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                                decoration: BoxDecoration(
                                  color: isEnabled
                                      ? primaryColor
                                      : primaryColor.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: primaryColor,
                                    width: isEnabled ? 1.5 : 1,
                                  ),
                                ),
                                child: Icon(
                                  Icons.check_rounded,
                                  size: 15,
                                  color: isEnabled ? Colors.white : primaryColor,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),

                          // Wrong Tick: Skip / Text Only
                          Tooltip(
                            message: 'Skip (Keep as text only)',
                            child: InkWell(
                              onTap: () => setModalState(() => item['enabled'] = false),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                                decoration: BoxDecoration(
                                  color: !isEnabled
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFFDC2626).withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFFDC2626),
                                    width: !isEnabled ? 1.5 : 1,
                                  ),
                                ),
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 15,
                                  color: !isEnabled ? Colors.white : const Color(0xFFDC2626),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildRowsPreviewTab({
    required List<Map<String, dynamic>> previewRows,
    required List<Map<String, dynamic>> detectedHeaders,
    required Set<String> selectedHeaders,
    required Color borderColor,
    required Color textMuted,
    required bool isDark,
  }) {
    if (previewRows.isEmpty) {
      return Center(
        child: Text('No preview rows available', style: TextStyle(color: textMuted)),
      );
    }

    final headersToShow = detectedHeaders
        .map((h) => h['header']?.toString() ?? '')
        .where((h) => h.isNotEmpty)
        .toList();

    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 38,
          dataRowMinHeight: 36,
          dataRowMaxHeight: 44,
          columnSpacing: 18,
          columns: [
            const DataColumn(
              label: Text('#', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
            ),
            ...headersToShow.map((h) {
              final isSelected = selectedHeaders.contains(h);
              return DataColumn(
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      h,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: isSelected ? null : textMuted,
                      ),
                    ),
                    if (!isSelected)
                      Text(
                        ' (Excluded)',
                        style: TextStyle(fontSize: 10, color: textMuted),
                      ),
                  ],
                ),
              );
            }),
          ],
          rows: previewRows.map((r) {
            final rowNum = r['_rowNumber']?.toString() ?? '';
            return DataRow(
              cells: [
                DataCell(Text(rowNum, style: TextStyle(fontSize: 12, color: textMuted))),
                ...headersToShow.map((h) {
                  final val = r[h]?.toString() ?? '';
                  final isSelected = selectedHeaders.contains(h);
                  return DataCell(
                    Text(
                      val,
                      style: TextStyle(
                        fontSize: 12,
                        color: isSelected ? null : textMuted.withValues(alpha: 0.6),
                      ),
                    ),
                  );
                }),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildMetricChip(String label, String value, bool isDark, {bool highlight = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: highlight
            ? const Color(0xFFD97706).withValues(alpha: 0.12)
            : (isDark ? const Color(0xFF334155).withValues(alpha: 0.6) : const Color(0xFFF1F5F9)),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: highlight ? const Color(0xFFD97706).withValues(alpha: 0.3) : Colors.transparent,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: highlight ? const Color(0xFFD97706) : (isDark ? Colors.white70 : Colors.black54),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: highlight ? const Color(0xFFD97706) : (isDark ? Colors.white : Colors.black87),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubTabButton({
    required String title,
    required bool isSelected,
    required VoidCallback onTap,
    required Color primaryColor,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? primaryColor.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSelected ? primaryColor : Colors.transparent,
          ),
        ),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? primaryColor : null,
          ),
        ),
      ),
    );
  }

  Widget _buildDetailField(String label, String value, Color textMuted) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: textMuted),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Dialog: Reusable Multi-Select Telecallers with Checkboxes
  // ---------------------------------------------------------------------------
  void _showTelecallerMultiSelectDialog({
    required BuildContext context,
    required List<CrmSalesUser> salesUsers,
    required List<int> initialSelected,
    required void Function(List<int> updated) onConfirm,
  }) {
    List<int> tempSelected = List<int>.from(initialSelected);
    String q = '';

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final filtered = salesUsers.where((u) {
            final query = q.toLowerCase().trim();
            if (query.isEmpty) return true;
            return u.fullName.toLowerCase().contains(query) ||
                (u.designation ?? '').toLowerCase().contains(query) ||
                u.employeeId.toString().contains(query);
          }).toList();

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.checklist_rounded, color: Color(0xFF16A34A)),
                SizedBox(width: 8),
                Text('Select Telecallers', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ],
            ),
            content: Container(
              constraints: const BoxConstraints(maxWidth: 400),
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    onChanged: (val) => setDlgState(() => q = val),
                    decoration: InputDecoration(
                      hintText: 'Search telecaller...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () => setDlgState(() {
                          tempSelected = salesUsers.map((u) => u.employeeId).toList();
                        }),
                        child: const Text('Select All', style: TextStyle(fontSize: 12)),
                      ),
                      TextButton(
                        onPressed: () => setDlgState(() {
                          tempSelected.clear();
                        }),
                        child: const Text('Clear All', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const Divider(height: 1),
                  SizedBox(
                    height: 220,
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      itemBuilder: (ctx, i) {
                        final u = filtered[i];
                        final checked = tempSelected.contains(u.employeeId);
                        return CheckboxListTile(
                          dense: true,
                          value: checked,
                          title: Text(u.fullName, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            u.designation?.isNotEmpty == true ? '${u.designation} (#${u.employeeId})' : '#${u.employeeId}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          onChanged: (val) {
                            setDlgState(() {
                              if (val == true) {
                                tempSelected.add(u.employeeId);
                              } else {
                                tempSelected.remove(u.employeeId);
                              }
                            });
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A), foregroundColor: Colors.white),
                onPressed: () {
                  Navigator.pop(dialogCtx);
                  onConfirm(tempSelected);
                },
                child: Text('Done (${tempSelected.length})'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Modal: Transfer Lead to another Telecaller
  // ---------------------------------------------------------------------------
  void _showTransferLeadModal(
    BuildContext context,
    CrmLead lead,
    List<CrmSalesUser> salesUsers,
  ) {
    final authState = context.read<AuthBloc>().state;
    final canTransfer = Permissions.canTransferLeads(authState.permissions, authState.user?.role);
    if (!canTransfer) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lead transfer is disabled for your role in RBAC permissions.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    int? selectedTelecallerId;
    final remarksCtrl = TextEditingController();
    String searchQuery = '';

    final currentTelecallerId = lead.telecallerId;
    final currentTelecallerName = (lead.telecallerName != null && lead.telecallerName!.isNotEmpty)
        ? lead.telecallerName!
        : 'Waiting List / Unallocated';

    final candidates = salesUsers.where((u) => u.employeeId != currentTelecallerId).toList();

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;

          final filtered = candidates.where((u) {
            final q = searchQuery.toLowerCase().trim();
            if (q.isEmpty) return true;
            return u.fullName.toLowerCase().contains(q) ||
                (u.designation ?? '').toLowerCase().contains(q) ||
                (u.role ?? '').toLowerCase().contains(q) ||
                u.employeeId.toString().contains(q);
          }).toList();

          return AlertDialog(
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF6366F1).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.swap_horiz_rounded, color: Color(0xFF6366F1), size: 22),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Transfer Allocated Telecaller',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Reassign lead calling & follow-ups to another telecaller',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: Container(
              constraints: const BoxConstraints(maxWidth: 480),
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF24201D) : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: isDark ? Colors.white12 : Colors.grey.shade300),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.person_rounded, size: 16, color: Colors.grey),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  lead.name.isNotEmpty ? lead.name : 'Unnamed Lead',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF6366F1).withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  lead.phone.isNotEmpty ? '+91 ${_displayPhone(lead.phone)}' : 'No phone',
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF6366F1)),
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 16),
                          Row(
                            children: [
                              const Text('Allocated Telecaller: ', style: TextStyle(fontSize: 12, color: Colors.grey)),
                              Text(
                                currentTelecallerName,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    const Text(
                      'Select New Telecaller *',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),

                    TextField(
                      onChanged: (val) => setModalState(() => searchQuery = val),
                      decoration: InputDecoration(
                        hintText: 'Search by telecaller name or designation...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        isDense: true,
                        filled: true,
                        fillColor: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                      ),
                    ),
                    const SizedBox(height: 8),

                    Container(
                      height: 180,
                      decoration: BoxDecoration(
                        border: Border.all(color: isDark ? Colors.white12 : Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: filtered.isEmpty
                          ? const Center(
                              child: Text('No matching telecallers found', style: TextStyle(fontSize: 12, color: Colors.grey)),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) => const Divider(height: 1),
                              itemBuilder: (ctx, i) {
                                final user = filtered[i];
                                final isSelected = selectedTelecallerId == user.employeeId;
                                return ListTile(
                                  dense: true,
                                  selected: isSelected,
                                  selectedTileColor: const Color(0xFF6366F1).withValues(alpha: 0.12),
                                  leading: CircleAvatar(
                                    radius: 14,
                                    backgroundColor: const Color(0xFF6366F1).withValues(alpha: 0.2),
                                    child: Text(
                                      user.fullName.isNotEmpty ? user.fullName[0].toUpperCase() : '?',
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF6366F1)),
                                    ),
                                  ),
                                  title: Text(
                                    user.fullName,
                                    style: TextStyle(
                                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                  subtitle: Text(
                                    user.designation?.isNotEmpty == true
                                        ? '${user.designation} (#${user.employeeId})'
                                        : 'Employee #${user.employeeId}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  trailing: isSelected
                                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF6366F1), size: 20)
                                      : null,
                                  onTap: () => setModalState(() => selectedTelecallerId = user.employeeId),
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 14),

                    const Text(
                      'Transfer Reason / Note (Optional)',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: remarksCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        hintText: 'e.g. Telecaller on leave, language preference, area re-assignment',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),

                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.info_outline_rounded, color: Colors.amber, size: 18),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Once transferred, this lead will be immediately removed from your part and assigned to the selected person.',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6366F1),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: const Text('Confirm Transfer'),
                onPressed: () {
                  if (selectedTelecallerId == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Please select a telecaller to transfer this lead to')),
                    );
                    return;
                  }
                  Navigator.pop(dialogCtx);
                  context.read<CrmLeadsBloc>().add(
                    CrmLeadTransferRequested(
                      leadId: lead.id,
                      targetTelecallerId: selectedTelecallerId!,
                      remarks: remarksCtrl.text.trim().isEmpty ? null : remarksCtrl.text.trim(),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Modal: Bulk Transfer (Admin only)
  // ---------------------------------------------------------------------------
  void _showBulkTransferLeadsModal(
    BuildContext context,
    List<CrmLead> leads,
    List<CrmSalesUser> salesUsers,
  ) {
    final authState = context.read<AuthBloc>().state;
    if (!Permissions.isAdmin(authState.user?.role)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bulk lead transfer is restricted to Admins only.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }
    if (leads.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one lead to transfer')),
      );
      return;
    }

    int? selectedTelecallerId;
    final remarksCtrl = TextEditingController();
    String searchQuery = '';
    final candidates = List<CrmSalesUser>.from(salesUsers);

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final filtered = candidates.where((u) {
            final q = searchQuery.toLowerCase().trim();
            if (q.isEmpty) return true;
            return u.fullName.toLowerCase().contains(q) ||
                (u.designation ?? '').toLowerCase().contains(q) ||
                (u.role ?? '').toLowerCase().contains(q) ||
                u.employeeId.toString().contains(q);
          }).toList();

          return AlertDialog(
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF6366F1).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.swap_horiz_rounded, color: Color(0xFF6366F1), size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Bulk Transfer Leads',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Reassign ${leads.length} selected lead${leads.length == 1 ? '' : 's'} to one telecaller',
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: Container(
              constraints: const BoxConstraints(maxWidth: 480),
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF24201D) : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: isDark ? Colors.white12 : Colors.grey.shade300),
                      ),
                      child: Text(
                        '${leads.length} leads selected'
                        '${leads.length <= 5 ? ': ${leads.map((l) => l.name.isNotEmpty ? l.name : _displayPhone(l.phone)).join(', ')}' : ''}',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Select New Telecaller *',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      onChanged: (val) => setModalState(() => searchQuery = val),
                      decoration: InputDecoration(
                        hintText: 'Search by telecaller name or designation...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        isDense: true,
                        filled: true,
                        fillColor: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 180,
                      decoration: BoxDecoration(
                        border: Border.all(color: isDark ? Colors.white12 : Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: filtered.isEmpty
                          ? const Center(
                              child: Text('No matching telecallers found', style: TextStyle(fontSize: 12, color: Colors.grey)),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) => const Divider(height: 1),
                              itemBuilder: (ctx, i) {
                                final user = filtered[i];
                                final isSelected = selectedTelecallerId == user.employeeId;
                                return ListTile(
                                  dense: true,
                                  selected: isSelected,
                                  selectedTileColor: const Color(0xFF6366F1).withValues(alpha: 0.12),
                                  leading: CircleAvatar(
                                    radius: 14,
                                    backgroundColor: const Color(0xFF6366F1).withValues(alpha: 0.2),
                                    child: Text(
                                      user.fullName.isNotEmpty ? user.fullName[0].toUpperCase() : '?',
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF6366F1)),
                                    ),
                                  ),
                                  title: Text(
                                    user.fullName,
                                    style: TextStyle(
                                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                  subtitle: Text(
                                    user.designation?.isNotEmpty == true
                                        ? '${user.designation} (#${user.employeeId})'
                                        : 'Employee #${user.employeeId}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  trailing: isSelected
                                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF6366F1), size: 20)
                                      : null,
                                  onTap: () => setModalState(() => selectedTelecallerId = user.employeeId),
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Transfer Reason / Note (Optional)',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: remarksCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        hintText: 'e.g. Desk rebalance, telecaller on leave',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.info_outline_rounded, color: Colors.amber, size: 18),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Admin only. Allocates immediately and overrides telecaller max capacity. Excel/admin assignments stay put (not reclaimed by untouched recovery).',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6366F1),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: Text('Transfer ${leads.length} Leads'),
                onPressed: () {
                  if (selectedTelecallerId == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Please select a telecaller to transfer these leads to')),
                    );
                    return;
                  }
                  Navigator.pop(dialogCtx);
                  final ids = leads.map((l) => l.id).toList();
                  setState(() => _bulkTransferSelectedIds.clear());
                  context.read<CrmLeadsBloc>().add(
                    CrmLeadsBulkTransferRequested(
                      leadIds: ids,
                      targetTelecallerId: selectedTelecallerId!,
                      remarks: remarksCtrl.text.trim().isEmpty ? null : remarksCtrl.text.trim(),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  List<CrmCampaign> _accessibleCampaignsForFlow(
    CrmLeadsState state,
    String flow, {
    required bool isAdmin,
    int? userEmployeeId,
    required bool isExcelAssigned,
    required bool isMetaAssigned,
    required bool isGoogleAssigned,
  }) {
    return campaignsForLeadFlow(
      flow: flow,
      campaigns: state.campaigns,
      leads: state.leads,
      isAdmin: isAdmin,
      userEmployeeId: userEmployeeId,
      isExcelAssigned: isExcelAssigned,
      isMetaAssigned: isMetaAssigned,
      isGoogleAssigned: isGoogleAssigned,
    );
  }

  Future<void> _selectLeadFlow(
    BuildContext context,
    CrmLeadsState state,
    String flow, {
    required bool isAdmin,
    int? userEmployeeId,
    required bool isExcelAssigned,
    required bool isMetaAssigned,
    required bool isGoogleAssigned,
    bool forcePicker = false,
  }) async {
    final bloc = context.read<CrmLeadsBloc>();

    if (flow == 'ALL') {
      bloc.add(const CrmLeadsLeadFlowFilterChanged('ALL', clearCampaign: true));
      return;
    }

    final options = _accessibleCampaignsForFlow(
      state,
      flow,
      isAdmin: isAdmin,
      userEmployeeId: userEmployeeId,
      isExcelAssigned: isExcelAssigned,
      isMetaAssigned: isMetaAssigned,
      isGoogleAssigned: isGoogleAssigned,
    );

    final remembered = state.lastCampaignByFlow[flow];
    final rememberedValid =
        remembered != null && options.any((c) => c.id == remembered);

    if (!forcePicker) {
      if (options.isEmpty) {
        bloc.add(CrmLeadsLeadFlowFilterChanged(flow, clearCampaign: true));
        return;
      }
      if (options.length == 1) {
        bloc.add(CrmLeadsLeadFlowFilterChanged(flow, campaignId: options.first.id));
        return;
      }
      if (rememberedValid) {
        bloc.add(CrmLeadsLeadFlowFilterChanged(flow, campaignId: remembered));
        return;
      }
    }

    bloc.add(CrmLeadsLeadFlowFilterChanged(flow, awaitingPicker: true));
    if (!mounted) return;
    await _showFlowCampaignPicker(
      context,
      flow: flow,
      campaigns: options,
      leads: state.leads,
      selectedCampaignId: rememberedValid ? remembered : state.selectedCampaignId,
    );
  }

  Future<void> _showFlowCampaignPicker(
    BuildContext context, {
    required String flow,
    required List<CrmCampaign> campaigns,
    required List<CrmLead> leads,
    String? selectedCampaignId,
  }) async {
    final flowLabel = switch (flow) {
      'EXCEL' => 'Excel',
      'MANUAL' => 'Manual',
      'WEBHOOK' => 'Ads / Webhook',
      _ => flow,
    };

    final picked = await showModalBottomSheet<String?>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final maxH = MediaQuery.sizeOf(ctx).height * 0.65;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxH),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Which $flowLabel campaign?',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Headers and columns update to match the campaign you pick.',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      selectedCampaignId == null
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: selectedCampaignId == null ? const Color(0xFF2563EB) : null,
                    ),
                    title: const Text(
                      'All campaigns in this flow',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text('Shared / default headers'),
                    onTap: () => Navigator.pop(ctx, ''),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: campaigns.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final c = campaigns[i];
                        final count = leadCountForCampaignFlow(
                          campaign: c,
                          flow: flow,
                          leads: leads,
                        );
                        final selected = selectedCampaignId == c.id;
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            selected ? Icons.check_circle : Icons.campaign_outlined,
                            color: selected ? const Color(0xFF2563EB) : null,
                          ),
                          title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            '$count leads · ${c.platformLabel}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: Text(
                            '${c.columnsCount} cols',
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                          ),
                          onTap: () => Navigator.pop(ctx, c.id),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (!mounted) return;
    final bloc = context.read<CrmLeadsBloc>();
    if (picked == null) {
      // Dismissed — clear awaiting flag; keep prior campaign if any
      bloc.add(CrmLeadsFlowCampaignPicked(selectedCampaignId));
      return;
    }
    bloc.add(CrmLeadsFlowCampaignPicked(picked.isEmpty ? null : picked));
  }

  Future<void> _bulkDeleteSelectedLeads(BuildContext context) async {
    final ids = _bulkTransferSelectedIds.toList();
    if (ids.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete selected leads?'),
        content: Text(
          '${ids.length} lead(s) will move to Bin. Confirmed bookings are skipped.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final res = await context.read<CrmRepository>().bulkMoveLeadsToBin(ids);
      if (!mounted) return;
      setState(() => _bulkTransferSelectedIds.clear());
      context.read<CrmLeadsBloc>().add(const CrmLeadsLoadRequested());
      final moved = res['moved'] ?? ids.length;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Moved $moved lead(s) to Bin'),
          backgroundColor: const Color(0xFF16A34A),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Bulk delete failed: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _showRevertExcelImportDialog(BuildContext context) async {
    List<Map<String, dynamic>> batches = [];
    Object? loadError;
    try {
      batches = await context.read<CrmRepository>().listExcelImportBatches();
    } catch (e) {
      loadError = e;
    }
    if (!mounted) return;

    await showDialog(
      context: context,
      builder: (dialogCtx) {
        String? selectedBatchId;
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return AlertDialog(
              title: const Text('Revert Excel Upload'),
              content: SizedBox(
                width: 460,
                child: loadError != null
                    ? Text(
                        loadError is ApiException
                            ? loadError.message
                            : 'Failed to load batches: $loadError',
                        style: const TextStyle(color: Color(0xFFDC2626)),
                      )
                    : batches.isEmpty
                        ? const Text(
                            'No Excel import batches found.\n\n'
                            'Only uploads after this update are tracked. Older Excel leads can still be multi-selected and deleted.',
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Pick an upload batch to move all its leads to Bin (revert).',
                                style: TextStyle(fontSize: 13),
                              ),
                              const SizedBox(height: 12),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxHeight: 320),
                                child: ListView.separated(
                                  shrinkWrap: true,
                                  itemCount: batches.length,
                                  separatorBuilder: (_, __) => const Divider(height: 1),
                                  itemBuilder: (_, i) {
                                    final b = batches[i];
                                    final id = b['importBatchId']?.toString() ?? '';
                                    final name = b['importFileName']?.toString() ?? 'excel.xlsx';
                                    final count = b['count'] ?? 0;
                                    final when = b['importedAt']?.toString() ?? '';
                                    final selected = selectedBatchId == id;
                                    return ListTile(
                                      selected: selected,
                                      leading: Icon(
                                        selected ? Icons.radio_button_checked : Icons.radio_button_off,
                                        color: const Color(0xFFEA580C),
                                      ),
                                      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                      subtitle: Text('$count leads · $when', style: const TextStyle(fontSize: 11)),
                                      onTap: () => setModalState(() => selectedBatchId = id),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Close')),
                if (batches.isNotEmpty)
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFEA580C),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: selectedBatchId == null
                        ? null
                        : () async {
                            Navigator.pop(dialogCtx);
                            try {
                              final res = await context
                                  .read<CrmRepository>()
                                  .revertExcelImportBatch(selectedBatchId!);
                              if (!mounted) return;
                              context.read<CrmLeadsBloc>().add(const CrmLeadsLoadRequested());
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(res['message']?.toString() ?? 'Excel upload reverted'),
                                  backgroundColor: const Color(0xFF16A34A),
                                ),
                              );
                            } catch (e) {
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Revert failed: $e'), backgroundColor: Colors.red),
                              );
                            }
                          },
                    child: const Text('Revert Batch'),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Finserve: Loan Documents Auto-Checklist Widget & Inspection Modal
  // ---------------------------------------------------------------------------
  Widget _buildLeadDocChecklistWidget({
    required BuildContext context,
    required String selectedLoanType,
    required CrmSettings? settings,
    required Map<String, Map<String, dynamic>> uploadedDocs,
    required void Function(String docId, Map<String, dynamic> docData) onDocUploaded,
    required void Function(String docId) onDocRemoved,
    bool isReadOnly = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final requiredDocIds = settings?.loanTypeDocsMap[selectedLoanType] ?? [];
    final docTypesPool = settings?.loanDocTypes ?? CrmSettings.defaultLoanDocTypes;

    final attachedCount = requiredDocIds.where((id) => uploadedDocs.containsKey(id)).length;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8, bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF24201D) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFF2563EB).withValues(alpha: 0.35),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF2563EB).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(Icons.assignment_turned_in_outlined, size: 18, color: Color(0xFF2563EB)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Application Documents ($selectedLoanType)',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF2563EB)),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (attachedCount == requiredDocIds.length && requiredDocIds.isNotEmpty)
                      ? const Color(0xFF10B981).withValues(alpha: 0.15)
                      : const Color(0xFF2563EB).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '$attachedCount of ${requiredDocIds.length} Attached',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: (attachedCount == requiredDocIds.length && requiredDocIds.isNotEmpty)
                        ? const Color(0xFF10B981)
                        : const Color(0xFF2563EB),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (requiredDocIds.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'No documents configured for "$selectedLoanType" in Settings.',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            )
          else
            ...requiredDocIds.map((docId) {
              final doc = docTypesPool.firstWhere(
                (d) => d.id == docId,
                orElse: () => CrmLoanDocType(
                  id: docId,
                  name: docId.replaceAll('_', ' ').toUpperCase(),
                  maxFileSizeMb: 5,
                ),
              );
              final isUploaded = uploadedDocs.containsKey(docId);
              final uploadedInfo = uploadedDocs[docId];

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E1B18) : Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isUploaded
                        ? const Color(0xFF10B981).withValues(alpha: 0.6)
                        : (isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
                    width: isUploaded ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isUploaded ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                      size: 18,
                      color: isUploaded ? const Color(0xFF10B981) : Colors.grey,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  doc.name,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: isUploaded ? FontWeight.w600 : FontWeight.w500,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: Colors.blue.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'Max ${doc.maxFileSizeMb} MB',
                                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF2563EB)),
                                ),
                              ),
                            ],
                          ),
                          if (isUploaded && uploadedInfo != null) ...[
                            const SizedBox(height: 3),
                            Text(
                              '${uploadedInfo['fileName']} • ${uploadedInfo['fileSizeFormatted'] ?? ""}',
                              style: const TextStyle(fontSize: 11, color: Color(0xFF10B981), fontWeight: FontWeight.w500),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (isUploaded) ...[
                      if (!isReadOnly)
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                          tooltip: 'Remove document',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                          onPressed: () => onDocRemoved(docId),
                        ),
                    ] else if (!isReadOnly) ...[
                      ElevatedButton.icon(
                        onPressed: () async {
                          try {
                            final res = await FilePicker.pickFiles(
                              type: FileType.custom,
                              allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
                              withData: true,
                            );
                            if (res != null && res.files.isNotEmpty) {
                              final file = res.files.first;
                              final maxBytes = doc.maxFileSizeMb * 1024 * 1024;
                              if (file.size > maxBytes) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'File size (${(file.size / (1024 * 1024)).toStringAsFixed(1)} MB) exceeds maximum allowed limit of ${doc.maxFileSizeMb} MB.',
                                      ),
                                      backgroundColor: Colors.red,
                                    ),
                                  );
                                }
                                return;
                              }
                              final sizeFormatted = file.size > 1024 * 1024
                                  ? '${(file.size / (1024 * 1024)).toStringAsFixed(1)} MB'
                                  : '${(file.size / 1024).toStringAsFixed(0)} KB';
                              onDocUploaded(docId, {
                                'docId': docId,
                                'docName': doc.name,
                                'fileName': file.name,
                                'fileSize': file.size,
                                'fileSizeFormatted': sizeFormatted,
                                'uploadedAt': DateTime.now().toIso8601String(),
                              });
                            }
                          } catch (err) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('File selection failed: $err'), backgroundColor: Colors.red),
                              );
                            }
                          }
                        },
                        icon: const Icon(Icons.upload_file_rounded, size: 14),
                        label: const Text('Attach', style: TextStyle(fontSize: 11)),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  void _showLeadDocsModal(BuildContext context, CrmLead lead, CrmSettings? settings) {
    String currentLoanType = lead.customFields['Loan_Type']?.toString() ??
        lead.customFields['loan_type']?.toString() ??
        lead.customFields['Project_Type']?.toString() ??
        (settings?.loanTypes.isNotEmpty == true ? settings!.loanTypes.first : 'Home Loan');

    final uploadedDocs = <String, Map<String, dynamic>>{};
    try {
      final rawDocs = lead.customFields['loan_documents'];
      if (rawDocs is List) {
        for (final item in rawDocs) {
          if (item is Map) {
            final docId = item['docId']?.toString() ?? item['id']?.toString() ?? '';
            if (docId.isNotEmpty) {
              uploadedDocs[docId] = Map<String, dynamic>.from(item);
            }
          }
        }
      }
    } catch (_) {}

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.folder_shared_rounded, color: Color(0xFF10B981)),
                const SizedBox(width: 10),
                Expanded(child: Text('Loan Documents: ${lead.name}')),
              ],
            ),
            content: Container(
              constraints: const BoxConstraints(maxWidth: 520),
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Loan Type Selector
                    Row(
                      children: [
                        const Text('Type of Loan:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: NbDropdownButtonFormField<String>(
                            value: settings?.loanTypes.contains(currentLoanType) == true
                                ? currentLoanType
                                : (settings?.loanTypes.firstOrNull ?? currentLoanType),
                            isExpanded: true,
                            decoration: const InputDecoration(
                              isDense: true,
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            ),
                            items: (settings?.loanTypes ?? [currentLoanType])
                                .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                                .toList(),
                            onChanged: (val) {
                              if (val != null) {
                                setModalState(() => currentLoanType = val);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _buildLeadDocChecklistWidget(
                      context: modalCtx,
                      selectedLoanType: currentLoanType,
                      settings: settings,
                      uploadedDocs: uploadedDocs,
                      onDocUploaded: (docId, data) {
                        setModalState(() => uploadedDocs[docId] = data);
                      },
                      onDocRemoved: (docId) {
                        setModalState(() => uploadedDocs.remove(docId));
                      },
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(modalCtx), child: const Text('Close')),
              ElevatedButton.icon(
                onPressed: () {
                  final updatedCustomFields = Map<String, dynamic>.from(lead.customFields);
                  updatedCustomFields['Loan_Type'] = currentLoanType;
                  updatedCustomFields['loan_documents'] = uploadedDocs.values.toList();
                  context.read<CrmLeadsBloc>().add(
                        CrmLeadsLeadUpdated(lead.id, {
                          'customFields': updatedCustomFields,
                        }),
                      );
                  Navigator.pop(modalCtx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Loan documents updated successfully'), backgroundColor: Colors.green),
                  );
                },
                icon: const Icon(Icons.save_rounded, size: 16),
                label: const Text('Save Documents'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Dialog: Add Lead Dynamically
  // ---------------------------------------------------------------------------
  Future<void> _showAddLeadDialog(BuildContext context, List<CrmColumnConfig> columns) async {
    // Exclude redundant source/flow keys so dynamic loop does not create duplicate Lead Source fields
    final formColumns = columns.where((col) {
      final k = col.columnKey.toLowerCase().replaceAll(' ', '_');
      final l = col.label.toLowerCase().trim();
      return !['flow', 'lead_flow', 'leadflow', 'source', 'lead_source', 'leadsource'].contains(k) &&
             !['lead flow', 'flow', 'source', 'lead source'].contains(l);
    }).toList();

    final controllers = <String, TextEditingController>{};
    for (final col in formColumns) {
      controllers[col.columnKey] = TextEditingController();
    }
    String selectedLeadSource = 'Walk-in';
    final cpNameController = TextEditingController();
    final cpPhoneController = TextEditingController();
    final cpCountryCodeController = TextEditingController(text: '+91');
    final phoneCountryCodeController = TextEditingController(text: '+91');
    final refNameController = TextEditingController();
    String selectedRefType = 'Client';
    final settings = context.read<CrmLeadsBloc>().state.settings;
    String? selectedLoanType;
    final uploadedDocs = <String, Map<String, dynamic>>{};
    Map<String, dynamic>? existingLeadInfo;
    bool isCheckingPhone = false;
    bool allowDuplicate = false;
    bool sendWhatsapp = true;

    const draftKey = 'crm_lead_create';
    final draft = await FormDraftService.instance.loadDraftInfo(draftKey);
    DateTime? draftTime;
    if (draft != null) {
      draftTime = draft.savedAt;
      final d = draft.data;
      if (d['selectedLeadSource'] != null) selectedLeadSource = d['selectedLeadSource'].toString();
      if (d['selectedRefType'] != null) selectedRefType = d['selectedRefType'].toString();
      if (d['selectedLoanType'] != null) selectedLoanType = d['selectedLoanType'].toString();
      if (d['cpName'] != null) cpNameController.text = d['cpName'].toString();
      if (d['cpPhone'] != null) cpPhoneController.text = d['cpPhone'].toString();
      if (d['cpCountryCode'] != null) cpCountryCodeController.text = d['cpCountryCode'].toString();
      if (d['phoneCountryCode'] != null) phoneCountryCodeController.text = d['phoneCountryCode'].toString();
      if (d['refName'] != null) refNameController.text = d['refName'].toString();
      final colValues = d['controllers'] as Map<String, dynamic>?;
      if (colValues != null) {
        for (final col in formColumns) {
          if (colValues[col.columnKey] != null) {
            controllers[col.columnKey]?.text = colValues[col.columnKey].toString();
          }
        }
      }
    }

    void autoSave({bool immediate = false}) {
      final colValues = <String, String>{};
      for (final col in formColumns) {
        colValues[col.columnKey] = controllers[col.columnKey]?.text ?? '';
      }
      FormDraftService.instance.autoSave(
        formId: draftKey,
        data: {
          'selectedLeadSource': selectedLeadSource,
          'selectedRefType': selectedRefType,
          'selectedLoanType': selectedLoanType,
          'cpName': cpNameController.text,
          'cpPhone': cpPhoneController.text,
          'cpCountryCode': cpCountryCodeController.text,
          'phoneCountryCode': phoneCountryCodeController.text,
          'refName': refNameController.text,
          'controllers': colValues,
        },
        immediate: immediate,
      );
    }

    for (final c in controllers.values) {
      c.addListener(autoSave);
    }
    cpNameController.addListener(autoSave);
    cpPhoneController.addListener(autoSave);
    refNameController.addListener(autoSave);

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => PopScope(
          canPop: true,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) autoSave(immediate: true);
          },
          child: AlertDialog(
          title: const Text('Add New Pre-Sales Lead'),
          content: Container(
            constraints: const BoxConstraints(maxWidth: 520),
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (draftTime != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: FormDraftBanner(
                        savedAt: draftTime!,
                        onDiscard: () async {
                          await FormDraftService.instance.clearDraft(draftKey);
                          setDialogState(() {
                            draftTime = null;
                            for (final c in controllers.values) {
                              c.clear();
                            }
                            cpNameController.clear();
                            cpPhoneController.clear();
                            refNameController.clear();
                            selectedLeadSource = 'Walk-in';
                          });
                        },
                      ),
                    ),
                  // Unified Lead Source Selection with Channel Partner, Reference, etc.
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Lead Source *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 6),
                        NbDropdownButtonFormField<String>(
                          value: selectedLeadSource,
                          isExpanded: true,
                          decoration: const InputDecoration(border: OutlineInputBorder(), prefixIcon: Icon(Icons.source_rounded)),
                          items: const [
                            DropdownMenuItem(value: 'Walk-in', child: Text('🚶 Walk-in', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'Channel Partner', child: Text('🤝 Channel Partner', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'Reference', child: Text('👥 Reference / Referral', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'Direct Call', child: Text('📞 Direct Call', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'Website', child: Text('🌐 Website', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'Social Media', child: Text('📱 Social Media', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'Meta Ads', child: Text('⚡ Meta Ads', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'Google Ads', child: Text('🔍 Google Ads', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'Excel Import', child: Text('📊 Excel Import', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'Other', child: Text('📋 Other', overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (val) {
                            if (val != null) setDialogState(() => selectedLeadSource = val);
                          },
                        ),
                      ],
                    ),
                  ),

                  // If Channel Partner is selected, show CP Name and CP Phone
                  if (selectedLeadSource == 'Channel Partner') ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Channel Partner Name *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 6),
                          TextField(
                            controller: cpNameController,
                            decoration: const InputDecoration(
                              hintText: 'Enter Channel Partner name',
                              prefixIcon: Icon(Icons.badge_rounded, size: 20),
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Channel Partner Number *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 6),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 88,
                                child: TextField(
                                  controller: cpCountryCodeController,
                                  keyboardType: TextInputType.phone,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(RegExp(r'[0-9+]')),
                                    LengthLimitingTextInputFormatter(5),
                                  ],
                                  decoration: const InputDecoration(
                                    labelText: 'Code',
                                    hintText: '+91',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                            controller: cpPhoneController,
                            keyboardType: TextInputType.phone,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                    LengthLimitingTextInputFormatter(15),
                                  ],
                                  decoration: const InputDecoration(
                                    hintText: 'Mobile number',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],

                  // If Reference is selected, show Reference Type & Name
                  if (selectedLeadSource == 'Reference') ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Reference Type *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 6),
                          NbDropdownButtonFormField<String>(
                            value: selectedRefType,
                            isExpanded: true,
                            decoration: const InputDecoration(border: OutlineInputBorder(), prefixIcon: Icon(Icons.category_rounded)),
                            items: const [
                              DropdownMenuItem(value: 'Client', child: Text('Existing Client')),
                              DropdownMenuItem(value: 'Employee', child: Text('Employee Reference')),
                              DropdownMenuItem(value: 'B2B', child: Text('B2B Partner')),
                              DropdownMenuItem(value: 'Other', child: Text('Other')),
                            ],
                            onChanged: (val) {
                              if (val != null) setDialogState(() => selectedRefType = val);
                            },
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Referrer Name *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 6),
                          TextField(
                            controller: refNameController,
                            decoration: const InputDecoration(
                              hintText: 'Enter referrer name',
                              prefixIcon: Icon(Icons.person_pin_rounded, size: 20),
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  ...formColumns.map((col) {
                    final isFinserve = CrmRepository.crmScopeNotifier.value == 'NB_FINSERVE';
                    final labelLower = col.label.toLowerCase();
                    final keyLower = col.columnKey.toLowerCase();
                    final isLoanTypeCol = isFinserve && (labelLower.contains('requirement') ||
                        labelLower.contains('project') ||
                        keyLower.contains('loan') ||
                        keyLower.contains('project'));
                    final isBudgetCol = isFinserve && (labelLower == 'budget' || keyLower == 'budget' || labelLower == 'amount' || keyLower == 'amount');

                    final displayLabel = isLoanTypeCol ? 'Type of Loan' : (isBudgetCol ? 'Amount' : col.label);

                    final settingsLoanTypes = settings?.loanTypes ?? const [
                      'Home Loan', 'Personal Loan', 'Business Loan', 'Mortgage / LAP', 'Auto Loan', 'Education Loan'
                    ];
                    final loanOptions = col.options.isNotEmpty ? col.options : settingsLoanTypes;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$displayLabel${col.isRequired ? " *" : ""}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      if (isLoanTypeCol)
                        NbDropdownButtonFormField<String>(
                          isExpanded: true,
                          decoration: const InputDecoration(
                            hintText: 'Select type of loan',
                            prefixIcon: Icon(Icons.account_balance_rounded, size: 20),
                            border: OutlineInputBorder(),
                          ),
                          items: loanOptions
                              .map((opt) => DropdownMenuItem(value: opt, child: Text(opt, overflow: TextOverflow.ellipsis)))
                              .toList(),
                          onChanged: (val) {
                            if (val != null) {
                              controllers[col.columnKey]?.text = val;
                              controllers['Loan_Type']?.text = val;
                              setDialogState(() {
                                selectedLoanType = val;
                              });
                            }
                          },
                        )
                      else if (isBudgetCol)
                        TextField(
                          controller: controllers[col.columnKey],
                          keyboardType: TextInputType.text,
                          decoration: const InputDecoration(
                            hintText: 'Enter amount',
                            prefixIcon: Icon(Icons.currency_rupee_rounded, size: 20),
                            border: OutlineInputBorder(),
                          ),
                        )
                      else if (col.dataType == 'SELECT' && col.options.isNotEmpty)
                        NbDropdownButtonFormField<String>(
                          isExpanded: true,
                          decoration: const InputDecoration(border: OutlineInputBorder()),
                          items: col.options
                              .map((opt) => DropdownMenuItem(value: opt, child: Text(opt, overflow: TextOverflow.ellipsis)))
                              .toList(),
                          onChanged: (val) {
                            if (val != null) controllers[col.columnKey]?.text = val;
                          },
                        )
                      else if (col.dataType == 'PHONE' || col.columnKey == 'phone' || col.label.toLowerCase().contains('phone') || col.label.toLowerCase().contains('mobile'))
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 88,
                                  child: TextField(
                                    controller: phoneCountryCodeController,
                                    keyboardType: TextInputType.phone,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(RegExp(r'[0-9+]')),
                                      LengthLimitingTextInputFormatter(5),
                                    ],
                                    decoration: const InputDecoration(
                                      labelText: 'Code',
                                      hintText: '+91',
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                    onChanged: (_) => setDialogState(() {}),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                              controller: controllers[col.columnKey],
                              keyboardType: TextInputType.phone,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(15),
                                    ],
                              onChanged: (val) async {
                                      final composed = composeInternationalPhone(
                                        countryCode: phoneCountryCodeController.text,
                                        nationalNumber: val,
                                      );
                                      final clean = composed.length >= 10 ? composed.substring(composed.length - 10) : composed;
                                      if (clean.length >= 7) {
                                  setDialogState(() => isCheckingPhone = true);
                                  final res = await context.read<CrmRepository>().checkPhone(clean);
                                  setDialogState(() {
                                    isCheckingPhone = false;
                                    existingLeadInfo = res['exists'] == true ? (res['lead'] as Map<String, dynamic>?) : null;
                                    if (existingLeadInfo == null) allowDuplicate = false;
                                  });
                                } else if (existingLeadInfo != null) {
                                  setDialogState(() {
                                    existingLeadInfo = null;
                                    allowDuplicate = false;
                                  });
                                }
                              },
                              decoration: InputDecoration(
                                      hintText: 'Mobile number',
                                border: const OutlineInputBorder(),
                                suffixIcon: isCheckingPhone
                                    ? const Padding(
                                        padding: EdgeInsets.all(12),
                                        child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                                      )
                                    : (existingLeadInfo != null
                                        ? const Tooltip(
                                            message: 'Phone number already exists in CRM',
                                            child: Icon(Icons.warning_amber_rounded, color: Colors.amber),
                                          )
                                        : null),
                              ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Country code is editable for international numbers (default +91).',
                              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                            ),
                            if (existingLeadInfo != null) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.amber.shade50,
                                  border: Border.all(color: Colors.amber.shade400),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(Icons.warning_amber_rounded, size: 16, color: Colors.amber.shade900),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            'Lead already exists: ${existingLeadInfo!['name'] ?? "Unnamed"}',
                                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.amber.shade900),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Status: ${existingLeadInfo!['status'] ?? "Not started"} | Telecaller: ${existingLeadInfo!['telecallerName'] ?? "Unassigned"}',
                                      style: TextStyle(fontSize: 11, color: Colors.grey.shade800),
                                    ),
                                    const SizedBox(height: 4),
                                    CheckboxListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      value: allowDuplicate,
                                      activeColor: Colors.amber.shade800,
                                      title: const Text('Allow creating duplicate lead anyway', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                      onChanged: (v) => setDialogState(() => allowDuplicate = v ?? false),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        )
                      else
                        TextField(
                          controller: controllers[col.columnKey],
                          keyboardType: col.dataType == 'NUMBER'
                              ? TextInputType.number
                              : TextInputType.text,
                          decoration: InputDecoration(
                            hintText: 'Enter ${col.label.toLowerCase()}',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                    ],
                  ),
                );
              }).toList(),

              // Auto-Listed Documents Checklist for Selected Loan
              if (CrmRepository.crmScopeNotifier.value == 'NB_FINSERVE' &&
                  selectedLoanType != null &&
                  selectedLoanType!.isNotEmpty)
                _buildLeadDocChecklistWidget(
                  context: ctx,
                  selectedLoanType: selectedLoanType!,
                  settings: settings,
                  uploadedDocs: uploadedDocs,
                  onDocUploaded: (docId, data) {
                    setDialogState(() => uploadedDocs[docId] = data);
                  },
                  onDocRemoved: (docId) {
                    setDialogState(() => uploadedDocs.remove(docId));
                  },
                ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: sendWhatsapp,
                onChanged: (v) => setDialogState(() => sendWhatsapp = v ?? true),
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'Send WhatsApp welcome after creating?',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Opens the WhatsApp template dialog for this new lead',
                  style: TextStyle(fontSize: 11),
                ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () async {
            final customFields = <String, dynamic>{};
            String phone = '';
            String name = '';
            final isFinserve = CrmRepository.crmScopeNotifier.value == 'NB_FINSERVE';

            for (final col in columns) {
              final val = controllers[col.columnKey]?.text.trim() ?? '';
              final lowerKey = col.columnKey.toLowerCase();
              if (lowerKey == 'phone' || lowerKey.contains('phone') || col.dataType == 'PHONE') {
                if (phone.isEmpty && val.isNotEmpty) phone = val;
              } else if (lowerKey == 'name' || lowerKey.contains('name') || lowerKey.contains('client')) {
                if (name.isEmpty && val.isNotEmpty) name = val;
              }
              customFields[col.columnKey] = val;
              if (isFinserve) {
                if (lowerKey.contains('loan') || lowerKey.contains('project')) {
                  customFields['Loan_Type'] = val;
                }
                if (lowerKey == 'budget' || lowerKey == 'amount') {
                  customFields['Amount'] = val;
                }
              }
            }

            if (isFinserve) {
              if (selectedLoanType != null && selectedLoanType!.isNotEmpty) {
                customFields['Loan_Type'] = selectedLoanType;
              }
              customFields['loan_documents'] = uploadedDocs.values.toList();
            }

            if (phone.isEmpty) {
              phone = customFields['phone']?.toString() ??
                  customFields['Phone']?.toString() ??
                  customFields['Phone_Number']?.toString() ??
                  '';
            }
            if (name.isEmpty) {
              name = customFields['name']?.toString() ??
                  customFields['client_name']?.toString() ??
                  customFields['Client_Name']?.toString() ??
                  customFields['Full_Name']?.toString() ??
                  '';
            }

            phone = composeInternationalPhone(
              countryCode: phoneCountryCodeController.text,
              nationalNumber: phone,
            );
            if (phone.isEmpty || phone.length < 7) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Enter a valid phone number (with country code).')),
              );
              return;
            }

            final cpName = cpNameController.text.trim();
            final cpPhone = composeInternationalPhone(
              countryCode: cpCountryCodeController.text,
              nationalNumber: cpPhoneController.text,
            );
            final refName = refNameController.text.trim();

            if (selectedLeadSource == 'Channel Partner') {
              if (cpName.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Please enter Channel Partner Name.')),
                );
                return;
              }
              if (cpPhone.length < 7) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Enter a valid Channel Partner phone number.')),
                );
                return;
              }
            } else if (selectedLeadSource == 'Reference') {
              if (refName.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Please enter Referrer Name.')),
                );
                return;
              }
            }

            customFields['Source'] = selectedLeadSource;
            customFields['source'] = selectedLeadSource;
            customFields['leadSource'] = selectedLeadSource;
            customFields['lead_source_type'] = selectedLeadSource;
            if (selectedLeadSource == 'Channel Partner') {
              customFields['channelPartnerName'] = cpName;
              customFields['channelPartnerPhone'] = cpPhone;
            } else if (selectedLeadSource == 'Reference') {
              customFields['referenceType'] = selectedRefType;
              customFields['referenceName'] = refName;
            }

            if (existingLeadInfo != null && !allowDuplicate) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('A lead with phone $phone already exists ("${existingLeadInfo!['name']}"). Check "Allow creating duplicate lead anyway" or search and update the existing lead.'),
                  backgroundColor: Colors.amber.shade900,
                ),
              );
              return;
            }

            final leadsState = context.read<CrmLeadsBloc>().state;
            final activeCampaignId = leadsState.selectedCampaignId;
            final campaigns = leadsState.campaigns;
            final effectiveCampaignId = (activeCampaignId != null && activeCampaignId.isNotEmpty)
                ? activeCampaignId
                : (campaigns.isNotEmpty ? campaigns.first.id : null);

            final shouldSendWa = sendWhatsapp;
            final payload = <String, dynamic>{
                    'name': name.isEmpty ? 'Unnamed Lead' : name,
                    'phone': phone,
                    'status': 'NOT_STARTED',
                    'leadSource': 'MANUAL',
                    'channelPartnerName': selectedLeadSource == 'Channel Partner' ? cpName : null,
                    'channelPartnerPhone': selectedLeadSource == 'Channel Partner' ? cpPhone : null,
                    'referenceType': selectedLeadSource == 'Reference' ? selectedRefType : null,
                    'referenceName': selectedLeadSource == 'Reference' ? refName : null,
                    'campaignId': effectiveCampaignId,
                    'customFields': customFields,
                    'allowDuplicate': allowDuplicate,
            };

            Navigator.pop(dialogCtx);

            try {
              final created = await context.read<CrmRepository>().createLead(payload);
              await FormDraftService.instance.clearDraft(draftKey);
              if (!context.mounted) return;
              context.read<CrmLeadsBloc>().add(const CrmLeadsRefreshRequested());
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Lead created successfully'),
                  backgroundColor: Colors.green,
                  duration: Duration(seconds: 2),
                ),
              );
              if (shouldSendWa) {
                showSendWhatsappDialog(
                  context,
                  lead: created,
                  preferredTemplateName: 'newlead',
                );
              }
            } catch (e) {
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Failed to create lead: $e'),
                  backgroundColor: Colors.red,
                ),
              );
            }
          },
          child: const Text('Create Lead'),
        ),
      ],
    ),
  ),
),
);
  }

  // ---------------------------------------------------------------------------
  // Dialog: Edit Lead with Read-Only View for Telecallers on Assigned Leads
  // ---------------------------------------------------------------------------
  void _showEditLeadDialog(
    BuildContext context,
    CrmLead lead,
    List<CrmColumnConfig> columns,
    List<CrmSalesUser> salesUsers, {
    bool isReadOnly = false,
  }) {
    final isFinserve = CrmRepository.crmScopeNotifier.value == 'NB_FINSERVE';
    final isLeadBooked = lead.status == CrmStatus.bookingConfirmed || lead.proposals.any((p) => p.isBooked);
    final effectiveReadOnly = isReadOnly || isLeadBooked;

    final initialRawPhone = lead.phone.isNotEmpty
        ? lead.phone
        : (lead.customFields['Phone']?.toString() ??
            lead.customFields['phone']?.toString() ??
            '');
    final initialCustomCc = lead.customFields['countryCode']?.toString() ??
        lead.customFields['country_code']?.toString() ??
        lead.customFields['isd']?.toString();
    final parsedInitialPhone = parseCountryPhone(initialRawPhone, initialCustomCc);
    final phoneCountryCodeController = TextEditingController(
      text: '+${parsedInitialPhone.countryCode.isNotEmpty ? parsedInitialPhone.countryCode : "91"}',
    );

    final controllers = <String, TextEditingController>{};
    for (final col in columns) {
      String initialVal = '';
      final keyLower = col.columnKey.toLowerCase().replaceAll(' ', '_');
      final labelLower = col.label.toLowerCase();
      final isNameCol = keyLower == 'client_name' ||
          keyLower == 'name' ||
          keyLower == 'customer_name' ||
          labelLower.contains('name') ||
          labelLower.contains('client');
      final isPhoneCol = keyLower == 'phone' ||
          keyLower == 'phone_number' ||
          keyLower == 'mobile' ||
          keyLower == 'contact' ||
          labelLower.contains('phone') ||
          labelLower.contains('mobile') ||
          col.dataType == 'PHONE';

      if (isNameCol) {
        initialVal = lead.name.isNotEmpty
            ? lead.name
            : (lead.customFields[col.columnKey]?.toString() ??
                lead.customFields['Client_Name']?.toString() ??
                lead.customFields['client_name']?.toString() ??
                '');
      } else if (isPhoneCol) {
        final rawPhone = lead.phone.isNotEmpty
            ? lead.phone
            : (lead.customFields[col.columnKey]?.toString() ??
                lead.customFields['Phone']?.toString() ??
                lead.customFields['phone']?.toString() ??
                '');
        final parsed = parseCountryPhone(rawPhone, initialCustomCc);
        // Don't strip masked display values (e.g. ******3210) down to last-4 digits.
        initialVal = (!_showFullPhoneNumbers() || rawPhone.contains('*'))
            ? _displayPhone(rawPhone)
            : parsed.nationalNumber;
      } else if (isFinserve &&
          (keyLower.contains('loan') ||
              keyLower.contains('project') ||
              labelLower.contains('project') ||
              labelLower.contains('requirement'))) {
        initialVal = lead.customFields['Loan_Type']?.toString() ??
            lead.customFields['loan_type']?.toString() ??
            lead.customFields['Project_Type']?.toString() ??
            lead.customFields['project_type']?.toString() ??
            (lead.customFields[col.columnKey]?.toString() ?? '');
      } else if (isFinserve &&
          (keyLower == 'budget' ||
              keyLower == 'amount' ||
              labelLower == 'budget' ||
              labelLower == 'amount')) {
        initialVal = lead.customFields['Amount']?.toString() ??
            lead.customFields['amount']?.toString() ??
            lead.customFields['Budget']?.toString() ??
            lead.customFields['budget']?.toString() ??
            (lead.customFields[col.columnKey]?.toString() ?? '');
      } else if (
        keyLower == 'notes' ||
        keyLower == 'remarks' ||
        keyLower == 'remark' ||
        keyLower == 'comments' ||
        keyLower == 'comment' ||
        labelLower.contains('remark') ||
        labelLower.contains('note')
      ) {
        initialVal = lead.customFields['Notes']?.toString() ??
            lead.customFields['Remarks']?.toString() ??
            lead.customFields['remarks']?.toString() ??
            lead.customFields['Comments']?.toString() ??
            lead.customFields['comments']?.toString() ??
            lead.customFields['Remark']?.toString() ??
            lead.customFields[col.columnKey]?.toString() ??
            lead.customFields[col.columnKey.toLowerCase()]?.toString() ??
            '';
      } else {
        initialVal = lead.customFields[col.columnKey]?.toString() ??
            lead.customFields[col.columnKey.toLowerCase()]?.toString() ??
            '';
      }
      controllers[col.columnKey] = TextEditingController(text: initialVal);
    }

    final settings = context.read<CrmLeadsBloc>().state.settings;
    String selectedLoanType = '';
    if (isFinserve) {
      selectedLoanType = lead.customFields['Loan_Type']?.toString() ??
          lead.customFields['loan_type']?.toString() ??
          lead.customFields['Project_Type']?.toString() ??
          lead.customFields['project_type']?.toString() ??
          (settings?.loanTypes.isNotEmpty == true ? settings!.loanTypes.first : 'Home Loan');
    }
    final uploadedDocs = <String, Map<String, dynamic>>{};
    try {
      final rawDocs = lead.customFields['loan_documents'];
      if (rawDocs is List) {
        for (final item in rawDocs) {
          if (item is Map) {
            final docId = item['docId']?.toString() ?? item['id']?.toString() ?? '';
            if (docId.isNotEmpty) {
              uploadedDocs[docId] = Map<String, dynamic>.from(item);
            }
          }
        }
      }
    } catch (_) {}

    showDialog(
      context: context,
      builder: (dialogCtx) {
        final isDark = Theme.of(dialogCtx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setEditState) => AlertDialog(
            title: Row(
              children: [
                if (effectiveReadOnly) ...[
                  const Icon(Icons.lock_rounded, color: Colors.amber, size: 20),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    effectiveReadOnly
                        ? (isLeadBooked
                            ? 'Lead Details (Booking Confirmed - Locked)'
                            : 'Lead Details (Locked - In Sales)')
                        : 'Edit Lead: ${lead.name}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(dialogCtx),
                ),
              ],
            ),
            content: Container(
              constraints: const BoxConstraints(maxWidth: 520),
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (effectiveReadOnly) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: isLeadBooked
                              ? Colors.green.withValues(alpha: isDark ? 0.2 : 0.12)
                              : Colors.amber.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isLeadBooked
                                ? Colors.green.withValues(alpha: isDark ? 0.45 : 0.35)
                                : Colors.amber.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isLeadBooked ? Icons.verified_rounded : Icons.lock_rounded,
                              color: isLeadBooked ? Colors.green : Colors.amber,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                isLeadBooked
                                    ? '🎉 Booking Confirmed! This lead is finalized and completely locked. No further modifications can be made.'
                                    : 'This lead is assigned to Sales (${lead.assignedToName ?? "Sales Rep"}). Telecallers have view-only access. Edits and status changes are blocked.',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else if (lead.assignedToName != null || lead.telecallerName != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: Colors.blue.withValues(alpha: isDark ? 0.12 : 0.05),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.blue.withValues(alpha: isDark ? 0.25 : 0.18)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.badge_outlined, size: 15, color: Color(0xFF2563EB)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Telecaller: ${lead.telecallerName ?? "Unallocated"}   •   Sales Rep: ${lead.assignedToName ?? "Unassigned"}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: isDark ? Colors.white70 : const Color(0xFF1E293B),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                  ...columns.map((col) {
                    final labelLower = col.label.toLowerCase();
                    final keyLower = col.columnKey.toLowerCase();
                    final isLoanTypeCol = isFinserve && (labelLower.contains('requirement') ||
                        labelLower.contains('project') ||
                        keyLower.contains('loan') ||
                        keyLower.contains('project'));
                    final isBudgetCol = isFinserve && (labelLower == 'budget' || keyLower == 'budget' || labelLower == 'amount' || keyLower == 'amount');

                    final displayLabel = isLoanTypeCol ? 'Type of Loan' : (isBudgetCol ? 'Amount' : col.label);

                    final settingsLoanTypes = context.read<CrmLeadsBloc>().state.settings?.loanTypes ?? const [
                      'Home Loan', 'Personal Loan', 'Business Loan', 'Mortgage / LAP', 'Auto Loan', 'Education Loan'
                    ];
                    final loanOptions = col.options.isNotEmpty ? col.options : settingsLoanTypes;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(displayLabel, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 6),
                          if (isLoanTypeCol)
                            if (effectiveReadOnly)
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.grey.shade300),
                                  borderRadius: BorderRadius.circular(8),
                                  color: Colors.grey.withValues(alpha: 0.08),
                                ),
                                child: Text(controllers[col.columnKey]?.text ?? 'Not specified'),
                              )
                            else
                              NbDropdownButtonFormField<String>(
                                isExpanded: true,
                                initialValue: loanOptions.contains(controllers[col.columnKey]?.text)
                                    ? controllers[col.columnKey]?.text
                                    : null,
                                decoration: const InputDecoration(
                                  hintText: 'Select type of loan',
                                  prefixIcon: Icon(Icons.account_balance_rounded, size: 20),
                                  border: OutlineInputBorder(),
                                ),
                                items: [
                                  if (controllers[col.columnKey]?.text.isNotEmpty == true &&
                                      !loanOptions.contains(controllers[col.columnKey]?.text))
                                    DropdownMenuItem(
                                      value: controllers[col.columnKey]?.text,
                                      child: Text(controllers[col.columnKey]!.text, overflow: TextOverflow.ellipsis),
                                    ),
                                  ...loanOptions.map(
                                    (opt) => DropdownMenuItem(value: opt, child: Text(opt, overflow: TextOverflow.ellipsis)),
                                  ),
                                ],
                                onChanged: (val) {
                                  if (val != null) {
                                    controllers[col.columnKey]?.text = val;
                                    setEditState(() => selectedLoanType = val);
                                  }
                                },
                              )
                          else if (isBudgetCol)
                            TextField(
                              controller: controllers[col.columnKey],
                              readOnly: effectiveReadOnly,
                              decoration: InputDecoration(
                                hintText: 'Enter amount',
                                prefixIcon: const Icon(Icons.currency_rupee_rounded, size: 20),
                                border: const OutlineInputBorder(),
                                filled: effectiveReadOnly,
                                fillColor: effectiveReadOnly ? Colors.grey.withValues(alpha: 0.08) : null,
                              ),
                            )
                          else if (col.dataType == 'PHONE' ||
                              col.columnKey.toLowerCase().contains('phone') ||
                              col.columnKey.toLowerCase().contains('mobile') ||
                              col.label.toLowerCase().contains('phone') ||
                              col.label.toLowerCase().contains('mobile'))
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 90,
                                  child: TextField(
                                    controller: phoneCountryCodeController,
                                    readOnly: effectiveReadOnly,
                                    keyboardType: TextInputType.phone,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(RegExp(r'[0-9+]')),
                                      LengthLimitingTextInputFormatter(5),
                                    ],
                                    decoration: InputDecoration(
                                      labelText: 'Code',
                                      hintText: '+91',
                                      border: const OutlineInputBorder(),
                                      filled: effectiveReadOnly,
                                      fillColor: effectiveReadOnly ? Colors.grey.withValues(alpha: 0.08) : null,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: controllers[col.columnKey],
                                    readOnly: effectiveReadOnly,
                                    keyboardType: TextInputType.phone,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(15),
                                    ],
                                    decoration: InputDecoration(
                                      hintText: 'Phone number',
                                      border: const OutlineInputBorder(),
                                      filled: effectiveReadOnly,
                                      fillColor: effectiveReadOnly ? Colors.grey.withValues(alpha: 0.08) : null,
                                    ),
                                  ),
                                ),
                              ],
                            )
                          else
                            TextField(
                              controller: controllers[col.columnKey],
                              readOnly: effectiveReadOnly,
                              decoration: InputDecoration(
                                hintText: 'Enter ${col.label.toLowerCase()}',
                                border: const OutlineInputBorder(),
                                filled: effectiveReadOnly,
                                fillColor: effectiveReadOnly ? Colors.grey.withValues(alpha: 0.08) : null,
                              ),
                            ),
                        ],
                      ),
                    );
                  }),

                  // Auto-Listed Documents Checklist for Selected Loan
                  if (isFinserve && selectedLoanType.isNotEmpty)
                    _buildLeadDocChecklistWidget(
                      context: ctx,
                      selectedLoanType: selectedLoanType,
                      settings: settings,
                      uploadedDocs: uploadedDocs,
                      isReadOnly: effectiveReadOnly,
                      onDocUploaded: (docId, data) {
                        setEditState(() => uploadedDocs[docId] = data);
                      },
                      onDocRemoved: (docId) {
                        setEditState(() => uploadedDocs.remove(docId));
                      },
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: Text(isReadOnly ? 'Close' : 'Cancel'),
            ),
            if (!isReadOnly)
              ElevatedButton(
                onPressed: () async {
                  final customFields = Map<String, dynamic>.from(lead.customFields);
                  String phone = lead.phone;
                  String name = lead.name;

                  for (final col in columns) {
                    final val = controllers[col.columnKey]?.text.trim() ?? '';
                    final keyLower = col.columnKey.toLowerCase().replaceAll(' ', '_');
                    final labelLower = col.label.toLowerCase();
                    final isNameCol = keyLower == 'client_name' ||
                        keyLower == 'name' ||
                        keyLower == 'customer_name' ||
                        labelLower.contains('name') ||
                        labelLower.contains('client');
                    final isPhoneCol = keyLower == 'phone' ||
                        keyLower == 'phone_number' ||
                        keyLower == 'mobile' ||
                        keyLower == 'contact' ||
                        labelLower.contains('phone') ||
                        labelLower.contains('mobile') ||
                        col.dataType == 'PHONE';

                    if (isPhoneCol) {
                      final cc = phoneCountryCodeController.text.trim();
                      final nat = val.replaceAll(RegExp(r'\D'), '');
                      final composed = composeInternationalPhone(
                        countryCode: cc,
                        nationalNumber: nat,
                      );
                      if (composed.isNotEmpty) phone = composed;
                      customFields[col.columnKey] = composed;
                      customFields['Phone'] = composed;
                      customFields['phone'] = composed;
                      final ccDigits = digitsOnlyPhone(cc);
                      if (ccDigits.isNotEmpty) {
                        customFields['countryCode'] = ccDigits;
                      }
                    } else if (isNameCol) {
                      if (val.isNotEmpty) name = val;
                      customFields[col.columnKey] = val;
                      customFields['Client_Name'] = val;
                      customFields['client_name'] = val;
                    } else if (
                      keyLower == 'notes' ||
                      keyLower == 'remarks' ||
                      keyLower == 'remark' ||
                      keyLower == 'comments' ||
                      keyLower == 'comment' ||
                      labelLower.contains('remark') ||
                      labelLower.contains('note')
                    ) {
                      customFields[col.columnKey] = val;
                      customFields['Notes'] = val;
                      customFields['Remarks'] = val;
                    } else {
                      customFields[col.columnKey] = val;
                    }

                    if (isFinserve) {
                      if (keyLower.contains('loan') || keyLower.contains('project')) {
                        customFields['Loan_Type'] = val;
                      }
                      if (keyLower == 'budget' || keyLower == 'amount') {
                        customFields['Amount'] = val;
                      }
                    }
                  }

                  if (isFinserve) {
                    if (selectedLoanType.isNotEmpty) {
                      customFields['Loan_Type'] = selectedLoanType;
                    }
                    customFields['loan_documents'] = uploadedDocs.values.toList();
                  }

                  final phoneDigits = digitsOnlyPhone(phone);
                  if (phoneDigits.isNotEmpty && phoneDigits.length < 7) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Phone number must have at least 7 digits.')),
                    );
                    return;
                  }

                  Navigator.pop(dialogCtx);

                  context.read<CrmLeadsBloc>().add(
                        CrmLeadsLeadUpdated(lead.id, {
                          'name': name,
                          'phone': phone,
                          'customFields': customFields,
                        }),
                      );
                },
                child: const Text('Save Changes'),
              ),
          ],
        ),
      );
    },
  );
  }

  void _showMergeLeadModal(BuildContext context, CrmLead primaryLead) {
    final leadsState = context.read<CrmLeadsBloc>().state;
    final allLeads = leadsState.leads.where((l) => l.id != primaryLead.id).toList();

    // Prioritize leads with the exact same phone number
    final samePhoneLeads = allLeads.where((l) => cleanMobile10(l.phone) == cleanMobile10(primaryLead.phone)).toList();
    CrmLead? selectedDuplicateLead = samePhoneLeads.isNotEmpty ? samePhoneLeads.first : (allLeads.isNotEmpty ? allLeads.first : null);
    final remarksController = TextEditingController();

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return AlertDialog(
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0284C7).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.call_merge_rounded, color: Color(0xFF0284C7), size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Merge Duplicate Leads', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 2),
                      Text('Combine inquiries, call logs & requirements into one record', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                    ],
                  ),
                ),
              ],
            ),
            content: Container(
              constraints: const BoxConstraints(maxWidth: 520),
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Primary Lead Info Box
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0284C7).withValues(alpha: 0.08),
                        border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.3)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: const [
                              Icon(Icons.star_rounded, size: 16, color: Color(0xFF0284C7)),
                              SizedBox(width: 6),
                              Text('PRIMARY LEAD (Will be retained as active)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0284C7))),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text('${primaryLead.name} | ${_displayPhone(primaryLead.phone)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                          const SizedBox(height: 2),
                          Text('Status: ${primaryLead.status.name} | Telecaller: ${primaryLead.telecallerName ?? "Unassigned"}', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                          if (primaryLead.customFields.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Requirements: ${primaryLead.customFields.entries.take(4).map((e) => "${e.key}: ${e.value}").join(" | ")}',
                              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Duplicate Lead Selector
                    const Text('Select Duplicate Lead to Merge into Primary *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    if (allLeads.isEmpty)
                      const Text('No other leads available to merge.', style: TextStyle(color: Colors.red, fontSize: 12))
                    else
                      NbDropdownButtonFormField<CrmLead>(
                        isExpanded: true,
                        value: selectedDuplicateLead,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          isDense: true,
                          prefixIcon: Icon(Icons.person_search_rounded, size: 20),
                        ),
                        items: allLeads.map((lead) {
                          final isExactPhone = cleanMobile10(lead.phone) == cleanMobile10(primaryLead.phone);
                          return DropdownMenuItem<CrmLead>(
                            value: lead,
                            child: Text(
                              '${lead.name} (${_displayPhone(lead.phone)}) ${isExactPhone ? "★ Exact Number Match" : ""} [${lead.status.name}]',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: isExactPhone ? FontWeight.bold : FontWeight.normal,
                                color: isExactPhone ? const Color(0xFF0284C7) : null,
                              ),
                            ),
                          );
                        }).toList(),
                        onChanged: (lead) => setModalState(() => selectedDuplicateLead = lead),
                      ),

                    if (selectedDuplicateLead != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade50,
                          border: Border.all(color: Colors.amber.shade400),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.copy_rounded, size: 16, color: Colors.amber.shade900),
                                const SizedBox(width: 6),
                                Text('DUPLICATE LEAD (Will be merged and archived)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.amber.shade900)),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text('${selectedDuplicateLead!.name} | ${_displayPhone(selectedDuplicateLead!.phone)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            const SizedBox(height: 2),
                            Text('Status: ${selectedDuplicateLead!.status.name} | Telecaller: ${selectedDuplicateLead!.telecallerName ?? "Unassigned"}', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                            if (selectedDuplicateLead!.customFields.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Requirements: ${selectedDuplicateLead!.customFields.entries.take(4).map((e) => "${e.key}: ${e.value}").join(" | ")}',
                                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade800),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 14),
                    TextField(
                      controller: remarksController,
                      decoration: const InputDecoration(
                        labelText: 'Merge Remarks / Note (Optional)',
                        hintText: 'e.g. Combined inquiries for Legacy Tower & 4 BHK Simplex',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),

                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.green.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle_outline_rounded, size: 18, color: Color(0xFF16A34A)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'All follow-ups and call records will be moved to the primary lead automatically.',
                              style: TextStyle(fontSize: 11.5, color: Colors.green.shade800),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.call_merge_rounded, size: 16),
                label: const Text('Confirm Merge'),
                onPressed: selectedDuplicateLead == null
                    ? null
                    : () {
                        Navigator.pop(dialogCtx);
                        context.read<CrmLeadsBloc>().add(
                              CrmLeadsMergeRequested(
                                primaryLeadId: primaryLead.id,
                                duplicateLeadId: selectedDuplicateLead!.id,
                                remarks: remarksController.text.trim(),
                              ),
                            );
                      },
              ),
            ],
          );
        },
      ),
    );
  }

  void _confirmMoveToBin(BuildContext context, CrmLead lead) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Move Lead to Bin?'),
        content: Text('Are you sure you want to move "${lead.name}" to the Bin? You can restore it later.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () {
              Navigator.pop(ctx);
              context.read<CrmLeadsBloc>().add(CrmLeadsLeadMovedToBin(lead.id));
            },
            child: const Text('Move to Bin'),
          ),
        ],
      ),
    );
  }

  bool _isCnrOtherRemark(String value) {
    final t = value.trim().toLowerCase();
    return t == 'other' || t == 'others' || t.startsWith('other (');
  }

  void _showCnrModal(BuildContext context, CrmLead lead, CrmSettings? settings) {
    final tomorrow = DateTime.now().add(const Duration(hours: 24));
    DateTime selectedDate = tomorrow;
    TimeOfDay selectedTime = TimeOfDay.fromDateTime(tomorrow);
    final configuredRemarks = settings?.cnrRemarks ?? [];
    final remarks = configuredRemarks.isNotEmpty
        ? configuredRemarks
        : CrmSettings.defaultCnrRemarks;
    String selectedRemark = remarks.first;
    final remarkController = TextEditingController();
    String? remarkError;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final dateStr = DateFormat('yyyy-MM-dd').format(selectedDate);
            final timeStr = '${selectedTime.hour.toString().padLeft(2, '0')}:${selectedTime.minute.toString().padLeft(2, '0')}';
            final isOther = _isCnrOtherRemark(selectedRemark);

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.phone_missed_rounded, color: Color(0xFFF59E0B), size: 22),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'CNR — Auto Reschedule',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.25)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.info_outline_rounded, size: 16, color: Color(0xFFD97706)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Call Not Received: Auto-scheduled for +24 hours.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: isDark ? Colors.amber.shade200 : const Color(0xFFB45309),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Client: ${lead.name.isNotEmpty ? lead.name : "Unnamed"} • ${_displayPhone(lead.phone)}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: isDark ? Colors.white : const Color(0xFF1E293B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      const Text('Rescheduled Date', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      InkWell(
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: selectedDate,
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(const Duration(days: 365)),
                          );
                          if (picked != null) {
                            setModalState(() => selectedDate = picked);
                          }
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            border: Border.all(color: isDark ? Colors.white24 : Colors.grey.shade400),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(DateFormat('dd MMM yyyy (EEE)').format(selectedDate), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                              const Icon(Icons.calendar_today_rounded, size: 18),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      const Text('Rescheduled Time', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      InkWell(
                        onTap: () async {
                          final picked = await showTimePicker(
                            context: ctx,
                            initialTime: selectedTime,
                          );
                          if (picked != null) {
                            setModalState(() => selectedTime = picked);
                          }
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            border: Border.all(color: isDark ? Colors.white24 : Colors.grey.shade400),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(selectedTime.format(ctx), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                              const Icon(Icons.access_time_rounded, size: 18),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      const Text('Remark *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      NbDropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: remarks.contains(selectedRemark) ? selectedRemark : remarks.first,
                        decoration: InputDecoration(
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        items: remarks
                            .map((r) => DropdownMenuItem(value: r, child: Text(r, overflow: TextOverflow.ellipsis)))
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setModalState(() {
                              selectedRemark = val;
                              remarkError = null;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          const Text('Additional note', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          if (isOther) ...[
                            const SizedBox(width: 6),
                            const Text('(Mandatory for Other)', style: TextStyle(fontSize: 11, color: Colors.redAccent, fontWeight: FontWeight.w600)),
                          ] else ...[
                            const SizedBox(width: 6),
                            const Text('(Optional)', style: TextStyle(fontSize: 11, color: Colors.grey)),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: remarkController,
                        maxLines: 2,
                        decoration: InputDecoration(
                          hintText: isOther ? 'Please specify the CNR reason...' : 'Optional extra note...',
                          errorText: remarkError,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onChanged: (_) {
                          if (remarkError != null) {
                            setModalState(() => remarkError = null);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.check_circle_rounded, size: 18),
                  label: const Text('Confirm Reschedule'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFD97706),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () {
                    final detail = remarkController.text.trim();
                    if (isOther && detail.isEmpty) {
                      setModalState(() {
                        remarkError = 'Please specify the CNR reason.';
                      });
                      return;
                    }
                    final remarksText = isOther
                        ? 'CNR: $selectedRemark — $detail'
                        : (detail.isEmpty
                            ? 'CNR: $selectedRemark'
                            : 'CNR: $selectedRemark — $detail');
                    Navigator.pop(dialogCtx);
                    _updateLeadStatus(
                      lead.id,
                      'CNR',
                      scheduledDate: dateStr,
                      scheduledTime: timeStr,
                      remarks: remarksText,
                    );
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showScheduleVisitModal(BuildContext context, CrmLead lead) {
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    DateTime selectedDate = tomorrow;
    TimeOfDay selectedTime = const TimeOfDay(hour: 11, minute: 0);
    final remarkController = TextEditingController(text: 'Site visit scheduled.');
    bool sendWhatsapp = true;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final dateStr = DateFormat('yyyy-MM-dd').format(selectedDate);
            final timeStr = '${selectedTime.hour.toString().padLeft(2, '0')}:${selectedTime.minute.toString().padLeft(2, '0')}';
            final visitDateTime = DateTime(
              selectedDate.year,
              selectedDate.month,
              selectedDate.day,
              selectedTime.hour,
              selectedTime.minute,
            );
            final waDateStr = DateFormat('dd/MM/yyyy').format(visitDateTime);
            final waTimeStr = DateFormat('hh:mm a').format(visitDateTime);

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.calendar_month_rounded, color: Color(0xFF2563EB), size: 22),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Schedule A Site Visit',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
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
                      // Client Details Card
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: isDark ? Colors.white12 : const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'CLIENT DETAILS',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: Color(0xFF2563EB),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                const Icon(Icons.person_outline_rounded, size: 16),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    lead.name.isNotEmpty ? lead.name : 'Client Name Not Set',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                const Icon(Icons.phone_outlined, size: 16),
                                const SizedBox(width: 8),
                                Text(
                                  lead.phone.isNotEmpty ? '+91 ${_displayPhone(lead.phone)}' : 'No phone',
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ],
                            ),
                            if (lead.campaignName != null && lead.campaignName!.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  const Icon(Icons.campaign_rounded, size: 16),
                                  const SizedBox(width: 8),
                                  Text('Campaign: ${lead.campaignName}', style: const TextStyle(fontSize: 13)),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      const Text('Site Visit Date', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      InkWell(
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: selectedDate,
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(const Duration(days: 365)),
                          );
                          if (picked != null) {
                            setModalState(() => selectedDate = picked);
                          }
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            border: Border.all(color: isDark ? Colors.white24 : Colors.grey.shade400),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(DateFormat('dd MMMM yyyy (EEEE)').format(selectedDate), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                              const Icon(Icons.calendar_today_rounded, size: 18),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      const Text('Site Visit Time', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      InkWell(
                        onTap: () async {
                          final picked = await showTimePicker(
                            context: ctx,
                            initialTime: selectedTime,
                          );
                          if (picked != null) {
                            setModalState(() => selectedTime = picked);
                          }
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            border: Border.all(color: isDark ? Colors.white24 : Colors.grey.shade400),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(selectedTime.format(ctx), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                              const Icon(Icons.access_time_rounded, size: 18),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      const Text('Notes / Visit Instructions', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      TextField(
                        controller: remarkController,
                        maxLines: 2,
                        decoration: InputDecoration(
                          hintText: 'e.g. Client interested in 3BHK tower A...',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: sendWhatsapp,
                        onChanged: (v) => setModalState(() => sendWhatsapp = v ?? true),
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text(
                          'Send WhatsApp site-visit confirmation?',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          'Uses CRM client name + $waDateStr at $waTimeStr',
                          style: TextStyle(fontSize: 11, color: isDark ? Colors.white60 : Colors.black54),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.schedule_rounded, size: 18),
                  label: const Text('Confirm Site Visit'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () {
                    final shouldSendWa = sendWhatsapp;
                    final visitIso = visitDateTime.toIso8601String();
                    final d = waDateStr;
                    final t = waTimeStr;
                    Navigator.pop(dialogCtx);
                    _updateLeadStatus(
                      lead.id,
                      'SCHEDULED_VISIT',
                      scheduledDate: dateStr,
                      scheduledTime: timeStr,
                      scheduledVisitAt: visitIso,
                      remarks: remarkController.text.trim(),
                    );
                    if (shouldSendWa && context.mounted) {
                      showSendWhatsappDialog(
                        context,
                        lead: lead.copyWith(scheduledVisitAt: visitDateTime),
                        preferredTemplateName: 'cal',
                        initialDate: d,
                        initialTime: t,
                      );
                    }
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showNotInterestedModal(BuildContext context, CrmLead lead, CrmSettings? settings) {
    final configuredReasons = settings?.notInterestedReasons ?? [];
    final reasons = configuredReasons.isNotEmpty
        ? configuredReasons
        : [
            'Budget mismatch',
            'Found somewhere else',
            'Locality mismatch',
            'Others',
          ];

    String selectedReason = reasons.contains('Budget mismatch') ? 'Budget mismatch' : reasons.first;
    final remarkController = TextEditingController();
    String? remarkError;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final isOthers = selectedReason.trim().toLowerCase() == 'others';

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.thumb_down_alt_rounded, color: Color(0xFFEF4444), size: 22),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Mark as Not Interested',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Select the reason why ${lead.name.isNotEmpty ? lead.name : "the client"} is not interested:',
                        style: const TextStyle(fontSize: 13),
                      ),
                      const SizedBox(height: 14),

                      const Text('Reason', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      NbDropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: reasons.contains(selectedReason) ? selectedReason : reasons.first,
                        decoration: InputDecoration(
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        items: reasons.map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setModalState(() {
                              selectedReason = val;
                              remarkError = null;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 14),

                      Row(
                        children: [
                          const Text('Remark', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          if (isOthers) ...[
                            const SizedBox(width: 6),
                            const Text('(Mandatory for "Others")', style: TextStyle(fontSize: 11, color: Colors.redAccent, fontWeight: FontWeight.w600)),
                          ] else ...[
                            const SizedBox(width: 6),
                            const Text('(Optional)', style: TextStyle(fontSize: 11, color: Colors.grey)),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: remarkController,
                        maxLines: 3,
                        decoration: InputDecoration(
                          hintText: isOthers ? 'Please describe reason in detail...' : 'Additional notes (optional)...',
                          errorText: remarkError,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onChanged: (_) {
                          if (remarkError != null) {
                            setModalState(() => remarkError = null);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('Not Interested → Bin'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () {
                    final remark = remarkController.text.trim();
                    if (isOthers && remark.isEmpty) {
                      setModalState(() {
                        remarkError = 'Please enter a remark explaining the reason.';
                      });
                      return;
                    }

                    Navigator.pop(dialogCtx);
                    _updateLeadStatus(
                      lead.id,
                      'NOT_INTERESTED',
                      notInterestedReason: selectedReason,
                      notInterestedRemark: remark,
                    );
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _handleDistributeLeads(BuildContext context) async {
    try {
      final repo = context.read<CrmRepository>();
      final res = await repo.dispatchWaitingQueue();
      final dispatched = res['dispatchedCount'] ?? 0;
      final remaining = res['remainingQueuedCount'] ?? 0;
      final active = res['activeTelecallersCount'] ?? 0;

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF16A34A),
            duration: const Duration(seconds: 4),
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '⚡ Auto-distributed $dispatched leads across $active active telecallers! ($remaining in Waiting List)',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        );
        context.read<CrmLeadsBloc>().add(const CrmLeadsRefreshRequested());
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red.shade700,
            content: Text('Failed to distribute leads: $e'),
          ),
        );
      }
    }
  }

  Future<void> _handleCleanCrmData(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626), size: 26),
            SizedBox(width: 10),
            Text('Clean Real Estate CRM Data?'),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This action is exclusively for ITADMIN (emp code 1).\n\nIt will wipe all Real Estate CRM pre-sales leads, follow-ups, and unbind call logs from the database without wiping the entire HRMS database.\n\nNB Capital leads will NOT be affected.',
              style: TextStyle(fontSize: 13, height: 1.4),
            ),
            SizedBox(height: 12),
            Text(
              'Are you sure you want to proceed?',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFFDC2626)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Yes, Clean CRM Data'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    try {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cleaning CRM pre-sales data...'), duration: Duration(seconds: 2)),
      );
      final repo = context.read<CrmRepository>();
      final res = await repo.wipeRealEstatePreSalesData();
      if (!context.mounted) return;
      final msg = res['message']?.toString() ?? 'Real Estate pre-sales data cleaned successfully!';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF16A34A),
          content: Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(msg, style: const TextStyle(fontWeight: FontWeight.bold))),
            ],
          ),
        ),
      );
      context.read<CrmLeadsBloc>().add(const CrmLeadsRefreshRequested());
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red.shade700,
            content: Text('Failed to clean CRM data: $e'),
          ),
        );
      }
    }
  }

  void _updateLeadStatus(
    String leadId,
    String status, {
    String? scheduledDate,
    String? scheduledTime,
    int? remindBeforeMinutes,
    bool includeRemindBefore = false,
    String? scheduledVisitAt,
    String? remarks,
    int? assignedToId,
    String? notInterestedReason,
    String? notInterestedRemark,
  }) {
    context.read<CrmLeadsBloc>().add(
          CrmLeadsLeadStatusUpdated(
            leadId,
            status: status,
            scheduledDate: scheduledDate,
            scheduledTime: scheduledTime,
            remindBeforeMinutes: remindBeforeMinutes,
            includeRemindBefore: includeRemindBefore,
            scheduledVisitAt: scheduledVisitAt,
            remarks: remarks,
            assignedToId: assignedToId,
            notInterestedReason: notInterestedReason,
            notInterestedRemark: notInterestedRemark,
          ),
        );
  }

  String _fmtLeadTs(DateTime? dt) {
    if (dt == null) return '—';
    return DateFormat('dd MMM yyyy, hh:mm a').format(dt.toLocal());
  }

  void _showLeadInfoDialog(
    BuildContext context,
    CrmLead lead, {
    required bool isAdmin,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final events = lead.leadEventHistory;
    final transfers = lead.transferHistory;
    String prettyJson = '';
    try {
      final raw = lead.webhookRawPayload;
      final source = raw ?? lead.customFields;
      prettyJson = const JsonEncoder.withIndent('  ').convert(source);
    } catch (_) {
      prettyJson = lead.customFields.toString();
    }

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0EA5E9).withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.info_outline_rounded, color: Color(0xFF0EA5E9), size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      lead.name.isNotEmpty ? lead.name : 'Lead details',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      lead.phone,
                      style: TextStyle(fontSize: 12, color: isDark ? Colors.white60 : Colors.black54),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 560,
            child: DefaultTabController(
              length: isAdmin ? 3 : 2,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TabBar(
                    isScrollable: true,
                    labelColor: const Color(0xFF0EA5E9),
                    tabs: [
                      const Tab(text: 'Timeline'),
                      const Tab(text: 'Details'),
                      if (isAdmin) const Tab(text: 'Webhook JSON'),
                    ],
                  ),
                  SizedBox(
                    height: 420,
                    child: TabBarView(
                      children: [
                        ListView(
                          padding: const EdgeInsets.only(top: 12),
                          children: [
                            _leadInfoKeyValue('Came in', _fmtLeadTs(lead.arrivedAt ?? lead.createdAt)),
                            _leadInfoKeyValue('First worked', _fmtLeadTs(lead.firstWorkedAt)),
                            _leadInfoKeyValue('Last worked', _fmtLeadTs(lead.lastWorkedAt)),
                            _leadInfoKeyValue('Last status toggle', _fmtLeadTs(lead.lastStatusToggledAt)),
                            _leadInfoKeyValue('Current status', lead.status.displayName),
                            if (lead.notInterestedReason != null && lead.notInterestedReason!.trim().isNotEmpty)
                              _leadInfoKeyValue('Not interested reason', lead.notInterestedReason!),
                            if (lead.notInterestedRemark != null && lead.notInterestedRemark!.trim().isNotEmpty)
                              _leadInfoKeyValue('Not interested remark', lead.notInterestedRemark!),
                            if (lead.deletedAt != null)
                              _leadInfoKeyValue('Moved to Bin', _fmtLeadTs(lead.deletedAt)),
                            const SizedBox(height: 10),
                            const Text('Event history', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                            const SizedBox(height: 6),
                            if (events.isEmpty && transfers.isEmpty)
                              Text(
                                'No timeline events recorded yet.',
                                style: TextStyle(fontSize: 12, color: isDark ? Colors.white54 : Colors.black45),
                              ),
                            ...events.map((e) {
                              final at = DateTime.tryParse(e['at']?.toString() ?? '');
                              final type = e['type']?.toString() ?? 'EVENT';
                              final summary = e['summary']?.toString() ?? '';
                              final by = e['by']?.toString();
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.circle, size: 10, color: Color(0xFF0EA5E9)),
                                title: Text(summary.isNotEmpty ? summary : type, style: const TextStyle(fontSize: 12.5)),
                                subtitle: Text(
                                  '${_fmtLeadTs(at)}${by != null && by.isNotEmpty ? ' · $by' : ''}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              );
                            }),
                            ...transfers.map((t) {
                              final at = DateTime.tryParse(t['transferredAt']?.toString() ?? '');
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.swap_horiz, size: 16, color: Color(0xFF6366F1)),
                                title: Text(
                                  'Transfer: ${t['fromName'] ?? '?'} → ${t['toName'] ?? '?'}',
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                                subtitle: Text(
                                  '${_fmtLeadTs(at)}${t['remarks'] != null ? ' · ${t['remarks']}' : ''}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              );
                            }),
                          ],
                        ),
                        ListView(
                          padding: const EdgeInsets.only(top: 12),
                          children: [
                            _leadInfoKeyValue('Source', lead.leadSource ?? '—'),
                            _leadInfoKeyValue('Campaign', lead.campaignName ?? '—'),
                            _leadInfoKeyValue('Telecaller', lead.telecallerName ?? 'Unallocated'),
                            _leadInfoKeyValue('Sales', lead.assignedToName ?? '—'),
                            _leadInfoKeyValue('Created', _fmtLeadTs(lead.createdAt)),
                            _leadInfoKeyValue('Updated', _fmtLeadTs(lead.updatedAt)),
                            if (lead.latestFollowUp != null)
                              _leadInfoKeyValue(
                                'Next follow-up',
                                '${_fmtLeadTs(lead.latestFollowUp!.scheduledDate)} ${lead.latestFollowUp!.scheduledTime}',
                              ),
                            const SizedBox(height: 8),
                            const Text('Custom fields', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                            const SizedBox(height: 6),
                            ...lead.customFields.entries
                                .where((e) => ![
                                      'leadEventHistory',
                                      'transferHistory',
                                      'webhookRawPayload',
                                      'webhookPayloadHistory',
                                      'rawWebhookJson',
                                      'activityLogs',
                                      'reInquiries',
                                      'proposals',
                                      'siteVisits',
                                    ].contains(e.key))
                                .take(40)
                                .map(
                                  (e) => _leadInfoKeyValue(
                                    e.key.replaceAll('_', ' '),
                                    e.value?.toString() ?? '—',
                                  ),
                                ),
                          ],
                        ),
                        if (isAdmin)
                          SingleChildScrollView(
                            padding: const EdgeInsets.only(top: 12),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF111827) : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: isDark ? Colors.white12 : Colors.grey.shade300),
                              ),
                              child: SelectableText(
                                prettyJson.isEmpty ? '{ }' : prettyJson,
                                style: TextStyle(
                                  fontFamily: 'Consolas',
                                  fontSize: 11.5,
                                  height: 1.35,
                                  color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF0F172A),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Close')),
            if (isAdmin)
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: prettyJson));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('JSON copied'), duration: Duration(seconds: 2)),
                    );
                  }
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy JSON'),
              ),
          ],
        );
      },
    );
  }

  Widget _leadInfoKeyValue(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey),
            ),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// PRE-SALES FULL SCREEN FOCUS STATION & SLIDE-OUT FILTER SIDEBAR
// =============================================================================

class _CrmPreSalesFullScreenStation extends StatefulWidget {
  const _CrmPreSalesFullScreenStation({
    required this.parentState,
  });

  final _CrmPreSalesViewState parentState;

  @override
  State<_CrmPreSalesFullScreenStation> createState() => _CrmPreSalesFullScreenStationState();
}

class _CrmPreSalesFullScreenStationState extends State<_CrmPreSalesFullScreenStation> {
  bool _isFilterSidebarOpen = false;
  bool? _isCardViewPreference;
  final ScrollController _hScrollController = ScrollController();
  final TextEditingController _focusSearchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _focusSearchController.text = widget.parentState._searchController.text;
  }

  @override
  void dispose() {
    _hScrollController.dispose();
    _focusSearchController.dispose();
    super.dispose();
  }

  int _getActiveFilterCount(CrmLeadsState state) {
    int count = 0;
    if (state.leadFlowFilter != 'ALL') count++;
    if (state.selectedProjectId != null && state.selectedProjectId != 'ALL') count++;
    if (state.selectedCampaignId != null && state.selectedCampaignId != 'ALL') count++;
    if (state.statusFilter != 'ALL') count++;
    if (state.datePreset != 'all' || state.fromDate != null || state.toDate != null) count++;
    if (state.search.isNotEmpty) count++;
    return count;
  }

  void _resetAllFilters(BuildContext context) async {
    final bloc = context.read<CrmLeadsBloc>();
    final scope = context.read<CrmRepository>().scope;
    _focusSearchController.clear();
    widget.parentState._searchController.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('crm_pref_project_$scope');
      await prefs.remove('crm_pref_campaign_$scope');
      await prefs.remove('crm_pref_flow_$scope');
      await prefs.remove('crm_pref_status_$scope');
      await prefs.remove('crm_pref_date_preset_$scope');
    } catch (_) {}
    bloc.add(const CrmLeadsSearchChanged(''));
    bloc.add(const CrmLeadsLeadFlowFilterChanged('ALL', clearCampaign: true));
    bloc.add(const CrmLeadsProjectSelected(null));
    bloc.add(const CrmLeadsCampaignSelected(null));
    bloc.add(const CrmLeadsStatusFilterChanged('ALL'));
    bloc.add(const CrmLeadsDateFilterChanged(datePreset: 'all'));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E1B18) : Colors.white;
    final borderColor = isDark
        ? const Color(0xFFC5A059).withValues(alpha: 0.18)
        : const Color(0xFFE2E8F0);
    final textMuted = isDark ? Colors.white.withValues(alpha: 0.6) : const Color(0xFF64748B);
    final primaryGold = isDark ? const Color(0xFFC5A059) : const Color(0xFF2563EB);

    final authState = context.watch<AuthBloc>().state;

    return BlocConsumer<CrmLeadsBloc, CrmLeadsState>(
      listener: (context, state) {
        if (state.errorMessage != null && state.errorMessage!.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(state.errorMessage!), backgroundColor: Colors.red),
          );
        } else if (state.actionSuccessMessage != null && state.actionSuccessMessage!.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.actionSuccessMessage!),
              backgroundColor: Colors.green,
              duration: const Duration(seconds: 2),
            ),
          );
        }
      },
      builder: (context, state) {
        final leads = state.leads;
        final projects = state.projects;
        final selectedProjectId = state.selectedProjectId;
        final campaigns = state.campaigns;
        final selectedCampaignId = state.selectedCampaignId;
        final columns = state.columns.where((c) {
          if (!c.isVisibleInTable || !c.isActive) return false;
          final k = c.columnKey.toLowerCase().replaceAll(' ', '_');
          return !['flow', 'lead_flow', 'source', 'lead_source', 'leadsource'].contains(k);
        }).toList();
        final salesUsers = state.salesUsers;

        final currentUser = authState.user;
        final userRole = currentUser?.role.toUpperCase() ?? '';
        final userEmployeeId = currentUser?.employeeId;
        final userName = (currentUser?.name ?? '').toUpperCase();
        final userUsername = (currentUser?.username ?? '').toUpperCase();
        final isItAdminEmp1 = userEmployeeId == 1 &&
            (userRole.contains('ITADMIN') ||
             userRole.contains('ADMIN') ||
             userName.contains('ITADMIN') ||
             userUsername.contains('ITADMIN') ||
             userUsername == '1');
        final canTransfer = Permissions.canTransferLeads(authState.permissions, authState.user?.role);
        final roleCompact = userRole.replaceAll(RegExp(r'[\s_-]+'), '');
        final isAdmin = Permissions.isAdmin(authState.user?.role) ||
            isItAdminEmp1 ||
            const ['ADMIN', 'SUPERADMIN', 'SUPER_ADMIN', 'SYSTEMADMIN', 'SYSTEM_ADMIN', 'ITADMIN']
                .any((r) => userRole == r || roleCompact == r.replaceAll('_', ''));
        final canWrite = Permissions.canWriteCrmPreSales(authState.permissions, authState.user?.role);
        final repo = context.read<CrmRepository>();
        final isFinserve = repo.scope == 'NB_FINSERVE';

        final excelAssignedIds = state.settings?.excelAssignedTelecallerIds ?? [];
        final metaAssignedIds = state.settings?.webhookAssignedTelecallerIds ?? [];
        final googleAssignedIds = state.settings?.googleAssignedTelecallerIds ?? [];

        final isExcelAssigned = userEmployeeId != null && excelAssignedIds.contains(userEmployeeId);
        final isMetaAssigned = userEmployeeId != null && metaAssignedIds.contains(userEmployeeId);
        final isGoogleAssigned = userEmployeeId != null && googleAssignedIds.contains(userEmployeeId);
        final isAdsDesk = isMetaAssigned || isGoogleAssigned;

        final isOnlyExcel = !isAdmin && isExcelAssigned && !isAdsDesk;
        final isOnlyWebhook = !isAdmin && isAdsDesk && !isExcelAssigned;
        final effectiveFlow = isOnlyExcel ? 'EXCEL' : (isOnlyWebhook ? 'WEBHOOK' : state.leadFlowFilter);

        final filteredLeads = leads.where((l) {
          if (widget.parentState._focusLeadId != null && l.id == widget.parentState._focusLeadId) return true;
          if (l.scope != repo.scope) return false;
          if (selectedCampaignId != null && l.campaignId != selectedCampaignId) {
            return false;
          }
          if (!isAdmin && l.isWaitingList) return false;
          if (state.statusFilter == 'WL') {
            if (!isAdmin) return false;
            return l.isWaitingList;
          }
          if (state.fromDate != null) {
            final start = DateTime(state.fromDate!.year, state.fromDate!.month, state.fromDate!.day);
            if (l.createdAt.isBefore(start)) return false;
          }
          if (state.toDate != null) {
            final end = DateTime(state.toDate!.year, state.toDate!.month, state.toDate!.day, 23, 59, 59, 999);
            if (l.createdAt.isAfter(end)) return false;
          }
          if (!isAdmin && userEmployeeId != null) {
            final personallyMine = l.assignedToId == userEmployeeId || l.telecallerId == userEmployeeId;
            if (personallyMine) return true;
            final campaignMine = l.campaignId != null &&
                state.campaigns.any(
                  (c) => c.id == l.campaignId && c.assignedTelecallerIds.contains(userEmployeeId),
                );
            if (campaignMine) {
              if (effectiveFlow == 'ALL') return true;
              if (effectiveFlow == 'EXCEL') {
                return !l.isManual && (l.leadSource == 'EXCEL' || l.customFields['isExcelImport'] == true);
              }
              if (effectiveFlow == 'MANUAL') return l.isManual;
              if (effectiveFlow == 'WEBHOOK') {
                return !l.isManual &&
                    (l.leadSource == 'WEBHOOK' || l.leadSource == 'META' || l.leadSource == 'GOOGLE');
              }
              return true;
            }
          }
          if (effectiveFlow == 'EXCEL') {
            return !l.isManual && (l.leadSource == 'EXCEL' || l.customFields['isExcelImport'] == true);
          } else if (effectiveFlow == 'MANUAL') {
            return l.isManual;
          } else if (effectiveFlow == 'WEBHOOK') {
            if (!isAdmin && isAdsDesk) {
              final allowMeta = isMetaAssigned && (l.leadSource == 'META' || l.leadSource == 'WEBHOOK');
              final allowGoogle = isGoogleAssigned && l.leadSource == 'GOOGLE';
              return !l.isManual && (allowMeta || allowGoogle);
            }
            return (l.leadSource == 'WEBHOOK' || l.leadSource == 'META' || l.leadSource == 'GOOGLE') && !l.isManual;
          }
          return true;
        }).toList();

        final activeFilterCount = _getActiveFilterCount(state);
        final hasActiveFilters = activeFilterCount > 0;
        final isMobile = MediaQuery.sizeOf(context).width < 700;
        final effectiveIsCardView = _isCardViewPreference ??
            (isMobile ? true : (widget.parentState._cardViewPreference ?? false));

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_isFilterSidebarOpen) {
              setState(() => _isFilterSidebarOpen = false);
            } else {
              Navigator.of(context).pop();
            }
          },
          child: Focus(
            autofocus: true,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
                if (_isFilterSidebarOpen) {
                  setState(() => _isFilterSidebarOpen = false);
                  return KeyEventResult.handled;
                } else {
                  Navigator.of(context).pop();
                  return KeyEventResult.handled;
                }
              }
              return KeyEventResult.ignored;
            },
            child: Scaffold(
              backgroundColor: isDark ? const Color(0xFF141210) : const Color(0xFFF8FAFC),
              body: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Focus Station Header Bar
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: isMobile ? 10 : 14, vertical: isMobile ? 8 : 0),
                      height: isMobile ? null : 52,
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
                        border: Border(bottom: BorderSide(color: borderColor)),
                      ),
                      child: isMobile
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    IconButton(
                                      tooltip: 'Exit Focus Mode (Back / Esc)',
                                      icon: const Icon(Icons.arrow_back_rounded, size: 20),
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                      onPressed: () {
                                        if (_isFilterSidebarOpen) {
                                          setState(() => _isFilterSidebarOpen = false);
                                        } else {
                                          Navigator.of(context).pop();
                                        }
                                      },
                                    ),
                                    const SizedBox(width: 4),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFC5A059).withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0xFFC5A059).withValues(alpha: 0.4)),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.fullscreen_rounded, size: 14, color: Color(0xFFC5A059)),
                                          SizedBox(width: 3),
                                          Text(
                                            'FOCUS',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFFC5A059),
                                              letterSpacing: 0.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        '${filteredLeads.length}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: isDark ? Colors.white70 : const Color(0xFF334155),
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    IconButton(
                                      tooltip: effectiveIsCardView ? 'Switch to Table View' : 'Switch to Cards View',
                                      icon: Icon(
                                        effectiveIsCardView ? Icons.table_chart_rounded : Icons.view_agenda_rounded,
                                        size: 18,
                                        color: primaryGold,
                                      ),
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                      onPressed: () {
                                        setState(() {
                                          _isCardViewPreference = !effectiveIsCardView;
                                        });
                                      },
                                    ),
                                    const SizedBox(width: 4),
                                    Badge(
                                      isLabelVisible: hasActiveFilters,
                                      label: Text('$activeFilterCount', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                      backgroundColor: primaryGold,
                                      child: IconButton(
                                        tooltip: 'Filters',
                                        icon: Icon(
                                          _isFilterSidebarOpen ? Icons.close_rounded : Icons.tune_rounded,
                                          size: 18,
                                          color: hasActiveFilters ? primaryGold : null,
                                        ),
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                        onPressed: () => setState(() => _isFilterSidebarOpen = !_isFilterSidebarOpen),
                                      ),
                                    ),
                                    if (canWrite) ...[
                                      const SizedBox(width: 4),
                                      IconButton(
                                        tooltip: 'Add Lead',
                                        icon: const Icon(Icons.person_add_rounded, size: 17, color: Colors.white),
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                        style: IconButton.styleFrom(
                                          backgroundColor: primaryGold,
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                        ),
                                        onPressed: () => widget.parentState._showAddLeadDialog(context, state.columns),
                                      ),
                                    ],
                                    const SizedBox(width: 4),
                                    IconButton(
                                      tooltip: 'Exit Focus Mode',
                                      icon: const Icon(Icons.fullscreen_exit_rounded, size: 18),
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                      onPressed: () => Navigator.of(context).pop(),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                SizedBox(
                                  height: 36,
                                  child: TextField(
                                    controller: _focusSearchController,
                                    decoration: InputDecoration(
                                      hintText: 'Search name or phone...',
                                      hintStyle: TextStyle(fontSize: 12, color: textMuted),
                                      prefixIcon: Icon(Icons.search_rounded, size: 16, color: textMuted),
                                      suffixIcon: _focusSearchController.text.isNotEmpty
                                          ? IconButton(
                                              icon: const Icon(Icons.clear_rounded, size: 14),
                                              padding: EdgeInsets.zero,
                                              onPressed: () {
                                                _focusSearchController.clear();
                                                widget.parentState._searchController.clear();
                                                context.read<CrmLeadsBloc>().add(const CrmLeadsSearchChanged(''));
                                                setState(() {});
                                              },
                                            )
                                          : null,
                                      isDense: true,
                                      filled: true,
                                      fillColor: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF8FAFC),
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: borderColor)),
                                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: borderColor)),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide(color: primaryGold, width: 1.4),
                                      ),
                                    ),
                                    onChanged: (val) {
                                      widget.parentState._searchController.text = val;
                                      context.read<CrmLeadsBloc>().add(CrmLeadsSearchChanged(val.trim()));
                                      setState(() {});
                                    },
                                  ),
                                ),
                              ],
                            )
                          : Row(
                              children: [
                                IconButton(
                                  tooltip: 'Exit Focus Mode (Back / Esc)',
                                  icon: const Icon(Icons.arrow_back_rounded, size: 20),
                                  onPressed: () {
                                    if (_isFilterSidebarOpen) {
                                      setState(() => _isFilterSidebarOpen = false);
                                    } else {
                                      Navigator.of(context).pop();
                                    }
                                  },
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFC5A059).withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: const Color(0xFFC5A059).withValues(alpha: 0.4)),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.fullscreen_rounded, size: 16, color: Color(0xFFC5A059)),
                                      SizedBox(width: 6),
                                      Text(
                                        'FOCUS MODE',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFFC5A059),
                                          letterSpacing: 0.6,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${filteredLeads.length} leads',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: isDark ? Colors.white70 : const Color(0xFF334155),
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                SizedBox(
                                  width: 280,
                                  height: 38,
                                  child: TextField(
                                    controller: _focusSearchController,
                                    decoration: InputDecoration(
                                      hintText: 'Quick search name or phone...',
                                      hintStyle: TextStyle(fontSize: 12, color: textMuted),
                                      prefixIcon: Icon(Icons.search_rounded, size: 16, color: textMuted),
                                      suffixIcon: _focusSearchController.text.isNotEmpty
                                          ? IconButton(
                                              icon: const Icon(Icons.clear_rounded, size: 14),
                                              onPressed: () {
                                                _focusSearchController.clear();
                                                widget.parentState._searchController.clear();
                                                context.read<CrmLeadsBloc>().add(const CrmLeadsSearchChanged(''));
                                                setState(() {});
                                              },
                                            )
                                          : null,
                                      isDense: true,
                                      filled: true,
                                      fillColor: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF8FAFC),
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: borderColor)),
                                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: borderColor)),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                        borderSide: BorderSide(color: primaryGold, width: 1.4),
                                      ),
                                    ),
                                    onChanged: (val) {
                                      widget.parentState._searchController.text = val;
                                      context.read<CrmLeadsBloc>().add(CrmLeadsSearchChanged(val.trim()));
                                      setState(() {});
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Tooltip(
                                  message: effectiveIsCardView ? 'Switch to Table View' : 'Switch to Cards View',
                                  child: IconButton(
                                    onPressed: () {
                                      setState(() {
                                        _isCardViewPreference = !effectiveIsCardView;
                                      });
                                    },
                                    icon: Icon(
                                      effectiveIsCardView ? Icons.table_chart_rounded : Icons.view_agenda_rounded,
                                      size: 18,
                                      color: isDark ? Colors.white70 : const Color(0xFF334155),
                                    ),
                                    style: IconButton.styleFrom(
                                      side: BorderSide(color: borderColor),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  onPressed: () => setState(() => _isFilterSidebarOpen = !_isFilterSidebarOpen),
                                  icon: Icon(
                                    _isFilterSidebarOpen ? Icons.close_rounded : Icons.tune_rounded,
                                    size: 15,
                                  ),
                                  label: Text(
                                    hasActiveFilters ? 'Filters ($activeFilterCount)' : 'Filters',
                                    style: TextStyle(
                                      fontWeight: hasActiveFilters ? FontWeight.w700 : FontWeight.w600,
                                      fontSize: 12,
                                    ),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: hasActiveFilters ? primaryGold : (isDark ? Colors.white70 : const Color(0xFF334155)),
                                    side: BorderSide(
                                      color: hasActiveFilters ? primaryGold : borderColor,
                                      width: hasActiveFilters ? 1.5 : 1,
                                    ),
                                    backgroundColor: hasActiveFilters
                                        ? primaryGold.withValues(alpha: 0.1)
                                        : (isDark ? Colors.white.withValues(alpha: 0.03) : Colors.white),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (canWrite) ...[
                                  FilledButton.icon(
                                    onPressed: () => widget.parentState._showAddLeadDialog(context, state.columns),
                                    icon: const Icon(Icons.person_add_rounded, size: 14),
                                    label: const Text('Add Lead', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: primaryGold,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                IconButton(
                                  tooltip: 'Exit Focus Mode (Esc)',
                                  onPressed: () => Navigator.of(context).pop(),
                                  icon: const Icon(Icons.fullscreen_exit_rounded, size: 20),
                                  style: IconButton.styleFrom(
                                    backgroundColor: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ],
                            ),
                    ),

                    // 2. 9ance Dialer Dock
                    Padding(
                      padding: EdgeInsets.fromLTRB(isMobile ? 10 : 14, 8, isMobile ? 10 : 14, 0),
                      child: CrmNineanceDialerPanel(
                        onIncomingLead: (leadId) {
                          context.read<CrmLeadsBloc>().add(const CrmLeadsLoadRequested());
                        },
                      ),
                    ),
                    const SizedBox(height: 8),

                    // 3. Body: Leads Table / Cards + Filter Sidebar
                    Expanded(
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: SingleChildScrollView(
                              padding: EdgeInsets.fromLTRB(isMobile ? 10 : 14, 0, isMobile ? 10 : 14, 14),
                              child: widget.parentState._buildLeadsTableAndPagination(
                                context: context,
                                filteredLeads: filteredLeads,
                                columns: columns,
                                salesUsers: salesUsers,
                                isAdmin: isAdmin,
                                canWrite: canWrite,
                                canTransfer: canTransfer,
                                isFinserve: isFinserve,
                                userEmployeeId: userEmployeeId,
                                isDark: isDark,
                                cardBg: cardBg,
                                borderColor: borderColor,
                                textMuted: textMuted,
                                primaryColor: primaryGold,
                                horizontalController: _hScrollController,
                                onStateUpdated: () => setState(() {}),
                                isCardView: effectiveIsCardView,
                              ),
                            ),
                          ),

                          // If mobile: full screen modal overlay for filter sidebar
                          if (isMobile && _isFilterSidebarOpen)
                            Positioned.fill(
                              child: Container(
                                color: cardBg,
                                child: Column(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                      decoration: BoxDecoration(
                                        color: isDark ? const Color(0xFF1E1B18) : Colors.white,
                                        border: Border(bottom: BorderSide(color: borderColor)),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(Icons.tune_rounded, size: 18),
                                          const SizedBox(width: 8),
                                          const Text('Filters & Flow', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                          const Spacer(),
                                          FilledButton(
                                            onPressed: () => setState(() => _isFilterSidebarOpen = false),
                                            style: FilledButton.styleFrom(
                                              backgroundColor: primaryGold,
                                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                              visualDensity: VisualDensity.compact,
                                            ),
                                            child: const Text('Apply / Close'),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Expanded(
                                      child: SingleChildScrollView(
                                        child: _buildFilterSidebarContent(
                                          context: context,
                                          state: state,
                                          leads: leads,
                                          filteredLeads: filteredLeads,
                                          projects: projects,
                                          selectedProjectId: selectedProjectId,
                                          campaigns: campaigns,
                                          selectedCampaignId: selectedCampaignId,
                                          isAdmin: isAdmin,
                                          canWrite: canWrite,
                                          userEmployeeId: userEmployeeId,
                                          isExcelAssigned: isExcelAssigned,
                                          isMetaAssigned: isMetaAssigned,
                                          isGoogleAssigned: isGoogleAssigned,
                                          isOnlyExcel: isOnlyExcel,
                                          isOnlyWebhook: isOnlyWebhook,
                                          effectiveFlow: effectiveFlow,
                                          isDark: isDark,
                                          cardBg: cardBg,
                                          borderColor: borderColor,
                                          textMuted: textMuted,
                                          primaryColor: primaryGold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                          // If desktop: side drawer
                          if (!isMobile)
                            Positioned(
                              top: 0,
                              right: 0,
                              bottom: 0,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 240),
                                curve: Curves.easeInOutCubic,
                                width: _isFilterSidebarOpen ? 340 : 0,
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  border: Border(
                                    left: BorderSide(
                                      color: _isFilterSidebarOpen ? borderColor : Colors.transparent,
                                    ),
                                  ),
                                  boxShadow: _isFilterSidebarOpen
                                      ? [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 10, offset: const Offset(-2, 0))]
                                      : null,
                                ),
                                clipBehavior: Clip.hardEdge,
                                child: _isFilterSidebarOpen
                                    ? _buildFilterSidebarContent(
                                        context: context,
                                        state: state,
                                        leads: leads,
                                        filteredLeads: filteredLeads,
                                        projects: projects,
                                        selectedProjectId: selectedProjectId,
                                        campaigns: campaigns,
                                        selectedCampaignId: selectedCampaignId,
                                        isAdmin: isAdmin,
                                        canWrite: canWrite,
                                        userEmployeeId: userEmployeeId,
                                        isExcelAssigned: isExcelAssigned,
                                        isMetaAssigned: isMetaAssigned,
                                        isGoogleAssigned: isGoogleAssigned,
                                        isOnlyExcel: isOnlyExcel,
                                        isOnlyWebhook: isOnlyWebhook,
                                        effectiveFlow: effectiveFlow,
                                        isDark: isDark,
                                        cardBg: cardBg,
                                        borderColor: borderColor,
                                        textMuted: textMuted,
                                        primaryColor: primaryGold,
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
              ),
            ),
          ),
        ),
      );
    },
    );
  }

  Widget _buildFilterSidebarContent({
    required BuildContext context,
    required CrmLeadsState state,
    required List<CrmLead> leads,
    required List<CrmLead> filteredLeads,
    required List<CrmProject> projects,
    required String? selectedProjectId,
    required List<CrmCampaign> campaigns,
    required String? selectedCampaignId,
    required bool isAdmin,
    required bool canWrite,
    required int? userEmployeeId,
    required bool isExcelAssigned,
    required bool isMetaAssigned,
    required bool isGoogleAssigned,
    required bool isOnlyExcel,
    required bool isOnlyWebhook,
    required String effectiveFlow,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color textMuted,
    required Color primaryColor,
  }) {
    final waitingCount = leads.where((l) => l.isWaitingList).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Sidebar Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: borderColor)),
          ),
          child: Row(
            children: [
              Icon(Icons.tune_rounded, size: 18, color: primaryColor),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Filters & Controls',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ),
              TextButton(
                onPressed: () => _resetAllFilters(context),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: const Text('Reset', style: TextStyle(fontSize: 12)),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                onPressed: () => setState(() => _isFilterSidebarOpen = false),
              ),
            ],
          ),
        ),

        // Scrollable filters
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Lead Flow Section
              const Text('Lead Flow', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: Text('All (${leads.length})'),
                    selected: effectiveFlow == 'ALL',
                    onSelected: (val) {
                      if (val) {
                        widget.parentState._selectLeadFlow(
                          context,
                          state,
                          'ALL',
                          isAdmin: isAdmin,
                          userEmployeeId: userEmployeeId,
                          isExcelAssigned: isExcelAssigned,
                          isMetaAssigned: isMetaAssigned,
                          isGoogleAssigned: isGoogleAssigned,
                        );
                      }
                    },
                  ),
                  ChoiceChip(
                    label: Text('Excel (${leads.where(isExcelLead).length})'),
                    selected: effectiveFlow == 'EXCEL',
                    onSelected: (val) {
                      if (val) {
                        widget.parentState._selectLeadFlow(
                          context,
                          state,
                          'EXCEL',
                          isAdmin: isAdmin,
                          userEmployeeId: userEmployeeId,
                          isExcelAssigned: isExcelAssigned,
                          isMetaAssigned: isMetaAssigned,
                          isGoogleAssigned: isGoogleAssigned,
                        );
                      }
                    },
                  ),
                  ChoiceChip(
                    label: Text('Manual (${leads.where((l) => l.isManual).length})'),
                    selected: effectiveFlow == 'MANUAL',
                    onSelected: (val) {
                      if (val) {
                        widget.parentState._selectLeadFlow(
                          context,
                          state,
                          'MANUAL',
                          isAdmin: isAdmin,
                          userEmployeeId: userEmployeeId,
                          isExcelAssigned: isExcelAssigned,
                          isMetaAssigned: isMetaAssigned,
                          isGoogleAssigned: isGoogleAssigned,
                        );
                      }
                    },
                  ),
                  ChoiceChip(
                    label: Text('Ads (${leads.where(isAdsLead).length})'),
                    selected: effectiveFlow == 'WEBHOOK',
                    onSelected: (val) {
                      if (val) {
                        widget.parentState._selectLeadFlow(
                          context,
                          state,
                          'WEBHOOK',
                          isAdmin: isAdmin,
                          userEmployeeId: userEmployeeId,
                          isExcelAssigned: isExcelAssigned,
                          isMetaAssigned: isMetaAssigned,
                          isGoogleAssigned: isGoogleAssigned,
                        );
                      }
                    },
                  ),
                  if (isAdmin)
                    ChoiceChip(
                      label: Text('Waiting (${leads.where((l) => l.isWaitingList).length})'),
                      selected: state.statusFilter == 'WL',
                      onSelected: (val) {
                        context.read<CrmLeadsBloc>().add(CrmLeadsStatusFilterChanged(val ? 'WL' : 'ALL'));
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: borderColor),
              const SizedBox(height: 16),

              // Project
              const Text('Project', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              NbDropdownButtonFormField<String>(
                key: ValueKey('sidebar-project-${selectedProjectId ?? 'ALL'}-${projects.length}'),
                isExpanded: true,
                initialValue: (selectedProjectId != null && projects.any((p) => p.id == selectedProjectId))
                    ? selectedProjectId
                    : 'ALL',
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: borderColor)),
                ),
                items: [
                  const DropdownMenuItem(value: 'ALL', child: Text('All Projects', style: TextStyle(fontSize: 13))),
                  ...projects.map((p) => DropdownMenuItem(value: p.id, child: Text(p.name, style: const TextStyle(fontSize: 13)))),
                ],
                onChanged: (val) {
                  context.read<CrmLeadsBloc>().add(CrmLeadsProjectSelected(val == 'ALL' ? null : val));
                },
              ),
              const SizedBox(height: 16),

              // Campaign
              const Text('Campaign', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              NbDropdownButtonFormField<String>(
                key: ValueKey('sidebar-campaign-${selectedCampaignId ?? 'ALL'}-${campaigns.length}'),
                isExpanded: true,
                initialValue: (selectedCampaignId != null && campaigns.any((c) => c.id == selectedCampaignId))
                    ? selectedCampaignId
                    : 'ALL',
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: borderColor)),
                ),
                items: [
                  DropdownMenuItem(value: 'ALL', child: Text(campaigns.isEmpty ? '0 Campaigns' : 'All Campaigns (${campaigns.length})', style: const TextStyle(fontSize: 13))),
                  ...campaigns.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name, style: const TextStyle(fontSize: 13)))),
                ],
                onChanged: (val) {
                  context.read<CrmLeadsBloc>().add(CrmLeadsCampaignSelected(val == 'ALL' ? null : val));
                },
              ),
              const SizedBox(height: 16),

              // Status
              const Text('Lead Status', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              NbDropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: state.statusFilter,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: borderColor)),
                ),
                items: const [
                  DropdownMenuItem(value: 'ALL', child: Text('All Statuses', style: TextStyle(fontSize: 13))),
                  DropdownMenuItem(value: 'NOT_STARTED', child: Text('Not started', style: TextStyle(fontSize: 13))),
                  DropdownMenuItem(value: 'CNR', child: Text('CNR', style: TextStyle(fontSize: 13))),
                  DropdownMenuItem(value: 'ASSIGNED', child: Text('Assigned', style: TextStyle(fontSize: 13))),
                  DropdownMenuItem(value: 'SCHEDULED_VISIT', child: Text('Scheduled Visit', style: TextStyle(fontSize: 13))),
                  DropdownMenuItem(value: 'SITE_VISIT_DONE', child: Text('Site Done', style: TextStyle(fontSize: 13))),
                  DropdownMenuItem(value: 'NOT_INTERESTED', child: Text('Not interested', style: TextStyle(fontSize: 13))),
                  DropdownMenuItem(value: 'FOLLOW_UP', child: Text('Follow up', style: TextStyle(fontSize: 13))),
                  DropdownMenuItem(value: 'INTERESTED', child: Text('Interested', style: TextStyle(fontSize: 13))),
                ],
                onChanged: (val) {
                  if (val != null) context.read<CrmLeadsBloc>().add(CrmLeadsStatusFilterChanged(val));
                },
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: borderColor),
              const SizedBox(height: 16),

              // Date Presets
              const Text('Date Filter', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('All'),
                    selected: state.datePreset == 'all' && state.fromDate == null && state.toDate == null,
                    onSelected: (_) {
                      context.read<CrmLeadsBloc>().add(const CrmLeadsDateFilterChanged(datePreset: 'all'));
                    },
                  ),
                  ChoiceChip(
                    label: const Text('Today'),
                    selected: state.datePreset == 'today',
                    onSelected: (_) {
                      final now = DateTime.now();
                      context.read<CrmLeadsBloc>().add(CrmLeadsDateFilterChanged(
                        fromDate: DateTime(now.year, now.month, now.day),
                        toDate: DateTime(now.year, now.month, now.day),
                        datePreset: 'today',
                      ));
                    },
                  ),
                  ChoiceChip(
                    label: const Text('Yesterday'),
                    selected: state.datePreset == 'yesterday',
                    onSelected: (_) {
                      final y = DateTime.now().subtract(const Duration(days: 1));
                      context.read<CrmLeadsBloc>().add(CrmLeadsDateFilterChanged(
                        fromDate: DateTime(y.year, y.month, y.day),
                        toDate: DateTime(y.year, y.month, y.day),
                        datePreset: 'yesterday',
                      ));
                    },
                  ),
                  ChoiceChip(
                    label: const Text('This Week'),
                    selected: state.datePreset == 'this_week',
                    onSelected: (_) {
                      final now = DateTime.now();
                      final start = now.subtract(Duration(days: now.weekday - 1));
                      context.read<CrmLeadsBloc>().add(CrmLeadsDateFilterChanged(
                        fromDate: DateTime(start.year, start.month, start.day),
                        toDate: DateTime(now.year, now.month, now.day),
                        datePreset: 'this_week',
                      ));
                    },
                  ),
                  ChoiceChip(
                    label: const Text('This Month'),
                    selected: state.datePreset == 'this_month',
                    onSelected: (_) {
                      final now = DateTime.now();
                      context.read<CrmLeadsBloc>().add(CrmLeadsDateFilterChanged(
                        fromDate: DateTime(now.year, now.month, 1),
                        toDate: DateTime(now.year, now.month, now.day),
                        datePreset: 'this_month',
                      ));
                    },
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Actions Section
              if (canWrite) ...[
                Divider(height: 1, color: borderColor),
                const SizedBox(height: 16),
                const Text('Actions & Tools', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                if (isAdmin && !isOnlyWebhook) ...[
                  OutlinedButton.icon(
                    onPressed: () => widget.parentState._handleExcelImport(context),
                    icon: const Icon(Icons.upload_file_rounded, size: 16),
                    label: const Text('Import Excel'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (isAdmin) ...[
                  OutlinedButton.icon(
                    onPressed: () => widget.parentState._handleExportExcel(context, filteredLeads, state),
                    icon: const Icon(Icons.file_download_outlined, size: 16),
                    label: const Text('Export Excel'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => widget.parentState._handleDistributeLeads(context),
                    icon: const Icon(Icons.bolt_rounded, size: 16),
                    label: Text('Distribute Leads ($waitingCount)'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => widget.parentState._showMergeColumnsDialog(context, primaryColor),
                    icon: const Icon(Icons.call_merge_rounded, size: 16),
                    label: const Text('Merge Columns'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => widget.parentState._showManageHeadersDialog(context, primaryColor),
                    icon: const Icon(Icons.view_column_rounded, size: 16, color: Color(0xFF0284C7)),
                    label: const Text('Manage Headers & Columns'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => widget.parentState._showRevertExcelImportDialog(context),
                    icon: const Icon(Icons.undo_rounded, size: 16, color: Color(0xFFEA580C)),
                    label: const Text('Revert Excel Upload', style: TextStyle(color: Color(0xFFEA580C))),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

