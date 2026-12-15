import 'dart:convert';
import 'package:intl/intl.dart';

class CrmProject {
  final String id;
  final String name;
  final String code;
  final String? description;
  final String? location;
  final DateTime? startDate;
  final bool isActive;
  final int campaignCount;
  final List<CrmCampaign> campaigns;

  const CrmProject({
    required this.id,
    required this.name,
    required this.code,
    this.description,
    this.location,
    this.startDate,
    this.isActive = true,
    this.campaignCount = 0,
    this.campaigns = const [],
  });

  factory CrmProject.fromJson(Map<String, dynamic> json) {
    var rawCampaigns = json['campaigns'] as List<dynamic>?;
    return CrmProject(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      code: json['code'] as String? ?? '',
      description: json['description'] as String?,
      location: json['location'] as String?,
      startDate: json['startDate'] != null
          ? DateTime.tryParse(json['startDate'].toString())?.toLocal()
          : null,
      isActive: json['isActive'] as bool? ?? true,
      campaignCount: (json['_count']?['campaigns'] as num?)?.toInt() ?? (rawCampaigns?.length ?? 0),
      campaigns: rawCampaigns != null
          ? rawCampaigns.map((c) => CrmCampaign.fromJson(Map<String, dynamic>.from(c as Map))).toList()
          : [],
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'code': code,
        'description': description,
        'location': location,
        'startDate': startDate?.toIso8601String(),
        'isActive': isActive,
      };
}

class CrmCampaign {
  final String id;
  final String? projectId;
  final String? projectName;
  final String name;
  final String code;
  final String? adId;
  /// META | GOOGLE | WEBHOOK
  final String platform;
  final String? webhookToken;
  final String? description;
  final DateTime? startDate;
  final String module;
  final bool isActive;
  final int columnsCount;
  /// Active (non-bin) leads — matches Pre-Sales list.
  final int leadsCount;
  final int activeLeadsCount;
  final int binLeadsCount;
  /// Active + bin — does not shrink when leads move to Bin.
  final int totalLeadsCount;
  final List<int> assignedTelecallerIds;
  final String assignmentMode;

  const CrmCampaign({
    required this.id,
    this.projectId,
    this.projectName,
    required this.name,
    required this.code,
    this.adId,
    this.platform = 'WEBHOOK',
    this.webhookToken,
    this.description,
    this.startDate,
    this.module = 'PRE_SALES',
    this.isActive = true,
    this.columnsCount = 0,
    this.leadsCount = 0,
    this.activeLeadsCount = 0,
    this.binLeadsCount = 0,
    this.totalLeadsCount = 0,
    this.assignedTelecallerIds = const [],
    this.assignmentMode = 'ROUND_ROBIN',
  });

  String get webhookUrl {
    if (webhookToken == null || webhookToken!.isEmpty) return '';
    // crm-public is VPN-exempt for Meta / Google / n8n cloud hosts
    return 'https://crm.nbsince1946.com/api/crm-public/campaigns/$webhookToken/webhook';
  }

  String get platformLabel {
    switch (platform.toUpperCase()) {
      case 'META':
        return 'Meta Ads';
      case 'GOOGLE':
        return 'Google Ads';
      default:
        return 'Website / Other';
    }
  }

  factory CrmCampaign.fromJson(Map<String, dynamic> json) {
    return CrmCampaign(
      id: json['id'] as String? ?? '',
      projectId: json['projectId'] as String?,
      projectName: json['projectName'] as String?,
      name: json['name'] as String? ?? '',
      code: json['code'] as String? ?? '',
      adId: json['adId'] as String?,
      platform: (json['platform'] as String?)?.toUpperCase() ?? 'WEBHOOK',
      webhookToken: json['webhookToken'] as String?,
      description: json['description'] as String?,
      startDate: json['startDate'] != null
          ? DateTime.tryParse(json['startDate'].toString())?.toLocal()
          : null,
      module: json['module'] as String? ?? 'PRE_SALES',
      isActive: json['isActive'] as bool? ?? true,
      columnsCount: (json['columnsCount'] as num?)?.toInt() ??
          ((json['_count'] is Map ? (json['_count'] as Map)['columns'] : null) as num?)?.toInt() ??
          0,
      leadsCount: (json['leadsCount'] as num?)?.toInt() ??
          ((json['_count'] is Map ? (json['_count'] as Map)['leads'] : null) as num?)?.toInt() ??
          0,
      activeLeadsCount: (json['activeLeadsCount'] as num?)?.toInt() ??
          (json['leadsCount'] as num?)?.toInt() ??
          ((json['_count'] is Map ? (json['_count'] as Map)['leads'] : null) as num?)?.toInt() ??
          0,
      binLeadsCount: (json['binLeadsCount'] as num?)?.toInt() ?? 0,
      totalLeadsCount: (json['totalLeadsCount'] as num?)?.toInt() ??
          (((json['activeLeadsCount'] as num?)?.toInt() ??
                  (json['leadsCount'] as num?)?.toInt() ??
                  0) +
              ((json['binLeadsCount'] as num?)?.toInt() ?? 0)),
      assignedTelecallerIds: (json['assignedTelecallerIds'] as List?)
              ?.map((e) => (e as num).toInt())
              .toList() ??
          const [],
      assignmentMode: json['assignmentMode'] as String? ?? 'ROUND_ROBIN',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'projectId': projectId,
        'name': name,
        'code': code,
        'adId': adId,
        'platform': platform,
        'webhookToken': webhookToken,
        'description': description,
        'startDate': startDate?.toIso8601String(),
        'module': module,
        'isActive': isActive,
        'assignedTelecallerIds': assignedTelecallerIds,
        'assignmentMode': assignmentMode,
      };
}

class CrmColumnConfig {
  final String id;
  final String module;
  final String? campaignId;
  final String columnKey;
  final String label;
  final String dataType;
  final List<String> options;
  final bool isRequired;
  final bool isSystem;
  final bool isVisibleInTable;
  final int displayOrder;
  final bool isActive;

  const CrmColumnConfig({
    required this.id,
    required this.module,
    this.campaignId,
    required this.columnKey,
    required this.label,
    required this.dataType,
    required this.options,
    required this.isRequired,
    required this.isSystem,
    this.isVisibleInTable = true,
    required this.displayOrder,
    required this.isActive,
  });

  factory CrmColumnConfig.fromJson(Map<String, dynamic> json) {
    return CrmColumnConfig(
      id: json['id'] as String? ?? '',
      module: json['module'] as String? ?? 'PRE_SALES',
      campaignId: json['campaignId'] as String?,
      columnKey: json['columnKey'] as String? ?? '',
      label: json['label'] as String? ?? '',
      dataType: json['dataType'] as String? ?? 'TEXT',
      options: (json['options'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      isRequired: json['isRequired'] as bool? ?? false,
      isSystem: json['isSystem'] as bool? ?? false,
      isVisibleInTable: json['isVisibleInTable'] as bool? ?? true,
      displayOrder: (json['displayOrder'] as num?)?.toInt() ?? 0,
      isActive: json['isActive'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'module': module,
        'campaignId': campaignId,
        'columnKey': columnKey,
        'label': label,
        'dataType': dataType,
        'options': options,
        'isRequired': isRequired,
        'isSystem': isSystem,
        'isVisibleInTable': isVisibleInTable,
        'displayOrder': displayOrder,
        'isActive': isActive,
      };
}

enum CrmStatus {
  notStarted,
  assigned,
  cnr,
  scheduledVisit,
  notInterested,
  siteVisitDone,
  followUp,
  interested,
  proposalSent,
  bookingConfirmed,
  rejected;

  String get backendValue {
    switch (this) {
      case CrmStatus.notStarted:
        return 'NOT_STARTED';
      case CrmStatus.assigned:
        return 'ASSIGNED';
      case CrmStatus.cnr:
        return 'CNR';
      case CrmStatus.scheduledVisit:
        return 'SCHEDULED_VISIT';
      case CrmStatus.notInterested:
        return 'NOT_INTERESTED';
      case CrmStatus.siteVisitDone:
        return 'SITE_VISIT_DONE';
      case CrmStatus.followUp:
        return 'FOLLOW_UP';
      case CrmStatus.interested:
        return 'INTERESTED';
      case CrmStatus.proposalSent:
        return 'PROPOSAL_SENT';
      case CrmStatus.bookingConfirmed:
        return 'BOOKING_CONFIRMED';
      case CrmStatus.rejected:
        return 'REJECTED';
    }
  }

  String get displayName {
    switch (this) {
      case CrmStatus.notStarted:
        return 'Not started';
      case CrmStatus.assigned:
        return 'Assigned';
      case CrmStatus.cnr:
        return 'CNR (Call Not received)';
      case CrmStatus.scheduledVisit:
        return 'Visit Scheduled';
      case CrmStatus.notInterested:
        return 'Not Interested';
      case CrmStatus.siteVisitDone:
        return 'Visit Done';
      case CrmStatus.followUp:
        return 'Follow Up';
      case CrmStatus.interested:
        return 'Interested';
      case CrmStatus.proposalSent:
        return 'Proposal Sent';
      case CrmStatus.bookingConfirmed:
        return 'Booking Confirmed';
      case CrmStatus.rejected:
        return 'Rejected';
    }
  }

  static CrmStatus fromString(String? val) {
    switch (val?.toUpperCase()) {
      case 'ASSIGNED':
        return CrmStatus.assigned;
      case 'CNR':
        return CrmStatus.cnr;
      case 'SCHEDULED_VISIT':
        return CrmStatus.scheduledVisit;
      case 'SITE_VISIT_DONE':
        return CrmStatus.siteVisitDone;
      case 'FOLLOW_UP':
        return CrmStatus.followUp;
      case 'INTERESTED':
        return CrmStatus.interested;
      case 'PROPOSAL_SENT':
        return CrmStatus.proposalSent;
      case 'BOOKING_CONFIRMED':
        return CrmStatus.bookingConfirmed;
      case 'REJECTED':
        return CrmStatus.rejected;
      case 'NOT_INTERESTED':
        return CrmStatus.notInterested;
      case 'NOT_STARTED':
      default:
        return CrmStatus.notStarted;
    }
  }
}

class CrmLead {
  final String id;
  final String scope;
  final String? campaignId;
  final String? campaignName;
  final String phone;
  final String name;
  final CrmStatus status;
  final Map<String, dynamic> customFields;
  final int? assignedToId;
  final String? assignedToName;
  final int? telecallerId;
  final String? telecallerName;
  final DateTime? lastCallAt;
  final DateTime? notInterestedAt;
  final String? notInterestedReason;
  final String? notInterestedRemark;
  final DateTime? scheduledVisitAt;
  final DateTime? visitedAt;
  final String? leadSource;
  final String? channelPartnerName;
  final String? referenceType;
  final String? referenceName;
  final String? createdById;
  final String? createdByName;
  final bool isDeleted;
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final CrmFollowUp? latestFollowUp;

  const CrmLead({
    required this.id,
    this.scope = 'NB_DEVELOPER',
    this.campaignId,
    this.campaignName,
    required this.phone,
    required this.name,
    required this.status,
    this.customFields = const {},
    this.assignedToId,
    this.assignedToName,
    this.telecallerId,
    this.telecallerName,
    this.lastCallAt,
    this.notInterestedAt,
    this.notInterestedReason,
    this.notInterestedRemark,
    this.scheduledVisitAt,
    this.visitedAt,
    this.leadSource,
    this.channelPartnerName,
    this.referenceType,
    this.referenceName,
    this.createdById,
    this.createdByName,
    this.isDeleted = false,
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
    this.latestFollowUp,
  });

  bool get isWaitingList => (telecallerId == null && assignedToId == null) || (status == CrmStatus.notStarted && telecallerId == null);

  bool get isDuplicateLead => customFields['isDuplicate'] == true;

  bool get isTransferredLead {
    final cpHist = customFields['cpHistory'];
    if (cpHist is List && cpHist.isNotEmpty) return true;
    final events = customFields['events'];
    if (events is List) {
      return events.any((e) =>
          e is Map && (e['type'] == 'CP_TRANSFERRED' || e['type'] == 'LEAD_TRANSFERRED'));
    }
    return false;
  }

  bool get isManual {
    final src = leadSource?.toUpperCase().trim();
    // Ads / Excel / webhook are never "manual" — even if an admin uploaded them
    if (src == 'EXCEL' ||
        src == 'META' ||
        src == 'GOOGLE' ||
        src == 'WEBHOOK' ||
        customFields['isExcelImport'] == true) {
      return false;
    }
    if (src == 'MANUAL' ||
        customFields['isManual'] == true ||
        customFields['is_manual'] == true) {
      return true;
    }
    // Only treat createdByName as manual when source is missing/manual
    if ((src == null || src.isEmpty || src == 'MANUAL') &&
        createdByName != null &&
        createdByName!.trim().isNotEmpty &&
        createdByName!.trim().toLowerCase() != 'system' &&
        createdByName!.trim().toLowerCase() != 'webhook') {
      return true;
    }
    final s = (customFields['lead_source_type'] ??
            customFields['leadSource'] ??
            customFields['Source'] ??
            customFields['source'])
        ?.toString()
        .trim()
        .toLowerCase();
    if (s != null &&
        [
          'walk in',
          'walk-in',
          'channel partner',
          'reference',
          'referral',
          'direct call',
          'direct call / other',
        ].contains(s)) {
      return true;
    }
    return false;
  }

  String? get importBatchId {
    final v = customFields['importBatchId'] ?? customFields['import_batch_id'];
    final s = v?.toString().trim();
    return (s != null && s.isNotEmpty) ? s : null;
  }

  String get allocatedAgentName {
    if (telecallerName != null && telecallerName!.trim().isNotEmpty) {
      return telecallerName!;
    }
    if (assignedToName != null && assignedToName!.trim().isNotEmpty) {
      return assignedToName!;
    }
    return isWaitingList ? 'Waiting List (WL)' : 'Unassigned';
  }

  factory CrmLead.fromJson(Map<String, dynamic> json) {
    String? assignedName;
    if (json['assignedTo'] is Map && (json['assignedTo'] as Map)['generalInfo'] is Map) {
      assignedName = (json['assignedTo'] as Map)['generalInfo']['fullName']?.toString();
    }

    String? teleName;
    if (json['telecaller'] is Map && (json['telecaller'] as Map)['generalInfo'] is Map) {
      teleName = (json['telecaller'] as Map)['generalInfo']['fullName']?.toString();
    }

    String? campName;
    if (json['campaign'] is Map) {
      campName = (json['campaign'] as Map)['name']?.toString();
    }

    CrmFollowUp? followUp;
    if (json['followUps'] is List && (json['followUps'] as List).isNotEmpty) {
      final first = (json['followUps'] as List).first;
      if (first is Map) {
        final parsed = CrmFollowUp.fromJson(Map<String, dynamic>.from(first));
        if (parsed.status.toUpperCase() == 'PENDING') {
          followUp = parsed;
        }
      }
    }

    return CrmLead(
      id: json['id']?.toString() ?? '',
      scope: json['scope']?.toString().toUpperCase() ?? 'NB_DEVELOPER',
      campaignId: json['campaignId']?.toString(),
      campaignName: campName,
      phone: json['phone']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      status: CrmStatus.fromString(json['status']?.toString()),
      customFields: json['customFields'] is Map ? Map<String, dynamic>.from(json['customFields'] as Map) : {},
      assignedToId: (json['assignedToId'] as num?)?.toInt(),
      assignedToName: assignedName,
      telecallerId: (json['telecallerId'] as num?)?.toInt(),
      telecallerName: teleName,
      lastCallAt: json['lastCallAt'] != null ? DateTime.tryParse(json['lastCallAt'].toString()) : null,
      notInterestedAt: json['notInterestedAt'] != null ? DateTime.tryParse(json['notInterestedAt'].toString()) : null,
      notInterestedReason: json['notInterestedReason']?.toString(),
      notInterestedRemark: json['notInterestedRemark']?.toString(),
      scheduledVisitAt: json['scheduledVisitAt'] != null ? DateTime.tryParse(json['scheduledVisitAt'].toString())?.toLocal() : null,
      visitedAt: json['visitedAt'] != null ? DateTime.tryParse(json['visitedAt'].toString())?.toLocal() : null,
      leadSource: json['leadSource']?.toString(),
      channelPartnerName: json['channelPartnerName']?.toString(),
      referenceType: json['referenceType']?.toString(),
      referenceName: json['referenceName']?.toString(),
      createdById: json['createdById']?.toString(),
      createdByName: json['createdByName']?.toString() ??
          (json['customFields'] is Map ? (json['customFields'] as Map)['createdByName']?.toString() : null),
      isDeleted: json['isDeleted'] as bool? ?? false,
      deletedAt: json['deletedAt'] != null ? DateTime.tryParse(json['deletedAt'].toString()) : null,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ?? DateTime.now(),
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? '') ?? DateTime.now(),
      latestFollowUp: followUp,
    );
  }

  List<CrmProposal> get proposals {
    final raw = customFields['proposals'];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((m) => CrmProposal.fromJson(Map<String, dynamic>.from(m)))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return const [];
  }

  Map<String, dynamic>? get unitShown {
    final raw = customFields['unitShown'];
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return null;
  }

  String? get email {
    final e = customFields['Email'] ?? customFields['email'] ?? customFields['client_email'];
    if (e != null && e.toString().trim().isNotEmpty) return e.toString().trim();
    return null;
  }

  String? get address {
    final a = customFields['Address'] ?? customFields['address'] ?? customFields['Location'] ?? customFields['location'];
    if (a != null && a.toString().trim().isNotEmpty) return a.toString().trim();
    return null;
  }

  List<CrmCustomerLog> get activityLogs {
    final raw = customFields['activityLogs'];
    final logs = <CrmCustomerLog>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          try {
            logs.add(CrmCustomerLog.fromJson(Map<String, dynamic>.from(item)));
          } catch (_) {}
        }
      }
    }
    return logs..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  }

  DateTime? get arrivedAt {
    final raw = customFields['arrivedAt'] ?? customFields['importedAt'];
    if (raw != null) return DateTime.tryParse(raw.toString())?.toLocal();
    return createdAt;
  }

  DateTime? get firstWorkedAt {
    final raw = customFields['firstWorkedAt'];
    if (raw != null) return DateTime.tryParse(raw.toString())?.toLocal();
    return lastCallAt;
  }

  DateTime? get lastWorkedAt {
    final raw = customFields['lastWorkedAt'];
    if (raw != null) return DateTime.tryParse(raw.toString())?.toLocal();
    return lastCallAt ?? firstWorkedAt;
  }

  DateTime? get lastStatusToggledAt {
    final raw = customFields['lastStatusToggledAt'];
    if (raw != null) return DateTime.tryParse(raw.toString())?.toLocal();
    return null;
  }

  List<Map<String, dynamic>> get leadEventHistory {
    final raw = customFields['leadEventHistory'];
    if (raw is! List) return const [];
    final out = <Map<String, dynamic>>[];
    for (final item in raw) {
      if (item is Map) out.add(Map<String, dynamic>.from(item));
    }
    out.sort((a, b) {
      final atA = DateTime.tryParse(a['at']?.toString() ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0);
      final atB = DateTime.tryParse(b['at']?.toString() ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0);
      return atB.compareTo(atA);
    });
    return out;
  }

  List<Map<String, dynamic>> get transferHistory {
    final raw = customFields['transferHistory'];
    if (raw is! List) return const [];
    final out = <Map<String, dynamic>>[];
    for (final item in raw) {
      if (item is Map) out.add(Map<String, dynamic>.from(item));
    }
    return out;
  }

  /// Raw inbound webhook / import JSON (admin-only from API).
  dynamic get webhookRawPayload =>
      customFields['webhookRawPayload'] ?? customFields['rawWebhookJson'];

  int get siteVisitCount {
    if (customFields['siteVisitCount'] is num) {
      return (customFields['siteVisitCount'] as num).toInt();
    }
    if (customFields['siteVisits'] is List) {
      return (customFields['siteVisits'] as List).length;
    }
    if (status == CrmStatus.siteVisitDone || visitedAt != null) {
      return 1;
    }
    return 0;
  }

  String get visitCountWording {
    final count = siteVisitCount;
    if (count <= 1) return 'once';
    if (count == 2) return 'twice';
    if (count == 3) return 'thrice';
    return '$count times';
  }

  String get visitCountBadge {
    final count = siteVisitCount;
    if (count == 0) return 'First visit';
    if (count == 1) return 'Visit #1 (Once)';
    if (count == 2) return 'Visit #2 (Twice)';
    if (count == 3) return 'Visit #3 (Thrice)';
    return 'Visit #$count ($count times)';
  }

  List<Map<String, dynamic>> get siteVisitsHistory {
    final raw = customFields['siteVisits'];
    if (raw is List) {
      return raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    }
    return const [];
  }

  CrmLead copyWith({
    String? id,
    String? scope,
    String? campaignId,
    String? campaignName,
    String? phone,
    String? name,
    CrmStatus? status,
    Map<String, dynamic>? customFields,
    int? assignedToId,
    bool clearAssignedTo = false,
    String? assignedToName,
    int? telecallerId,
    bool clearTelecaller = false,
    String? telecallerName,
    DateTime? lastCallAt,
    DateTime? notInterestedAt,
    String? notInterestedReason,
    String? notInterestedRemark,
    DateTime? scheduledVisitAt,
    DateTime? visitedAt,
    String? leadSource,
    String? channelPartnerName,
    String? referenceType,
    String? referenceName,
    bool? isDeleted,
    DateTime? deletedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
    CrmFollowUp? latestFollowUp,
  }) {
    return CrmLead(
      id: id ?? this.id,
      scope: scope ?? this.scope,
      campaignId: campaignId ?? this.campaignId,
      campaignName: campaignName ?? this.campaignName,
      phone: phone ?? this.phone,
      name: name ?? this.name,
      status: status ?? this.status,
      customFields: customFields ?? this.customFields,
      assignedToId: clearAssignedTo ? null : (assignedToId ?? this.assignedToId),
      assignedToName: clearAssignedTo ? null : (assignedToName ?? this.assignedToName),
      telecallerId: clearTelecaller ? null : (telecallerId ?? this.telecallerId),
      telecallerName: clearTelecaller ? null : (telecallerName ?? this.telecallerName),
      lastCallAt: lastCallAt ?? this.lastCallAt,
      notInterestedAt: notInterestedAt ?? this.notInterestedAt,
      notInterestedReason: notInterestedReason ?? this.notInterestedReason,
      notInterestedRemark: notInterestedRemark ?? this.notInterestedRemark,
      scheduledVisitAt: scheduledVisitAt ?? this.scheduledVisitAt,
      visitedAt: visitedAt ?? this.visitedAt,
      leadSource: leadSource ?? this.leadSource,
      channelPartnerName: channelPartnerName ?? this.channelPartnerName,
      referenceType: referenceType ?? this.referenceType,
      referenceName: referenceName ?? this.referenceName,
      isDeleted: isDeleted ?? this.isDeleted,
      deletedAt: deletedAt ?? this.deletedAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      latestFollowUp: latestFollowUp ?? this.latestFollowUp,
    );
  }
}

class CrmFollowUp {
  final String id;
  final String leadId;
  final String? leadName;
  final String? leadPhone;
  final DateTime scheduledDate;
  final String scheduledTime;
  final String? remarks;
  final String status;
  final int? remindBeforeMinutes;
  final int? minutesUntil;
  final int? assignedToId;
  final String? assignedToName;
  final DateTime createdAt;

  const CrmFollowUp({
    required this.id,
    required this.leadId,
    this.leadName,
    this.leadPhone,
    required this.scheduledDate,
    required this.scheduledTime,
    this.remarks,
    required this.status,
    this.remindBeforeMinutes,
    this.minutesUntil,
    this.assignedToId,
    this.assignedToName,
    required this.createdAt,
  });

  factory CrmFollowUp.fromJson(Map<String, dynamic> json) {
    String? name;
    String? phone;
    if (json['lead'] is Map) {
      name = (json['lead'] as Map)['name']?.toString();
      phone = (json['lead'] as Map)['phone']?.toString();
    }

    String? assignedName;
    if (json['assignedTo'] is Map && (json['assignedTo'] as Map)['generalInfo'] is Map) {
      assignedName = (json['assignedTo'] as Map)['generalInfo']['fullName']?.toString();
    }

    return CrmFollowUp(
      id: json['id']?.toString() ?? '',
      leadId: json['leadId']?.toString() ?? '',
      leadName: name,
      leadPhone: phone,
      scheduledDate: DateTime.tryParse(json['scheduledDate']?.toString() ?? '') ?? DateTime.now(),
      scheduledTime: json['scheduledTime']?.toString() ?? '10:00 AM',
      remarks: json['remarks']?.toString(),
      status: json['status']?.toString() ?? 'PENDING',
      remindBeforeMinutes: (json['remindBeforeMinutes'] as num?)?.toInt(),
      minutesUntil: (json['minutesUntil'] as num?)?.toInt(),
      assignedToId: (json['assignedToId'] as num?)?.toInt(),
      assignedToName: assignedName,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ?? DateTime.now(),
    );
  }
}

class CrmSalesUser {
  final int employeeId;
  /// HRMS employee_code — used for NB Hub admin identity (preserve leading zeros).
  final String? employeeCode;
  final String fullName;
  final String? designation;
  final String? department;
  final String? role;
  final String? organization;
  final String? subOrganization;

  const CrmSalesUser({
    required this.employeeId,
    this.employeeCode,
    required this.fullName,
    this.designation,
    this.department,
    this.role,
    this.organization,
    this.subOrganization,
  });

  bool get isTelecaller {
    final r = (role ?? '').toLowerCase();
    final d = (designation ?? '').toLowerCase();
    if (r.contains('admin') || r.contains('superadmin') || r.contains('itadmin')) return false;
    return r.contains('telecall') || d.contains('telecall');
  }

  factory CrmSalesUser.fromJson(Map<String, dynamic> json) {
    // Prefer CRM employeeId / employee_id. Never treat a UUID string as the id.
    int? asEmpId(dynamic v) {
      if (v is num) return v.toInt();
      final s = '$v'.trim();
      if (!RegExp(r'^\d+$').hasMatch(s)) return null;
      return int.tryParse(s);
    }

    final empId = asEmpId(json['employeeId']) ??
        asEmpId(json['employee_id']) ??
        asEmpId(json['id']) ??
        0;
    String name = json['fullName']?.toString() ??
        json['name']?.toString() ??
        'Sales User';
    String? desig = json['designation']?.toString();
    String? dept = json['department']?.toString();
    String? role = json['role']?.toString();
    String? org = json['organization']?.toString();
    String? subOrg = json['subOrganization']?.toString();

    String? empCode = json['employeeCode']?.toString().trim() ??
        json['employee_code']?.toString().trim();
    if (empCode != null && empCode.isEmpty) empCode = null;

    if (json['generalInfo'] is Map) {
      final gi = json['generalInfo'] as Map;
      if (gi['fullName'] != null && gi['fullName'].toString().trim().isNotEmpty) {
        name = gi['fullName'].toString().trim();
      }
      final giCode = gi['employeeCode']?.toString().trim() ??
          gi['employee_code']?.toString().trim();
      if (giCode != null && giCode.isNotEmpty) empCode = giCode;
      if (gi['designation'] != null) desig = gi['designation'].toString().trim();
      if (gi['department'] != null) dept = gi['department'].toString().trim();
      if (gi['organization'] != null) org = gi['organization'].toString().trim();
      if (gi['subOrganization'] != null) subOrg = gi['subOrganization'].toString().trim();
    }

    if (json['user'] is Map) {
      final u = json['user'] as Map;
      if (u['subOrganization'] != null && (subOrg == null || subOrg.isEmpty)) {
        subOrg = u['subOrganization'].toString().trim();
      }
      if (u['role'] is Map) {
        final roleMap = u['role'] as Map;
        if (roleMap['name'] != null) {
          role = roleMap['name'].toString();
        }
      }
    }

    return CrmSalesUser(
      employeeId: empId,
      employeeCode: empCode,
      fullName: name,
      designation: desig,
      department: dept,
      role: role,
      organization: org?.trim().isNotEmpty == true ? org!.trim() : null,
      subOrganization: subOrg?.trim().isNotEmpty == true ? subOrg!.trim() : null,
    );
  }
}

/// One installment line inside a CRM payment term template.
class CrmPaymentTermLine {
  final String name;
  final double percentage;
  /// Due after N months from booking (0 = on booking / immediate).
  final int months;

  const CrmPaymentTermLine({
    required this.name,
    required this.percentage,
    this.months = 0,
  });

  factory CrmPaymentTermLine.fromJson(Map<String, dynamic> json) {
    return CrmPaymentTermLine(
      name: json['name']?.toString() ?? '',
      percentage: (json['percentage'] as num?)?.toDouble() ??
          (json['percentPayment'] as num?)?.toDouble() ??
          0,
      months: (json['months'] as num?)?.toInt() ??
          (json['lastDayMonths'] as num?)?.toInt() ??
          0,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'percentage': percentage,
        'months': months,
      };

  String get timingLabel {
    if (months <= 0) return 'On booking';
    if (months == 1) return '1 month';
    return '$months months';
  }
}

/// Named payment term template (e.g. "20:80 Plan") — lines must total 100%.
class CrmPaymentTermTemplate {
  final String id;
  final String name;
  final List<CrmPaymentTermLine> lines;

  const CrmPaymentTermTemplate({
    required this.id,
    required this.name,
    this.lines = const [],
  });

  double get totalPercentage =>
      lines.fold<double>(0, (sum, l) => sum + l.percentage);

  bool get isValidTotal => (totalPercentage - 100).abs() < 0.05;

  factory CrmPaymentTermTemplate.fromJson(Map<String, dynamic> json) {
    final rawLines = json['lines'];
    return CrmPaymentTermTemplate(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      lines: rawLines is List
          ? rawLines
              .whereType<Map>()
              .map((m) => CrmPaymentTermLine.fromJson(Map<String, dynamic>.from(m)))
              .toList()
          : const [],
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'lines': lines.map((l) => l.toJson()).toList(),
      };

  /// Build proposal paymentSchedule rows with amounts + due dates from [baseAmount]
  /// (unit agreement value — excludes taxes / maintenance / other charges).
  List<Map<String, dynamic>> toPaymentSchedule(
    double baseAmount, {
    DateTime? bookingDate,
  }) {
    final base = bookingDate ?? DateTime.now();
    final out = <Map<String, dynamic>>[];
    for (var i = 0; i < lines.length; i++) {
      final amount = double.parse(
        ((baseAmount * lines[i].percentage) / 100).toStringAsFixed(2),
      );
      final due = DateTime(base.year, base.month + lines[i].months, base.day);
      final dueYmd =
          '${due.year.toString().padLeft(4, '0')}-${due.month.toString().padLeft(2, '0')}-${due.day.toString().padLeft(2, '0')}';
      out.add({
        'seq': i + 1,
        'name': lines[i].name,
        'percentage': lines[i].percentage,
        'months': lines[i].months,
        'timing': lines[i].timingLabel,
        'amount': amount,
        'dueDate': dueYmd,
        'status': 'PENDING',
        'paidAmount': 0.0,
        'balance': amount,
      });
    }
    return out;
  }
}

/// Dashboard KPI analysis copy (definition / calculation / action) from CRM settings.
class CrmKpiAnalysisEntry {
  final String key;
  final String title;
  final String definition;
  final String calculation;
  final String action;

  const CrmKpiAnalysisEntry({
    required this.key,
    required this.title,
    this.definition = '',
    this.calculation = '',
    this.action = '',
  });

  factory CrmKpiAnalysisEntry.fromJson(Map<String, dynamic> json) {
    return CrmKpiAnalysisEntry(
      key: json['key']?.toString() ?? '',
      title: json['title']?.toString() ?? json['key']?.toString() ?? '',
      definition: json['definition']?.toString() ?? '',
      calculation: json['calculation']?.toString() ?? '',
      action: json['action']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'title': title,
        'definition': definition,
        'calculation': calculation,
        'action': action,
      };

  CrmKpiAnalysisEntry copyWith({
    String? title,
    String? definition,
    String? calculation,
    String? action,
  }) {
    return CrmKpiAnalysisEntry(
      key: key,
      title: title ?? this.title,
      definition: definition ?? this.definition,
      calculation: calculation ?? this.calculation,
      action: action ?? this.action,
    );
  }
}

class CrmSettings {
  final String nineanceBaseUrl;
  final String nineanceEmail;
  final String nineancePassword;
  final bool nineanceHasPassword;
  final String nineanceApiKey;
  final bool nineanceHasApiKey;
  final String nineanceApiSecret;
  final bool nineanceHasApiSecret;
  final String nineancePermanentToken;
  final bool nineanceHasPermanentToken;
  final String nineanceServiceToken;
  final bool nineanceHasServiceToken;
  final String nineanceProviderKey;
  final String nineanceDisplayName;
  final String nineanceWebhookToken;
  final String nineanceWebhookUrl;
  final String nineanceDefaultDidId;
  final bool nineanceConnected;
  /** @deprecated kept for older builds */
  final String elisionApiUrl;
  final String elisionUserId;
  final String elisionDid;
  final String elisionRouteNumber;
  final String elisionDefaultAgentNumber;
  final String elisionApiKey;
  final String elisionCampaignId;
  final String elisionAgentId;
  final int notInterestedRetentionDays;
  final int binRetentionDays;
  /// When true, permanently delete binned leads after [binRetentionDays]. Default off.
  final bool binAutoDeleteEnabled;

  // Pre-Sales and Visitor Check-in Configurations
  final List<String> notInterestedReasons;
  /// CNR (Call Not Received) remark dropdown options
  final List<String> cnrRemarks;
  final List<String> leadSources;
  final List<String> referenceTypes;
  final int? siteVisitDeskEmployeeId;
  /// When set, Channel Partner (CP) leads are visible only to this employee + admins
  final int? cpLeadsViewerEmployeeId;

  // KPI Management Toggles
  final bool kpiShowActiveLeads;
  final bool kpiShowTodayFollowups;
  final bool kpiShowInterestedDeals;
  final bool kpiShowBinCount;
  final bool kpiShowTotalCalls;
  final bool kpiShowAnsweredCalls;
  final bool kpiShowMissedCalls;
  final bool kpiShowTalkTime;
  final bool kpiShowFreshLeads;
  final bool kpiShowConversionRate;
  /// Editable KPI analysis texts shown on dashboard cards (from API settings).
  final List<CrmKpiAnalysisEntry> kpiAnalysisCatalog;

  // Dual-Flow Lead Routing & Assignment
  final List<int> excelAssignedTelecallerIds;
  /// Meta Ads + generic website webhook desk
  final List<int> webhookAssignedTelecallerIds;
  /// Google Ads campaign desk (separate from Meta)
  final List<int> googleAssignedTelecallerIds;
  /// When true, mask lead phones unless admin / CRM_VIEW_PHONE_NUMBERS
  final bool numberMaskingEnabled;

  // Waiting Queue, Inactivity & Workload Management
  final int maxTelecallerActiveWorkload;
  final Map<String, int> telecallerMaxWorkloadMap;
  final int untouchedLeadTimeoutMinutes;
  final int idleTimeoutMinutes;

  // Loan Types & Document Configs (Finserve CRM)
  final List<String> loanTypes;
  final List<CrmLoanDocType> loanDocTypes;
  final Map<String, List<String>> loanTypeDocsMap;
  final List<FinserveApplicationField> finserveApplicationFields;
  final String quotationGeneralRemarks;
  final List<CrmPaymentTermTemplate> paymentTermTemplates;
  final List<String> bookingFormTncPage1;
  final List<String> bookingFormTncPage2;
  final List<String> bookingFormOtherInfo;
  final List<String> bookingFormDeclaration;

  static const List<String> defaultCnrRemarks = [
    'Call Rejected',
    'Other Call Busy',
    'Call Disconnected / Call Cut',
    'Forwarded to Voicemail',
    'Switched Off',
    'Not Reachable',
    'Network Error',
    'Other (please specify)',
  ];

  static const String defaultQuotationGeneralRemarks =
      '1. Prices and availability are subject to change without prior notice.\n2. Applicable Government GST and Stamp Duty charges are subject to statutory revisions.\n3. Booking is subject to clearance of booking token and standard terms of agreement.\n4. All payments to be made via Cheque / Demand Draft / RTGS in favor of NB Infra Projects LTD.';

  /// Use `{{TOKEN_AMOUNT}}` where the booking token should appear on the PDF.
  static const List<String> defaultBookingFormTncPage1 = [
    'The Purchaser(s) shall pay Token Amount of {{TOKEN_AMOUNT}} at the time of booking.',
    'The Purchaser(s) shall pay 30% of the Banakhat Amount within 60 days of booking.',
    'Thereafter installments shall be paid as per Construction Stage.',
    'The Developer / Company reserves the right to charge interest if payments are not made as per the construction stage / payment schedule.',
    'The Purchaser is responsible for getting the loan sanctioned within 30 days of booking and must provide a copy of the sanction letter to the Developer.',
    'Legal charges, stamp duty, registration fees, GST, development Charges, PLC charges, floor charges, society maintenance expense & deposit and any other charges will be extra.',
    'The Developer has the liberty to cancel / rescind the booking without notice if the terms & conditions or payment schedule are not followed.',
  ];

  static const List<String> defaultBookingFormTncPage2 = [
    'If the booking is cancelled, the Developer reserves the right to forfeit 10% of the original sale price. Any refund (if applicable) shall be issued only after a new customer books the same flat and pays.',
    'After serving a cancellation notice, the Developer may enter into a fresh booking with a new buyer. The Developer also reserves the right to make changes and charge separately for any additional work.',
    'The customer shall accept any future increase in government charges. Paid government duties are non-refundable.',
    'Prices are subject to changes without prior notice.',
    'Transfer of booking / allotment shall be at the sole discretion of the Developer.',
    'I / We hereby declare that I / We have read and understood all the terms and conditions stated herein and agree to abide by the same.',
  ];

  static const List<String> defaultBookingFormOtherInfo = [
    'No deduction for any removal of partition wall, window, grill and bathroom & any other.',
    "I/We have read and understood the contents stated hereto and hereunto and spontaneously in free consent and spontaneously applied for booking of the flat described in the booking application form enclosed herewith duly signed by me/us. The said application shall not be as a final 'Agreement for Sale'.",
  ];

  static const List<String> defaultBookingFormDeclaration = [
    'I declare that I have fully read, heard and understood the project layout, plot plan and methodology and terms and conditions of the company. I agree with all the terms and conditions of the company.',
  ];

  static const List<CrmLoanDocType> defaultLoanDocTypes = [
    CrmLoanDocType(id: 'pan_card', name: 'PAN Card', maxFileSizeMb: 5),
    CrmLoanDocType(id: 'aadhaar_card', name: 'Aadhaar Card', maxFileSizeMb: 5),
    CrmLoanDocType(id: 'salary_slips', name: 'Salary Slips (Last 3 Months)', maxFileSizeMb: 10),
    CrmLoanDocType(id: 'bank_statement', name: 'Bank Statement (Last 6 Months)', maxFileSizeMb: 15),
    CrmLoanDocType(id: 'itr_docs', name: 'ITR / Form 16 (Last 2 Years)', maxFileSizeMb: 10),
    CrmLoanDocType(id: 'property_docs', name: 'Property Chain Deeds / Title / Registry', maxFileSizeMb: 25),
    CrmLoanDocType(id: 'business_proof', name: 'Business Registration / GST Certificate', maxFileSizeMb: 10),
    CrmLoanDocType(id: 'utility_bill', name: 'Utility Bill / Residence Proof', maxFileSizeMb: 5),
  ];

  static const Map<String, List<String>> defaultLoanTypeDocsMap = {
    'Home Loan': ['pan_card', 'aadhaar_card', 'salary_slips', 'bank_statement', 'property_docs'],
    'Personal Loan': ['pan_card', 'aadhaar_card', 'salary_slips', 'bank_statement'],
    'Business Loan': ['pan_card', 'aadhaar_card', 'bank_statement', 'itr_docs', 'business_proof'],
    'Mortgage / LAP': ['pan_card', 'aadhaar_card', 'bank_statement', 'property_docs', 'itr_docs'],
    'Auto Loan': ['pan_card', 'aadhaar_card', 'salary_slips', 'bank_statement'],
    'Education Loan': ['pan_card', 'aadhaar_card', 'bank_statement', 'salary_slips'],
  };

  static const List<FinserveApplicationField> defaultFinserveApplicationFields = [
    FinserveApplicationField(key: 'mobileNo', label: 'Mobile No', section: 'PERSONAL', type: 'phone', required: true, enabled: true),
    FinserveApplicationField(key: 'alternateNo', label: 'Alternate No', section: 'PERSONAL', type: 'phone', required: false, enabled: true),
    FinserveApplicationField(key: 'personalEmail', label: 'Personal Mail ID', section: 'PERSONAL', type: 'email', required: true, enabled: true),
    FinserveApplicationField(key: 'maritalStatus', label: 'Marital Status', section: 'PERSONAL', type: 'select', options: ['Single', 'Married', 'Divorced', 'Widowed'], required: true, enabled: true),
    FinserveApplicationField(key: 'motherName', label: 'Mother Name', section: 'PERSONAL', type: 'text', required: true, enabled: true),
    FinserveApplicationField(key: 'spouseName', label: 'Spouse Name', section: 'PERSONAL', type: 'text', required: false, enabled: true),
    FinserveApplicationField(key: 'education', label: 'Education', section: 'PERSONAL', type: 'select', options: ['High School', 'Graduate', 'Post Graduate', 'Doctorate', 'Professional', 'Other'], required: true, enabled: true),
    FinserveApplicationField(key: 'currentAddress', label: 'Current Address', section: 'PERSONAL', type: 'textarea', required: true, enabled: true),
    FinserveApplicationField(key: 'currentAddressType', label: 'Current Address (Rent/Owned)', section: 'PERSONAL', type: 'select', options: ['Owned', 'Rented', 'Parental', 'Company Provided'], required: true, enabled: true),
    FinserveApplicationField(key: 'permanentAddress', label: 'Permanent Address', section: 'PERSONAL', type: 'textarea', required: true, enabled: true),
    FinserveApplicationField(key: 'permanentAddressType', label: 'Permanent Address (Rent/Owned)', section: 'PERSONAL', type: 'select', options: ['Owned', 'Rented', 'Parental'], required: true, enabled: true),
    FinserveApplicationField(key: 'requiredLoanAmount', label: 'Require Loan Amount', section: 'PERSONAL', type: 'number', required: true, enabled: true),
    FinserveApplicationField(key: 'loanPurpose', label: 'Loan Purpose', section: 'PERSONAL', type: 'text', required: true, enabled: true),

    FinserveApplicationField(key: 'companyName', label: 'Company Name', section: 'COMPANY', type: 'text', required: true, enabled: true),
    FinserveApplicationField(key: 'companyAddress', label: 'Company Address', section: 'COMPANY', type: 'textarea', required: true, enabled: true),
    FinserveApplicationField(key: 'currentWorkExp', label: 'Current Work Exp', section: 'COMPANY', type: 'text', required: true, enabled: true),
    FinserveApplicationField(key: 'totalWorkExp', label: 'Total Work Exp', section: 'COMPANY', type: 'text', required: true, enabled: true),
    FinserveApplicationField(key: 'officialEmail', label: 'Official Mail ID', section: 'COMPANY', type: 'email', required: false, enabled: true),
    FinserveApplicationField(key: 'officeLandlineNo', label: 'Office Landline No', section: 'COMPANY', type: 'phone', required: false, enabled: true),

    FinserveApplicationField(key: 'ref1Name', label: '1. Name', section: 'REFERENCE', type: 'text', required: true, enabled: true),
    FinserveApplicationField(key: 'ref1Mobile', label: '1. Mobile No', section: 'REFERENCE', type: 'phone', required: true, enabled: true),
    FinserveApplicationField(key: 'ref1Relation', label: '1. Relation', section: 'REFERENCE', type: 'text', required: true, enabled: true),
    FinserveApplicationField(key: 'ref1Address', label: '1. Address', section: 'REFERENCE', type: 'textarea', required: true, enabled: true),

    FinserveApplicationField(key: 'ref2Name', label: '2. Name', section: 'REFERENCE', type: 'text', required: true, enabled: true),
    FinserveApplicationField(key: 'ref2Mobile', label: '2. Mobile No', section: 'REFERENCE', type: 'phone', required: true, enabled: true),
    FinserveApplicationField(key: 'ref2Relation', label: '2. Relation', section: 'REFERENCE', type: 'text', required: true, enabled: true),
    FinserveApplicationField(key: 'ref2Address', label: '2. Address', section: 'REFERENCE', type: 'textarea', required: true, enabled: true),
  ];

  const CrmSettings({
    this.nineanceBaseUrl = 'https://crmapi.9ance.com',
    this.nineanceEmail = '',
    this.nineancePassword = '',
    this.nineanceHasPassword = false,
    this.nineanceApiKey = '',
    this.nineanceHasApiKey = false,
    this.nineanceApiSecret = '',
    this.nineanceHasApiSecret = false,
    this.nineancePermanentToken = '',
    this.nineanceHasPermanentToken = false,
    this.nineanceServiceToken = '',
    this.nineanceHasServiceToken = false,
    this.nineanceProviderKey = 'indiavoice',
    this.nineanceDisplayName = 'NB Dialer',
    this.nineanceWebhookToken = '',
    this.nineanceWebhookUrl = '',
    this.nineanceDefaultDidId = '',
    this.nineanceConnected = false,
    this.elisionApiUrl = '',
    this.elisionUserId = '',
    this.elisionDid = '',
    this.elisionRouteNumber = '',
    this.elisionDefaultAgentNumber = '',
    this.elisionApiKey = '',
    this.elisionCampaignId = '',
    this.elisionAgentId = '',
    required this.notInterestedRetentionDays,
    required this.binRetentionDays,
    this.binAutoDeleteEnabled = false,
    this.notInterestedReasons = const [
      'Budget mismatch',
      'Found somewhere else',
      'Locality mismatch',
      'Others',
    ],
    this.cnrRemarks = defaultCnrRemarks,
    this.leadSources = const [
      'Walk IN',
      'Channel Partner',
      'Reference',
    ],
    this.referenceTypes = const [
      'B2B',
      'Employee',
      'Other Client',
    ],
    this.siteVisitDeskEmployeeId,
    this.cpLeadsViewerEmployeeId,
    this.kpiShowActiveLeads = true,
    this.kpiShowTodayFollowups = true,
    this.kpiShowInterestedDeals = true,
    this.kpiShowBinCount = true,
    this.kpiShowTotalCalls = true,
    this.kpiShowAnsweredCalls = true,
    this.kpiShowMissedCalls = true,
    this.kpiShowTalkTime = true,
    this.kpiShowFreshLeads = true,
    this.kpiShowConversionRate = true,
    this.kpiAnalysisCatalog = const [],
    this.excelAssignedTelecallerIds = const [],
    this.webhookAssignedTelecallerIds = const [],
    this.googleAssignedTelecallerIds = const [],
    this.numberMaskingEnabled = false,
    this.maxTelecallerActiveWorkload = 20,
    this.telecallerMaxWorkloadMap = const {},
    this.untouchedLeadTimeoutMinutes = 30,
    this.idleTimeoutMinutes = 5,
    this.loanTypes = const [
      'Home Loan',
      'Personal Loan',
      'Business Loan',
      'Mortgage / LAP',
      'Auto Loan',
      'Education Loan',
    ],
    this.loanDocTypes = defaultLoanDocTypes,
    this.loanTypeDocsMap = defaultLoanTypeDocsMap,
    this.finserveApplicationFields = defaultFinserveApplicationFields,
    this.quotationGeneralRemarks = defaultQuotationGeneralRemarks,
    this.paymentTermTemplates = const [],
    this.bookingFormTncPage1 = defaultBookingFormTncPage1,
    this.bookingFormTncPage2 = defaultBookingFormTncPage2,
    this.bookingFormOtherInfo = defaultBookingFormOtherInfo,
    this.bookingFormDeclaration = defaultBookingFormDeclaration,
  });

  static List<int> _parseIntList(dynamic raw) {
    if (raw == null) return const [];
    if (raw is List) {
      return raw.map((e) => int.tryParse(e.toString())).whereType<int>().toList();
    }
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          return decoded.map((e) => int.tryParse(e.toString())).whereType<int>().toList();
        }
      } catch (_) {
        return raw.split(',').map((e) => int.tryParse(e.trim())).whereType<int>().toList();
      }
    }
    return const [];
  }

  static List<String> _parseList(dynamic raw, List<String> fallback) {
    if (raw == null) return fallback;
    if (raw is List) return raw.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          return decoded.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
        }
      } catch (_) {
        return raw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      }
    }
    return fallback;
  }

  static List<CrmLoanDocType> _parseLoanDocTypes(dynamic raw) {
    if (raw == null) return defaultLoanDocTypes;
    List list = [];
    if (raw is List) {
      list = raw;
    } else if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) list = decoded;
      } catch (_) {}
    }
    if (list.isNotEmpty) {
      return list.map((e) {
        if (e is Map<String, dynamic>) return CrmLoanDocType.fromJson(e);
        if (e is Map) return CrmLoanDocType.fromJson(Map<String, dynamic>.from(e));
        return CrmLoanDocType(id: e.toString(), name: e.toString());
      }).toList();
    }
    return defaultLoanDocTypes;
  }

  static Map<String, List<String>> _parseLoanTypeDocsMap(dynamic raw) {
    if (raw == null) return defaultLoanTypeDocsMap;
    Map map = {};
    if (raw is Map) {
      map = raw;
    } else if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) map = decoded;
      } catch (_) {}
    }
    if (map.isNotEmpty) {
      final res = <String, List<String>>{};
      map.forEach((k, v) {
        if (v is List) {
          res[k.toString()] = v.map((e) => e.toString()).toList();
        }
      });
      return res;
    }
    return defaultLoanTypeDocsMap;
  }

  factory CrmSettings.fromJson(Map<String, dynamic> json) {
    return CrmSettings(
      nineanceBaseUrl: json['nineance_base_url']?.toString() ?? 'https://crmapi.9ance.com',
      nineanceEmail: json['nineance_email']?.toString() ?? '',
      nineancePassword: json['nineance_password']?.toString() ?? '',
      nineanceHasPassword: json['nineance_has_password'] == true ||
          json['nineance_has_password']?.toString() == 'true',
      nineanceApiKey: json['nineance_api_key']?.toString() ?? '',
      nineanceHasApiKey: json['nineance_has_api_key'] == true ||
          json['nineance_has_api_key']?.toString() == 'true',
      nineanceApiSecret: json['nineance_api_secret']?.toString() ?? '',
      nineanceHasApiSecret: json['nineance_has_api_secret'] == true ||
          json['nineance_has_api_secret']?.toString() == 'true',
      nineancePermanentToken: json['nineance_permanent_token']?.toString() ?? '',
      nineanceHasPermanentToken: json['nineance_has_permanent_token'] == true ||
          json['nineance_has_permanent_token']?.toString() == 'true',
      nineanceServiceToken: json['nineance_service_token']?.toString() ?? '',
      nineanceHasServiceToken: json['nineance_has_service_token'] == true ||
          json['nineance_has_service_token']?.toString() == 'true',
      nineanceProviderKey: json['nineance_provider_key']?.toString() ?? 'indiavoice',
      nineanceDisplayName: json['nineance_display_name']?.toString() ?? 'NB Dialer',
      nineanceWebhookToken: json['nineance_webhook_token']?.toString() ?? '',
      nineanceWebhookUrl: json['nineance_webhook_url']?.toString() ?? '',
      nineanceDefaultDidId: json['nineance_default_did_id']?.toString() ?? '',
      nineanceConnected: json['nineance_connected'] == true ||
          json['nineance_connected']?.toString() == 'true',
      elisionApiUrl: json['elision_api_url']?.toString() ?? '',
      elisionUserId: json['elision_user_id']?.toString() ?? '',
      elisionDid: json['elision_did']?.toString() ?? '',
      elisionRouteNumber: json['elision_route_number']?.toString() ?? '',
      elisionDefaultAgentNumber: json['elision_default_agent_number']?.toString() ?? '',
      elisionApiKey: json['elision_api_key']?.toString() ?? '',
      elisionCampaignId: json['elision_campaign_id']?.toString() ?? '',
      elisionAgentId: json['elision_agent_id']?.toString() ?? '',
      notInterestedRetentionDays: int.tryParse(json['not_interested_retention_days']?.toString() ?? '30') ?? 30,
      binRetentionDays: int.tryParse(json['bin_retention_days']?.toString() ?? '30') ?? 30,
      binAutoDeleteEnabled: json['bin_auto_delete_enabled'] == true ||
          json['bin_auto_delete_enabled']?.toString().toLowerCase() == 'true',
      notInterestedReasons: _parseList(json['not_interested_reasons'], const [
        'Budget mismatch',
        'Found somewhere else',
        'Locality mismatch',
        'Others',
      ]),
      cnrRemarks: _parseList(json['cnr_remarks'], defaultCnrRemarks),
      leadSources: _parseList(json['lead_sources'], const [
        'Walk IN',
        'Channel Partner',
        'Reference',
      ]),
      referenceTypes: _parseList(json['reference_types'], const [
        'B2B',
        'Employee',
        'Other Client',
      ]),
      siteVisitDeskEmployeeId: int.tryParse(json['site_visit_desk_employee_id']?.toString() ?? ''),
      cpLeadsViewerEmployeeId: int.tryParse(json['cp_leads_viewer_employee_id']?.toString() ?? ''),
      kpiShowActiveLeads: json['kpi_show_active_leads']?.toString() != 'false',
      kpiShowTodayFollowups: json['kpi_show_today_followups']?.toString() != 'false',
      kpiShowInterestedDeals: json['kpi_show_interested_deals']?.toString() != 'false',
      kpiShowBinCount: json['kpi_show_bin_count']?.toString() != 'false',
      kpiShowTotalCalls: json['kpi_show_total_calls']?.toString() != 'false',
      kpiShowAnsweredCalls: json['kpi_show_answered_calls']?.toString() != 'false',
      kpiShowMissedCalls: json['kpi_show_missed_calls']?.toString() != 'false',
      kpiShowTalkTime: json['kpi_show_talk_time']?.toString() != 'false',
      kpiShowFreshLeads: json['kpi_show_fresh_leads']?.toString() != 'false',
      kpiShowConversionRate: json['kpi_show_conversion_rate']?.toString() != 'false',
      kpiAnalysisCatalog: _parseKpiAnalysisCatalog(json['kpi_analysis_catalog']),
      excelAssignedTelecallerIds: _parseIntList(json['excel_assigned_telecaller_ids']),
      webhookAssignedTelecallerIds: _parseIntList(json['webhook_assigned_telecaller_ids']),
      googleAssignedTelecallerIds: _parseIntList(json['google_assigned_telecaller_ids']),
      numberMaskingEnabled: json['crm_number_masking_enabled']?.toString() == 'true',
      maxTelecallerActiveWorkload: int.tryParse(json['max_telecaller_active_workload']?.toString() ?? '20') ?? 20,
      telecallerMaxWorkloadMap: _parseWorkloadMap(json['telecaller_max_workload_map']),
      untouchedLeadTimeoutMinutes: int.tryParse(json['untouched_lead_timeout_minutes']?.toString() ?? '30') ?? 30,
      idleTimeoutMinutes: int.tryParse(json['idle_timeout_minutes']?.toString() ?? '5') ?? 5,
      loanTypes: _parseList(json['loan_types'], const [
        'Home Loan',
        'Personal Loan',
        'Business Loan',
        'Mortgage / LAP',
        'Auto Loan',
        'Education Loan',
      ]),
      loanDocTypes: _parseLoanDocTypes(json['loan_doc_types']),
      loanTypeDocsMap: _parseLoanTypeDocsMap(json['loan_type_docs_map']),
      finserveApplicationFields: _parseFinserveAppFields(json['finserve_application_fields'] ?? json['application_fields']),
      quotationGeneralRemarks: json['quotation_general_remarks']?.toString() ?? defaultQuotationGeneralRemarks,
      paymentTermTemplates: _parsePaymentTermTemplates(json['payment_term_templates']),
      bookingFormTncPage1: _parseList(json['booking_form_tnc_page1'], defaultBookingFormTncPage1),
      bookingFormTncPage2: _parseList(json['booking_form_tnc_page2'], defaultBookingFormTncPage2),
      bookingFormOtherInfo: _parseList(json['booking_form_other_info'], defaultBookingFormOtherInfo),
      bookingFormDeclaration: _parseList(json['booking_form_declaration'], defaultBookingFormDeclaration),
    );
  }

  static List<CrmPaymentTermTemplate> _parsePaymentTermTemplates(dynamic raw) {
    if (raw == null) return const [];
    dynamic decoded = raw;
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        decoded = jsonDecode(raw);
      } catch (_) {
        return const [];
      }
    }
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map>()
        .map((m) => CrmPaymentTermTemplate.fromJson(Map<String, dynamic>.from(m)))
        .toList();
  }

  static List<CrmKpiAnalysisEntry> _parseKpiAnalysisCatalog(dynamic raw) {
    if (raw == null) return const [];
    dynamic decoded = raw;
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        decoded = jsonDecode(raw);
      } catch (_) {
        return const [];
      }
    }
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map>()
        .map((m) => CrmKpiAnalysisEntry.fromJson(Map<String, dynamic>.from(m)))
        .where((e) => e.key.isNotEmpty)
        .toList();
  }

  CrmKpiAnalysisEntry? kpiAnalysisFor(String key) {
    for (final e in kpiAnalysisCatalog) {
      if (e.key == key) return e;
    }
    return null;
  }

  static List<FinserveApplicationField> _parseFinserveAppFields(dynamic raw) {
    if (raw == null) return defaultFinserveApplicationFields;
    List list = [];
    if (raw is List) {
      list = raw;
    } else if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) list = decoded;
      } catch (_) {}
    }
    if (list.isNotEmpty) {
      return list.map((e) {
        if (e is Map<String, dynamic>) return FinserveApplicationField.fromJson(e);
        if (e is Map) return FinserveApplicationField.fromJson(Map<String, dynamic>.from(e));
        return FinserveApplicationField(key: e.toString(), label: e.toString());
      }).toList();
    }
    return defaultFinserveApplicationFields;
  }

  static Map<String, int> _parseWorkloadMap(dynamic raw) {
    if (raw == null) return const {};
    Map map = {};
    if (raw is Map) {
      map = raw;
    } else if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) map = decoded;
      } catch (_) {}
    }
    if (map.isNotEmpty) {
      final res = <String, int>{};
      map.forEach((k, v) {
        final val = int.tryParse(v.toString());
        if (val != null && val > 0) {
          res[k.toString()] = val;
        }
      });
      return res;
    }
    return const {};
  }
}

class TelecallerPresenceInfo {
  final int employeeId;
  final String fullName;
  final String? subOrganization;
  final String? department;
  final String? designation;
  final bool isPunchedIn;
  final String presenceStatus; // 'ACTIVE' | 'ON_BREAK'
  final DateTime? lastActiveAt;
  final bool isActiveOnScreen;
  final int maxCapacity;
  final int currentWorkload;
  final int availableCapacity;
  final bool isEligibleForDispatch;
  final int inactiveSeconds;
  final String? ineligibleReason;

  const TelecallerPresenceInfo({
    required this.employeeId,
    required this.fullName,
    this.subOrganization,
    this.department,
    this.designation,
    this.isPunchedIn = false,
    this.presenceStatus = 'ON_BREAK',
    this.lastActiveAt,
    this.isActiveOnScreen = false,
    this.maxCapacity = 20,
    this.currentWorkload = 0,
    this.availableCapacity = 20,
    this.isEligibleForDispatch = false,
    this.inactiveSeconds = 0,
    this.ineligibleReason,
  });

  String get inactiveDurationFormatted {
    if (inactiveSeconds <= 0) return '0s';
    final mins = inactiveSeconds ~/ 60;
    final secs = inactiveSeconds % 60;
    if (mins == 0) return '${secs}s';
    if (mins < 60) return '${mins}m ${secs}s';
    final hours = mins ~/ 60;
    final remMins = mins % 60;
    return '${hours}h ${remMins}m';
  }

  factory TelecallerPresenceInfo.fromJson(Map<String, dynamic> json) {
    return TelecallerPresenceInfo(
      employeeId: int.tryParse(json['employeeId']?.toString() ?? '0') ?? 0,
      fullName: json['fullName']?.toString() ?? 'Unknown Telecaller',
      subOrganization: json['subOrganization']?.toString(),
      department: json['department']?.toString(),
      designation: json['designation']?.toString(),
      isPunchedIn: json['isPunchedIn'] == true,
      presenceStatus: json['presenceStatus']?.toString().toUpperCase() ?? 'ON_BREAK',
      lastActiveAt: json['lastActiveAt'] != null ? DateTime.tryParse(json['lastActiveAt'].toString()) : null,
      isActiveOnScreen: json['isActiveOnScreen'] == true,
      maxCapacity: int.tryParse(json['maxCapacity']?.toString() ?? '20') ?? 20,
      currentWorkload: int.tryParse(json['currentWorkload']?.toString() ?? '0') ?? 0,
      availableCapacity: int.tryParse(json['availableCapacity']?.toString() ?? '20') ?? 20,
      isEligibleForDispatch: json['isEligibleForDispatch'] == true,
      inactiveSeconds: int.tryParse(json['inactiveSeconds']?.toString() ?? '0') ?? 0,
      ineligibleReason: json['ineligibleReason']?.toString(),
    );
  }
}

class WaitingQueueStatus {
  final int queuedLeadsCount;
  final int activeTelecallersCount;
  final int totalTelecallersCount;
  final int totalAvailableCapacity;
  final List<TelecallerPresenceInfo> telecallers;

  const WaitingQueueStatus({
    this.queuedLeadsCount = 0,
    this.activeTelecallersCount = 0,
    this.totalTelecallersCount = 0,
    this.totalAvailableCapacity = 0,
    this.telecallers = const [],
  });

  factory WaitingQueueStatus.fromJson(Map<String, dynamic> json) {
    return WaitingQueueStatus(
      queuedLeadsCount: int.tryParse(json['queuedLeadsCount']?.toString() ?? '0') ?? 0,
      activeTelecallersCount: int.tryParse(json['activeTelecallersCount']?.toString() ?? '0') ?? 0,
      totalTelecallersCount: int.tryParse(json['totalTelecallersCount']?.toString() ?? '0') ?? 0,
      totalAvailableCapacity: int.tryParse(json['totalAvailableCapacity']?.toString() ?? '0') ?? 0,
      telecallers: (json['telecallers'] as List? ?? [])
          .map((e) => TelecallerPresenceInfo.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }
}

class CrmLoanDocType {
  final String id;
  final String name;
  final int maxFileSizeMb;
  final List<String> allowedFormats;

  const CrmLoanDocType({
    required this.id,
    required this.name,
    this.maxFileSizeMb = 5,
    this.allowedFormats = const ['pdf', 'jpg', 'jpeg', 'png'],
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'maxFileSizeMb': maxFileSizeMb,
    'allowedFormats': allowedFormats,
  };

  factory CrmLoanDocType.fromJson(Map<String, dynamic> json) {
    return CrmLoanDocType(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      maxFileSizeMb: int.tryParse(json['maxFileSizeMb']?.toString() ?? '5') ?? 5,
      allowedFormats: (json['allowedFormats'] as List?)
              ?.map((e) => e.toString().trim().toLowerCase())
              .where((e) => e.isNotEmpty)
              .toList() ??
          const ['pdf', 'jpg', 'jpeg', 'png'],
    );
  }
}

class FinserveApplicationField {
  final String key;
  final String label;
  final String section; // PERSONAL, COMPANY, REFERENCE, CUSTOM
  final String type; // text, number, phone, email, select, textarea
  final List<String> options;
  final bool required;
  final bool enabled;

  const FinserveApplicationField({
    required this.key,
    required this.label,
    this.section = 'PERSONAL',
    this.type = 'text',
    this.options = const [],
    this.required = true,
    this.enabled = true,
  });

  Map<String, dynamic> toJson() => {
    'key': key,
    'label': label,
    'section': section,
    'type': type,
    'options': options,
    'required': required,
    'enabled': enabled,
  };

  factory FinserveApplicationField.fromJson(Map<String, dynamic> json) {
    return FinserveApplicationField(
      key: json['key']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      section: json['section']?.toString().toUpperCase() ?? 'PERSONAL',
      type: json['type']?.toString().toLowerCase() ?? 'text',
      options: (json['options'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      required: json['required'] == true,
      enabled: json['enabled'] != false,
    );
  }

  FinserveApplicationField copyWith({
    String? key,
    String? label,
    String? section,
    String? type,
    List<String>? options,
    bool? required,
    bool? enabled,
  }) {
    return FinserveApplicationField(
      key: key ?? this.key,
      label: label ?? this.label,
      section: section ?? this.section,
      type: type ?? this.type,
      options: options ?? this.options,
      required: required ?? this.required,
      enabled: enabled ?? this.enabled,
    );
  }
}

class CrmTelecallerTelephonyConfig {
  const CrmTelecallerTelephonyConfig({
    this.agentId = '',
    this.agentNumber = '',
    this.agentEmail = '',
    this.didId = '',
  });

  final String agentId;
  final String agentNumber;
  final String agentEmail;
  final String didId;

  factory CrmTelecallerTelephonyConfig.fromJson(Map<String, dynamic> json) {
    return CrmTelecallerTelephonyConfig(
      agentId: json['agent_id']?.toString() ?? '',
      agentNumber: json['agent_number']?.toString() ?? '',
      agentEmail: json['agent_email']?.toString() ?? '',
      didId: json['did_id']?.toString() ?? json['did']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'agent_id': agentId,
        'agent_number': agentNumber,
        'agent_email': agentEmail,
        'did_id': didId,
      };
}

class CrmTelecallerTelephony {
  const CrmTelecallerTelephony({
    required this.employeeId,
    required this.name,
    this.employeeCode,
    this.designation,
    this.configured = false,
    required this.config,
  });

  final int employeeId;
  final String name;
  final String? employeeCode;
  final String? designation;
  final bool configured;
  final CrmTelecallerTelephonyConfig config;

  factory CrmTelecallerTelephony.fromJson(Map<String, dynamic> json) {
    final cfg = json['config'];
    return CrmTelecallerTelephony(
      employeeId: (json['employeeId'] as num?)?.toInt() ?? 0,
      name: json['name']?.toString() ?? 'Telecaller',
      employeeCode: json['employeeCode']?.toString(),
      designation: json['designation']?.toString(),
      configured: json['configured'] == true,
      config: cfg is Map
          ? CrmTelecallerTelephonyConfig.fromJson(Map<String, dynamic>.from(cfg))
          : const CrmTelecallerTelephonyConfig(),
    );
  }
}

class CrmTelecallerTelephonyList {
  const CrmTelecallerTelephonyList({
    required this.telecallers,
    this.defaults,
  });

  final List<CrmTelecallerTelephony> telecallers;
  final CrmTelecallerTelephonyConfig? defaults;

  factory CrmTelecallerTelephonyList.fromJson(Map<String, dynamic> json) {
    final list = json['telecallers'];
    final defaults = json['defaults'];
    return CrmTelecallerTelephonyList(
      telecallers: list is List
          ? list
              .map((e) => CrmTelecallerTelephony.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList()
          : const [],
      defaults: defaults is Map
          ? CrmTelecallerTelephonyConfig.fromJson(Map<String, dynamic>.from(defaults))
          : null,
    );
  }
}

class CrmKpiMetrics {
  final int totalActiveLeads;
  /// Active + bin — stable when leads move to Bin.
  final int totalLeads;
  final int todayFollowUps;
  final int interestedDeals;
  final int binCount;
  final int freshLeads;
  final int followUpLeads;
  final int totalCalls;
  final int answeredCalls;
  final int missedCalls;
  final int totalTalkTimeMinutes;
  final double conversionRate;
  final bool isPersonal;

  const CrmKpiMetrics({
    required this.totalActiveLeads,
    this.totalLeads = 0,
    required this.todayFollowUps,
    required this.interestedDeals,
    required this.binCount,
    this.freshLeads = 0,
    this.followUpLeads = 0,
    this.totalCalls = 0,
    this.answeredCalls = 0,
    this.missedCalls = 0,
    this.totalTalkTimeMinutes = 0,
    this.conversionRate = 0.0,
    this.isPersonal = false,
  });

  factory CrmKpiMetrics.fromJson(Map<String, dynamic> json) {
    final active = (json['totalActiveLeads'] as num?)?.toInt() ?? 0;
    final bin = (json['binCount'] as num?)?.toInt() ?? 0;
    return CrmKpiMetrics(
      totalActiveLeads: active,
      totalLeads: (json['totalLeads'] as num?)?.toInt() ?? (active + bin),
      todayFollowUps: (json['todayFollowUps'] as num?)?.toInt() ?? 0,
      interestedDeals: (json['interestedDeals'] as num?)?.toInt() ?? 0,
      binCount: bin,
      freshLeads: (json['freshLeads'] as num?)?.toInt() ?? 0,
      followUpLeads: (json['followUpLeads'] as num?)?.toInt() ?? 0,
      totalCalls: (json['totalCalls'] as num?)?.toInt() ?? 0,
      answeredCalls: (json['answeredCalls'] as num?)?.toInt() ?? 0,
      missedCalls: (json['missedCalls'] as num?)?.toInt() ?? 0,
      totalTalkTimeMinutes: (json['totalTalkTimeMinutes'] as num?)?.toInt() ?? 0,
      conversionRate: (json['conversionRate'] as num?)?.toDouble() ?? 0.0,
      isPersonal: json['isPersonal'] == true,
    );
  }
}

class CrmCallLog {
  final String id;
  final String? leadId;
  final String? customerNumber;
  final String? agentNumber;
  final String? did;
  final String callStatus;
  final int duration;
  final String? recordingUrl;
  final DateTime callTime;
  final String? callId;
  final String? leadName;
  final String? leadStatus;

  const CrmCallLog({
    required this.id,
    this.leadId,
    this.customerNumber,
    this.agentNumber,
    this.did,
    required this.callStatus,
    required this.duration,
    this.recordingUrl,
    required this.callTime,
    this.callId,
    this.leadName,
    this.leadStatus,
  });

  factory CrmCallLog.fromJson(Map<String, dynamic> json) {
    String? leadName;
    String? leadStatus;
    if (json['lead'] is Map) {
      leadName = json['lead']['name'] as String?;
      leadStatus = json['lead']['status'] as String?;
    }

    return CrmCallLog(
      id: json['id'] as String? ?? '',
      leadId: json['leadId'] as String?,
      customerNumber: json['customerNumber'] as String?,
      agentNumber: json['agentNumber'] as String?,
      did: json['did'] as String?,
      callStatus: json['callStatus'] as String? ?? 'UNKNOWN',
      duration: (json['duration'] as num?)?.toInt() ?? 0,
      recordingUrl: json['recordingUrl'] as String?,
      callTime: json['callTime'] != null
          ? (DateTime.tryParse(json['callTime'].toString())?.toLocal() ?? DateTime.now())
          : DateTime.now(),
      callId: json['callId'] as String?,
      leadName: leadName,
      leadStatus: leadStatus,
    );
  }
}

class CrmProposal {
  final String id;
  final String leadId;
  final int revision;
  final String status; // 'ACTIVE', 'REJECTED', 'BOOKED'
  final DateTime createdAt;
  final DateTime expiryDate;

  // Client details
  final String clientName;
  final String clientPhone;
  final String clientEmail;
  final String clientAddress;

  // Unit details
  final String projectId;
  final String projectName;
  final String towerId;
  final String towerName;
  final String unitId;
  final String unitNo;
  final String unitType;
  final int floorNo;
  final double carpetArea;
  final double superBuiltUp;
  final String areaUnit;

  // Financial details (every value can be changed by sales guy)
  final double baseRate;
  final double basePrice;
  final double plc;
  final double frc;
  final double developmentCharges;
  final double parkingCharges;
  final double maintenanceCharges;
  final double gstPercentage;
  final double gstAmount;
  final double stampDutyPercentage;
  final double stampDutyAmount;
  final double registrationCharges;
  final double otherChargesAmount;
  final double discountAmount;
  final double grandTotal;

  // Additional Payment Schedule (optional milestones)
  final List<Map<String, dynamic>> paymentSchedule;
  final String? paymentTermTemplateId;
  final String? paymentTermTemplateName;

  // Notes & Disclaimers
  final String description;
  final String disclaimer;
  final String additionalRemarks;

  // Sales guy metadata
  final int? createdById;
  final String? createdByName;

  const CrmProposal({
    required this.id,
    required this.leadId,
    this.revision = 1,
    this.status = 'ACTIVE',
    required this.createdAt,
    required this.expiryDate,
    required this.clientName,
    required this.clientPhone,
    this.clientEmail = '',
    this.clientAddress = '',
    this.projectId = '',
    this.projectName = '',
    this.towerId = '',
    this.towerName = '',
    this.unitId = '',
    required this.unitNo,
    this.unitType = '',
    this.floorNo = 0,
    this.carpetArea = 0.0,
    this.superBuiltUp = 0.0,
    this.areaUnit = 'sq.ft',
    this.baseRate = 0.0,
    this.basePrice = 0.0,
    this.plc = 0.0,
    this.frc = 0.0,
    this.developmentCharges = 0.0,
    this.parkingCharges = 0.0,
    this.maintenanceCharges = 0.0,
    this.gstPercentage = 5.0,
    this.gstAmount = 0.0,
    this.stampDutyPercentage = 6.0,
    this.stampDutyAmount = 0.0,
    this.registrationCharges = 0.0,
    this.otherChargesAmount = 0.0,
    this.discountAmount = 0.0,
    required this.grandTotal,
    this.paymentSchedule = const [],
    this.paymentTermTemplateId,
    this.paymentTermTemplateName,
    this.description = '',
    this.disclaimer = '',
    this.additionalRemarks = '',
    this.createdById,
    this.createdByName,
  });

  bool get isExpired {
    final now = DateTime.now();
    final endOfExpiryDay = DateTime(expiryDate.year, expiryDate.month, expiryDate.day, 23, 59, 59);
    return now.isAfter(endOfExpiryDay);
  }

  bool get isRejected => status.toUpperCase() == 'REJECTED';
  bool get isBooked => status.toUpperCase() == 'BOOKED' || status.toUpperCase() == 'BOOKING_CONFIRMED';

  /// Unit value that booking-plan % applies to (excludes taxes / maintenance / other).
  double get unitAgreementValue {
    final v = basePrice + plc + frc + developmentCharges + parkingCharges - discountAmount;
    return v < 0 ? 0.0 : double.parse(v.toStringAsFixed(2));
  }

  /// Snapshot of statutory / maintenance / other dues tracked separately in Post Sales.
  Map<String, dynamic> buildChargeBreakdown() {
    Map<String, dynamic> line({
      required String key,
      required String name,
      required double amount,
      double? ratePercent,
      double? ratePerSqft,
    }) =>
        {
          'key': key,
          'name': name,
          'amount': double.parse(amount.toStringAsFixed(2)),
          'paidAmount': 0.0,
          'balance': double.parse(amount.toStringAsFixed(2)),
          if (ratePercent != null) 'ratePercent': ratePercent,
          if (ratePerSqft != null) 'ratePerSqft': ratePerSqft,
        };

    final taxes = <Map<String, dynamic>>[];
    if (gstAmount > 0) {
      taxes.add(line(
        key: 'gst',
        name: 'GST',
        amount: gstAmount,
        ratePercent: gstPercentage,
      ));
    }
    if (stampDutyAmount > 0) {
      taxes.add(line(
        key: 'stamp_duty',
        name: 'Stamp Duty',
        amount: stampDutyAmount,
        ratePercent: stampDutyPercentage,
      ));
    }
    if (registrationCharges > 0) {
      taxes.add(line(
        key: 'registration',
        name: 'Registration Fee',
        amount: registrationCharges,
      ));
    }

    final maintenance = <Map<String, dynamic>>[];
    if (maintenanceCharges > 0) {
      maintenance.add(line(
        key: 'maintenance',
        name: 'Maintenance',
        amount: maintenanceCharges,
      ));
    }

    final other = <Map<String, dynamic>>[];
    if (otherChargesAmount > 0) {
      other.add(line(
        key: 'other',
        name: 'Other Charges',
        amount: otherChargesAmount,
      ));
    }

    double sum(List<Map<String, dynamic>> rows) =>
        rows.fold<double>(0, (s, r) => s + ((r['amount'] as num?)?.toDouble() ?? 0));

    return {
      'taxes': taxes,
      'maintenance': maintenance,
      'otherCharges': other,
      'taxesSubtotal': sum(taxes),
      'maintenanceSubtotal': sum(maintenance),
      'otherChargesSubtotal': sum(other),
    };
  }

  String get displayStatus {
    if (isBooked) return 'BOOKING CONFIRMED';
    if (isRejected) return 'REJECTED';
    if (isExpired) return 'EXPIRED';
    return 'PROPOSAL SENT';
  }

  String get validityNotice =>
      'This proposal is valid till ${DateFormat('dd MMMM yyyy').format(expiryDate)}';

  factory CrmProposal.fromJson(Map<String, dynamic> json) {
    return CrmProposal(
      id: json['id']?.toString() ?? '',
      leadId: json['leadId']?.toString() ?? '',
      revision: (json['revision'] as num?)?.toInt() ?? 1,
      status: json['status']?.toString() ?? 'ACTIVE',
      createdAt: json['createdAt'] != null
          ? (DateTime.tryParse(json['createdAt'].toString())?.toLocal() ?? DateTime.now())
          : DateTime.now(),
      expiryDate: json['expiryDate'] != null
          ? (DateTime.tryParse(json['expiryDate'].toString())?.toLocal() ??
              DateTime.now().add(const Duration(days: 7)))
          : DateTime.now().add(const Duration(days: 7)),
      clientName: json['clientName']?.toString() ?? '',
      clientPhone: json['clientPhone']?.toString() ?? '',
      clientEmail: json['clientEmail']?.toString() ?? '',
      clientAddress: json['clientAddress']?.toString() ?? '',
      projectId: json['projectId']?.toString() ?? '',
      projectName: json['projectName']?.toString() ?? '',
      towerId: json['towerId']?.toString() ?? '',
      towerName: json['towerName']?.toString() ?? '',
      unitId: json['unitId']?.toString() ?? '',
      unitNo: json['unitNo']?.toString() ?? '',
      unitType: json['unitType']?.toString() ?? '',
      floorNo: (json['floorNo'] as num?)?.toInt() ?? 0,
      carpetArea: (json['carpetArea'] as num?)?.toDouble() ?? 0.0,
      superBuiltUp: (json['superBuiltUp'] as num?)?.toDouble() ?? 0.0,
      areaUnit: json['areaUnit']?.toString() ?? 'sq.ft',
      baseRate: (json['baseRate'] as num?)?.toDouble() ?? 0.0,
      basePrice: (json['basePrice'] as num?)?.toDouble() ?? 0.0,
      plc: (json['plc'] as num?)?.toDouble() ?? 0.0,
      frc: (json['frc'] as num?)?.toDouble() ?? 0.0,
      developmentCharges: (json['developmentCharges'] as num?)?.toDouble() ?? 0.0,
      parkingCharges: (json['parkingCharges'] as num?)?.toDouble() ?? 0.0,
      maintenanceCharges: (json['maintenanceCharges'] as num?)?.toDouble() ?? 0.0,
      gstPercentage: (json['gstPercentage'] as num?)?.toDouble() ?? 5.0,
      gstAmount: (json['gstAmount'] as num?)?.toDouble() ?? 0.0,
      stampDutyPercentage: (json['stampDutyPercentage'] as num?)?.toDouble() ?? 6.0,
      stampDutyAmount: (json['stampDutyAmount'] as num?)?.toDouble() ?? 0.0,
      registrationCharges: (json['registrationCharges'] as num?)?.toDouble() ?? 0.0,
      otherChargesAmount: (json['otherChargesAmount'] as num?)?.toDouble() ??
          (json['otherCharges'] as num?)?.toDouble() ??
          0.0,
      discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0.0,
      grandTotal: (json['grandTotal'] as num?)?.toDouble() ?? 0.0,
      paymentSchedule: (json['paymentSchedule'] is List)
          ? (json['paymentSchedule'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList()
          : const [],
      paymentTermTemplateId: json['paymentTermTemplateId']?.toString(),
      paymentTermTemplateName: json['paymentTermTemplateName']?.toString(),
      description: json['description']?.toString() ?? '',
      disclaimer: json['disclaimer']?.toString() ?? '',
      additionalRemarks: json['additionalRemarks']?.toString() ?? '',
      createdById: (json['createdById'] as num?)?.toInt(),
      createdByName: json['createdByName']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'leadId': leadId,
        'revision': revision,
        'status': status,
        'createdAt': createdAt.toIso8601String(),
        'expiryDate': expiryDate.toIso8601String(),
        'clientName': clientName,
        'clientPhone': clientPhone,
        'clientEmail': clientEmail,
        'clientAddress': clientAddress,
        'projectId': projectId,
        'projectName': projectName,
        'towerId': towerId,
        'towerName': towerName,
        'unitId': unitId,
        'unitNo': unitNo,
        'unitType': unitType,
        'floorNo': floorNo,
        'carpetArea': carpetArea,
        'superBuiltUp': superBuiltUp,
        'areaUnit': areaUnit,
        'baseRate': baseRate,
        'basePrice': basePrice,
        'plc': plc,
        'frc': frc,
        'developmentCharges': developmentCharges,
        'parkingCharges': parkingCharges,
        'maintenanceCharges': maintenanceCharges,
        'gstPercentage': gstPercentage,
        'gstAmount': gstAmount,
        'stampDutyPercentage': stampDutyPercentage,
        'stampDutyAmount': stampDutyAmount,
        'registrationCharges': registrationCharges,
        'otherChargesAmount': otherChargesAmount,
        'discountAmount': discountAmount,
        'grandTotal': grandTotal,
        'paymentSchedule': paymentSchedule,
        'paymentTermTemplateId': paymentTermTemplateId,
        'paymentTermTemplateName': paymentTermTemplateName,
        'description': description,
        'disclaimer': disclaimer,
        'additionalRemarks': additionalRemarks,
        'createdById': createdById,
        'createdByName': createdByName,
      };
}

class CrmCustomerLog {
  final String id;
  final String title;
  final String description;
  final String type; // 'CALL', 'VISIT_SCHEDULED', 'VISIT_DONE', 'SALES_MANAGER_APPOINTED', 'FOLLOW_UP', 'UNIT_SHOWN', 'PROPOSAL_GENERATED', 'STATUS_CHANGE'
  final DateTime timestamp;
  final String? performedByName;
  final int? performedById;
  final Map<String, dynamic>? metadata;

  const CrmCustomerLog({
    required this.id,
    required this.title,
    required this.description,
    required this.type,
    required this.timestamp,
    this.performedByName,
    this.performedById,
    this.metadata,
  });

  factory CrmCustomerLog.fromJson(Map<String, dynamic> json) {
    return CrmCustomerLog(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      type: json['type']?.toString() ?? 'NOTE',
      timestamp: json['timestamp'] != null
          ? (DateTime.tryParse(json['timestamp'].toString())?.toLocal() ?? DateTime.now())
          : DateTime.now(),
      performedByName: json['performedByName']?.toString(),
      performedById: (json['performedById'] as num?)?.toInt(),
      metadata: json['metadata'] is Map ? Map<String, dynamic>.from(json['metadata'] as Map) : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'type': type,
        'timestamp': timestamp.toIso8601String(),
        'performedByName': performedByName,
        'performedById': performedById,
        if (metadata != null) 'metadata': metadata,
      };
}

// ---------------------------------------------------------------------------
// WhatsApp Automation Models
// ---------------------------------------------------------------------------

class CrmWhatsappTrigger {
  const CrmWhatsappTrigger({
    required this.id,
    required this.event,
    required this.name,
    this.enabled = true,
    required this.messageTemplate,
    this.messageType = 'TEXT',
    this.templateId,
    this.templateName,
    this.templateEndpoint,
    this.headerMediaUrl,
    this.headerType,
    this.language = 'en_US',
    this.mediaUrl = '',
    this.includeCalendarLink = false,
    this.locationUrl = '',
  });

  final String id;
  final String event;
  final String name;
  final bool enabled;
  final String messageTemplate;
  final String messageType; // 'TEXT' | 'TEMPLATE'
  final String? templateId;
  final String? templateName;
  final String? templateEndpoint;
  final String? headerMediaUrl;
  final String? headerType;
  final String language;
  final String mediaUrl;
  final bool includeCalendarLink;
  final String locationUrl;

  CrmWhatsappTrigger copyWith({
    String? id,
    String? event,
    String? name,
    bool? enabled,
    String? messageTemplate,
    String? messageType,
    String? templateId,
    String? templateName,
    String? templateEndpoint,
    String? headerMediaUrl,
    String? headerType,
    String? language,
    String? mediaUrl,
    bool? includeCalendarLink,
    String? locationUrl,
    bool clearTemplate = false,
  }) {
    return CrmWhatsappTrigger(
      id: id ?? this.id,
      event: event ?? this.event,
      name: name ?? this.name,
      enabled: enabled ?? this.enabled,
      messageTemplate: messageTemplate ?? this.messageTemplate,
      messageType: messageType ?? this.messageType,
      templateId: clearTemplate ? null : (templateId ?? this.templateId),
      templateName: clearTemplate ? null : (templateName ?? this.templateName),
      templateEndpoint: templateEndpoint ?? this.templateEndpoint,
      headerMediaUrl: headerMediaUrl ?? this.headerMediaUrl,
      headerType: headerType ?? this.headerType,
      language: language ?? this.language,
      mediaUrl: mediaUrl ?? this.mediaUrl,
      includeCalendarLink: includeCalendarLink ?? this.includeCalendarLink,
      locationUrl: locationUrl ?? this.locationUrl,
    );
  }

  factory CrmWhatsappTrigger.fromJson(Map<String, dynamic> json) {
    return CrmWhatsappTrigger(
      id: json['id']?.toString() ?? '',
      event: json['event']?.toString() ?? 'LEAD_CREATED',
      name: json['name']?.toString() ?? '',
      enabled: json['enabled'] != false,
      messageTemplate: json['messageTemplate']?.toString() ?? '',
      messageType: json['messageType']?.toString() ?? 'TEXT',
      templateId: json['templateId']?.toString(),
      templateName: json['templateName']?.toString(),
      templateEndpoint: json['templateEndpoint']?.toString(),
      headerMediaUrl: json['headerMediaUrl']?.toString(),
      headerType: json['headerType']?.toString(),
      language: json['language']?.toString() ?? 'en_US',
      mediaUrl: json['mediaUrl']?.toString() ?? '',
      includeCalendarLink: json['includeCalendarLink'] == true,
      locationUrl: json['locationUrl']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'event': event,
        'name': name,
        'enabled': enabled,
        'messageTemplate': messageTemplate,
        'messageType': messageType,
        'templateId': templateId,
        'templateName': templateName,
        'templateEndpoint': templateEndpoint,
        'headerMediaUrl': headerMediaUrl,
        'headerType': headerType,
        'language': language,
        'mediaUrl': mediaUrl,
        'includeCalendarLink': includeCalendarLink,
        'locationUrl': locationUrl,
      };
}

class CrmWhatsappConfig {
  const CrmWhatsappConfig({
    required this.enabled,
    required this.provider,
    required this.apiBase,
    required this.apiUrl,
    required this.apiKey,
    this.hasApiKey = false,
    required this.senderId,
    this.defaultCalendarLink = '',
    this.defaultBrochureUrl = '',
    this.defaultBrochureName = 'Legacy_Tower_Brochure.pdf',
    required this.defaultLocationUrl,
    required this.defaultProjectName,
    this.connectionStatus = 'NOT_CONFIGURED',
    this.lastVerifiedAt,
    this.lastVerificationResult,
    required this.triggers,
  });

  final bool enabled;
  final String provider;
  final String apiBase;
  final String apiUrl;
  final String apiKey;
  final bool hasApiKey;
  final String senderId;
  final String defaultCalendarLink;
  final String defaultBrochureUrl;
  final String defaultBrochureName;
  final String defaultLocationUrl;
  final String defaultProjectName;
  final String connectionStatus; // 'NOT_CONFIGURED' | 'CONFIGURED_UNVERIFIED' | 'CONNECTED_VERIFIED'
  final String? lastVerifiedAt;
  final String? lastVerificationResult;
  final List<CrmWhatsappTrigger> triggers;

  CrmWhatsappConfig copyWith({
    bool? enabled,
    String? provider,
    String? apiBase,
    String? apiUrl,
    String? apiKey,
    bool? hasApiKey,
    String? senderId,
    String? defaultCalendarLink,
    String? defaultBrochureUrl,
    String? defaultBrochureName,
    String? defaultLocationUrl,
    String? defaultProjectName,
    String? connectionStatus,
    String? lastVerifiedAt,
    String? lastVerificationResult,
    List<CrmWhatsappTrigger>? triggers,
  }) {
    return CrmWhatsappConfig(
      enabled: enabled ?? this.enabled,
      provider: provider ?? this.provider,
      apiBase: apiBase ?? this.apiBase,
      apiUrl: apiUrl ?? this.apiUrl,
      apiKey: apiKey ?? this.apiKey,
      hasApiKey: hasApiKey ?? this.hasApiKey,
      senderId: senderId ?? this.senderId,
      defaultCalendarLink: defaultCalendarLink ?? this.defaultCalendarLink,
      defaultBrochureUrl: defaultBrochureUrl ?? this.defaultBrochureUrl,
      defaultBrochureName: defaultBrochureName ?? this.defaultBrochureName,
      defaultLocationUrl: defaultLocationUrl ?? this.defaultLocationUrl,
      defaultProjectName: defaultProjectName ?? this.defaultProjectName,
      connectionStatus: connectionStatus ?? this.connectionStatus,
      lastVerifiedAt: lastVerifiedAt ?? this.lastVerifiedAt,
      lastVerificationResult: lastVerificationResult ?? this.lastVerificationResult,
      triggers: triggers ?? this.triggers,
    );
  }

  factory CrmWhatsappConfig.fromJson(Map<String, dynamic> json) {
    final rawTriggers = json['triggers'];
    final list = <CrmWhatsappTrigger>[];
    if (rawTriggers is List) {
      for (final t in rawTriggers) {
        if (t is Map) {
          list.add(CrmWhatsappTrigger.fromJson(Map<String, dynamic>.from(t)));
        }
      }
    }
    return CrmWhatsappConfig(
      enabled: json['enabled'] != false,
      provider: json['provider']?.toString() ?? 'botbiz',
      apiBase: json['apiBase']?.toString() ?? 'https://dash.botbiz.io/api/v1',
      apiUrl: json['apiUrl']?.toString() ?? 'https://dash.botbiz.io/api/v1/whatsapp/send',
      apiKey: json['apiKey']?.toString() ?? '',
      hasApiKey: json['hasApiKey'] == true,
      senderId: json['senderId']?.toString() ?? '',
      defaultCalendarLink: json['defaultCalendarLink']?.toString() ?? json['calendarLink']?.toString() ?? json['calendar_link']?.toString() ?? '',
      defaultBrochureUrl: json['defaultBrochureUrl']?.toString() ?? '',
      defaultBrochureName: json['defaultBrochureName']?.toString() ?? 'Legacy_Tower_Brochure.pdf',
      defaultLocationUrl: json['defaultLocationUrl']?.toString() ?? '',
      defaultProjectName: json['defaultProjectName']?.toString() ?? 'Legacy Tower',
      connectionStatus: json['connectionStatus']?.toString() ?? 'NOT_CONFIGURED',
      lastVerifiedAt: json['lastVerifiedAt']?.toString(),
      lastVerificationResult: json['lastVerificationResult']?.toString(),
      triggers: list,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'provider': provider,
        'apiBase': apiBase,
        'apiUrl': apiUrl,
        'apiKey': apiKey,
        'senderId': senderId,
        'defaultCalendarLink': defaultCalendarLink,
        'defaultBrochureUrl': defaultBrochureUrl,
        'defaultBrochureName': defaultBrochureName,
        'defaultLocationUrl': defaultLocationUrl,
        'defaultProjectName': defaultProjectName,
        'triggers': triggers.map((t) => t.toJson()).toList(),
      };
}

class BotbizTemplateModel {
  const BotbizTemplateModel({
    required this.id,
    required this.name,
    required this.language,
    this.category,
    required this.status,
    this.variableCount,
    this.headerFormat,
    this.headerExampleUrl,
    this.headerExampleText,
    this.bodyText,
    this.bodyExampleVariables = const [],
  });

  final String id;
  final String name;
  final String language;
  final String? category;
  final String status; // 'APPROVED' | 'PENDING' | 'REJECTED' | 'PAUSED' | 'DISABLED' | 'UNKNOWN'
  final int? variableCount;
  final String? headerFormat;
  final String? headerExampleUrl;
  final String? headerExampleText;
  final String? bodyText;
  final List<String> bodyExampleVariables;

  factory BotbizTemplateModel.fromJson(Map<String, dynamic> json) {
    final rawVars = json['bodyExampleVariables'];
    final vars = <String>[];
    if (rawVars is List) {
      for (final v in rawVars) {
        if (v != null) vars.add(v.toString());
      }
    }
    return BotbizTemplateModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      language: json['language']?.toString() ?? 'en_US',
      category: json['category']?.toString(),
      status: json['status']?.toString() ?? 'UNKNOWN',
      variableCount: json['variableCount'] is num ? (json['variableCount'] as num).toInt() : null,
      headerFormat: json['headerFormat']?.toString(),
      headerExampleUrl: json['headerExampleUrl']?.toString(),
      headerExampleText: json['headerExampleText']?.toString(),
      bodyText: json['bodyText']?.toString(),
      bodyExampleVariables: vars,
    );
  }
}

class CrmWhatsappLogItem {
  const CrmWhatsappLogItem({
    required this.id,
    required this.phone,
    required this.event,
    this.leadId,
    required this.message,
    this.messageType,
    this.templateId,
    this.waMessageId,
    this.mediaUrl,
    required this.status,
    this.error,
    required this.timestamp,
  });

  final String id;
  final String phone;
  final String event;
  final String? leadId;
  final String message;
  final String? messageType;
  final String? templateId;
  final String? waMessageId;
  final String? mediaUrl;
  final String status;
  final String? error;
  final String timestamp;

  factory CrmWhatsappLogItem.fromJson(Map<String, dynamic> json) {
    return CrmWhatsappLogItem(
      id: json['id']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      event: json['event']?.toString() ?? '',
      leadId: json['leadId']?.toString(),
      message: json['message']?.toString() ?? '',
      messageType: json['messageType']?.toString(),
      templateId: json['templateId']?.toString(),
      waMessageId: json['waMessageId']?.toString(),
      mediaUrl: json['mediaUrl']?.toString(),
      status: json['status']?.toString() ?? 'SENT',
      error: json['error']?.toString(),
      timestamp: json['timestamp']?.toString() ?? '',
    );
  }
}
