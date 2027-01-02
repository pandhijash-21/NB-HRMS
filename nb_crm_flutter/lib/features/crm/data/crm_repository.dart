import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../../core/network/dio_client.dart';
import '../../../core/realtime/app_event_bus.dart';
import '../domain/crm_models.dart';
import '../domain/hub_partner_model.dart';


class CrmRepository {
  final DioClient _dio;
  static final ValueNotifier<String> crmScopeNotifier = ValueNotifier<String>('NB_DEVELOPER');
  static final ValueNotifier<int> leadMutationNotifier = ValueNotifier<int>(0);

  static void notifyLeadMutated([String? leadId]) {
    leadMutationNotifier.value = leadMutationNotifier.value + 1;
    AppEventBus.instance.fireCrmLeadMutated(leadId ?? '', action: 'mutation');
  }

  CrmRepository({required DioClient dioClient}) : _dio = dioClient {
    _dio.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers['x-crm-scope'] = crmScopeNotifier.value;
          handler.next(options);
        },
      ),
    );
  }

  ValueNotifier<String> get scopeNotifier => crmScopeNotifier;
  String get scope => crmScopeNotifier.value;

  void setScope(String newScope) {
    final s = (newScope.toUpperCase() == 'NB_FINSERVE') ? 'NB_FINSERVE' : 'NB_DEVELOPER';
    if (crmScopeNotifier.value != s) {
      crmScopeNotifier.value = s;
    }
  }

  // ---------------------------------------------------------------------------
  // Projects
  // ---------------------------------------------------------------------------
  Future<List<CrmProject>> getProjects() async {
    return _dio.getEnvelope<List<CrmProject>>(
      'crm/projects',
      queryParameters: {'scope': crmScopeNotifier.value},
      parse: (raw) {
        if (raw is! List) return [];
        return raw
            .map((e) => CrmProject.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<CrmProject> createProject(Map<String, dynamic> data) async {
    return _dio.postEnvelope<CrmProject>(
      'crm/projects',
      data: data,
      parse: (raw) => CrmProject.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<CrmProject> updateProject(String id, Map<String, dynamic> data) async {
    return _dio.putEnvelope<CrmProject>(
      'crm/projects/$id',
      data: data,
      parse: (raw) => CrmProject.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<void> deleteProject(String id) async {
    await _dio.deleteEnvelope<void>(
      'crm/projects/$id',
      parse: (_) {},
    );
  }

  // ---------------------------------------------------------------------------
  // Campaigns
  // ---------------------------------------------------------------------------
  Future<List<CrmCampaign>> getCampaigns({
    String module = 'PRE_SALES',
    String? projectId,
  }) async {
    final query = <String, dynamic>{
      'module': module,
      'scope': crmScopeNotifier.value,
    };
    if (projectId != null && projectId.isNotEmpty) {
      query['projectId'] = projectId;
    }

    return _dio.getEnvelope<List<CrmCampaign>>(
      'crm/campaigns',
      queryParameters: query,
      parse: (raw) {
        if (raw is! List) return [];
        return raw
            .map((e) => CrmCampaign.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<CrmCampaign> createCampaign(Map<String, dynamic> data) async {
    return _dio.postEnvelope<CrmCampaign>(
      'crm/campaigns',
      data: data,
      parse: (raw) => CrmCampaign.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<CrmCampaign> updateCampaign(String id, Map<String, dynamic> data) async {
    return _dio.putEnvelope<CrmCampaign>(
      'crm/campaigns/$id',
      data: data,
      parse: (raw) => CrmCampaign.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<void> deleteCampaign(String id) async {
    await _dio.deleteEnvelope<void>(
      'crm/campaigns/$id',
      parse: (_) {},
    );
  }

  /// Campaign-wise lead counts per assignee (+ unallocated).
  Future<Map<String, dynamic>> getCampaignAllocation(String campaignId) async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'crm/campaigns/$campaignId/allocation',
      queryParameters: {'scope': crmScopeNotifier.value},
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  /// Fire a sample Meta/Google/Website payload at the campaign webhook and return the response.
  Future<Map<String, dynamic>> testCampaignWebhook(String campaignId) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/campaigns/$campaignId/test-webhook',
      data: const {},
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  // ---------------------------------------------------------------------------
  // Columns & Headers Management
  // ---------------------------------------------------------------------------
  Future<List<CrmColumnConfig>> getColumns({
    String module = 'PRE_SALES',
    String? campaignId,
  }) async {
    final query = <String, dynamic>{
      'module': module,
      'scope': crmScopeNotifier.value,
    };
    if (campaignId != null && campaignId.isNotEmpty) {
      query['campaignId'] = campaignId;
    }

    return _dio.getEnvelope<List<CrmColumnConfig>>(
      'crm/columns',
      queryParameters: query,
      parse: (raw) {
        if (raw is! List) return [];
        return raw
            .map((e) => CrmColumnConfig.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<CrmColumnConfig> createColumn(Map<String, dynamic> data) async {
    return _dio.postEnvelope<CrmColumnConfig>(
      'crm/columns',
      data: data,
      parse: (raw) => CrmColumnConfig.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<CrmColumnConfig> toggleColumnVisibility(String id, bool isVisibleInTable) async {
    return _dio.patchEnvelope<CrmColumnConfig>(
      'crm/columns/$id/visibility',
      data: {'isVisibleInTable': isVisibleInTable},
      parse: (raw) => CrmColumnConfig.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<Map<String, dynamic>> mergeColumns({
    String? campaignId,
    String module = 'PRE_SALES',
    required String sourceKey,
    required String targetKey,
    String? targetLabel,
  }) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/columns/merge',
      data: {
        if (campaignId != null) 'campaignId': campaignId,
        'module': module,
        'sourceKey': sourceKey,
        'targetKey': targetKey,
        if (targetLabel != null) 'targetLabel': targetLabel,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<CrmColumnConfig> updateColumn(String id, Map<String, dynamic> data) async {
    return _dio.putEnvelope<CrmColumnConfig>(
      'crm/columns/$id',
      data: data,
      parse: (raw) => CrmColumnConfig.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<void> deleteColumn(String id) async {
    await _dio.deleteEnvelope<void>(
      'crm/columns/$id',
      parse: (_) {},
    );
  }

  // ---------------------------------------------------------------------------
  // Leads
  // ---------------------------------------------------------------------------
  Future<List<CrmLead>> getLeads({
    String? projectId,
    String? campaignId,
    String? status,
    String? search,
    String? leadFlow,
    int? assignedToId,
    DateTime? fromDate,
    DateTime? toDate,
    int page = 1,
    int limit = 2000,
  }) async {
    // Fetch all pages until we have every lead (fixes silent truncate at 100).
    final pageSize = limit.clamp(1, 5000);
    final all = <CrmLead>[];
    var currentPage = page < 1 ? 1 : page;
    var total = 0;
    const maxPages = 200;

    while (currentPage <= maxPages) {
      final query = <String, dynamic>{
        'page': currentPage.toString(),
        'limit': pageSize.toString(),
        'scope': crmScopeNotifier.value,
      };
      if (projectId != null && projectId != 'ALL' && projectId.isNotEmpty) {
        query['projectId'] = projectId;
      }
      if (campaignId != null && campaignId != 'ALL' && campaignId.isNotEmpty) {
        query['campaignId'] = campaignId;
      }
      if (status != null && status != 'ALL') query['status'] = status;
      if (search != null && search.isNotEmpty) query['search'] = search;
      if (assignedToId != null) query['assignedToId'] = assignedToId.toString();
      if (leadFlow != null && leadFlow != 'ALL') query['leadFlow'] = leadFlow;
      if (fromDate != null) query['fromDate'] = fromDate.toIso8601String();
      if (toDate != null) query['toDate'] = toDate.toIso8601String();

      final batch = await _dio.getEnvelope<({List<CrmLead> items, int total})>(
        'crm/leads',
        queryParameters: query,
        parse: (raw) {
          if (raw is! Map) return (items: <CrmLead>[], total: 0);
          final itemsRaw = raw['items'];
          final items = itemsRaw is List
              ? itemsRaw
                  .map((e) => CrmLead.fromJson(Map<String, dynamic>.from(e as Map)))
                  .toList()
              : <CrmLead>[];
          final t = raw['total'];
          final totalCount = t is num ? t.toInt() : items.length;
          return (items: items, total: totalCount);
        },
      );

      all.addAll(batch.items);
      total = batch.total;
      if (batch.items.isEmpty || all.length >= total) break;
      currentPage += 1;
    }

    return all;
  }

  Future<({
    Map<String, dynamic> summary,
    List<CrmLead> items,
    int total,
    int page,
    int limit,
  })> getLeadMineData({
    String? search,
    String? status,
    String? binStatus,
    String? campaignId,
    String? leadSource,
    String? prospect,
    int? telecallerId,
    DateTime? fromDate,
    DateTime? toDate,
    int page = 1,
    int limit = 100,
  }) async {
    final query = <String, dynamic>{
      'page': page.toString(),
      'limit': limit.toString(),
      'scope': crmScopeNotifier.value,
    };
    if (search != null && search.trim().isNotEmpty) query['search'] = search.trim();
    if (status != null && status != 'ALL' && status.isNotEmpty) query['status'] = status;
    if (binStatus != null && binStatus != 'ALL' && binStatus.isNotEmpty) query['binStatus'] = binStatus;
    if (campaignId != null && campaignId != 'ALL' && campaignId.isNotEmpty) query['campaignId'] = campaignId;
    if (leadSource != null && leadSource != 'ALL' && leadSource.isNotEmpty) query['leadSource'] = leadSource;
    if (prospect != null && prospect != 'ALL' && prospect.isNotEmpty) query['prospect'] = prospect;
    if (telecallerId != null) query['telecallerId'] = telecallerId.toString();
    if (fromDate != null) query['fromDate'] = fromDate.toIso8601String();
    if (toDate != null) query['toDate'] = toDate.toIso8601String();

    return _dio.getEnvelope<({
      Map<String, dynamic> summary,
      List<CrmLead> items,
      int total,
      int page,
      int limit,
    })>(
      'crm/admin/lead-mine',
      queryParameters: query,
      parse: (raw) {
        if (raw is! Map) {
          return (summary: <String, dynamic>{}, items: <CrmLead>[], total: 0, page: 1, limit: limit);
        }
        final summaryRaw = raw['summary'] is Map ? Map<String, dynamic>.from(raw['summary'] as Map) : <String, dynamic>{};
        final itemsRaw = raw['items'];
        final items = itemsRaw is List
            ? itemsRaw
                .map((e) => CrmLead.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList()
            : <CrmLead>[];
        final totalCount = (raw['total'] as num?)?.toInt() ?? items.length;
        final resPage = (raw['page'] as num?)?.toInt() ?? page;
        final resLimit = (raw['limit'] as num?)?.toInt() ?? limit;
        return (
          summary: summaryRaw,
          items: items,
          total: totalCount,
          page: resPage,
          limit: resLimit,
        );
      },
    );
  }

  Future<CrmLead> getLeadById(String leadId) async {
    return _dio.getEnvelope<CrmLead>(
      'crm/leads/$leadId',
      parse: (raw) {
        if (raw is! Map) throw Exception('Lead not found');
        return CrmLead.fromJson(Map<String, dynamic>.from(raw as Map));
      },
    );
  }

  Future<Uint8List> exportLeadsExcel({
    String? projectId,
    String? campaignId,
    String? status,
    String? search,
    String? leadFlow,
    int? assignedToId,
    DateTime? fromDate,
    DateTime? toDate,
    bool includeFollowUps = false,
  }) async {
    final query = <String, dynamic>{
      'scope': crmScopeNotifier.value,
    };
    if (includeFollowUps) {
      query['includeFollowUps'] = 'true';
    }
    if (projectId != null && projectId != 'ALL' && projectId.isNotEmpty) {
      query['projectId'] = projectId;
    }
    if (campaignId != null && campaignId != 'ALL' && campaignId.isNotEmpty) {
      query['campaignId'] = campaignId;
    }
    if (status != null && status != 'ALL') query['status'] = status;
    if (search != null && search.isNotEmpty) query['search'] = search;
    if (assignedToId != null) query['assignedToId'] = assignedToId;
    if (leadFlow != null && leadFlow != 'ALL') query['leadFlow'] = leadFlow;
    if (fromDate != null) query['fromDate'] = fromDate.toIso8601String();
    if (toDate != null) query['toDate'] = toDate.toIso8601String();

    final response = await _dio.dio.get<List<int>>(
      'crm/leads/export-excel',
      queryParameters: query,
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data ?? []);
  }

  Future<CrmLead> createLead(Map<String, dynamic> data) async {
    return _dio.postEnvelope<CrmLead>(
      'crm/leads',
      data: data,
      parse: (raw) => CrmLead.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<Map<String, dynamic>> bulkMoveLeadsToBin(List<String> leadIds) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/leads/bulk-bin',
      data: {'ids': leadIds},
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<List<Map<String, dynamic>>> listExcelImportBatches({int limit = 20}) async {
    return _dio.getEnvelope<List<Map<String, dynamic>>>(
      'crm/leads/excel-import-batches',
      queryParameters: {'scope': crmScopeNotifier.value, 'limit': limit},
      parse: (raw) {
        if (raw is! List) return [];
        return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );
  }

  Future<Map<String, dynamic>> revertExcelImportBatch(String importBatchId) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/leads/excel-import-batches/revert',
      data: {
        'importBatchId': importBatchId,
        'scope': crmScopeNotifier.value,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> previewExcelImport(
    Uint8List fileBytes,
    String fileName, {
    String? campaignId,
    String? sheetName,
    String? allocatedHeader,
    String? assignedHeader,
  }) async {
    final map = <String, dynamic>{
      'file': MultipartFile.fromBytes(fileBytes, filename: fileName),
    };
    if (campaignId != null && campaignId.isNotEmpty) {
      map['campaignId'] = campaignId;
    }
    if (sheetName != null && sheetName.isNotEmpty) {
      map['sheetName'] = sheetName;
    }
    if (allocatedHeader != null && allocatedHeader.isNotEmpty) {
      map['allocatedHeader'] = allocatedHeader;
    }
    if (assignedHeader != null && assignedHeader.isNotEmpty) {
      map['assignedHeader'] = assignedHeader;
    }
    final formData = FormData.fromMap(map);
    final res = await _dio.dio.post<Map<String, dynamic>>(
      'crm/leads/import-excel/preview',
      data: formData,
    );
    if (res.data != null && res.data!['data'] is Map) {
      return Map<String, dynamic>.from(res.data!['data'] as Map);
    }
    return {};
  }

  Future<Map<String, dynamic>> importExcel(
    Uint8List fileBytes,
    String fileName, {
    String? campaignId,
    String? assignmentMode,
    int? telecallerId,
    List<int>? assignedTelecallerIds,
    bool skipDuplicates = true,
    String? sheetName,
    String? allocatedHeader,
    String? assignedHeader,
    List<String>? selectedHeaders,
    List<int>? excludedRowNumbers,
    List<int>? keepRowNumbers,
    List<int>? updateRowNumbers,
    bool scheduleFollowUps = true,
    List<Map<String, dynamic>>? customFollowUps,
  }) async {
    final map = <String, dynamic>{
      'file': MultipartFile.fromBytes(fileBytes, filename: fileName),
      'skipDuplicates': skipDuplicates,
      'scheduleFollowUps': scheduleFollowUps,
    };
    if (customFollowUps != null && customFollowUps.isNotEmpty) {
      map['customFollowUps'] = jsonEncode(customFollowUps);
    }
    if (campaignId != null && campaignId.isNotEmpty) {
      map['campaignId'] = campaignId;
    }
    if (sheetName != null && sheetName.isNotEmpty) {
      map['sheetName'] = sheetName;
    }
    if (allocatedHeader != null && allocatedHeader.isNotEmpty) {
      map['allocatedHeader'] = allocatedHeader;
    }
    if (assignedHeader != null && assignedHeader.isNotEmpty) {
      map['assignedHeader'] = assignedHeader;
    }
    if (selectedHeaders != null && selectedHeaders.isNotEmpty) {
      map['selectedHeaders'] = jsonEncode(selectedHeaders);
    }
    if (excludedRowNumbers != null && excludedRowNumbers.isNotEmpty) {
      map['excludedRowNumbers'] = jsonEncode(excludedRowNumbers);
    }
    if (keepRowNumbers != null && keepRowNumbers.isNotEmpty) {
      map['keepRowNumbers'] = jsonEncode(keepRowNumbers);
    }
    if (updateRowNumbers != null && updateRowNumbers.isNotEmpty) {
      map['updateRowNumbers'] = jsonEncode(updateRowNumbers);
    }
    if (assignmentMode != null && assignmentMode.isNotEmpty) {
      map['assignmentMode'] = assignmentMode;
    }
    if (telecallerId != null && telecallerId > 0) {
      map['telecallerId'] = telecallerId;
    }
    if (assignedTelecallerIds != null && assignedTelecallerIds.isNotEmpty) {
      map['assignedTelecallerIds'] = jsonEncode(assignedTelecallerIds);
    }

    final formData = FormData.fromMap(map);

    final res = await _dio.dio.post<Map<String, dynamic>>(
      'crm/leads/import-excel',
      data: formData,
    );

    notifyLeadMutated();

    if (res.data != null && res.data!['data'] is Map) {
      return Map<String, dynamic>.from(res.data!['data'] as Map);
    }
    return {'count': 0, 'message': 'Upload completed'};
  }

  Future<Map<String, dynamic>> checkPhone(String phone, {String? scope}) async {
    try {
      final query = <String, dynamic>{
        'phone': phone,
        if (scope != null && scope.isNotEmpty) 'scope': scope,
      };
      final res = await _dio.dio.get<Map<String, dynamic>>(
        'crm/leads/check-phone',
        queryParameters: query,
      );
      if (res.data != null && res.data!['data'] is Map) {
        return Map<String, dynamic>.from(res.data!['data'] as Map);
      }
    } catch (_) {}
    return {'exists': false};
  }

  Future<List<Map<String, dynamic>>> searchVisitorDeskMatches(String query) async {
    final q = query.trim();
    if (q.length < 2) return const [];
    try {
      final res = await _dio.dio.get<Map<String, dynamic>>(
        'crm/visitor-desk-matches',
        queryParameters: {'q': q},
      );
      final data = res.data?['data'];
      if (data is List) {
        return data
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<Map<String, dynamic>> mergeLeads({
    required String primaryLeadId,
    required String duplicateLeadId,
    String? remarks,
  }) async {
    final res = await _dio.dio.post<Map<String, dynamic>>(
      'crm/leads/merge',
      data: {
        'primaryLeadId': primaryLeadId,
        'duplicateLeadId': duplicateLeadId,
        if (remarks != null && remarks.isNotEmpty) 'remarks': remarks,
      },
    );
    notifyLeadMutated();
    if (res.data != null && res.data!['data'] is Map) {
      return Map<String, dynamic>.from(res.data!['data'] as Map);
    }
    return {'status': 'success'};
  }

  Future<Map<String, dynamic>> transferLead(
    String leadId, {
    required int targetTelecallerId,
    String? remarks,
  }) async {
    final res = await _dio.dio.post<Map<String, dynamic>>(
      'crm/leads/$leadId/transfer',
      data: {
        'targetTelecallerId': targetTelecallerId,
        if (remarks != null && remarks.isNotEmpty) 'remarks': remarks,
      },
    );
    notifyLeadMutated();
    if (res.data != null && res.data!['data'] is Map) {
      return Map<String, dynamic>.from(res.data!['data'] as Map);
    }
    return {'status': 'success'};
  }

  /// Transfer a customer lead to another registered NB Hub Channel Partner and record history.
  Future<Map<String, dynamic>> transferLeadToCp(
    String leadId, {
    required String toCpId,
    String? toCpName,
    String? remarks,
    String? source,
  }) async {
    final res = await _dio.dio.post<Map<String, dynamic>>(
      'crm/leads/$leadId/transfer-cp',
      data: {
        'toCpId': toCpId,
        if (toCpName != null && toCpName.isNotEmpty) 'toCpName': toCpName,
        if (remarks != null && remarks.isNotEmpty) 'remarks': remarks,
        if (source != null && source.isNotEmpty) 'source': source,
      },
    );
    notifyLeadMutated();
    if (res.data != null && res.data!['data'] is Map) {
      return Map<String, dynamic>.from(res.data!['data'] as Map);
    }
    return {'status': 'success'};
  }

  /// Admin-only: transfer many leads to one telecaller.
  Future<Map<String, dynamic>> bulkTransferLeads({
    required List<String> leadIds,
    required int targetTelecallerId,
    String? remarks,
  }) async {
    final res = await _dio.dio.post<Map<String, dynamic>>(
      'crm/leads/bulk-transfer',
      data: {
        'leadIds': leadIds,
        'targetTelecallerId': targetTelecallerId,
        if (remarks != null && remarks.isNotEmpty) 'remarks': remarks,
      },
    );
    notifyLeadMutated();
    if (res.data != null && res.data!['data'] is Map) {
      return Map<String, dynamic>.from(res.data!['data'] as Map);
    }
    return {'status': 'success'};
  }

  /// Admin-only: move selected leads to another campaign with audit trail and optional column sync.
  Future<Map<String, dynamic>> bulkMoveLeadsToCampaign({
    required List<String> leadIds,
    required String targetCampaignId,
    bool preserveAllocation = true,
    bool syncColumns = true,
    String? reason,
    String? remarks,
  }) async {
    final res = await _dio.dio.post<Map<String, dynamic>>(
      'crm/leads/bulk-move-campaign',
      data: {
        'leadIds': leadIds,
        'targetCampaignId': targetCampaignId,
        'preserveAllocation': preserveAllocation,
        'syncColumns': syncColumns,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
        if (remarks != null && remarks.trim().isNotEmpty) 'remarks': remarks.trim(),
      },
    );
    notifyLeadMutated();
    if (res.data != null && res.data!['data'] is Map) {
      return Map<String, dynamic>.from(res.data!['data'] as Map);
    }
    return {'status': 'success'};
  }

  Future<({int? employeeId, String? employeeName})> getCpDealsClosedBy() async {
    final res = await _dio.dio.get<Map<String, dynamic>>('crm/cp-deals-closed-by');
    final data = res.data?['data'];
    if (data is Map) {
      final rawId = data['employeeId'];
      final empId = rawId is num ? rawId.toInt() : int.tryParse(rawId?.toString() ?? '');
      final empName = data['employeeName']?.toString().trim();
      return (employeeId: empId, employeeName: (empName != null && empName.isNotEmpty) ? empName : null);
    }
    return (employeeId: null, employeeName: null);
  }

  Future<({int? employeeId, String? employeeName})> saveCpDealsClosedBy({
    int? employeeId,
    String? employeeName,
  }) async {
    final res = await _dio.dio.put<Map<String, dynamic>>(
      'crm/cp-deals-closed-by',
      data: {
        'employeeId': employeeId,
        if (employeeName != null) 'employeeName': employeeName,
      },
    );
    final data = res.data?['data'];
    if (data is Map) {
      final rawId = data['employeeId'];
      final empId = rawId is num ? rawId.toInt() : int.tryParse(rawId?.toString() ?? '');
      final empName = data['employeeName']?.toString().trim();
      return (employeeId: empId, employeeName: (empName != null && empName.isNotEmpty) ? empName : null);
    }
    return (employeeId: employeeId, employeeName: employeeName);
  }

  Future<CrmLead> updateLeadClosedBy(
    String leadId, {
    int? employeeId,
    String? closedByName,
    String? reason,
  }) async {
    final res = await _dio.dio.patch<Map<String, dynamic>>(
      'crm/leads/$leadId/closed-by',
      data: {
        if (employeeId != null) 'employeeId': employeeId,
        if (closedByName != null && closedByName.trim().isNotEmpty) 'closedByName': closedByName.trim(),
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    notifyLeadMutated();
    final data = res.data?['data'];
    if (data is Map) {
      return CrmLead.fromJson(Map<String, dynamic>.from(data));
    }
    throw Exception('Failed to update Closed By');
  }

  Future<CrmLead> updateLeadStatus(
    String leadId, {
    required String status,
    String? scheduledDate,
    String? scheduledTime,
    int? remindBeforeMinutes,
    bool includeRemindBefore = false,
    String? scheduledVisitAt,
    String? remarks,
    int? assignedToId,
    String? notInterestedReason,
    String? notInterestedRemark,
    String? prospect,
  }) async {
    final updated = await _dio.patchEnvelope<CrmLead>(
      'crm/leads/$leadId/status',
      data: {
        'status': status,
        if (scheduledDate != null) 'scheduledDate': scheduledDate,
        if (scheduledTime != null) 'scheduledTime': scheduledTime,
        if (includeRemindBefore || remindBeforeMinutes != null)
          'remindBeforeMinutes': remindBeforeMinutes,
        if (scheduledVisitAt != null) 'scheduledVisitAt': scheduledVisitAt,
        if (remarks != null) 'remarks': remarks,
        if (assignedToId != null) 'assignedToId': assignedToId,
        if (notInterestedReason != null) 'notInterestedReason': notInterestedReason,
        if (notInterestedRemark != null) 'notInterestedRemark': notInterestedRemark,
        if (prospect != null) 'prospect': prospect,
      },
      parse: (raw) => CrmLead.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
    notifyLeadMutated();
    return updated;
  }

  Future<CrmLead> updateLeadProspect(String leadId, String prospect, {String source = 'STATUS'}) async {
    final updated = await _dio.patchEnvelope<CrmLead>(
      'crm/leads/$leadId/prospect',
      data: {'prospect': prospect, 'source': source},
      parse: (raw) => CrmLead.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
    notifyLeadMutated();
    return updated;
  }

  Future<List<Map<String, dynamic>>> getLeadProspectHistory(String leadId) async {
    return _dio.getEnvelope<List<Map<String, dynamic>>>(
      'crm/leads/$leadId/prospect-history',
      parse: (raw) {
        if (raw is! List) return [];
        return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );
  }

  Future<List<CrmFollowUp>> getDueFollowUpReminders() async {
    return _dio.getEnvelope<List<CrmFollowUp>>(
      'crm/follow-ups/due-reminders',
      parse: (raw) => (raw is List ? raw : const [])
          .map((e) => CrmFollowUp.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }

  Future<void> snoozeFollowUp(String id, {int minutes = 10}) async {
    await _dio.patchEnvelope<dynamic>(
      'crm/follow-ups/$id/snooze',
      data: {'minutes': minutes},
      parse: (raw) => raw,
    );
    notifyLeadMutated();
  }

  Future<Map<String, dynamic>> visitorLookup(String phone) async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'crm/visitor-lookup',
      queryParameters: {'phone': phone},
      parse: (raw) => raw is Map ? Map<String, dynamic>.from(raw) : {'exists': false},
    );
  }

  Future<CrmLead> visitorCheckin(Map<String, dynamic> data) async {
    final res = await _dio.postEnvelope<CrmLead>(
      'crm/visitor-checkin',
      data: data,
      parse: (raw) => CrmLead.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
    notifyLeadMutated();
    return res;
  }

  Future<CrmLead> updateLead(String leadId, Map<String, dynamic> data) async {
    final res = await _dio.patchEnvelope<CrmLead>(
      'crm/leads/$leadId',
      data: data,
      parse: (raw) => CrmLead.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
    notifyLeadMutated();
    return res;
  }

  Future<void> moveToBin(String leadId) async {
    await _dio.deleteEnvelope<void>(
      'crm/leads/$leadId',
      parse: (_) {},
    );
    notifyLeadMutated();
  }

  Future<void> restoreFromBin(String leadId) async {
    await _dio.patchEnvelope<void>(
      'crm/leads/$leadId/restore',
      data: {},
      parse: (_) {},
    );
  }

  Future<Map<String, dynamic>> bulkRestoreFromBin(List<String> leadIds) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/bin/bulk-restore',
      data: {'leadIds': leadIds},
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<void> permanentlyDeleteFromBin(String leadId) async {
    await _dio.deleteEnvelope<void>(
      'crm/bin/$leadId',
      parse: (_) {},
    );
  }

  Future<Map<String, dynamic>> bulkPermanentlyDeleteFromBin(List<String> leadIds) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/bin/bulk-delete',
      data: {'leadIds': leadIds},
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<List<CrmLead>> getBinLeads({String module = 'PRE_SALES'}) async {
    return _dio.getEnvelope<List<CrmLead>>(
      'crm/bin',
      queryParameters: {'module': module},
      parse: (raw) {
        if (raw is! List) return [];
        return raw
            .map((e) => CrmLead.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Follow-ups
  // ---------------------------------------------------------------------------
  Future<List<CrmFollowUp>> getFollowUps({String? filter, String? leadId}) async {
    final now = DateTime.now();
    final localDate =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final query = <String, dynamic>{
      'scope': crmScopeNotifier.value,
      'date': localDate,
    };
    if (filter != null) query['filter'] = filter;
    if (leadId != null) query['leadId'] = leadId;

    return _dio.getEnvelope<List<CrmFollowUp>>(
      'crm/follow-ups',
      queryParameters: query.isEmpty ? null : query,
      parse: (raw) {
        if (raw is! List) return [];
        return raw
            .map((e) => CrmFollowUp.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<CrmFollowUp> scheduleFollowUp(Map<String, dynamic> data) async {
    return _dio.postEnvelope<CrmFollowUp>(
      'crm/follow-ups',
      data: data,
      parse: (raw) => CrmFollowUp.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<void> completeFollowUp(String id, {String? remarks}) async {
    await _dio.patchEnvelope<void>(
      'crm/follow-ups/$id/complete',
      data: {'remarks': remarks},
      parse: (_) {},
    );
  }

  // ---------------------------------------------------------------------------
  // Settings & Elision Telephony
  // ---------------------------------------------------------------------------
  Future<CrmSettings> getSettings() async {
    return _dio.getEnvelope<CrmSettings>(
      'crm/settings',
      queryParameters: {'scope': crmScopeNotifier.value},
      parse: (raw) => CrmSettings.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<CrmSettings> updateSettings(Map<String, dynamic> data) async {
    return _dio.putEnvelope<CrmSettings>(
      'crm/settings',
      data: data,
      parse: (raw) => CrmSettings.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<Map<String, dynamic>> reportTelecallerActivity(String status) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/telecallers/activity?scope=${crmScopeNotifier.value}',
      data: {'status': status, 'scope': crmScopeNotifier.value},
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<WaitingQueueStatus> getWaitingQueueStatus() async {
    return _dio.getEnvelope<WaitingQueueStatus>(
      'crm/waiting-queue/status',
      queryParameters: {'scope': crmScopeNotifier.value},
      parse: (raw) => WaitingQueueStatus.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<Map<String, dynamic>> dispatchWaitingQueue() async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/waiting-queue/dispatch?scope=${crmScopeNotifier.value}',
      data: {'scope': crmScopeNotifier.value},
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<CrmTelecallerTelephonyList> listTelecallerTelephony() async {
    return _dio.getEnvelope<CrmTelecallerTelephonyList>(
      'crm/telephony/telecallers',
      parse: (raw) => CrmTelecallerTelephonyList.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<CrmTelecallerTelephony> saveTelecallerTelephony(
    int employeeId,
    Map<String, dynamic> config,
  ) async {
    return _dio.putEnvelope<CrmTelecallerTelephony>(
      'crm/telephony/telecallers/$employeeId',
      data: config,
      parse: (raw) => CrmTelecallerTelephony.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<Map<String, dynamic>> clickToCall(
    String leadId, {
    String? agentId,
    String? customerNumber,
  }) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/telephony/click-to-call',
      data: {
        'leadId': leadId,
        if (agentId != null) 'agentId': agentId,
        if (customerNumber != null && customerNumber.isNotEmpty) 'customerNumber': customerNumber,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> testNineanceConnection() async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/telephony/test-connection',
      data: {},
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> activateNineance([Map<String, dynamic>? body]) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/telephony/activate',
      data: body ?? {},
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<List<Map<String, dynamic>>> listNineanceAgents() async {
    return _dio.getEnvelope<List<Map<String, dynamic>>>(
      'crm/telephony/agents',
      parse: (raw) {
        final map = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
        final list = map['agents'] ?? raw;
        if (list is! List) return [];
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );
  }

  Future<Map<String, dynamic>> createNineanceAgent({
    required String name,
    required String phone,
    String access = '2',
    String? sipPassword,
  }) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/telephony/agents',
      data: {
        'name': name,
        'phone': phone,
        'access': access,
        if (sipPassword != null && sipPassword.isNotEmpty) 'sip_password': sipPassword,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<void> deleteNineanceAgent(String agentId) async {
    await _dio.deleteEnvelope<void>(
      'crm/telephony/agents/$agentId',
      parse: (_) {},
    );
  }

  Future<List<Map<String, dynamic>>> syncNineanceAgents() async {
    return _dio.postEnvelope<List<Map<String, dynamic>>>(
      'crm/telephony/agents/sync',
      data: {},
      parse: (raw) {
        final map = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
        final list = map['agents'] ?? raw;
        if (list is! List) return [];
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );
  }

  Future<Map<String, dynamic>> assignNineanceAgent(
    String agentId, {
    int? employeeId,
    String? userId,
  }) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/telephony/agents/$agentId/assign',
      data: {
        if (employeeId != null) 'employee_id': employeeId,
        if (userId != null) 'user_id': userId,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> setNineanceAgentStatus(
    String agentId,
    String status, {
    String? breakType,
  }) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/telephony/agents/$agentId/status',
      data: {
        'status': status,
        if (breakType != null) 'break_type': breakType,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<List<Map<String, dynamic>>> listNineanceDids() async {
    return _dio.getEnvelope<List<Map<String, dynamic>>>(
      'crm/telephony/dids',
      parse: (raw) {
        final map = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
        final list = map['dids'] ?? raw;
        if (list is! List) return [];
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );
  }

  Future<List<Map<String, dynamic>>> syncNineanceDids() async {
    return _dio.postEnvelope<List<Map<String, dynamic>>>(
      'crm/telephony/dids/sync',
      data: {},
      parse: (raw) {
        final map = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
        final list = map['dids'] ?? raw;
        if (list is! List) return [];
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );
  }

  Future<Map<String, dynamic>> setNineanceDefaultDid(String didId) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/telephony/dids/$didId/set-default',
      data: {},
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> syncNineanceCalls() async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/telephony/calls/sync',
      data: {},
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> getNineanceDialerConfig() async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'crm/telephony/dialer-config',
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> getNineanceWsToken() async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'crm/telephony/ws-token',
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<dynamic> listNineanceLiveCalls() async {
    return _dio.getEnvelope<dynamic>(
      'crm/telephony/live-calls',
      parse: (raw) => raw,
    );
  }

  Future<Map<String, dynamic>> matchNineancePhone(String phone) async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'crm/telephony/match-phone',
      queryParameters: {'phone': phone},
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> addLeadComment(String leadId, String comment) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/leads/$leadId/comments',
      data: {'comment': comment.trim()},
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> dispositionNineanceCall(
    String callId, {
    required String disposition,
    String? notes,
    String? followUpAt,
  }) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/telephony/calls/$callId/disposition',
      data: {
        'disposition': disposition,
        if (notes != null) 'notes': notes,
        if (followUpAt != null) 'follow_up_at': followUpAt,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<dynamic> listNineanceCampaigns() async {
    return _dio.getEnvelope<dynamic>(
      'crm/telephony/campaigns',
      parse: (raw) => raw,
    );
  }

  Future<Map<String, dynamic>> createNineanceCampaign(Map<String, dynamic> body) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/telephony/campaigns',
      data: body,
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> startNineanceCampaign(String id) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/telephony/campaigns/$id/start',
      data: {},
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> stopNineanceCampaign(String id) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/telephony/campaigns/$id/stop',
      data: {},
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> nineanceCampaignReport(String id) async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'crm/telephony/campaigns/$id/report',
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<CrmKpiMetrics> getKpiMetrics({
    String? projectId,
    String? campaignId,
  }) async {
    final now = DateTime.now();
    final localDate =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final query = <String, dynamic>{
      'date': localDate,
    };
    if (projectId != null && projectId.isNotEmpty && projectId != 'ALL') {
      query['projectId'] = projectId;
    }
    if (campaignId != null && campaignId.isNotEmpty && campaignId != 'ALL') {
      query['campaignId'] = campaignId;
    }
    return _dio.getEnvelope<CrmKpiMetrics>(
      'crm/kpi',
      queryParameters: query.isEmpty ? null : query,
      parse: (raw) => CrmKpiMetrics.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<List<CrmCallLog>> getCallLogs({
    String? leadId,
    bool? hasRecording,
    String? search,
    String? dateFilter,
    String? startDate,
    String? endDate,
    String? callStatus,
    String? did,
    String? agent,
    int? limit,
  }) async {
    final query = <String, dynamic>{
      'scope': crmScopeNotifier.value,
    };
    if (leadId != null) query['leadId'] = leadId;
    if (hasRecording != null) query['hasRecording'] = hasRecording.toString();
    if (search != null && search.isNotEmpty) query['search'] = search;
    if (dateFilter != null && dateFilter.isNotEmpty) query['dateFilter'] = dateFilter;
    if (startDate != null) query['startDate'] = startDate;
    if (endDate != null) query['endDate'] = endDate;
    if (callStatus != null && callStatus != 'ALL') query['callStatus'] = callStatus;
    if (did != null && did != 'ALL') query['did'] = did;
    if (agent != null && agent.isNotEmpty && agent != 'ALL') query['agent'] = agent;
    if (limit != null) query['limit'] = limit.toString();

    return _dio.getEnvelope<List<CrmCallLog>>(
      'crm/telephony/call-logs',
      queryParameters: query.isEmpty ? null : query,
      parse: (raw) {
        if (raw is! List) return [];
        return raw
            .map((e) => CrmCallLog.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<Map<String, dynamic>> syncCallsFromNineance({int pageSize = 100}) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/telephony/calls/sync',
      data: {'page_size': pageSize},
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  /// Download call audio via CRM proxy (authenticated). Prefer this over UrlSource.
  Future<Uint8List> downloadCallRecordingAudio(String logId) async {
    // Try authenticated CRM route first, then public stream path
    try {
      final response = await _dio.dio.get<List<int>>(
        'crm/telephony/recordings/$logId/audio',
        options: Options(
          responseType: ResponseType.bytes,
          followRedirects: true,
          validateStatus: (s) => s != null && s >= 200 && s < 400,
        ),
      );
      final bytes = Uint8List.fromList(response.data ?? []);
      if (bytes.isNotEmpty) return bytes;
    } catch (_) {}

    final response = await _dio.dio.get<List<int>>(
      'crm-public/telephony/recordings/$logId/audio',
      options: Options(
        responseType: ResponseType.bytes,
        followRedirects: true,
        validateStatus: (s) => s != null && s >= 200 && s < 400,
      ),
    );
    return Uint8List.fromList(response.data ?? []);
  }

  Future<CrmCallLog> updateCallLog(
    String id, {
    String? recordingUrl,
    int? duration,
    String? callStatus,
  }) async {
    final body = <String, dynamic>{};
    if (recordingUrl != null) body['recordingUrl'] = recordingUrl;
    if (duration != null) body['duration'] = duration;
    if (callStatus != null) body['callStatus'] = callStatus;

    return _dio.patchEnvelope<CrmCallLog>(
      'crm/telephony/call-logs/$id',
      data: body,
      parse: (raw) => CrmCallLog.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  // ---------------------------------------------------------------------------
  // HRMS Employee Lookup for Sales Assignment
  // ---------------------------------------------------------------------------
  Future<List<CrmSalesUser>> getHrmsEmployees() async {
    return _dio.getEnvelope<List<CrmSalesUser>>(
      'crm/sales-users',
      parse: (raw) {
        if (raw is! List) return [];
        return raw
            .map((e) => CrmSalesUser.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  // ---------------------------------------------------------------------------
  // WhatsApp Automation API
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> getSmsConfig() async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'crm/sms/config',
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> updateSmsConfig(Map<String, dynamic> config) async {
    return _dio.putEnvelope<Map<String, dynamic>>(
      'crm/sms/config',
      data: config,
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> getSmsUsage() async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'crm/sms/usage',
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> sendTestSms({
    required String phone,
    required String message,
    String? templateId,
  }) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/sms/test',
      data: {
        'phone': phone.trim(),
        'message': message.trim(),
        if (templateId != null && templateId.trim().isNotEmpty) 'templateId': templateId.trim(),
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<CrmWhatsappConfig> getWhatsappConfig() async {
    return _dio.getEnvelope<CrmWhatsappConfig>(
      'crm/whatsapp/config',
      parse: (raw) => CrmWhatsappConfig.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<CrmWhatsappConfig> updateWhatsappConfig(Map<String, dynamic> config) async {
    return _dio.putEnvelope<CrmWhatsappConfig>(
      'crm/whatsapp/config',
      data: config,
      parse: (raw) => CrmWhatsappConfig.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<Map<String, dynamic>> testWhatsappConnection() async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/whatsapp/test-connection',
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> syncWhatsappTemplates() async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/whatsapp/sync-templates',
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<List<BotbizTemplateModel>> getWhatsappTemplates() async {
    return _dio.getEnvelope<List<BotbizTemplateModel>>(
      'crm/whatsapp/templates',
      parse: (raw) {
        if (raw is! Map) return [];
        final list = raw['templates'];
        if (list is! List) return [];
        return list
            .map((e) => BotbizTemplateModel.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<Map<String, dynamic>> checkWhatsappTemplateStatus(String templateId) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/whatsapp/template-status/$templateId',
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> retryWhatsappLog(String logId) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/whatsapp/retry/$logId',
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> testWhatsapp(String phone, [String? message, String? templateId]) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/whatsapp/test',
      data: {
        'phone': phone,
        if (message != null) 'message': message,
        if (templateId != null) 'templateId': templateId,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<List<CrmWhatsappLogItem>> getWhatsappLogs([int limit = 50]) async {
    return _dio.getEnvelope<List<CrmWhatsappLogItem>>(
      'crm/whatsapp/logs',
      queryParameters: {'limit': limit},
      parse: (raw) {
        if (raw is! List) return [];
        return raw
            .map((e) => CrmWhatsappLogItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<Map<String, dynamic>> sendLeadWhatsapp(
    String leadId, {
    String? phone,
    String? event,
    String? message,
    String? mediaUrl,
    String? headerMediaUrl,
    String? headerText,
    String? templateId,
    String? templateName,
    String? templateEndpoint,
    Map<String, String>? variables,
  }) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/leads/$leadId/whatsapp',
      data: {
        if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
        if (event != null) 'event': event,
        if (message != null) 'message': message,
        if (mediaUrl != null) 'mediaUrl': mediaUrl,
        if (headerMediaUrl != null) 'headerMediaUrl': headerMediaUrl,
        if (headerText != null) 'headerText': headerText,
        if (templateId != null) 'templateId': templateId,
        if (templateName != null) 'templateName': templateName,
        if (templateEndpoint != null) 'templateEndpoint': templateEndpoint,
        if (variables != null) 'variables': variables,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  // ---------------------------------------------------------------------------
  // Virtual Building Elevation & Inventory
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> getVirtualBuilding({
    required String projectId,
    required String towerId,
  }) async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'crm/virtual-building',
      queryParameters: {
        'projectId': projectId,
        'towerId': towerId,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> updateVirtualBuildingUnit(Map<String, dynamic> data) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/virtual-building/unit-action',
      data: data,
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  // ---------------------------------------------------------------------------
  // Finserve Application Form & Client Portal
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> updateLeadApplicationDetails(
    String leadId,
    Map<String, dynamic> data,
  ) async {
    return _dio.putEnvelope<Map<String, dynamic>>(
      'crm/leads/$leadId/application-details',
      data: data,
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> generateClientPortalLink(String leadId) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/leads/$leadId/portal-link',
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> uploadLeadDoc(
    String leadId, {
    required String docTypeId,
    required String docName,
    required List<int> bytes,
    required String filename,
  }) async {
    final formData = FormData.fromMap({
      'docTypeId': docTypeId,
      'docName': docName,
      'document': MultipartFile.fromBytes(bytes, filename: filename),
    });
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/leads/$leadId/upload-doc',
      data: formData,
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  /// Record a post-sales ledger payment against a unit installment or charge line.
  Future<Map<String, dynamic>> recordPaymentEntry(
    String leadId, {
    int? installmentSeq,
    required double amount,
    required String mode,
    String category = 'UNIT',
    String? chargeKey,
    String? reference,
    String? note,
    String? proofUrl,
    String? proofFileName,
    String? paidAt,
  }) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/leads/$leadId/payment-entries',
      data: {
        'category': category,
        if (installmentSeq != null) 'installmentSeq': installmentSeq,
        if (chargeKey != null && chargeKey.isNotEmpty) 'chargeKey': chargeKey,
        'amount': amount,
        'mode': mode,
        if (reference != null && reference.isNotEmpty) 'reference': reference,
        if (note != null && note.isNotEmpty) 'note': note,
        if (proofUrl != null && proofUrl.isNotEmpty) 'proofUrl': proofUrl,
        if (proofFileName != null && proofFileName.isNotEmpty) 'proofFileName': proofFileName,
        if (paidAt != null && paidAt.isNotEmpty) 'paidAt': paidAt,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  /// Download the booking application form PDF for a finalized booking.
  Future<Uint8List> downloadBookingFormPdf(String leadId) async {
    final response = await _dio.dio.get<List<int>>(
      'crm/leads/$leadId/booking-form.pdf',
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data ?? const []);
  }

  // ---------------------------------------------------------------------------
  // Finserve Bank Processing, Post-Sanction & Disbursement Pipeline
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> updateFinservePipeline(
    String leadId,
    Map<String, dynamic> data,
  ) async {
    return _dio.putEnvelope<Map<String, dynamic>>(
      'crm/leads/$leadId/finserve-pipeline',
      data: data,
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> addBankQuery(
    String leadId, {
    required String query,
    required String required,
    String? stage,
  }) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/leads/$leadId/bank-queries',
      data: {
        'query': query,
        'required': required,
        if (stage != null) 'stage': stage,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> resolveBankQuery(
    String leadId,
    String queryId, {
    String? resolutionNotes,
  }) async {
    return _dio.patchEnvelope<Map<String, dynamic>>(
      'crm/leads/$leadId/bank-queries/$queryId/resolve',
      data: {
        if (resolutionNotes != null) 'resolutionNotes': resolutionNotes,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> wipeRealEstatePreSalesData() async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/admin/wipe-real-estate-presales',
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  // ---------------------------------------------------------------------------
  // NB Hub Partners Integration
  // ---------------------------------------------------------------------------
  Future<List<HubPartner>> getHubPartners({String? role, String? status, String? search}) async {
    return _dio.getEnvelope<List<HubPartner>>(
      'crm/partners',
      queryParameters: {
        if (role != null && role.isNotEmpty && role != 'ALL') 'role': role,
        if (status != null && status.isNotEmpty && status != 'ALL') 'status': status,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
      parse: (raw) {
        if (raw is! List) return [];
        return raw
            .map((e) => HubPartner.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<HubPartner?> getHubPartnerProfile(String identifier) async {
    return _dio.getEnvelope<HubPartner?>(
      'crm/partners/profile/${Uri.encodeComponent(identifier)}',
      parse: (raw) {
        if (raw == null) return null;
        if (raw is Map) {
          final m = Map<String, dynamic>.from(raw);
          return HubPartner.fromJson(m);
        }
        return null;
      },
    );
  }

  Future<HubPartner> createHubPartner(Map<String, dynamic> data) async {
    return _dio.postEnvelope<HubPartner>(
      'crm/partners',
      data: data,
      parse: (raw) => HubPartner.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<HubPartner> updateHubPartner(String id, Map<String, dynamic> data) async {
    return _dio.putEnvelope<HubPartner>(
      'crm/partners/${Uri.encodeComponent(id)}',
      data: data,
      parse: (raw) => HubPartner.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<Map<String, dynamic>> updatePartnerCommission(
    String partnerId, {
    double? commissionRate,
    String? commissionNotes,
    String? email,
    String? phone,
    String? companyOrFirmName,
    String? contactPersonName,
  }) async {
    return _dio.patchEnvelope<Map<String, dynamic>>(
      'crm/partners/$partnerId/commission',
      data: {
        'commissionRate': commissionRate,
        if (commissionNotes != null) 'commissionNotes': commissionNotes,
        if (email != null) 'email': email,
        if (phone != null) 'phone': phone,
        if (companyOrFirmName != null) 'companyOrFirmName': companyOrFirmName,
        if (contactPersonName != null) 'contactPersonName': contactPersonName,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> getMySalesCommissions() async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'crm/commissions/my',
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<List<Map<String, dynamic>>> listEmployeeSalesCommissions() async {
    return _dio.getEnvelope<List<Map<String, dynamic>>>(
      'crm/commissions/employees',
      parse: (raw) {
        if (raw is! List) return [];
        return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );
  }

  Future<Map<String, dynamic>> updateEmployeeSalesCommission(
    int employeeId, {
    required double commissionRate,
    String? notes,
  }) async {
    return _dio.putEnvelope<Map<String, dynamic>>(
      'crm/commissions/employees/$employeeId',
      data: {
        'commissionRate': commissionRate,
        if (notes != null) 'notes': notes,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<List<Map<String, dynamic>>> listDealCommissions({
    String? beneficiaryType,
    String? status,
  }) async {
    return _dio.getEnvelope<List<Map<String, dynamic>>>(
      'crm/commissions/deals',
      queryParameters: {
        if (beneficiaryType != null && beneficiaryType != 'ALL') 'beneficiaryType': beneficiaryType,
        if (status != null && status != 'ALL') 'status': status,
      },
      parse: (raw) {
        if (raw is! List) return [];
        return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );
  }

  Future<Map<String, dynamic>> decideDealCommission(
    String id, {
    required String action,
    double? dealAmount,
    double? commissionRate,
    double? commissionAmount,
    String? rejectionReason,
    String? remarks,
  }) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/commissions/deals/$id/decision',
      data: {
        'action': action,
        if (dealAmount != null) 'dealAmount': dealAmount,
        if (commissionRate != null) 'commissionRate': commissionRate,
        if (commissionAmount != null) 'commissionAmount': commissionAmount,
        if (rejectionReason != null) 'rejectionReason': rejectionReason,
        if (remarks != null) 'remarks': remarks,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<bool> deleteHubPartner(String id) async {
    return _dio.deleteEnvelope<bool>(
      'crm/partners/${Uri.encodeComponent(id)}',
      parse: (raw) {
        if (raw is Map && raw['success'] == true) return true;
        return true;
      },
    );
  }

  Future<Map<String, dynamic>> bulkDeleteHubPartners(List<String> ids) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'crm/partners/bulk-delete',
      data: {'ids': ids},
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<CrmLead> markLeadUnique(String leadId) async {
    return _dio.postEnvelope<CrmLead>(
      'crm/leads/$leadId/mark-unique',
      data: const {},
      parse: (raw) => CrmLead.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<List<Map<String, dynamic>>> getHubHierarchy({
    String? scope,
    String? search,
  }) async {
    return _dio.getEnvelope<List<Map<String, dynamic>>>(
      'crm/partners/hierarchy',
      queryParameters: {
        if (scope != null && scope.isNotEmpty && scope != 'ALL') 'scope': scope,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
      parse: (raw) {
        if (raw is! List) return [];
        return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );
  }

  Future<Map<String, dynamic>?> getMyHubDashboard({String? search}) async {
    return _dio.getEnvelope<Map<String, dynamic>?>(
      'crm/partners/my-dashboard',
      queryParameters: {
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
      parse: (raw) {
        if (raw is Map) return Map<String, dynamic>.from(raw);
        if (raw is List && raw.isNotEmpty && raw.first is Map) {
          return Map<String, dynamic>.from(raw.first as Map);
        }
        return null;
      },
    );
  }

  Future<List<Map<String, dynamic>>> getHubTrash() async {
    return _dio.getEnvelope<List<Map<String, dynamic>>>(
      'crm/partners/trash',
      parse: (raw) {
        if (raw is! List) return [];
        return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );
  }

  /// Parse employee codes for Hub admins (preserve leading zeros; reject UUIDs).
  static List<String> _parseEmployeeCodes(dynamic raw) {
    if (raw is! List) return <String>[];
    final out = <String>{};
    for (final e in raw) {
      final s = '$e'.trim();
      if (s.isEmpty) continue;
      if (RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
        caseSensitive: false,
      ).hasMatch(s)) {
        continue;
      }
      if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(s)) continue;
      out.add(s);
    }
    return out.toList();
  }

  /// Whether the signed-in user is an NB Hub Partner Admin (CP/CA/DSA/Member).
  Future<bool> getHubAdminStatus() async {
    return _dio.getEnvelope<bool>(
      'crm/hub-admin-status',
      parse: (raw) {
        final m = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
        return m['isHubPartnerAdmin'] == true;
      },
    );
  }

  /// Employees granted NB Hub admin access (keyed by employee_code).
  Future<({List<String> employeeCodes, List<Map<String, dynamic>> admins})> getHubAdmins() async {
    return _dio.getEnvelope(
      'crm/partners/admins',
      parse: (raw) {
        final m = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
        final codes = _parseEmployeeCodes(m['employeeCodes'] ?? m['employee_codes']);
        final admins = (m['admins'] is List)
            ? (m['admins'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList()
            : <Map<String, dynamic>>[];
        return (employeeCodes: codes, admins: admins);
      },
    );
  }

  Future<({List<String> employeeCodes, List<Map<String, dynamic>> admins})> setHubAdmins(
    List<String> employeeCodes, {
    List<String>? profiles,
    List<Map<String, dynamic>>? admins,
  }) async {
    final normalizedProfiles = (profiles ?? const <String>[])
        .map((p) => p.trim().toUpperCase())
        .where((p) => p == 'CP' || p == 'CA' || p == 'DSA' || p == 'MEMBER')
        .toSet()
        .toList();
    return _dio.putEnvelope(
      'crm/partners/admins',
      // employee_code only — never employees.id / Hub admin UUID row ids
      data: {
        'employeeCodes': employeeCodes,
        'employee_codes': employeeCodes,
        if (normalizedProfiles.isNotEmpty) 'profiles': normalizedProfiles,
        if (admins != null && admins.isNotEmpty) 'admins': admins,
      },
      parse: (raw) {
        final m = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
        final codes = _parseEmployeeCodes(m['employeeCodes'] ?? m['employee_codes']);
        final adminRows = (m['admins'] is List)
            ? (m['admins'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList()
            : <Map<String, dynamic>>[];
        return (employeeCodes: codes, admins: adminRows);
      },
    );
  }

  Future<int> getNewCpLimit() async {
    return _dio.getEnvelope<int>(
      'crm/partners/new-cp-limit',
      parse: (raw) {
        if (raw is Map) {
          final v = int.tryParse('${raw['limit'] ?? ''}');
          if (v != null && v >= 1 && v <= 500) return v;
        }
        return 10;
      },
    );
  }

  Future<int> setNewCpLimit(int limit) async {
    return _dio.putEnvelope<int>(
      'crm/partners/new-cp-limit',
      data: {'limit': limit},
      parse: (raw) {
        if (raw is Map) {
          final v = int.tryParse('${raw['limit'] ?? ''}');
          if (v != null && v >= 1 && v <= 500) return v;
        }
        return limit;
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Ops Health (admin / ITADMIN)
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>> getOpsDashboard() async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'ops/dashboard',
      queryParameters: {'scope': crmScopeNotifier.value},
      parse: (raw) {
        if (raw is Map) return Map<String, dynamic>.from(raw);
        return <String, dynamic>{};
      },
    );
  }

  Future<Map<String, dynamic>> createOpsBackup() async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'ops/backups',
      data: const {},
      parse: (raw) {
        if (raw is Map) return Map<String, dynamic>.from(raw);
        return <String, dynamic>{};
      },
    );
  }

  Future<List<Map<String, dynamic>>> listOpsLiveLogs({int limit = 100}) async {
    return _dio.getEnvelope<List<Map<String, dynamic>>>(
      'ops/live-logs',
      queryParameters: {'limit': limit.toString()},
      parse: (raw) {
        if (raw is! List) return [];
        return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );
  }

  /// IT/admin-only: verify printed PO Doc control seal.
  Future<Map<String, dynamic>> verifyPoDocSeal({
    required String poNumber,
    required String controlCode,
  }) {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'ops/verify-po-doc-seal',
      data: {
        'poNumber': poNumber,
        'controlCode': controlCode,
      },
      parse: (raw) {
        if (raw is Map) return Map<String, dynamic>.from(raw);
        return <String, dynamic>{};
      },
    );
  }
}


