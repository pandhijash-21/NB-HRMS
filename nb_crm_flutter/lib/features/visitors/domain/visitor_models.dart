class VisitorLog {
  final String id;
  final String? passNumber;
  final String visitorName;
  final String phoneNumber;
  final String? email;
  final String? companyName;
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
  final int? durationMinutes;
  final String? assetsDeclared;
  final String? vehicleNumber;
  final String? remarks;
  final String? receptionistId;
  final String? buildingId;
  final String? buildingName;
  final String? subOrganization;

  const VisitorLog({
    required this.id,
    this.passNumber,
    required this.visitorName,
    required this.phoneNumber,
    this.email,
    this.companyName,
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
    this.durationMinutes,
    this.assetsDeclared,
    this.vehicleNumber,
    this.remarks,
    this.receptionistId,
    this.buildingId,
    this.buildingName,
    this.subOrganization,
  });

  factory VisitorLog.fromJson(Map<String, dynamic> json) {
    return VisitorLog(
      id: json['id']?.toString() ?? '',
      passNumber: json['passNumber']?.toString() ?? json['pass_number']?.toString(),
      visitorName: json['visitorName']?.toString() ?? json['visitor_name']?.toString() ?? 'Visitor',
      phoneNumber: json['phoneNumber']?.toString() ?? json['phone_number']?.toString() ?? '',
      email: json['email']?.toString(),
      companyName: json['companyName']?.toString() ?? json['company_name']?.toString(),
      photoUrl: json['photoUrl']?.toString() ?? json['photo_url']?.toString(),
      govIdType: json['govIdType']?.toString() ?? json['gov_id_type']?.toString(),
      govIdNumber: json['govIdNumber']?.toString() ?? json['gov_id_number']?.toString(),
      visitorType: json['visitorType']?.toString() ?? json['visitor_type']?.toString() ?? 'CLIENT',
      purpose: json['purpose']?.toString() ?? '',
      meetingLocation: json['meetingLocation']?.toString() ?? json['meeting_location']?.toString(),
      hostEmployeeId: (json['hostEmployeeId'] ?? json['host_employee_id'] as num?)?.toInt() ?? 0,
      hostEmployeeName: json['hostEmployeeName']?.toString() ?? json['host_employee_name']?.toString(),
      hostDepartment: json['hostDepartment']?.toString() ?? json['host_department']?.toString(),
      status: json['status']?.toString() ?? 'CHECKED_IN',
      checkInTime: DateTime.tryParse(json['checkInTime']?.toString() ?? json['check_in_time']?.toString() ?? '') ?? DateTime.now(),
      checkOutTime: json['checkOutTime'] != null
          ? DateTime.tryParse(json['checkOutTime'].toString())
          : (json['check_out_time'] != null ? DateTime.tryParse(json['check_out_time'].toString()) : null),
      durationMinutes: (json['durationMinutes'] ?? json['duration_minutes'] as num?)?.toInt(),
      assetsDeclared: json['assetsDeclared']?.toString() ?? json['assets_declared']?.toString(),
      vehicleNumber: json['vehicleNumber']?.toString() ?? json['vehicle_number']?.toString(),
      remarks: json['remarks']?.toString(),
      receptionistId: json['receptionistId']?.toString() ?? json['receptionist_id']?.toString(),
      buildingId: json['buildingId']?.toString() ?? json['building_id']?.toString(),
      buildingName: json['buildingName']?.toString() ?? json['building_name']?.toString(),
      subOrganization: json['subOrganization']?.toString() ?? json['sub_organization']?.toString(),
    );
  }

  bool get isCheckedIn => status == 'CHECKED_IN';
  bool get isExpected => status == 'EXPECTED';
  bool get isCheckedOut => status == 'CHECKED_OUT';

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
  });

  factory ReturningVisitorProfile.fromJson(Map<String, dynamic> json) {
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

class VisitorDeskConfig {
  final bool requirePhoto;
  final bool requireGovtId;
  final bool requireVehicle;
  final int overstayThresholdHours;
  final String passNumberPrefix;
  final bool autoNotifyHost;

  const VisitorDeskConfig({
    this.requirePhoto = false,
    this.requireGovtId = false,
    this.requireVehicle = false,
    this.overstayThresholdHours = 4,
    this.passNumberPrefix = 'NB-VIS-',
    this.autoNotifyHost = true,
  });

  factory VisitorDeskConfig.fromJson(Map<String, dynamic> json) {
    return VisitorDeskConfig(
      requirePhoto: json['requirePhoto'] ?? json['require_photo'] ?? false,
      requireGovtId: json['requireGovtId'] ?? json['require_govt_id'] ?? false,
      requireVehicle: json['requireVehicle'] ?? json['require_vehicle'] ?? false,
      overstayThresholdHours: (json['overstayThresholdHours'] ?? json['overstay_threshold_hours'] as num?)?.toInt() ?? 4,
      passNumberPrefix: json['passNumberPrefix']?.toString() ?? json['pass_number_prefix']?.toString() ?? 'NB-VIS-',
      autoNotifyHost: json['autoNotifyHost'] ?? json['auto_notify_host'] ?? true,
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
  final bool isActive;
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
    this.isActive = true,
    this.createdAt,
  });

  factory VisitorBuilding.fromJson(Map<String, dynamic> json) {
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
      isActive: json['isActive'] ?? json['is_active'] ?? true,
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
      'isActive': isActive,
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
  final VisitorBuilding? assignedBuilding;
  final String? effectiveBuildingId;

  const DeskScopeInfo({
    this.isAdmin = false,
    this.isOperator = false,
    this.assignedBuilding,
    this.effectiveBuildingId,
  });

  factory DeskScopeInfo.fromJson(Map<String, dynamic> json) {
    return DeskScopeInfo(
      isAdmin: json['isAdmin'] ?? false,
      isOperator: json['isOperator'] ?? false,
      assignedBuilding: json['assignedBuilding'] != null && json['assignedBuilding'] is Map
          ? VisitorBuilding.fromJson(Map<String, dynamic>.from(json['assignedBuilding'] as Map))
          : null,
      effectiveBuildingId: json['effectiveBuildingId']?.toString(),
    );
  }
}
