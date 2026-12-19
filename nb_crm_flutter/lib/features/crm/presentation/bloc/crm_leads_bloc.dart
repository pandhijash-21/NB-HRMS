import 'dart:typed_data';
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/bloc/load_status.dart';
import '../../data/crm_repository.dart';
import '../../domain/crm_models.dart';

// ---------------------------------------------------------------------------
// Events
// ---------------------------------------------------------------------------
abstract class CrmLeadsEvent extends Equatable {
  const CrmLeadsEvent();

  @override
  List<Object?> get props => [];
}

class CrmLeadsLoadRequested extends CrmLeadsEvent {
  const CrmLeadsLoadRequested({this.ignoreSavedFilters = false});
  final bool ignoreSavedFilters;

  @override
  List<Object?> get props => [ignoreSavedFilters];
}

class CrmLeadsRefreshRequested extends CrmLeadsEvent {
  const CrmLeadsRefreshRequested();
}

class CrmLeadsProjectSelected extends CrmLeadsEvent {
  const CrmLeadsProjectSelected(this.projectId);
  final String? projectId;

  @override
  List<Object?> get props => [projectId];
}

class CrmLeadsCampaignSelected extends CrmLeadsEvent {
  const CrmLeadsCampaignSelected(this.campaignId);
  final String? campaignId;

  @override
  List<Object?> get props => [campaignId];
}

class CrmLeadsStatusFilterChanged extends CrmLeadsEvent {
  const CrmLeadsStatusFilterChanged(this.status);
  final String status;

  @override
  List<Object?> get props => [status];
}

class CrmLeadsLeadFlowFilterChanged extends CrmLeadsEvent {
  /// [awaitingPicker] = UI will show "Which campaign?" next; do not reload yet.
  /// [campaignId] auto-selects a campaign and reloads columns + leads.
  /// [clearCampaign] clears campaign (used for All flow).
  const CrmLeadsLeadFlowFilterChanged(
    this.leadFlow, {
    this.campaignId,
    this.clearCampaign = false,
    this.awaitingPicker = false,
  });
  final String leadFlow;
  final String? campaignId;
  final bool clearCampaign;
  final bool awaitingPicker;

  @override
  List<Object?> get props => [leadFlow, campaignId, clearCampaign, awaitingPicker];
}

/// Picked a campaign after a lead-flow toggle (reloads leads + headers).
class CrmLeadsFlowCampaignPicked extends CrmLeadsEvent {
  const CrmLeadsFlowCampaignPicked(this.campaignId);
  final String? campaignId;

  @override
  List<Object?> get props => [campaignId];
}

class CrmLeadsSearchChanged extends CrmLeadsEvent {
  const CrmLeadsSearchChanged(this.search);
  final String search;

  @override
  List<Object?> get props => [search];
}

class CrmLeadsDateFilterChanged extends CrmLeadsEvent {
  const CrmLeadsDateFilterChanged({
    this.fromDate,
    this.toDate,
    this.datePreset = 'all',
  });
  final DateTime? fromDate;
  final DateTime? toDate;
  final String datePreset;

  @override
  List<Object?> get props => [fromDate, toDate, datePreset];
}

class CrmLeadsLeadCreated extends CrmLeadsEvent {
  const CrmLeadsLeadCreated(this.data);
  final Map<String, dynamic> data;

  @override
  List<Object?> get props => [data];
}

class CrmLeadsLeadUpdated extends CrmLeadsEvent {
  const CrmLeadsLeadUpdated(this.leadId, this.data);
  final String leadId;
  final Map<String, dynamic> data;

  @override
  List<Object?> get props => [leadId, data];
}

class CrmLeadsLeadStatusUpdated extends CrmLeadsEvent {
  const CrmLeadsLeadStatusUpdated(
    this.leadId, {
    required this.status,
    this.scheduledDate,
    this.scheduledTime,
    this.remindBeforeMinutes,
    this.includeRemindBefore = false,
    this.scheduledVisitAt,
    this.remarks,
    this.assignedToId,
    this.notInterestedReason,
    this.notInterestedRemark,
  });

  final String leadId;
  final String status;
  final String? scheduledDate;
  final String? scheduledTime;
  final int? remindBeforeMinutes;
  final bool includeRemindBefore;
  final String? scheduledVisitAt;
  final String? remarks;
  final int? assignedToId;
  final String? notInterestedReason;
  final String? notInterestedRemark;

  @override
  List<Object?> get props => [
        leadId,
        status,
        scheduledDate,
        scheduledTime,
        scheduledVisitAt,
        remarks,
        assignedToId,
        notInterestedReason,
        notInterestedRemark,
      ];
}

class CrmLeadsLeadMovedToBin extends CrmLeadsEvent {
  const CrmLeadsLeadMovedToBin(this.leadId);
  final String leadId;

  @override
  List<Object?> get props => [leadId];
}

class CrmLeadsExcelImported extends CrmLeadsEvent {
  const CrmLeadsExcelImported(
    this.fileBytes,
    this.fileName, {
    this.campaignId,
    this.assignmentMode,
    this.telecallerId,
    this.assignedTelecallerIds,
    this.skipDuplicates = true,
    this.sheetName,
    this.selectedHeaders,
    this.excludedRowNumbers,
    this.keepRowNumbers,
    this.updateRowNumbers,
    this.scheduleFollowUps = true,
    this.customFollowUps,
  });
  final Uint8List fileBytes;
  final String fileName;
  final String? campaignId;
  final String? assignmentMode;
  final int? telecallerId;
  final List<int>? assignedTelecallerIds;
  final bool skipDuplicates;
  final String? sheetName;
  final List<String>? selectedHeaders;
  final List<int>? excludedRowNumbers;
  final List<int>? keepRowNumbers;
  final List<int>? updateRowNumbers;
  final bool scheduleFollowUps;
  final List<Map<String, dynamic>>? customFollowUps;

  @override
  List<Object?> get props => [
        fileBytes,
        fileName,
        campaignId,
        assignmentMode,
        telecallerId,
        assignedTelecallerIds,
        skipDuplicates,
        sheetName,
        selectedHeaders,
        excludedRowNumbers,
        keepRowNumbers,
        scheduleFollowUps,
        customFollowUps,
      ];
}

class CrmLeadsMergeRequested extends CrmLeadsEvent {
  const CrmLeadsMergeRequested({
    required this.primaryLeadId,
    required this.duplicateLeadId,
    this.remarks,
  });
  final String primaryLeadId;
  final String duplicateLeadId;
  final String? remarks;

  @override
  List<Object?> get props => [primaryLeadId, duplicateLeadId, remarks];
}

class CrmLeadTransferRequested extends CrmLeadsEvent {
  const CrmLeadTransferRequested({
    required this.leadId,
    required this.targetTelecallerId,
    this.remarks,
  });
  final String leadId;
  final int targetTelecallerId;
  final String? remarks;

  @override
  List<Object?> get props => [leadId, targetTelecallerId, remarks];
}

class CrmLeadsBulkTransferRequested extends CrmLeadsEvent {
  const CrmLeadsBulkTransferRequested({
    required this.leadIds,
    required this.targetTelecallerId,
    this.remarks,
  });
  final List<String> leadIds;
  final int targetTelecallerId;
  final String? remarks;

  @override
  List<Object?> get props => [leadIds, targetTelecallerId, remarks];
}

class CrmLeadsFollowUpFilterChanged extends CrmLeadsEvent {
  const CrmLeadsFollowUpFilterChanged(this.filter);
  final String filter;

  @override
  List<Object?> get props => [filter];
}

class CrmLeadsFollowUpScheduled extends CrmLeadsEvent {
  const CrmLeadsFollowUpScheduled(this.data);
  final Map<String, dynamic> data;

  @override
  List<Object?> get props => [data];
}

class CrmLeadsFollowUpCompleted extends CrmLeadsEvent {
  const CrmLeadsFollowUpCompleted(this.id, {this.remarks});
  final String id;
  final String? remarks;

  @override
  List<Object?> get props => [id, remarks];
}

class CrmLeadsVisitorCheckinSubmitted extends CrmLeadsEvent {
  const CrmLeadsVisitorCheckinSubmitted(this.payload);
  final Map<String, dynamic> payload;

  @override
  List<Object?> get props => [payload];
}

class CrmLeadsCallLogsFilterChanged extends CrmLeadsEvent {
  const CrmLeadsCallLogsFilterChanged({
    this.search,
    this.dateFilter,
    this.callStatus,
    this.hasRecording,
    this.agent,
  });

  final String? search;
  final String? dateFilter;
  final String? callStatus;
  final bool? hasRecording;
  /// 'ALL' or agent number / name string
  final String? agent;

  @override
  List<Object?> get props => [search, dateFilter, callStatus, hasRecording, agent];
}

class CrmLeadsCallLogsSyncRequested extends CrmLeadsEvent {
  const CrmLeadsCallLogsSyncRequested();
}

class CrmLeadsClickToCallRequested extends CrmLeadsEvent {
  const CrmLeadsClickToCallRequested(this.leadId, {this.agentId, this.customerNumber});
  final String leadId;
  final String? agentId;
  final String? customerNumber;

  @override
  List<Object?> get props => [leadId, agentId, customerNumber];
}

class CrmLeadsColumnVisibilityToggled extends CrmLeadsEvent {
  const CrmLeadsColumnVisibilityToggled(this.columnId, this.isVisible);
  final String columnId;
  final bool isVisible;

  @override
  List<Object?> get props => [columnId, isVisible];
}

class CrmLeadsColumnsMerged extends CrmLeadsEvent {
  const CrmLeadsColumnsMerged({
    required this.sourceKey,
    required this.targetKey,
    this.targetLabel,
  });

  final String sourceKey;
  final String targetKey;
  final String? targetLabel;

  @override
  List<Object?> get props => [sourceKey, targetKey, targetLabel];
}

class CrmLeadsSilentRefreshRequested extends CrmLeadsEvent {
  const CrmLeadsSilentRefreshRequested();
  @override
  List<Object?> get props => [];
}

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------
class CrmLeadsState extends Equatable {
  const CrmLeadsState({
    this.status = LoadStatus.initial,
    this.projects = const [],
    this.selectedProjectId,
    this.campaigns = const [],
    this.selectedCampaignId,
    this.columns = const [],
    this.leads = const [],
    this.statusFilter = 'ALL',
    this.leadFlowFilter = 'ALL',
    this.search = '',
    this.fromDate,
    this.toDate,
    this.datePreset = 'all',
    this.salesUsers = const [],
    this.followUps = const [],
    this.followUpFilter = 'today',
    this.callLogs = const [],
    this.callRecordingFilterDate = 'all',
    this.callRecordingFilterStatus = 'ALL',
    this.callRecordingFilterAgent = 'ALL',
    this.callRecordingAgents = const [],
    this.callRecordingSearch = '',
    this.callRecordingsOnlyWithAudio = false,
    this.isActing = false,
    this.errorMessage,
    this.actionSuccessMessage,
    this.settings,
    this.lastCampaignByFlow = const {},
    this.awaitingFlowCampaignPick = false,
  });

  final LoadStatus status;
  final List<CrmProject> projects;
  final String? selectedProjectId;
  final List<CrmCampaign> campaigns;
  final String? selectedCampaignId;
  final List<CrmColumnConfig> columns;
  final List<CrmLead> leads;
  final String statusFilter;
  final String leadFlowFilter;
  final String search;
  final DateTime? fromDate;
  final DateTime? toDate;
  final String datePreset;
  final List<CrmSalesUser> salesUsers;
  final List<CrmFollowUp> followUps;
  final String followUpFilter;
  final List<CrmCallLog> callLogs;
  final String callRecordingFilterDate;
  final String callRecordingFilterStatus;
  final String callRecordingFilterAgent;
  /// Distinct agent labels for the Agent filter dropdown
  final List<String> callRecordingAgents;
  final String callRecordingSearch;
  final bool callRecordingsOnlyWithAudio;
  final bool isActing;
  final String? errorMessage;
  final String? actionSuccessMessage;
  final CrmSettings? settings;
  /// Last campaign chosen per lead-flow (EXCEL / MANUAL / WEBHOOK).
  final Map<String, String?> lastCampaignByFlow;
  /// True while UI should show the "Which campaign?" picker.
  final bool awaitingFlowCampaignPick;

  CrmLeadsState copyWith({
    LoadStatus? status,
    List<CrmProject>? projects,
    String? selectedProjectId,
    bool clearSelectedProject = false,
    List<CrmCampaign>? campaigns,
    String? selectedCampaignId,
    bool clearSelectedCampaign = false,
    List<CrmColumnConfig>? columns,
    List<CrmLead>? leads,
    String? statusFilter,
    String? leadFlowFilter,
    String? search,
    DateTime? fromDate,
    bool clearFromDate = false,
    DateTime? toDate,
    bool clearToDate = false,
    String? datePreset,
    List<CrmSalesUser>? salesUsers,
    List<CrmFollowUp>? followUps,
    String? followUpFilter,
    List<CrmCallLog>? callLogs,
    String? callRecordingFilterDate,
    String? callRecordingFilterStatus,
    String? callRecordingFilterAgent,
    List<String>? callRecordingAgents,
    String? callRecordingSearch,
    bool? callRecordingsOnlyWithAudio,
    bool? isActing,
    String? errorMessage,
    String? actionSuccessMessage,
    CrmSettings? settings,
    Map<String, String?>? lastCampaignByFlow,
    bool? awaitingFlowCampaignPick,
  }) {
    return CrmLeadsState(
      status: status ?? this.status,
      projects: projects ?? this.projects,
      selectedProjectId: clearSelectedProject
          ? null
          : (selectedProjectId ?? this.selectedProjectId),
      campaigns: campaigns ?? this.campaigns,
      selectedCampaignId: clearSelectedCampaign
          ? null
          : (selectedCampaignId ?? this.selectedCampaignId),
      columns: columns ?? this.columns,
      leads: leads ?? this.leads,
      statusFilter: statusFilter ?? this.statusFilter,
      leadFlowFilter: leadFlowFilter ?? this.leadFlowFilter,
      search: search ?? this.search,
      fromDate: clearFromDate ? null : (fromDate ?? this.fromDate),
      toDate: clearToDate ? null : (toDate ?? this.toDate),
      datePreset: datePreset ?? this.datePreset,
      salesUsers: salesUsers ?? this.salesUsers,
      followUps: followUps ?? this.followUps,
      followUpFilter: followUpFilter ?? this.followUpFilter,
      callLogs: callLogs ?? this.callLogs,
      callRecordingFilterDate:
          callRecordingFilterDate ?? this.callRecordingFilterDate,
      callRecordingFilterStatus:
          callRecordingFilterStatus ?? this.callRecordingFilterStatus,
      callRecordingFilterAgent:
          callRecordingFilterAgent ?? this.callRecordingFilterAgent,
      callRecordingAgents: callRecordingAgents ?? this.callRecordingAgents,
      callRecordingSearch: callRecordingSearch ?? this.callRecordingSearch,
      callRecordingsOnlyWithAudio:
          callRecordingsOnlyWithAudio ?? this.callRecordingsOnlyWithAudio,
      isActing: isActing ?? this.isActing,
      errorMessage: errorMessage,
      actionSuccessMessage: actionSuccessMessage,
      settings: settings ?? this.settings,
      lastCampaignByFlow: lastCampaignByFlow ?? this.lastCampaignByFlow,
      awaitingFlowCampaignPick:
          awaitingFlowCampaignPick ?? this.awaitingFlowCampaignPick,
    );
  }

  @override
  List<Object?> get props => [
        status,
        projects,
        selectedProjectId,
        campaigns,
        selectedCampaignId,
        columns,
        leads,
        statusFilter,
        leadFlowFilter,
        search,
        fromDate,
        toDate,
        datePreset,
        salesUsers,
        followUps,
        followUpFilter,
        callLogs,
        callRecordingFilterDate,
        callRecordingFilterStatus,
        callRecordingFilterAgent,
        callRecordingAgents,
        callRecordingSearch,
        callRecordingsOnlyWithAudio,
        isActing,
        errorMessage,
        actionSuccessMessage,
        settings,
        lastCampaignByFlow,
        awaitingFlowCampaignPick,
      ];
}

// ---------------------------------------------------------------------------
// BLoC
// ---------------------------------------------------------------------------
class CrmLeadsBloc extends Bloc<CrmLeadsEvent, CrmLeadsState> {
  CrmLeadsBloc({required CrmRepository crmRepository})
      : _crmRepository = crmRepository,
        super(const CrmLeadsState()) {
    on<CrmLeadsLoadRequested>(_onLoad);
    on<CrmLeadsRefreshRequested>(_onRefresh);
    on<CrmLeadsProjectSelected>(_onProjectSelected);
    on<CrmLeadsCampaignSelected>(_onCampaignSelected);
    on<CrmLeadsFlowCampaignPicked>(_onFlowCampaignPicked);
    on<CrmLeadsStatusFilterChanged>(_onStatusFilterChanged);
    on<CrmLeadsLeadFlowFilterChanged>(_onLeadFlowFilterChanged);
    on<CrmLeadsSearchChanged>(_onSearchChanged);
    on<CrmLeadsDateFilterChanged>(_onDateFilterChanged);
    on<CrmLeadsLeadCreated>(_onLeadCreated);
    on<CrmLeadsLeadUpdated>(_onLeadUpdated);
    on<CrmLeadsLeadStatusUpdated>(_onLeadStatusUpdated);
    on<CrmLeadsLeadMovedToBin>(_onLeadMovedToBin);
    on<CrmLeadsExcelImported>(_onExcelImported);
    on<CrmLeadsMergeRequested>(_onMergeRequested);
    on<CrmLeadTransferRequested>(_onLeadTransferRequested);
    on<CrmLeadsBulkTransferRequested>(_onBulkLeadTransferRequested);
    on<CrmLeadsFollowUpFilterChanged>(_onFollowUpFilterChanged);
    on<CrmLeadsFollowUpScheduled>(_onFollowUpScheduled);
    on<CrmLeadsFollowUpCompleted>(_onFollowUpCompleted);
    on<CrmLeadsVisitorCheckinSubmitted>(_onVisitorCheckinSubmitted);
    on<CrmLeadsCallLogsFilterChanged>(_onCallLogsFilterChanged);
    on<CrmLeadsCallLogsSyncRequested>(_onCallLogsSyncRequested);
    on<CrmLeadsClickToCallRequested>(_onClickToCallRequested);
    on<CrmLeadsColumnVisibilityToggled>(_onColumnVisibilityToggled);
    on<CrmLeadsColumnsMerged>(_onColumnsMerged);
    on<CrmLeadsSilentRefreshRequested>(_onSilentRefresh);

    CrmRepository.leadMutationNotifier.addListener(_onLeadMutationNotified);
  }

  final CrmRepository _crmRepository;

  void _onLeadMutationNotified() {
    add(const CrmLeadsSilentRefreshRequested());
  }

  @override
  Future<void> close() {
    CrmRepository.leadMutationNotifier.removeListener(_onLeadMutationNotified);
    return super.close();
  }

  Future<void> _onSilentRefresh(
    CrmLeadsSilentRefreshRequested event,
    Emitter<CrmLeadsState> emit,
  ) async {
    await _refreshLeadsOnly(emit);
  }

  Future<void> _onDateFilterChanged(
    CrmLeadsDateFilterChanged event,
    Emitter<CrmLeadsState> emit,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final scope = _crmRepository.scope;
      if (event.datePreset != 'all') {
        await prefs.setString('crm_pref_date_preset_$scope', event.datePreset);
      } else {
        await prefs.remove('crm_pref_date_preset_$scope');
      }
    } catch (_) {}

    emit(state.copyWith(
      fromDate: event.fromDate,
      clearFromDate: event.fromDate == null,
      toDate: event.toDate,
      clearToDate: event.toDate == null,
      datePreset: event.datePreset,
    ));
    await _refreshLeadsOnly(emit);
  }

  Future<void> _refreshLeadsOnly(Emitter<CrmLeadsState> emit) async {
    try {
      final effectiveStatus = state.statusFilter;
      final effectiveSearch = state.search;

      // Fetch project-scoped leads without campaignId so flow chip totals stay accurate.
      // Campaign + lead-flow filters are applied client-side in the Pre-Sales screen.
      final updatedLeads = await _crmRepository.getLeads(
        projectId: state.selectedProjectId,
        status: (effectiveStatus == 'ALL' || effectiveStatus == 'WL')
            ? null
            : effectiveStatus,
        search: effectiveSearch.isEmpty ? null : effectiveSearch,
        fromDate: state.fromDate,
        toDate: state.toDate,
        limit: 2000,
      );
      emit(state.copyWith(leads: updatedLeads));
    } catch (_) {
      // Retain optimistic local state on network error
    }
  }

  Map<String, String?> _rememberCampaign(String flow, String? campaignId) {
    if (flow == 'ALL') return state.lastCampaignByFlow;
    final next = Map<String, String?>.from(state.lastCampaignByFlow);
    next[flow] = campaignId;
    return next;
  }

  Future<void> _fetchData(
    Emitter<CrmLeadsState> emit, {
    String? projectId,
    String? campaignId,
    String? statusFilter,
    String? leadFlowFilter,
    String? search,
    String? followUpFilter,
    bool includeCallLogs = false,
  }) async {
    try {
      final effectiveStatus = statusFilter ?? state.statusFilter;
      final effectiveSearch = search ?? state.search;
      final effectiveFollowUp = followUpFilter ?? state.followUpFilter;
      // leadFlowFilter is applied client-side in the Pre-Sales screen.

      // Critical path only — call recordings load lazily when that tab is used.
      final results = await Future.wait([
        _crmRepository.getProjects(),
        _crmRepository.getCampaigns(module: 'PRE_SALES', projectId: projectId),
        _crmRepository.getColumns(module: 'PRE_SALES', campaignId: campaignId),
        _crmRepository.getLeads(
          projectId: projectId,
          // Do not pass campaignId — keep full set for flow chip totals.
          // Headers still load for [campaignId] via getColumns above.
          status: (effectiveStatus == 'ALL' || effectiveStatus == 'WL')
              ? null
              : effectiveStatus,
          search: effectiveSearch.isEmpty ? null : effectiveSearch,
          fromDate: state.fromDate,
          toDate: state.toDate,
          limit: 2000,
        ),
        _crmRepository.getHrmsEmployees(),
        _crmRepository.getFollowUps(filter: effectiveFollowUp),
        _crmRepository.getSettings(),
        if (includeCallLogs)
          _crmRepository.getCallLogs(
            search: state.callRecordingSearch.isEmpty ? null : state.callRecordingSearch,
            dateFilter: state.callRecordingFilterDate == 'all' ? null : state.callRecordingFilterDate,
            callStatus: state.callRecordingFilterStatus == 'ALL' ? null : state.callRecordingFilterStatus,
            hasRecording: state.callRecordingsOnlyWithAudio ? true : null,
            agent: state.callRecordingFilterAgent == 'ALL' ? null : state.callRecordingFilterAgent,
          ),
      ]);

      final loadedLogs = includeCallLogs ? results[7] as List<CrmCallLog> : null;
      final loadedProjects = results[0] as List<CrmProject>;
      final loadedCampaigns = results[1] as List<CrmCampaign>;

      final effectiveProjId = projectId ?? state.selectedProjectId;
      final effectiveCampId = campaignId ?? state.selectedCampaignId;

      final validProjectId = (effectiveProjId != null && loadedProjects.any((p) => p.id == effectiveProjId))
          ? effectiveProjId
          : null;
      final validCampaignId = (effectiveCampId != null && loadedCampaigns.any((c) => c.id == effectiveCampId))
          ? effectiveCampId
          : null;

      emit(state.copyWith(
        status: LoadStatus.success,
        projects: loadedProjects,
        campaigns: loadedCampaigns,
        columns: results[2] as List<CrmColumnConfig>,
        leads: results[3] as List<CrmLead>,
        salesUsers: results[4] as List<CrmSalesUser>,
        followUps: results[5] as List<CrmFollowUp>,
        settings: results[6] as CrmSettings,
        selectedProjectId: validProjectId,
        clearSelectedProject: effectiveProjId != null && validProjectId == null,
        selectedCampaignId: validCampaignId,
        clearSelectedCampaign: effectiveCampId != null && validCampaignId == null,
        callLogs: loadedLogs ?? state.callLogs,
        callRecordingAgents: loadedLogs != null
            ? (state.callRecordingFilterAgent == 'ALL'
                ? _agentsFromLogs(loadedLogs)
                : _agentsFromLogs(loadedLogs, previous: state.callRecordingAgents))
            : state.callRecordingAgents,
      ));
    } catch (e) {
      emit(state.copyWith(status: LoadStatus.failure, errorMessage: e.toString()));
    }
  }

  Future<void> _onLeadFlowFilterChanged(
    CrmLeadsLeadFlowFilterChanged event,
    Emitter<CrmLeadsState> emit,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final scope = _crmRepository.scope;
      if (event.leadFlow != 'ALL') {
        await prefs.setString('crm_pref_flow_$scope', event.leadFlow);
      } else {
        await prefs.remove('crm_pref_flow_$scope');
      }
    } catch (_) {}

    if (event.awaitingPicker) {
      emit(state.copyWith(
        leadFlowFilter: event.leadFlow,
        awaitingFlowCampaignPick: true,
      ));
      return;
    }

    if (event.clearCampaign) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final scope = _crmRepository.scope;
        await prefs.remove('crm_pref_campaign_$scope');
      } catch (_) {}

      emit(state.copyWith(
        leadFlowFilter: event.leadFlow,
        clearSelectedCampaign: true,
        awaitingFlowCampaignPick: false,
        lastCampaignByFlow: _rememberCampaign(event.leadFlow, null),
        status: LoadStatus.loading,
      ));
      await _fetchData(
        emit,
        projectId: state.selectedProjectId,
        campaignId: null,
        leadFlowFilter: event.leadFlow,
      );
      return;
    }

    final campId = event.campaignId ?? state.selectedCampaignId;
    emit(state.copyWith(
      leadFlowFilter: event.leadFlow,
      selectedCampaignId: campId,
      clearSelectedCampaign: campId == null,
      awaitingFlowCampaignPick: false,
      lastCampaignByFlow: _rememberCampaign(event.leadFlow, campId),
      status: LoadStatus.loading,
    ));
    await _fetchData(
      emit,
      projectId: state.selectedProjectId,
      campaignId: campId,
      leadFlowFilter: event.leadFlow,
    );
  }

  Future<void> _onFlowCampaignPicked(
    CrmLeadsFlowCampaignPicked event,
    Emitter<CrmLeadsState> emit,
  ) async {
    final flow = state.leadFlowFilter;
    try {
      final prefs = await SharedPreferences.getInstance();
      final scope = _crmRepository.scope;
      if (event.campaignId != null) {
        await prefs.setString('crm_pref_campaign_$scope', event.campaignId!);
      } else {
        await prefs.remove('crm_pref_campaign_$scope');
      }
    } catch (_) {}

    emit(state.copyWith(
      status: LoadStatus.loading,
      selectedCampaignId: event.campaignId,
      clearSelectedCampaign: event.campaignId == null,
      awaitingFlowCampaignPick: false,
      lastCampaignByFlow: _rememberCampaign(flow, event.campaignId),
    ));
    await _fetchData(
      emit,
      projectId: state.selectedProjectId,
      campaignId: event.campaignId,
    );
  }

  Future<void> _onLoad(
    CrmLeadsLoadRequested event,
    Emitter<CrmLeadsState> emit,
  ) async {
    emit(state.copyWith(status: LoadStatus.loading));

    String? effProjectId = event.ignoreSavedFilters ? null : state.selectedProjectId;
    String? effCampaignId = event.ignoreSavedFilters ? null : state.selectedCampaignId;
    String? effFlow = (!event.ignoreSavedFilters && state.leadFlowFilter != 'ALL') ? state.leadFlowFilter : null;
    String? effStatus = (!event.ignoreSavedFilters && state.statusFilter != 'ALL') ? state.statusFilter : null;
    String? effDatePreset = (!event.ignoreSavedFilters && state.datePreset != 'all') ? state.datePreset : null;

    if (!event.ignoreSavedFilters) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final scope = _crmRepository.scope;
        effProjectId ??= prefs.getString('crm_pref_project_$scope');
        effCampaignId ??= prefs.getString('crm_pref_campaign_$scope');
        effFlow ??= prefs.getString('crm_pref_flow_$scope');
        effStatus ??= prefs.getString('crm_pref_status_$scope');
        effDatePreset ??= prefs.getString('crm_pref_date_preset_$scope');
      } catch (_) {}
    }

    if (effProjectId != state.selectedProjectId ||
        effCampaignId != state.selectedCampaignId ||
        effFlow != null ||
        effStatus != null ||
        effDatePreset != null) {
      emit(state.copyWith(
        selectedProjectId: effProjectId,
        selectedCampaignId: effCampaignId,
        leadFlowFilter: effFlow ?? state.leadFlowFilter,
        statusFilter: effStatus ?? state.statusFilter,
        datePreset: effDatePreset ?? state.datePreset,
      ));
    }

    await _fetchData(
      emit,
      projectId: effProjectId,
      campaignId: effCampaignId,
      statusFilter: effStatus,
      leadFlowFilter: effFlow,
    );
  }

  Future<void> _onRefresh(
    CrmLeadsRefreshRequested event,
    Emitter<CrmLeadsState> emit,
  ) async {
    // Soft refresh: leads + follow-ups only (keeps UI snappy).
    await _refreshLeadsOnly(emit);
    try {
      final followUps = await _crmRepository.getFollowUps(filter: state.followUpFilter);
      emit(state.copyWith(followUps: followUps));
    } catch (_) {}
  }

  Future<void> _onProjectSelected(
    CrmLeadsProjectSelected event,
    Emitter<CrmLeadsState> emit,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final scope = _crmRepository.scope;
      if (event.projectId != null) {
        await prefs.setString('crm_pref_project_$scope', event.projectId!);
      } else {
        await prefs.remove('crm_pref_project_$scope');
      }
      await prefs.remove('crm_pref_campaign_$scope');
    } catch (_) {}

    emit(state.copyWith(
      status: LoadStatus.loading,
      selectedProjectId: event.projectId,
      clearSelectedProject: event.projectId == null,
      clearSelectedCampaign: true,
    ));
    await _fetchData(emit, projectId: event.projectId, campaignId: null);
  }

  Future<void> _onCampaignSelected(
    CrmLeadsCampaignSelected event,
    Emitter<CrmLeadsState> emit,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final scope = _crmRepository.scope;
      if (event.campaignId != null) {
        await prefs.setString('crm_pref_campaign_$scope', event.campaignId!);
      } else {
        await prefs.remove('crm_pref_campaign_$scope');
      }
    } catch (_) {}

    emit(state.copyWith(
      status: LoadStatus.loading,
      selectedCampaignId: event.campaignId,
      clearSelectedCampaign: event.campaignId == null,
      awaitingFlowCampaignPick: false,
      lastCampaignByFlow: _rememberCampaign(state.leadFlowFilter, event.campaignId),
    ));
    await _fetchData(
      emit,
      projectId: state.selectedProjectId,
      campaignId: event.campaignId,
    );
  }

  Future<void> _onStatusFilterChanged(
    CrmLeadsStatusFilterChanged event,
    Emitter<CrmLeadsState> emit,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final scope = _crmRepository.scope;
      if (event.status != 'ALL') {
        await prefs.setString('crm_pref_status_$scope', event.status);
      } else {
        await prefs.remove('crm_pref_status_$scope');
      }
    } catch (_) {}

    emit(state.copyWith(statusFilter: event.status));
    await _refreshLeadsOnly(emit);
  }

  Future<void> _onSearchChanged(
    CrmLeadsSearchChanged event,
    Emitter<CrmLeadsState> emit,
  ) async {
    emit(state.copyWith(search: event.search));
    await _refreshLeadsOnly(emit);
  }

  Future<void> _onLeadCreated(
    CrmLeadsLeadCreated event,
    Emitter<CrmLeadsState> emit,
  ) async {
    emit(state.copyWith(isActing: true));
    try {
      final payload = Map<String, dynamic>.from(event.data);
      if (state.selectedCampaignId != null && !payload.containsKey('campaignId')) {
        payload['campaignId'] = state.selectedCampaignId;
      }
      await _crmRepository.createLead(payload);
      emit(state.copyWith(
        isActing: false,
        actionSuccessMessage: 'Lead created successfully',
      ));
      await _fetchData(
        emit,
        projectId: state.selectedProjectId,
        campaignId: state.selectedCampaignId,
      );
    } catch (e) {
      emit(state.copyWith(isActing: false, errorMessage: e.toString()));
    }
  }

  Future<void> _onLeadUpdated(
    CrmLeadsLeadUpdated event,
    Emitter<CrmLeadsState> emit,
  ) async {
    // 1. Instant Optimistic Update in State
    final assignedId = event.data['assignedToId'] as int?;
    final targetUser = assignedId != null
        ? state.salesUsers.firstWhere(
            (u) => u.employeeId == assignedId,
            orElse: () => CrmSalesUser(
              employeeId: assignedId,
              fullName: 'Sales Manager #$assignedId',
            ),
          )
        : null;
    final statusStr = event.data['status']?.toString();
    final newStatus = statusStr != null ? CrmStatus.fromString(statusStr) : null;

    final optimisticallyUpdated = state.leads.map((l) {
      if (l.id == event.leadId) {
        return l.copyWith(
          assignedToId: event.data.containsKey('assignedToId') ? assignedId : l.assignedToId,
          clearAssignedTo: event.data.containsKey('assignedToId') && assignedId == null,
          assignedToName: event.data.containsKey('assignedToId') ? targetUser?.fullName : l.assignedToName,
          status: newStatus ?? l.status,
          name: event.data['name']?.toString() ?? l.name,
          phone: event.data['phone']?.toString() ?? l.phone,
          customFields: event.data['customFields'] is Map
              ? Map<String, dynamic>.from(event.data['customFields'] as Map)
              : l.customFields,
        );
      }
      return l;
    }).toList();

    emit(state.copyWith(
      leads: optimisticallyUpdated,
      actionSuccessMessage: assignedId != null
          ? 'Lead assigned to ${targetUser?.fullName ?? "Sales Manager"}'
          : 'Lead updated',
    ));

    // 2. Perform background update & silent refresh
    try {
      await _crmRepository.updateLead(event.leadId, event.data);
      await _refreshLeadsOnly(emit);
    } catch (e) {
      emit(state.copyWith(errorMessage: 'Update failed: $e'));
    }
  }

  Future<void> _onLeadStatusUpdated(
    CrmLeadsLeadStatusUpdated event,
    Emitter<CrmLeadsState> emit,
  ) async {
    // 1. Instant Optimistic Update
    final newStatus = CrmStatus.fromString(event.status);
    final optimisticallyUpdated = state.leads.map((l) {
      if (l.id == event.leadId) {
        CrmFollowUp? updatedFollowUp = l.latestFollowUp;
        if (event.scheduledDate != null && event.scheduledTime != null) {
          updatedFollowUp = CrmFollowUp(
            id: l.latestFollowUp?.id ?? 'optimistic-${DateTime.now().millisecondsSinceEpoch}',
            leadId: l.id,
            leadName: l.name,
            leadPhone: l.phone,
            scheduledDate: DateTime.tryParse(event.scheduledDate!) ?? DateTime.now(),
            scheduledTime: event.scheduledTime!,
            remarks: event.remarks,
            status: 'PENDING',
            createdAt: DateTime.now(),
          );
        }
        return l.copyWith(
          status: newStatus,
          latestFollowUp: updatedFollowUp,
        );
      }
      return l;
    }).toList();

    emit(state.copyWith(
      leads: optimisticallyUpdated,
      actionSuccessMessage: 'Status updated to ${event.status}',
    ));

    // 2. Background update & silent refresh
    try {
      await _crmRepository.updateLeadStatus(
        event.leadId,
        status: event.status,
        scheduledDate: event.scheduledDate,
        scheduledTime: event.scheduledTime,
        remindBeforeMinutes: event.remindBeforeMinutes,
        includeRemindBefore: event.includeRemindBefore,
        scheduledVisitAt: event.scheduledVisitAt,
        remarks: event.remarks,
        assignedToId: event.assignedToId,
        notInterestedReason: event.notInterestedReason,
        notInterestedRemark: event.notInterestedRemark,
      );
      await _refreshLeadsOnly(emit);
      if (event.scheduledDate != null || event.status == 'FOLLOW_UP') {
        try {
          final updatedFollowUps = await _crmRepository.getFollowUps(filter: state.followUpFilter);
          emit(state.copyWith(followUps: updatedFollowUps));
        } catch (_) {}
      }
    } catch (e) {
      emit(state.copyWith(errorMessage: 'Status update failed: $e'));
    }
  }

  Future<void> _onLeadMovedToBin(
    CrmLeadsLeadMovedToBin event,
    Emitter<CrmLeadsState> emit,
  ) async {
    final updatedLeads = state.leads.where((l) => l.id != event.leadId).toList();
    emit(state.copyWith(
      leads: updatedLeads,
      actionSuccessMessage: 'Lead moved to bin',
    ));
    try {
      await _crmRepository.moveToBin(event.leadId);
      await _refreshLeadsOnly(emit);
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  Future<void> _onExcelImported(
    CrmLeadsExcelImported event,
    Emitter<CrmLeadsState> emit,
  ) async {
    emit(state.copyWith(isActing: true));
    try {
      final res = await _crmRepository.importExcel(
        event.fileBytes,
        event.fileName,
        campaignId: event.campaignId ?? state.selectedCampaignId,
        assignmentMode: event.assignmentMode,
        telecallerId: event.telecallerId,
        assignedTelecallerIds: event.assignedTelecallerIds,
        skipDuplicates: event.skipDuplicates,
        sheetName: event.sheetName,
        selectedHeaders: event.selectedHeaders,
        excludedRowNumbers: event.excludedRowNumbers,
        keepRowNumbers: event.keepRowNumbers,
        updateRowNumbers: event.updateRowNumbers,
        scheduleFollowUps: event.scheduleFollowUps,
        customFollowUps: event.customFollowUps,
      );
      final count = res['count'] ?? 0;
      final msg = res['message'] ?? 'Imported $count leads';
      final targetCampaignId = event.campaignId ?? state.selectedCampaignId;
      emit(state.copyWith(
        isActing: false,
        actionSuccessMessage: msg,
        selectedCampaignId: targetCampaignId,
        leadFlowFilter: state.leadFlowFilter == 'MANUAL' || state.leadFlowFilter == 'WEBHOOK'
            ? 'ALL'
            : state.leadFlowFilter,
      ));
      await _fetchData(
        emit,
        projectId: state.selectedProjectId,
        campaignId: targetCampaignId,
      );
    } catch (e) {
      emit(state.copyWith(isActing: false, errorMessage: e.toString()));
    }
  }

  Future<void> _onMergeRequested(
    CrmLeadsMergeRequested event,
    Emitter<CrmLeadsState> emit,
  ) async {
    emit(state.copyWith(isActing: true));
    try {
      await _crmRepository.mergeLeads(
        primaryLeadId: event.primaryLeadId,
        duplicateLeadId: event.duplicateLeadId,
        remarks: event.remarks,
      );
      emit(state.copyWith(
        isActing: false,
        actionSuccessMessage: 'Leads merged successfully',
      ));
      await _fetchData(
        emit,
        projectId: state.selectedProjectId,
        campaignId: state.selectedCampaignId,
      );
    } catch (e) {
      emit(state.copyWith(isActing: false, errorMessage: 'Merge failed: $e'));
    }
  }

  Future<void> _onLeadTransferRequested(
    CrmLeadTransferRequested event,
    Emitter<CrmLeadsState> emit,
  ) async {
    // 1. Instant Optimistic Update in State
    final targetUser = state.salesUsers.firstWhere(
      (u) => u.employeeId == event.targetTelecallerId,
      orElse: () => CrmSalesUser(
        employeeId: event.targetTelecallerId,
        fullName: 'Telecaller #${event.targetTelecallerId}',
      ),
    );

    final optimisticallyUpdated = state.leads.map((l) {
      if (l.id == event.leadId) {
        return l.copyWith(
          telecallerId: event.targetTelecallerId,
          telecallerName: targetUser.fullName,
        );
      }
      return l;
    }).toList();

    emit(state.copyWith(
      leads: optimisticallyUpdated,
      actionSuccessMessage: 'Lead transferred to ${targetUser.fullName}',
    ));

    // 2. Background transfer & silent refresh
    try {
      await _crmRepository.transferLead(
        event.leadId,
        targetTelecallerId: event.targetTelecallerId,
        remarks: event.remarks,
      );
      await _refreshLeadsOnly(emit);
    } catch (e) {
      emit(state.copyWith(errorMessage: 'Transfer failed: $e'));
    }
  }

  Future<void> _onBulkLeadTransferRequested(
    CrmLeadsBulkTransferRequested event,
    Emitter<CrmLeadsState> emit,
  ) async {
    final ids = event.leadIds.toSet();
    if (ids.isEmpty) return;

    final targetUser = state.salesUsers.firstWhere(
      (u) => u.employeeId == event.targetTelecallerId,
      orElse: () => CrmSalesUser(
        employeeId: event.targetTelecallerId,
        fullName: 'Telecaller #${event.targetTelecallerId}',
      ),
    );

    final optimisticallyUpdated = state.leads.map((l) {
      if (ids.contains(l.id)) {
        return l.copyWith(
          telecallerId: event.targetTelecallerId,
          telecallerName: targetUser.fullName,
        );
      }
      return l;
    }).toList();

    emit(state.copyWith(
      isActing: true,
      leads: optimisticallyUpdated,
      actionSuccessMessage: 'Transferring ${ids.length} leads to ${targetUser.fullName}…',
    ));

    try {
      final result = await _crmRepository.bulkTransferLeads(
        leadIds: ids.toList(),
        targetTelecallerId: event.targetTelecallerId,
        remarks: event.remarks,
      );
      final transferred = result['transferred'] is num
          ? (result['transferred'] as num).toInt()
          : ids.length;
      final failed = result['failed'] is num ? (result['failed'] as num).toInt() : 0;
      await _refreshLeadsOnly(emit);
      emit(state.copyWith(
        isActing: false,
        actionSuccessMessage: failed > 0
            ? 'Transferred $transferred of ${ids.length} leads to ${targetUser.fullName} ($failed failed)'
            : 'Transferred $transferred leads to ${targetUser.fullName}',
      ));
    } catch (e) {
      emit(state.copyWith(isActing: false, errorMessage: 'Bulk transfer failed: $e'));
      await _refreshLeadsOnly(emit);
    }
  }

  Future<void> _onFollowUpFilterChanged(
    CrmLeadsFollowUpFilterChanged event,
    Emitter<CrmLeadsState> emit,
  ) async {
    emit(state.copyWith(followUpFilter: event.filter));
    try {
      final list = await _crmRepository.getFollowUps(filter: event.filter);
      emit(state.copyWith(followUps: list));
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  Future<void> _onFollowUpScheduled(
    CrmLeadsFollowUpScheduled event,
    Emitter<CrmLeadsState> emit,
  ) async {
    emit(state.copyWith(isActing: true));
    try {
      await _crmRepository.scheduleFollowUp(event.data);
      emit(state.copyWith(
        isActing: false,
        actionSuccessMessage: 'Follow-up scheduled',
      ));
      final list = await _crmRepository.getFollowUps(filter: state.followUpFilter);
      emit(state.copyWith(followUps: list));
    } catch (e) {
      emit(state.copyWith(isActing: false, errorMessage: e.toString()));
    }
  }

  Future<void> _onFollowUpCompleted(
    CrmLeadsFollowUpCompleted event,
    Emitter<CrmLeadsState> emit,
  ) async {
    emit(state.copyWith(isActing: true));
    try {
      await _crmRepository.completeFollowUp(event.id, remarks: event.remarks);
      emit(state.copyWith(
        isActing: false,
        actionSuccessMessage: 'Follow-up marked complete',
      ));
      final list = await _crmRepository.getFollowUps(filter: state.followUpFilter);
      emit(state.copyWith(followUps: list));
    } catch (e) {
      emit(state.copyWith(isActing: false, errorMessage: e.toString()));
    }
  }

  Future<void> _onVisitorCheckinSubmitted(
    CrmLeadsVisitorCheckinSubmitted event,
    Emitter<CrmLeadsState> emit,
  ) async {
    emit(state.copyWith(isActing: true));
    try {
      final checkedIn = await _crmRepository.visitorCheckin(event.payload);
      final existingIndex = state.leads.indexWhere((l) => l.id == checkedIn.id);
      final updatedLeads = List<CrmLead>.from(state.leads);
      if (existingIndex >= 0) {
        updatedLeads[existingIndex] = checkedIn;
      } else {
        updatedLeads.insert(0, checkedIn);
      }

      emit(state.copyWith(
        isActing: false,
        leads: updatedLeads,
        actionSuccessMessage: 'Visitor check-in completed & status updated to Site Done!',
      ));
      await _refreshLeadsOnly(emit);
    } catch (e) {
      emit(state.copyWith(isActing: false, errorMessage: e.toString()));
    }
  }

  List<String> _agentsFromLogs(List<CrmCallLog> logs, {List<String>? previous}) {
    final set = <String>{...(previous ?? const [])};
    for (final log in logs) {
      final a = log.agentNumber?.trim() ?? '';
      if (a.isNotEmpty) set.add(a);
    }
    final list = set.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  Future<void> _onCallLogsFilterChanged(
    CrmLeadsCallLogsFilterChanged event,
    Emitter<CrmLeadsState> emit,
  ) async {
    final search = event.search ?? state.callRecordingSearch;
    final dateFilter = event.dateFilter ?? state.callRecordingFilterDate;
    final callStatus = event.callStatus ?? state.callRecordingFilterStatus;
    final hasRec = event.hasRecording ?? state.callRecordingsOnlyWithAudio;
    final agent = event.agent ?? state.callRecordingFilterAgent;

    emit(state.copyWith(
      callRecordingSearch: search,
      callRecordingFilterDate: dateFilter,
      callRecordingFilterStatus: callStatus,
      callRecordingFilterAgent: agent,
      callRecordingsOnlyWithAudio: hasRec,
    ));

    try {
      final logs = await _crmRepository.getCallLogs(
        search: search.isEmpty ? null : search,
        dateFilter: dateFilter == 'all' ? null : dateFilter,
        callStatus: callStatus == 'ALL' ? null : callStatus,
        hasRecording: hasRec ? true : null,
        agent: agent == 'ALL' ? null : agent,
      );
      // Refresh agent options from unfiltered set when viewing All Agents;
      // otherwise merge so the dropdown does not collapse.
      final agents = agent == 'ALL'
          ? _agentsFromLogs(logs)
          : _agentsFromLogs(logs, previous: state.callRecordingAgents);
      emit(state.copyWith(callLogs: logs, callRecordingAgents: agents));
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  Future<void> _onCallLogsSyncRequested(
    CrmLeadsCallLogsSyncRequested event,
    Emitter<CrmLeadsState> emit,
  ) async {
    emit(state.copyWith(isActing: true));
    try {
      final sync = await _crmRepository.syncCallsFromNineance();
      final agent = state.callRecordingFilterAgent;
      final logs = await _crmRepository.getCallLogs(
        search: state.callRecordingSearch.isEmpty ? null : state.callRecordingSearch,
        dateFilter: state.callRecordingFilterDate == 'all' ? null : state.callRecordingFilterDate,
        callStatus:
            state.callRecordingFilterStatus == 'ALL' ? null : state.callRecordingFilterStatus,
        hasRecording: state.callRecordingsOnlyWithAudio ? true : null,
        agent: agent == 'ALL' ? null : agent,
      );
      final healed = sync['healed'];
      final upserted = sync['upserted'];
      final skipped = sync['skipped'];
      final agents = agent == 'ALL'
          ? _agentsFromLogs(logs)
          : _agentsFromLogs(logs, previous: state.callRecordingAgents);
      emit(state.copyWith(
        isActing: false,
        callLogs: logs,
        callRecordingAgents: agents,
        actionSuccessMessage:
            'Synced from 9ance — updated $upserted call(s)'
            '${healed != null && healed != 0 ? ', healed $healed error(s)' : ''}'
            '${skipped != null && skipped != 0 ? ', skipped $skipped' : ''}.',
      ));
    } catch (e) {
      emit(state.copyWith(isActing: false, errorMessage: e.toString()));
    }
  }

  Future<void> _onClickToCallRequested(
    CrmLeadsClickToCallRequested event,
    Emitter<CrmLeadsState> emit,
  ) async {
    try {
      await _crmRepository.clickToCall(
        event.leadId,
        agentId: event.agentId,
        customerNumber: event.customerNumber,
      );
      emit(state.copyWith(actionSuccessMessage: 'Calling lead...'));
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  Future<void> _onColumnVisibilityToggled(
    CrmLeadsColumnVisibilityToggled event,
    Emitter<CrmLeadsState> emit,
  ) async {
    try {
      await _crmRepository.toggleColumnVisibility(event.columnId, event.isVisible);
      final cols = await _crmRepository.getColumns(
        module: 'PRE_SALES',
        campaignId: state.selectedCampaignId,
      );
      emit(state.copyWith(columns: cols));
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  Future<void> _onColumnsMerged(
    CrmLeadsColumnsMerged event,
    Emitter<CrmLeadsState> emit,
  ) async {
    emit(state.copyWith(isActing: true));
    try {
      final res = await _crmRepository.mergeColumns(
        campaignId: state.selectedCampaignId,
        sourceKey: event.sourceKey,
        targetKey: event.targetKey,
        targetLabel: event.targetLabel,
      );
      emit(state.copyWith(
        isActing: false,
        actionSuccessMessage: res['message']?.toString() ?? 'Columns merged successfully!',
      ));
      await _fetchData(
        emit,
        projectId: state.selectedProjectId,
        campaignId: state.selectedCampaignId,
      );
    } catch (e) {
      emit(state.copyWith(isActing: false, errorMessage: e.toString()));
    }
  }
}
