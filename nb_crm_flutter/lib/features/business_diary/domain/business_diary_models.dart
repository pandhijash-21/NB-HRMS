class BusinessDiaryEntry {
  const BusinessDiaryEntry({
    required this.id,
    required this.serialNo,
    this.officeBranch,
    this.departmentCategory,
    this.assignedToEmployeeId,
    this.assignedToName,
    this.liaisonName,
    this.city,
    this.year,
    this.companyName,
    this.contactName,
    this.mobileNumber,
    this.alternateNumber,
    this.companyEmail,
    this.remarks,
    this.frontImageUrl,
    this.backImageUrl,
    this.rating,
    this.visitorLogId,
    this.source,
    this.status,
    this.isSubmitted = false,
  });

  final String id;
  final int serialNo;
  final String? officeBranch;
  final String? departmentCategory;
  final int? assignedToEmployeeId;
  final String? assignedToName;
  final String? liaisonName;
  final String? city;
  final int? year;
  final String? companyName;
  final String? contactName;
  final String? mobileNumber;
  final String? alternateNumber;
  final String? companyEmail;
  final String? remarks;
  final String? frontImageUrl;
  final String? backImageUrl;
  final String? rating;
  final String? visitorLogId;
  final String? source;
  final String? status;
  final bool isSubmitted;

  factory BusinessDiaryEntry.fromJson(Map<String, dynamic> json) {
    int? asInt(dynamic v) {
      if (v == null) return null;
      if (v is int) return v;
      return int.tryParse(v.toString());
    }

    return BusinessDiaryEntry(
      id: json['id']?.toString() ?? '',
      serialNo: asInt(json['serialNo'] ?? json['serial_no']) ?? 0,
      officeBranch: json['officeBranch']?.toString() ?? json['office_branch']?.toString(),
      departmentCategory:
          json['departmentCategory']?.toString() ?? json['department_category']?.toString(),
      assignedToEmployeeId: asInt(json['assignedToEmployeeId'] ?? json['assigned_to_employee_id']),
      assignedToName: json['assignedToName']?.toString() ?? json['assigned_to_name']?.toString(),
      liaisonName: json['liaisonName']?.toString() ?? json['liaison_name']?.toString(),
      city: json['city']?.toString(),
      year: asInt(json['year']),
      companyName: json['companyName']?.toString() ?? json['company_name']?.toString(),
      contactName: json['contactName']?.toString() ?? json['contact_name']?.toString(),
      mobileNumber: json['mobileNumber']?.toString() ?? json['mobile_number']?.toString(),
      alternateNumber: json['alternateNumber']?.toString() ?? json['alternate_number']?.toString(),
      companyEmail: json['companyEmail']?.toString() ?? json['company_email']?.toString(),
      remarks: json['remarks']?.toString(),
      frontImageUrl: json['frontImageUrl']?.toString() ?? json['front_image_url']?.toString(),
      backImageUrl: json['backImageUrl']?.toString() ?? json['back_image_url']?.toString(),
      rating: json['rating']?.toString(),
      visitorLogId: json['visitorLogId']?.toString() ?? json['visitor_log_id']?.toString(),
      source: json['source']?.toString(),
      status: json['status']?.toString(),
      isSubmitted: json['isSubmitted'] == true || json['is_submitted'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'officeBranch': officeBranch,
        'departmentCategory': departmentCategory,
        'assignedToEmployeeId': assignedToEmployeeId,
        'assignedToName': assignedToName,
        'liaisonName': liaisonName,
        'city': city,
        'year': year,
        'companyName': companyName,
        'contactName': contactName,
        'mobileNumber': mobileNumber,
        'alternateNumber': alternateNumber,
        'companyEmail': companyEmail,
        'remarks': remarks,
        'frontImageUrl': frontImageUrl,
        'backImageUrl': backImageUrl,
        'rating': rating,
      };
}

class BusinessDiaryInboxItem {
  const BusinessDiaryInboxItem({
    required this.visitorId,
    required this.visitorName,
    this.phoneNumber,
    this.companyName,
    this.purpose,
    this.hostEmployeeId,
    this.buildingName,
    this.checkInTime,
  });

  final String visitorId;
  final String visitorName;
  final String? phoneNumber;
  final String? companyName;
  final String? purpose;
  final int? hostEmployeeId;
  final String? buildingName;
  final String? checkInTime;

  factory BusinessDiaryInboxItem.fromJson(Map<String, dynamic> json) {
    return BusinessDiaryInboxItem(
      visitorId: json['visitorId']?.toString() ?? '',
      visitorName: json['visitorName']?.toString() ?? 'Visitor',
      phoneNumber: json['phoneNumber']?.toString(),
      companyName: json['companyName']?.toString(),
      purpose: json['purpose']?.toString(),
      hostEmployeeId: json['hostEmployeeId'] is int
          ? json['hostEmployeeId'] as int
          : int.tryParse('${json['hostEmployeeId'] ?? ''}'),
      buildingName: json['buildingName']?.toString(),
      checkInTime: json['checkInTime']?.toString(),
    );
  }
}

class BusinessDiaryVisitorRow {
  const BusinessDiaryVisitorRow({
    required this.id,
    required this.visitorName,
    required this.phoneNumber,
    required this.visitorType,
    required this.purpose,
    required this.status,
    required this.hostEmployeeId,
    this.passNumber,
    this.entryCode,
    this.email,
    this.companyName,
    this.clientName,
    this.meetingLocation,
    this.hostName,
    this.hostDepartment,
    this.buildingId,
    this.buildingName,
    this.checkInTime,
    this.expectedAt,
    this.checkInVia,
    this.membersCount = 1,
    this.vehicleNumber,
    this.remarks,
    this.sharedEntryId,
    this.isTest = false,
  });

  final String id;
  final String? passNumber;
  final String? entryCode;
  final String visitorName;
  final String phoneNumber;
  final String? email;
  final String? companyName;
  final String? clientName;
  final String visitorType;
  final String purpose;
  final String? meetingLocation;
  final int hostEmployeeId;
  final String? hostName;
  final String? hostDepartment;
  final String? buildingId;
  final String? buildingName;
  final String status;
  final DateTime? checkInTime;
  final DateTime? expectedAt;
  final String? checkInVia;
  final int membersCount;
  final String? vehicleNumber;
  final String? remarks;
  final String? sharedEntryId;
  final bool isTest;

  bool get isCheckedIn => status == 'CHECKED_IN';
  bool get isExpected => status == 'EXPECTED';
  bool get isShared => sharedEntryId != null && sharedEntryId!.isNotEmpty;

  BusinessDiaryInboxItem toInboxItem() => BusinessDiaryInboxItem(
        visitorId: id,
        visitorName: visitorName,
        phoneNumber: phoneNumber,
        companyName: companyName,
        purpose: purpose,
        hostEmployeeId: hostEmployeeId,
        buildingName: buildingName,
        checkInTime: checkInTime?.toIso8601String(),
      );

  factory BusinessDiaryVisitorRow.fromJson(Map<String, dynamic> json) {
    DateTime? parseDt(dynamic v) => v == null ? null : DateTime.tryParse(v.toString());
    return BusinessDiaryVisitorRow(
      id: json['id']?.toString() ?? '',
      passNumber: json['passNumber']?.toString() ?? json['pass_number']?.toString(),
      entryCode: json['entryCode']?.toString() ?? json['entry_code']?.toString(),
      visitorName: json['visitorName']?.toString() ?? json['visitor_name']?.toString() ?? 'Visitor',
      phoneNumber: json['phoneNumber']?.toString() ?? json['phone_number']?.toString() ?? '',
      email: json['email']?.toString(),
      companyName: json['companyName']?.toString() ?? json['company_name']?.toString(),
      clientName: json['clientName']?.toString() ?? json['client_name']?.toString(),
      visitorType: json['visitorType']?.toString() ?? json['visitor_type']?.toString() ?? 'CLIENT',
      purpose: json['purpose']?.toString() ?? '',
      meetingLocation: json['meetingLocation']?.toString() ?? json['meeting_location']?.toString(),
      hostEmployeeId: (json['hostEmployeeId'] ?? json['host_employee_id'] as num?)?.toInt() ?? 0,
      hostName: json['hostName']?.toString() ?? json['host_name']?.toString(),
      hostDepartment: json['hostDepartment']?.toString() ?? json['host_department']?.toString(),
      buildingId: json['buildingId']?.toString() ?? json['building_id']?.toString(),
      buildingName: json['buildingName']?.toString() ?? json['building_name']?.toString(),
      status: json['status']?.toString() ?? 'CHECKED_IN',
      checkInTime: parseDt(json['checkInTime'] ?? json['check_in_time']),
      expectedAt: parseDt(json['expectedAt'] ?? json['expected_at']),
      checkInVia: json['checkInVia']?.toString() ?? json['check_in_via']?.toString(),
      membersCount: (json['membersCount'] ?? json['members_count'] as num?)?.toInt() ?? 1,
      vehicleNumber: json['vehicleNumber']?.toString() ?? json['vehicle_number']?.toString(),
      remarks: json['remarks']?.toString(),
      sharedEntryId: json['sharedEntryId']?.toString(),
      isTest: json['isTest'] == true || json['is_test'] == true,
    );
  }
}
