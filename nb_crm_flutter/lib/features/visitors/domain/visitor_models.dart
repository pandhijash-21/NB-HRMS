/// Top-left brand chip on the printable / Expected Pass badge dialog.
/// Keep spelling exactly as product requested (including "Projets").
const String kVisitorPassBrandBadge = 'NB Infra Projets LTD';

/// Staff desk check-in/out timestamps (include seconds).
const String kVisitorStaffTimePattern = 'hh:mm:ss a';

/// Visitor-facing pass / public pages / messages (no seconds).
const String kVisitorFacingTimePattern = 'hh:mm a';

const String kVisitorBuildingRequiredMessage = 'Add a building before checking in';

bool visitorHasBuildingAssigned({String? buildingId, String? buildingName}) {
  final id = buildingId?.trim() ?? '';
  if (id.isNotEmpty) return true;
  final name = buildingName?.trim() ?? '';
  return name.isNotEmpty && name != '—';
}

class VisitorLog {
  final String id;
  final String? passNumber;
  final String? qrToken;
  final String? entryCode;
  final String? passLink;
  final String visitorName;
  final String phoneNumber;
  final String? email;
  final String? companyName;
  final String? clientName;
  final String? photoUrl;
  final String? govIdType;
  final String? govIdNumber;
  final String visitorType;
  final String purpose;
  final String? meetingLocation;
  final int hostEmployeeId;
  final String? hostEmployeeName;
  final String? hostDepartment;
  final String status;
  final DateTime checkInTime;
  final DateTime? checkOutTime;
  final DateTime? expectedAt;
  final int? durationMinutes;
  final String? assetsDeclared;
  final String? vehicleNumber;
  final String? remarks;
  final String? receptionistId;
  final String? buildingId;
  final String? buildingName;
  final String? subOrganization;
  final int? assignedToEmployeeId;
  final String? assignedToName;
  final int? currentlyHandledById;
  final String? currentlyHandledByName;
  final String? hubPartnerId;
  final bool isNewCp;
  final bool isTest;
  final int membersCount;
  final String? memberNames;
  final String? referredByCpId;
  final String? referredByCpName;
  final String? crmLeadId;
  final String? checkInVia;
  final List<Map<String, dynamic>> comments;

  const VisitorLog({
    required this.id,
    this.passNumber,
    this.qrToken,
    this.entryCode,
    this.passLink,
    required this.visitorName,
    required this.phoneNumber,
    this.email,
    this.companyName,
    this.clientName,
    this.photoUrl,
    this.govIdType,
    this.govIdNumber,
    required this.visitorType,
    required this.purpose,
    this.meetingLocation,
    required this.hostEmployeeId,
    this.hostEmployeeName,
    this.hostDepartment,
    required this.status,
    required this.checkInTime,
    this.checkOutTime,
    this.expectedAt,
    this.durationMinutes,
    this.assetsDeclared,
    this.vehicleNumber,
    this.remarks,
    this.receptionistId,
    this.buildingId,
    this.buildingName,
    this.subOrganization,
    this.assignedToEmployeeId,
    this.assignedToName,
    this.currentlyHandledById,
    this.currentlyHandledByName,
    this.hubPartnerId,
    this.isNewCp = false,
    this.isTest = false,
    this.membersCount = 1,
    this.memberNames,
    this.referredByCpId,
    this.referredByCpName,
    this.crmLeadId,
    this.checkInVia,
    this.comments = const [],
  });

  factory VisitorLog.fromJson(Map<String, dynamic> json) {
    final rawComments = json['comments'];
    final parsedComments = rawComments is List
        ? rawComments
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : const <Map<String, dynamic>>[];
    return VisitorLog(
      id: json['id']?.toString() ?? '',
      passNumber: json['passNumber']?.toString() ?? json['pass_number']?.toString(),
      qrToken: json['qrToken']?.toString() ?? json['qr_token']?.toString(),
      entryCode: json['entryCode']?.toString() ?? json['entry_code']?.toString(),
      passLink: json['passLink']?.toString() ?? json['pass_link']?.toString(),
      visitorName: json['visitorName']?.toString() ?? json['visitor_name']?.toString() ?? 'Visitor',
      phoneNumber: json['phoneNumber']?.toString() ?? json['phone_number']?.toString() ?? '',
      email: json['email']?.toString(),
      companyName: json['companyName']?.toString() ?? json['company_name']?.toString(),
      clientName: json['clientName']?.toString() ?? json['client_name']?.toString(),
      photoUrl: json['photoUrl']?.toString() ?? json['photo_url']?.toString(),
      govIdType: json['govIdType']?.toString() ?? json['gov_id_type']?.toString(),
      govIdNumber: json['govIdNumber']?.toString() ?? json['gov_id_number']?.toString(),
      visitorType: json['visitorType']?.toString() ?? json['visitor_type']?.toString() ?? 'CLIENT',
      purpose: json['purpose']?.toString() ?? '',
      meetingLocation: json['meetingLocation']?.toString() ?? json['meeting_location']?.toString(),
      hostEmployeeId: (json['hostEmployeeId'] ?? json['host_employee_id'] as num?)?.toInt() ?? 0,
      hostEmployeeName: json['hostEmployeeName']?.toString() ??
          json['host_employee_name']?.toString() ??
          json['hostName']?.toString() ??
          json['host_name']?.toString(),
      hostDepartment: json['hostDepartment']?.toString() ?? json['host_department']?.toString(),
      status: json['status']?.toString() ?? 'CHECKED_IN',
      checkInTime: DateTime.tryParse(json['checkInTime']?.toString() ?? json['check_in_time']?.toString() ?? '') ?? DateTime.now(),
      checkOutTime: json['checkOutTime'] != null
          ? DateTime.tryParse(json['checkOutTime'].toString())
          : (json['check_out_time'] != null ? DateTime.tryParse(json['check_out_time'].toString()) : null),
      expectedAt: json['expectedAt'] != null
          ? DateTime.tryParse(json['expectedAt'].toString())
          : (json['expected_at'] != null ? DateTime.tryParse(json['expected_at'].toString()) : null),
      durationMinutes: (json['durationMinutes'] ?? json['duration_minutes'] as num?)?.toInt(),
      assetsDeclared: json['assetsDeclared']?.toString() ?? json['assets_declared']?.toString(),
      vehicleNumber: json['vehicleNumber']?.toString() ?? json['vehicle_number']?.toString(),
      remarks: json['remarks']?.toString(),
      receptionistId: json['receptionistId']?.toString() ?? json['receptionist_id']?.toString(),
      buildingId: json['buildingId']?.toString() ?? json['building_id']?.toString(),
      buildingName: json['buildingName']?.toString() ?? json['building_name']?.toString(),
      subOrganization: json['subOrganization']?.toString() ?? json['sub_organization']?.toString(),
      assignedToEmployeeId: (json['assignedToEmployeeId'] ?? json['assigned_to_employee_id'] as num?)?.toInt(),
      assignedToName: json['assignedToName']?.toString() ?? json['assigned_to_name']?.toString(),
      currentlyHandledById: (json['currentlyHandledById'] ?? json['currently_handled_by_id'] as num?)?.toInt(),
      currentlyHandledByName: json['currentlyHandledByName']?.toString() ?? json['currently_handled_by_name']?.toString(),
      hubPartnerId: json['hubPartnerId']?.toString() ?? json['hub_partner_id']?.toString(),
      isNewCp: json['isNewCp'] == true || json['is_new_cp'] == true,
      isTest: json['isTest'] == true || json['is_test'] == true,
      membersCount: (json['membersCount'] ?? json['members_count'] as num?)?.toInt() ?? 1,
      memberNames: json['memberNames']?.toString() ?? json['member_names']?.toString(),
      referredByCpId: json['referredByCpId']?.toString() ?? json['referred_by_cp_id']?.toString(),
      referredByCpName: json['referredByCpName']?.toString() ?? json['referred_by_cp_name']?.toString(),
      crmLeadId: json['crmLeadId']?.toString() ?? json['crm_lead_id']?.toString(),
      checkInVia: json['checkInVia']?.toString() ?? json['check_in_via']?.toString(),
      comments: parsedComments,
    );
  }

  bool get isCheckedIn => status == 'CHECKED_IN';
  bool get isExpected => status == 'EXPECTED';
  bool get isCheckedOut => status == 'CHECKED_OUT';

  bool get hasBuildingAssigned =>
      visitorHasBuildingAssigned(buildingId: buildingId, buildingName: buildingName);

  bool get isCpVisitor {
    final t = visitorType.toUpperCase();
    return t == 'CHANNEL_PARTNER' || t == 'VISITOR_CP';
  }

  bool get isCpCustomer => visitorType.toUpperCase() == 'CP_CUSTOMER';

  int get currentStayMinutes {
    if (checkOutTime != null && durationMinutes != null) {
      return durationMinutes!;
    }
    final diff = DateTime.now().difference(checkInTime).inMinutes;
    return diff > 0 ? diff : 1;
  }

  bool isOverstay(int thresholdHours) {
    if (!isCheckedIn) return false;
    return currentStayMinutes > (thresholdHours * 60);
  }
}

class VisitorScanResult {
  final String action;
  final VisitorLog visitor;

  const VisitorScanResult({
    required this.action,
    required this.visitor,
  });

  factory VisitorScanResult.fromJson(Map<String, dynamic> json) {
    final visitorRaw = json['visitor'];
    return VisitorScanResult(
      action: (json['action'] ?? '').toString().toUpperCase(),
      visitor: visitorRaw is Map
          ? VisitorLog.fromJson(Map<String, dynamic>.from(visitorRaw))
          : VisitorLog.fromJson(json),
    );
  }

  bool get isCheckedIn => action == 'CHECKED_IN' || action.contains('CHECK_IN') || action.contains('CHECKIN');
  bool get isCheckedOut => action == 'CHECKED_OUT' || action.contains('CHECK_OUT') || action.contains('CHECKOUT');
}

class VisitorCpOption {
  final String id;
  final String visitorName;
  final String phoneNumber;
  final String? companyName;
  final String? email;
  final String visitorType;
  final bool isNewCp;
  final String? hubPartnerId;
  final DateTime? lastVisitDate;

  const VisitorCpOption({
    required this.id,
    required this.visitorName,
    required this.phoneNumber,
    this.companyName,
    this.email,
    this.visitorType = 'VISITOR_CP',
    this.isNewCp = true,
    this.hubPartnerId,
    this.lastVisitDate,
  });

  String get displayName {
    final firm = (companyName ?? '').trim();
    final name = visitorName.trim();
    if (firm.isNotEmpty && name.isNotEmpty) return '$name ($firm)';
    if (name.isNotEmpty) return name;
    if (firm.isNotEmpty) return firm;
    return phoneNumber;
  }

  factory VisitorCpOption.fromJson(Map<String, dynamic> json) {
    return VisitorCpOption(
      id: json['id']?.toString() ?? '',
      visitorName: json['visitorName']?.toString() ?? json['visitor_name']?.toString() ?? '',
      phoneNumber: json['phoneNumber']?.toString() ?? json['phone_number']?.toString() ?? '',
      companyName: json['companyName']?.toString() ?? json['company_name']?.toString(),
      email: json['email']?.toString(),
      visitorType: json['visitorType']?.toString() ?? json['visitor_type']?.toString() ?? 'VISITOR_CP',
      isNewCp: json['isNewCp'] == true || json['is_new_cp'] == true || true,
      hubPartnerId: json['hubPartnerId']?.toString() ?? json['hub_partner_id']?.toString(),
      lastVisitDate: json['lastVisitDate'] != null
          ? DateTime.tryParse(json['lastVisitDate'].toString())
          : (json['checkInTime'] != null ? DateTime.tryParse(json['checkInTime'].toString()) : null),
    );
  }
}

class CpCustomerMatch {
  final String? leadId;
  final String? leadName;
  final String? phone;
  final String? email;
  final String? companyName;
  final String? currentCpId;
  final String? currentCpName;
  final int score;
  final List<String> matchedFields;

  const CpCustomerMatch({
    this.leadId,
    this.leadName,
    this.phone,
    this.email,
    this.companyName,
    this.currentCpId,
    this.currentCpName,
    this.score = 0,
    this.matchedFields = const [],
  });

  factory CpCustomerMatch.fromJson(Map<String, dynamic> json) {
    final rawFields = json['matchedFields'] ?? json['matched_fields'];
    return CpCustomerMatch(
      leadId: (json['leadId'] ?? json['crmLeadId'] ?? json['id'])?.toString(),
      leadName: (json['leadName'] ?? json['name'] ?? json['visitorName'])?.toString(),
      phone: (json['phone'] ?? json['phoneNumber'])?.toString(),
      email: json['email']?.toString(),
      companyName: (json['companyName'] ?? json['company'])?.toString(),
      currentCpId: (json['currentCpId'] ?? json['hubPartnerId'] ?? json['cpId'])?.toString(),
      currentCpName: (json['currentCpName'] ?? json['cpName'] ?? json['referredByCpName'])?.toString(),
      score: (json['score'] ?? json['cpMatchScore'] as num?)?.toInt() ?? 0,
      matchedFields: rawFields is List ? rawFields.map((e) => e.toString()).toList() : const [],
    );
  }
}

class VisitorStats {
  final int inBuilding;
  final int expectedToday;
  final int checkedOutToday;
  final int totalToday;
  final int overstayCount;
  final int couriersPending;

  const VisitorStats({
    this.inBuilding = 0,
    this.expectedToday = 0,
    this.checkedOutToday = 0,
    this.totalToday = 0,
    this.overstayCount = 0,
    this.couriersPending = 0,
  });

  factory VisitorStats.fromJson(Map<String, dynamic> json) {
    return VisitorStats(
      inBuilding: (json['inBuilding'] as num?)?.toInt() ?? 0,
      expectedToday: (json['expectedToday'] as num?)?.toInt() ?? 0,
      checkedOutToday: (json['checkedOutToday'] as num?)?.toInt() ?? 0,
      totalToday: (json['totalToday'] as num?)?.toInt() ?? 0,
      overstayCount: (json['overstayCount'] as num?)?.toInt() ?? 0,
      couriersPending: (json['couriersPending'] as num?)?.toInt() ?? 0,
    );
  }
}

class ReturningVisitorProfile {
  final String visitorName;
  final String phoneNumber;
  final String? email;
  final String? companyName;
  final String? photoUrl;
  final String? govIdType;
  final String? govIdNumber;
  final String visitorType;
  final int totalVisits;
  final DateTime? lastVisitDate;
  final int? lastHostId;
  final bool isChannelPartner;
  final bool isVisitorCp;
  final String? hubPartnerId;
  final int? assignedToEmployeeId;
  final String? assignedToName;
  final bool isNewCp;
  final bool isTest;
  final String? crmLeadId;
  final String? crmLeadName;
  final String? crmLeadStatus;
  final String? crmLeadCpName;
  final String? crmLeadHubPartnerId;
  final List<Map<String, dynamic>> crmLeadCpTransfers;
  final int matchScore;
  final List<String> matchedFields;
  final List<Map<String, dynamic>> cpCandidates;

  const ReturningVisitorProfile({
    required this.visitorName,
    required this.phoneNumber,
    this.email,
    this.companyName,
    this.photoUrl,
    this.govIdType,
    this.govIdNumber,
    required this.visitorType,
    this.totalVisits = 1,
    this.lastVisitDate,
    this.lastHostId,
    this.isChannelPartner = false,
    this.isVisitorCp = false,
    this.hubPartnerId,
    this.assignedToEmployeeId,
    this.assignedToName,
    this.isNewCp = false,
    this.isTest = false,
    this.crmLeadId,
    this.crmLeadName,
    this.crmLeadStatus,
    this.crmLeadCpName,
    this.crmLeadHubPartnerId,
    this.crmLeadCpTransfers = const [],
    this.matchScore = 0,
    this.matchedFields = const [],
    this.cpCandidates = const [],
  });

  bool get isCpSelf {
    final t = visitorType.toUpperCase();
    return isChannelPartner ||
        isVisitorCp ||
        t == 'CHANNEL_PARTNER' ||
        t == 'VISITOR_CP' ||
        t == 'VISITOR_CA' ||
        t == 'VISITOR_DSA' ||
        t == 'CP' ||
        t == 'CA' ||
        t == 'DSA';
  }

  /// Transfer UI is only for CP customers (leads referred by a CP), not the CP themselves.
  bool get canTransferCustomerToCp =>
      crmLeadId != null && crmLeadId!.isNotEmpty && !isCpSelf;

  factory ReturningVisitorProfile.fromJson(Map<String, dynamic> json) {
    final rawTransfers = json['crmLeadCpTransfers'];
    return ReturningVisitorProfile(
      visitorName: json['visitorName']?.toString() ?? '',
      phoneNumber: json['phoneNumber']?.toString() ?? '',
      email: json['email']?.toString(),
      companyName: json['companyName']?.toString(),
      photoUrl: json['photoUrl']?.toString(),
      govIdType: json['govIdType']?.toString(),
      govIdNumber: json['govIdNumber']?.toString(),
      visitorType: json['visitorType']?.toString() ?? 'CLIENT',
      totalVisits: (json['totalVisits'] as num?)?.toInt() ?? 1,
      lastVisitDate: json['lastVisitDate'] != null ? DateTime.tryParse(json['lastVisitDate'].toString()) : null,
      lastHostId: (json['lastHostId'] as num?)?.toInt(),
      isChannelPartner: json['isChannelPartner'] == true,
      isVisitorCp: json['isVisitorCp'] == true || json['is_visitor_cp'] == true,
      hubPartnerId: json['hubPartnerId']?.toString(),
      assignedToEmployeeId: (json['assignedToEmployeeId'] as num?)?.toInt(),
      assignedToName: json['assignedToName']?.toString(),
      isNewCp: json['isNewCp'] == true,
      crmLeadId: json['crmLeadId']?.toString(),
      crmLeadName: json['crmLeadName']?.toString(),
      crmLeadStatus: json['crmLeadStatus']?.toString(),
      crmLeadCpName: json['crmLeadCpName']?.toString(),
      crmLeadHubPartnerId: json['crmLeadHubPartnerId']?.toString(),
      crmLeadCpTransfers: rawTransfers is List
          ? rawTransfers.map((e) => Map<String, dynamic>.from(e as Map)).toList()
          : const [],
      matchScore: (json['matchScore'] as num?)?.toInt() ?? 0,
      matchedFields: (json['matchedFields'] is List)
          ? (json['matchedFields'] as List).map((e) => e.toString()).toList()
          : const [],
      cpCandidates: (json['cpCandidates'] is List)
          ? (json['cpCandidates'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList()
          : const [],
    );
  }
}

class ChannelPartnerOption {
  final String id;
  final String role;
  final String email;
  final String? phone;
  final String? companyOrFirmName;
  final String? contactPersonName;
  final int? assignedToEmployeeId;
  final String? assignedToName;
  final bool isNewCp;

  const ChannelPartnerOption({
    required this.id,
    this.role = 'CP',
    this.email = '',
    this.phone,
    this.companyOrFirmName,
    this.contactPersonName,
    this.assignedToEmployeeId,
    this.assignedToName,
    this.isNewCp = false,
  });

  String get displayName {
    final firm = (companyOrFirmName ?? '').trim();
    final contact = (contactPersonName ?? '').trim();
    if (firm.isNotEmpty && contact.isNotEmpty) return '$contact ($firm)';
    if (contact.isNotEmpty) return contact;
    if (firm.isNotEmpty) return firm;
    return email.isNotEmpty ? email : id;
  }

  factory ChannelPartnerOption.fromJson(Map<String, dynamic> json) {
    return ChannelPartnerOption(
      id: (json['id'] ?? '').toString(),
      role: (json['role'] ?? 'CP').toString().toUpperCase(),
      email: (json['email'] ?? '').toString(),
      phone: json['phone']?.toString(),
      companyOrFirmName: (json['company_or_firm_name'] ?? json['companyOrFirmName'] ?? json['firmName'])?.toString(),
      contactPersonName: (json['contact_person_name'] ?? json['contactPersonName'] ?? json['name'])?.toString(),
      assignedToEmployeeId: (json['assigned_to_employee_id'] ?? json['assignedToEmployeeId'] as num?)?.toInt(),
      assignedToName: (json['assigned_to_name'] ?? json['assignedToName'])?.toString(),
      isNewCp: json['is_new_cp'] == true || json['isNewCp'] == true,
    );
  }
}

class CourierLog {
  final String id;
  final String courierCompany;
  final String? trackingNumber;
  final String? senderName;
  final int recipientId;
  final String? recipientName;
  final DateTime receivedAt;
  final DateTime? collectedAt;
  final String status;
  final String? remarks;
  final String? buildingId;

  const CourierLog({
    required this.id,
    required this.courierCompany,
    this.trackingNumber,
    this.senderName,
    required this.recipientId,
    this.recipientName,
    required this.receivedAt,
    this.collectedAt,
    required this.status,
    this.remarks,
    this.buildingId,
  });

  factory CourierLog.fromJson(Map<String, dynamic> json) {
    return CourierLog(
      id: json['id']?.toString() ?? '',
      courierCompany: json['courierCompany']?.toString() ?? json['courier_company']?.toString() ?? '',
      trackingNumber: json['trackingNumber']?.toString() ?? json['tracking_number']?.toString(),
      senderName: json['senderName']?.toString() ?? json['sender_name']?.toString(),
      recipientId: (json['recipientId'] ?? json['recipient_id'] as num?)?.toInt() ?? 0,
      recipientName: json['recipientName']?.toString() ?? json['recipient_name']?.toString(),
      receivedAt: DateTime.tryParse(json['receivedAt']?.toString() ?? json['received_at']?.toString() ?? '') ?? DateTime.now(),
      collectedAt: json['collectedAt'] != null
          ? DateTime.tryParse(json['collectedAt'].toString())
          : (json['collected_at'] != null ? DateTime.tryParse(json['collected_at'].toString()) : null),
      status: json['status']?.toString() ?? 'PENDING',
      remarks: json['remarks']?.toString(),
      buildingId: json['buildingId']?.toString() ?? json['building_id']?.toString(),
    );
  }

  bool get isPending => status == 'PENDING';
  bool get isCollected => status == 'COLLECTED';
}

class VisitorTypeWorkflowConfig {
  final String code;
  final String label;
  final bool isActive;
  final int sortOrder;
  final String workflowMode; // DIRECT_CLIENT, REGISTERED_CP, UNREGISTERED_CP, CP_CUSTOMER, VENDOR_OTHER
  final String? partnerRole; // CP, CA, DSA
  final bool requiresCompanyClient;
  final bool requiresAssignedStaff;
  final bool showHubCpPicker;
  final bool showReferringCpPicker;
  final bool isUnregisteredCp;
  final bool autoDetectPartner;
  final bool requiresCustomText;
  final bool createsLeadOnCheckIn;
  final bool syncsLeadToHub;
  final bool allowsCpTransfer;
  final bool showInPublicForm;

  const VisitorTypeWorkflowConfig({
    required this.code,
    required this.label,
    this.isActive = true,
    this.sortOrder = 0,
    this.workflowMode = 'VENDOR_OTHER',
    this.partnerRole,
    this.requiresCompanyClient = false,
    this.requiresAssignedStaff = false,
    this.showHubCpPicker = false,
    this.showReferringCpPicker = false,
    this.isUnregisteredCp = false,
    this.autoDetectPartner = false,
    this.requiresCustomText = false,
    this.createsLeadOnCheckIn = false,
    this.syncsLeadToHub = false,
    this.allowsCpTransfer = false,
    this.showInPublicForm = true,
  });

  factory VisitorTypeWorkflowConfig.fromJson(Map<String, dynamic> json) {
    return VisitorTypeWorkflowConfig(
      code: (json['code'] ?? '').toString().toUpperCase(),
      label: (json['label'] ?? json['code'] ?? '').toString(),
      isActive: json['isActive'] ?? true,
      sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
      workflowMode: (json['workflowMode'] ?? 'VENDOR_OTHER').toString().toUpperCase(),
      partnerRole: json['partnerRole']?.toString(),
      requiresCompanyClient: json['requiresCompanyClient'] == true,
      requiresAssignedStaff: json['requiresAssignedStaff'] == true,
      showHubCpPicker: json['showHubCpPicker'] == true,
      showReferringCpPicker: json['showReferringCpPicker'] == true,
      isUnregisteredCp: json['isUnregisteredCp'] == true,
      autoDetectPartner: json['autoDetectPartner'] == true,
      requiresCustomText: json['requiresCustomText'] == true,
      createsLeadOnCheckIn: json['createsLeadOnCheckIn'] == true,
      syncsLeadToHub: json['syncsLeadToHub'] == true,
      allowsCpTransfer: json['allowsCpTransfer'] == true,
      showInPublicForm: json['showInPublicForm'] ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        'code': code,
        'label': label,
        'isActive': isActive,
        'sortOrder': sortOrder,
        'workflowMode': workflowMode,
        'requiresCompanyClient': requiresCompanyClient,
        'requiresAssignedStaff': requiresAssignedStaff,
        'showHubCpPicker': showHubCpPicker,
        'showReferringCpPicker': showReferringCpPicker,
        'isUnregisteredCp': isUnregisteredCp,
        'createsLeadOnCheckIn': createsLeadOnCheckIn,
        'syncsLeadToHub': syncsLeadToHub,
        'allowsCpTransfer': allowsCpTransfer,
        'showInPublicForm': showInPublicForm,
      };

  VisitorTypeWorkflowConfig copyWith({
    String? code,
    String? label,
    bool? isActive,
    int? sortOrder,
    String? workflowMode,
    bool? requiresCompanyClient,
    bool? requiresAssignedStaff,
    bool? showHubCpPicker,
    bool? showReferringCpPicker,
    bool? isUnregisteredCp,
    bool? createsLeadOnCheckIn,
    bool? syncsLeadToHub,
    bool? allowsCpTransfer,
    bool? showInPublicForm,
  }) {
    return VisitorTypeWorkflowConfig(
      code: code ?? this.code,
      label: label ?? this.label,
      isActive: isActive ?? this.isActive,
      sortOrder: sortOrder ?? this.sortOrder,
      workflowMode: workflowMode ?? this.workflowMode,
      requiresCompanyClient: requiresCompanyClient ?? this.requiresCompanyClient,
      requiresAssignedStaff: requiresAssignedStaff ?? this.requiresAssignedStaff,
      showHubCpPicker: showHubCpPicker ?? this.showHubCpPicker,
      showReferringCpPicker: showReferringCpPicker ?? this.showReferringCpPicker,
      isUnregisteredCp: isUnregisteredCp ?? this.isUnregisteredCp,
      createsLeadOnCheckIn: createsLeadOnCheckIn ?? this.createsLeadOnCheckIn,
      syncsLeadToHub: syncsLeadToHub ?? this.syncsLeadToHub,
      allowsCpTransfer: allowsCpTransfer ?? this.allowsCpTransfer,
      showInPublicForm: showInPublicForm ?? this.showInPublicForm,
    );
  }
}

class VisitorMessageTemplates {
  final bool whatsappCheckInEnabled;
  final String whatsappCheckInTemplate;
  final bool whatsappScheduleEnabled;
  final String whatsappScheduleTemplate;
  final bool emailCheckInEnabled;
  final String emailCheckInSubject;
  final String emailCheckInBody;
  final bool emailScheduleEnabled;
  final String emailScheduleSubject;
  final String emailScheduleBody;

  const VisitorMessageTemplates({
    this.whatsappCheckInEnabled = true,
    this.whatsappCheckInTemplate = defaultWhatsappCheckIn,
    this.whatsappScheduleEnabled = true,
    this.whatsappScheduleTemplate = defaultWhatsappSchedule,
    this.emailCheckInEnabled = true,
    this.emailCheckInSubject = defaultEmailCheckInSubject,
    this.emailCheckInBody = defaultEmailCheckInBody,
    this.emailScheduleEnabled = true,
    this.emailScheduleSubject = defaultEmailScheduleSubject,
    this.emailScheduleBody = defaultEmailScheduleBody,
  });

  static const String defaultWhatsappCheckIn =
      'Welcome to *{{buildingName}}*, {{visitorName}}!\n'
      'You are checked in at {{gateName}} to meet *{{hostName}}* ({{purpose}}).\n'
      'Pass No: *{{passNumber}}*\n'
      'We wish you a pleasant visit with NB Since 1946.';

  static const String defaultWhatsappSchedule =
      '*NB Visitor Desk — Visit Scheduled*\n'
      'Hi {{visitorName}}, your visit at *{{buildingName}}* with *{{hostName}}* is scheduled for {{scheduledTime}}.\n'
      'Your Express Entry Code: *{{entryCode}}*\n'
      'At reception ({{gateName}}), scan the Self Check-IN QR and choose "I have a code".\n'
      'Note: Early check-in opens 1 hour before your scheduled time and remains valid for the rest of the day (IST).';

  static const String defaultEmailCheckInSubject =
      'Welcome to {{buildingName}} — Your Visitor Pass ({{passNumber}})';

  static const String defaultEmailCheckInBody =
      'Warm welcome, {{visitorName}}! Your check-in at {{buildingName}} ({{gateName}}) is confirmed. {{hostName}} has been notified of your arrival.';

  static const String defaultEmailScheduleSubject =
      'Scheduled Visit & Entry Code {{entryCode}} — {{buildingName}}';

  static const String defaultEmailScheduleBody =
      'Hi {{visitorName}}, your upcoming visit to {{buildingName}} is confirmed. Present the 6-character Express Entry Code below at {{gateName}} (early check-in opens 1 hour before your slot).';

  static const List<String> availablePlaceholders = [
    '{{visitorName}}',
    '{{phone}}',
    '{{visitorType}}',
    '{{companyName}}',
    '{{clientName}}',
    '{{buildingName}}',
    '{{gateName}}',
    '{{buildingAddress}}',
    '{{hostName}}',
    '{{handledByName}}',
    '{{purpose}}',
    '{{passNumber}}',
    '{{entryCode}}',
    '{{scheduledTime}}',
    '{{checkInTime}}',
  ];

  factory VisitorMessageTemplates.fromJson(Map<String, dynamic> json) {
    String strOr(String key, String fallback) {
      final v = json[key]?.toString() ?? '';
      return v.trim().isNotEmpty ? v : fallback;
    }

    return VisitorMessageTemplates(
      whatsappCheckInEnabled: json['whatsappCheckInEnabled'] ?? true,
      whatsappCheckInTemplate: strOr('whatsappCheckInTemplate', defaultWhatsappCheckIn),
      whatsappScheduleEnabled: json['whatsappScheduleEnabled'] ?? true,
      whatsappScheduleTemplate: strOr('whatsappScheduleTemplate', defaultWhatsappSchedule),
      emailCheckInEnabled: json['emailCheckInEnabled'] ?? true,
      emailCheckInSubject: strOr('emailCheckInSubject', defaultEmailCheckInSubject),
      emailCheckInBody: strOr('emailCheckInBody', defaultEmailCheckInBody),
      emailScheduleEnabled: json['emailScheduleEnabled'] ?? true,
      emailScheduleSubject: strOr('emailScheduleSubject', defaultEmailScheduleSubject),
      emailScheduleBody: strOr('emailScheduleBody', defaultEmailScheduleBody),
    );
  }

  Map<String, dynamic> toJson() => {
        'whatsappCheckInEnabled': whatsappCheckInEnabled,
        'whatsappCheckInTemplate': whatsappCheckInTemplate,
        'whatsappScheduleEnabled': whatsappScheduleEnabled,
        'whatsappScheduleTemplate': whatsappScheduleTemplate,
        'emailCheckInEnabled': emailCheckInEnabled,
        'emailCheckInSubject': emailCheckInSubject,
        'emailCheckInBody': emailCheckInBody,
        'emailScheduleEnabled': emailScheduleEnabled,
        'emailScheduleSubject': emailScheduleSubject,
        'emailScheduleBody': emailScheduleBody,
      };
}

class VisitorDeskConfig {
  final bool requirePhoto;
  final bool requireGovtId;
  final bool requireVehicle;
  final int overstayThresholdHours;
  final String passNumberPrefix;
  final bool autoNotifyHost;
  final VisitorMessageTemplates messageTemplates;
  final List<VisitorTypeWorkflowConfig> visitorWorkflows;

  const VisitorDeskConfig({
    this.requirePhoto = false,
    this.requireGovtId = false,
    this.requireVehicle = false,
    this.overstayThresholdHours = 4,
    this.passNumberPrefix = 'NB-VIS-',
    this.autoNotifyHost = true,
    this.messageTemplates = const VisitorMessageTemplates(),
    this.visitorWorkflows = const [],
  });

  factory VisitorDeskConfig.fromJson(Map<String, dynamic> json) {
    final rawWf = json['visitorWorkflows'];
    final rawTpl = json['messageTemplates'] ?? json['message_templates'];
    return VisitorDeskConfig(
      requirePhoto: json['requirePhoto'] ?? json['require_photo'] ?? false,
      requireGovtId: json['requireGovtId'] ?? json['require_govt_id'] ?? false,
      requireVehicle: json['requireVehicle'] ?? json['require_vehicle'] ?? false,
      overstayThresholdHours: (json['overstayThresholdHours'] ?? json['overstay_threshold_hours'] as num?)?.toInt() ?? 4,
      passNumberPrefix: json['passNumberPrefix']?.toString() ?? json['pass_number_prefix']?.toString() ?? 'NB-VIS-',
      autoNotifyHost: json['autoNotifyHost'] ?? json['auto_notify_host'] ?? true,
      messageTemplates: rawTpl is Map
          ? VisitorMessageTemplates.fromJson(Map<String, dynamic>.from(rawTpl))
          : const VisitorMessageTemplates(),
      visitorWorkflows: rawWf is List
          ? rawWf.map((e) => VisitorTypeWorkflowConfig.fromJson(Map<String, dynamic>.from(e as Map))).toList()
          : const [],
    );
  }
}

class VisitorBuilding {
  final String id;
  final String name;
  final String? code;
  final String? address;
  final String? gateName;
  final int? operatorEmployeeId;
  final String? operatorUserId;
  final String? operatorName;
  final String? subOrganization;
  final String? attendanceLocationId;
  final String? attendanceLocationName;
  final bool isActive;
  final bool whatsappEnabled;
  final String? checkInWhatsappTemplate;
  final String? scheduleWhatsappTemplate;
  final bool emailEnabled;
  final String? checkInEmailSubject;
  final String? checkInEmailBody;
  final String? scheduleEmailSubject;
  final String? scheduleEmailBody;
  final DateTime? createdAt;

  const VisitorBuilding({
    required this.id,
    required this.name,
    this.code,
    this.address,
    this.gateName,
    this.operatorEmployeeId,
    this.operatorUserId,
    this.operatorName,
    this.subOrganization,
    this.attendanceLocationId,
    this.attendanceLocationName,
    this.isActive = true,
    this.whatsappEnabled = true,
    this.checkInWhatsappTemplate,
    this.scheduleWhatsappTemplate,
    this.emailEnabled = true,
    this.checkInEmailSubject,
    this.checkInEmailBody,
    this.scheduleEmailSubject,
    this.scheduleEmailBody,
    this.createdAt,
  });

  factory VisitorBuilding.fromJson(Map<String, dynamic> json) {
    final loc = json['attendanceLocation'];
    String? locName;
    if (loc is Map) {
      locName = loc['name']?.toString();
    }
    return VisitorBuilding(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Building',
      code: json['code']?.toString(),
      address: json['address']?.toString(),
      gateName: json['gateName']?.toString() ?? json['gate_name']?.toString(),
      operatorEmployeeId: (json['operatorEmployeeId'] ?? json['operator_employee_id'] as num?)?.toInt(),
      operatorUserId: json['operatorUserId']?.toString() ?? json['operator_user_id']?.toString(),
      operatorName: json['operatorName']?.toString() ?? json['operator_name']?.toString(),
      subOrganization: json['subOrganization']?.toString() ?? json['sub_organization']?.toString(),
      attendanceLocationId: json['attendanceLocationId']?.toString() ?? json['attendance_location_id']?.toString(),
      attendanceLocationName: json['attendanceLocationName']?.toString() ??
          json['attendance_location_name']?.toString() ??
          locName,
      isActive: json['isActive'] ?? json['is_active'] ?? true,
      whatsappEnabled: json['whatsappEnabled'] ?? json['whatsapp_enabled'] ?? true,
      checkInWhatsappTemplate: (json['checkInWhatsappTemplate'] ?? json['check_in_whatsapp_template'])?.toString(),
      scheduleWhatsappTemplate: (json['scheduleWhatsappTemplate'] ?? json['schedule_whatsapp_template'])?.toString(),
      emailEnabled: json['emailEnabled'] ?? json['email_enabled'] ?? true,
      checkInEmailSubject: (json['checkInEmailSubject'] ?? json['check_in_email_subject'])?.toString(),
      checkInEmailBody: (json['checkInEmailBody'] ?? json['check_in_email_body'])?.toString(),
      scheduleEmailSubject: (json['scheduleEmailSubject'] ?? json['schedule_email_subject'])?.toString(),
      scheduleEmailBody: (json['scheduleEmailBody'] ?? json['schedule_email_body'])?.toString(),
      createdAt: json['createdAt'] != null ? DateTime.tryParse(json['createdAt'].toString()) : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      if (code != null) 'code': code,
      if (address != null) 'address': address,
      if (gateName != null) 'gateName': gateName,
      if (operatorEmployeeId != null) 'operatorEmployeeId': operatorEmployeeId,
      if (operatorUserId != null) 'operatorUserId': operatorUserId,
      if (operatorName != null) 'operatorName': operatorName,
      if (subOrganization != null) 'subOrganization': subOrganization,
      if (attendanceLocationId != null) 'attendanceLocationId': attendanceLocationId,
      'isActive': isActive,
      'whatsappEnabled': whatsappEnabled,
      if (checkInWhatsappTemplate != null) 'checkInWhatsappTemplate': checkInWhatsappTemplate,
      if (scheduleWhatsappTemplate != null) 'scheduleWhatsappTemplate': scheduleWhatsappTemplate,
      'emailEnabled': emailEnabled,
      if (checkInEmailSubject != null) 'checkInEmailSubject': checkInEmailSubject,
      if (checkInEmailBody != null) 'checkInEmailBody': checkInEmailBody,
      if (scheduleEmailSubject != null) 'scheduleEmailSubject': scheduleEmailSubject,
      if (scheduleEmailBody != null) 'scheduleEmailBody': scheduleEmailBody,
    };
  }

  String get displayName {
    if (gateName != null && gateName!.isNotEmpty) {
      return '$name • $gateName';
    }
    return name;
  }
}

class DeskScopeInfo {
  final bool isAdmin;
  final bool isOperator;
  final bool isHubPartnerAdmin;
  final List<String> hubAdminProfiles;
  final VisitorBuilding? assignedBuilding;
  final String? effectiveBuildingId;

  const DeskScopeInfo({
    this.isAdmin = false,
    this.isOperator = false,
    this.isHubPartnerAdmin = false,
    this.hubAdminProfiles = const [],
    this.assignedBuilding,
    this.effectiveBuildingId,
  });

  factory DeskScopeInfo.fromJson(Map<String, dynamic> json) {
    final rawProfiles = json['hubAdminProfiles'];
    final profiles = rawProfiles is List
        ? rawProfiles.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : const <String>[];
    return DeskScopeInfo(
      isAdmin: json['isAdmin'] ?? false,
      isOperator: json['isOperator'] ?? false,
      isHubPartnerAdmin: json['isHubPartnerAdmin'] ?? false,
      hubAdminProfiles: profiles,
      assignedBuilding: json['assignedBuilding'] != null && json['assignedBuilding'] is Map
          ? VisitorBuilding.fromJson(Map<String, dynamic>.from(json['assignedBuilding'] as Map))
          : null,
      effectiveBuildingId: json['effectiveBuildingId']?.toString(),
    );
  }
}
