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
