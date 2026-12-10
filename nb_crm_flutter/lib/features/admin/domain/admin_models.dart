class EmployeeNameOption {
  final String type;
  final String userId;
  final String fullName;
  final String? employeeCode;
  final String? designationName;
  final int? employeeId;

  const EmployeeNameOption({
    required this.type,
    required this.userId,
    required this.fullName,
    this.employeeCode,
    this.designationName,
    this.employeeId,
  });

  factory EmployeeNameOption.fromJson(Map<String, dynamic> json) {
    final rawId = json['id'];
    int? employeeId;
    if (json['type'] == 'EMPLOYEE' || json['type'] == null) {
      if (rawId is int) {
        employeeId = rawId;
      } else if (rawId != null) {
        employeeId = int.tryParse(rawId.toString());
      }
    }
    return EmployeeNameOption(
      type: json['type'] as String? ?? 'EMPLOYEE',
      userId: json['userId']?.toString() ?? '',
      fullName: json['fullName'] as String? ?? '',
      employeeCode: json['employeeCode'] as String?,
      designationName: json['designationName'] as String?,
      employeeId: employeeId,
    );
  }

  String get displayLabel {
    final code = employeeCode;
    final designation = designationName;
    final parts = <String>[fullName];
    if (code != null && code.isNotEmpty) parts.add(code);
    if (designation != null && designation.isNotEmpty) parts.add(designation);
    return parts.join(' • ');
  }
}

class ChangeRequestGeneralInfo {
  final String fullName;
  final String? employeeCode;
  final String? designation;

  ChangeRequestGeneralInfo({
    required this.fullName,
    this.employeeCode,
    this.designation,
  });

  factory ChangeRequestGeneralInfo.fromJson(Map<String, dynamic> json) {
    return ChangeRequestGeneralInfo(
      fullName: json['fullName'] as String? ?? '',
      employeeCode: json['employeeCode'] as String?,
      designation: json['designation'] as String?,
    );
  }
}

class ChangeRequestEmployee {
  final int id;
  final ChangeRequestGeneralInfo? generalInfo;

  ChangeRequestEmployee({
    required this.id,
    this.generalInfo,
  });

  factory ChangeRequestEmployee.fromJson(Map<String, dynamic> json) {
    return ChangeRequestEmployee(
      id: json['id'] as int? ?? 0,
      generalInfo: json['generalInfo'] != null
          ? ChangeRequestGeneralInfo.fromJson(Map<String, dynamic>.from(json['generalInfo'] as Map))
          : null,
    );
  }
}

class ChangeRequest {
  final String id;
  final int employeeId;
  final String module;
  final Map<String, dynamic> oldData;
  final Map<String, dynamic> newData;
  final String status;
  final DateTime requestedAt;
  final DateTime? reviewedAt;
  final ChangeRequestEmployee employee;

  ChangeRequest({
    required this.id,
    required this.employeeId,
    required this.module,
    required this.oldData,
    required this.newData,
    required this.status,
    required this.requestedAt,
    this.reviewedAt,
    required this.employee,
  });

  factory ChangeRequest.fromJson(Map<String, dynamic> json) {
    return ChangeRequest(
      id: json['id'] as String? ?? '',
      employeeId: json['employeeId'] as int? ?? 0,
      module: json['module'] as String? ?? '',
      oldData: json['oldData'] != null ? Map<String, dynamic>.from(json['oldData'] as Map) : {},
      newData: json['newData'] != null ? Map<String, dynamic>.from(json['newData'] as Map) : {},
      status: json['status'] as String? ?? 'PENDING',
      requestedAt: json['requestedAt'] != null
          ? DateTime.parse(json['requestedAt'].toString())
          : DateTime.now(),
      reviewedAt: json['reviewedAt'] != null ? DateTime.parse(json['reviewedAt'].toString()) : null,
      employee: ChangeRequestEmployee.fromJson(
        Map<String, dynamic>.from(json['employee'] as Map? ?? {}),
      ),
    );
  }
}

class EmployeeAssignment {
  final String id;
  final int employeeId;
  final DateTime effectiveFrom;
  final DateTime? effectiveTo;
  final String? organization;
  final String? instituteId;
  final String? instituteName;
  final String? instituteCode;
  final String? subOrganization;
  final String? department;
  final String designation;
  final String? designationId;
  final String? shift;
  final String? reason;
  final String? changeType;
  final String changedBy;
  final DateTime createdAt;

  EmployeeAssignment({
    required this.id,
    required this.employeeId,
    required this.effectiveFrom,
    this.effectiveTo,
    this.organization,
    this.instituteId,
    this.instituteName,
    this.instituteCode,
    this.subOrganization,
    this.department,
    required this.designation,
    this.designationId,
    this.shift,
    this.reason,
    this.changeType,
    required this.changedBy,
    required this.createdAt,
  });

  factory EmployeeAssignment.fromJson(Map<String, dynamic> json) {
    return EmployeeAssignment(
      id: json['id'] as String? ?? '',
      employeeId: json['employeeId'] as int? ?? 0,
      effectiveFrom: json['effectiveFrom'] != null
          ? DateTime.parse(json['effectiveFrom'].toString())
          : DateTime.now(),
      effectiveTo: json['effectiveTo'] != null ? DateTime.parse(json['effectiveTo'].toString()) : null,
      organization: json['organization'] as String?,
      instituteId: json['instituteId'] as String?,
      instituteName: json['instituteName'] as String?,
      instituteCode: json['instituteCode'] as String?,
      subOrganization: json['subOrganization'] as String?,
      department: json['department'] as String?,
      designation: json['designation'] as String? ?? '',
      designationId: json['designationId'] as String?,
      shift: json['shift'] as String?,
      reason: json['reason'] as String?,
      changeType: json['changeType'] as String?,
      changedBy: json['changedBy'] as String? ?? '',
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'].toString())
          : DateTime.now(),
    );
  }
}

String assignmentEventLabel(EmployeeAssignment current, EmployeeAssignment? previous) {
  switch (current.changeType) {
    case 'INSTITUTE_TRANSFER':
      return 'Subsidiary Company transfer';
    case 'DESIGNATION_UPGRADE':
      return 'Designation upgrade';
    case 'JOINING':
      return 'Joined';
  }
  if (previous == null) return 'Joined / initial assignment';
  final currentInst = current.instituteId ?? current.subOrganization ?? '';
  final previousInst = previous.instituteId ?? previous.subOrganization ?? '';
  final instChanged = currentInst != previousInst;
  final desChanged = current.designation != previous.designation;
  if (instChanged && desChanged) return 'Subsidiary Company + designation change';
  if (instChanged) return 'Subsidiary Company transfer';
  if (desChanged) return 'Designation upgrade';
  return current.reason?.trim().isNotEmpty == true ? current.reason! : 'Assignment update';
}

/// Field-level profile change from GET employees/:id/audit-log.
class EmployeeAuditLogEntry {
  const EmployeeAuditLogEntry({
    required this.id,
    required this.tableName,
    required this.fieldName,
    required this.changedAt,
    this.oldValue,
    this.newValue,
    this.changedBy,
    this.changedByName,
    this.changeReason,
  });

  final String id;
  final String tableName;
  final String fieldName;
  final DateTime changedAt;
  final String? oldValue;
  final String? newValue;
  final String? changedBy;
  final String? changedByName;
  final String? changeReason;

  factory EmployeeAuditLogEntry.fromJson(Map<String, dynamic> json) {
    return EmployeeAuditLogEntry(
      id: json['id']?.toString() ?? '',
      tableName: json['tableName']?.toString() ?? json['table_name']?.toString() ?? '',
      fieldName: json['fieldName']?.toString() ?? json['field_name']?.toString() ?? '',
      oldValue: json['oldValue']?.toString() ?? json['old_value']?.toString(),
      newValue: json['newValue']?.toString() ?? json['new_value']?.toString(),
      changedBy: json['changedBy']?.toString() ?? json['changed_by']?.toString(),
      changedByName: json['changedByName']?.toString(),
      changeReason: json['changeReason']?.toString() ?? json['change_reason']?.toString(),
      changedAt: DateTime.tryParse(
            '${json['changedAt'] ?? json['changed_at'] ?? ''}',
          ) ??
          DateTime.now(),
    );
  }

  String get summary {
    final field = fieldName.isEmpty ? 'field' : fieldName;
    if (field == 'updatedBy' || field == 'id' || field == 'employeeId') {
      return 'Internal update';
    }
    const labels = {
      'photoUrl': 'profile picture',
      'birthPlace': 'birth place',
      'homeTown': 'home town',
      'birthDate': 'date of birth',
      'maritalStatus': 'marital status',
      'motherTongue': 'mother tongue',
      'bloodGroup': 'blood group',
      'castCategory': 'caste category',
      'subCaste': 'sub caste',
      'nomineeName': 'nominee name',
      'nomineeRelation': 'nominee relation',
      'aadhaarNo': 'Aadhaar number',
      'panNo': 'PAN number',
      'aadhaarCardUrl': 'Aadhaar card',
      'panCardUrl': 'PAN card',
      'otherDocumentUrl': 'other document',
      'passportNo': 'passport number',
      'passportIssuePlace': 'passport issue place',
      'passportIssueDate': 'passport issue date',
      'passportExpiryDate': 'passport expiry date',
      'record': 'personal record',
      'isEmergencyContact': 'emergency contact flag',
    };
    final label = labels[field] ?? field;
    if (field == 'photoUrl') return 'Updated profile picture';
    if (field == 'record' && newValue == 'created') return 'Created personal info';
    if (oldValue == null || oldValue!.isEmpty) return 'Set $label';
    return 'Changed $label';
  }

  bool get isNoiseField =>
      fieldName == 'updatedBy' ||
      fieldName == 'id' ||
      fieldName == 'employeeId' ||
      fieldName == 'createdAt' ||
      fieldName == 'updatedAt';
}

int _asInt(Object? v) {
  if (v is int) return v;
  if (v is num) return v.round();
  return int.tryParse('$v') ?? 0;
}

double _asDouble(Object? v) {
  if (v is double) return v;
  if (v is num) return v.toDouble();
  return double.tryParse('$v') ?? 0;
}

class StorageUsage {
  const StorageUsage({
    required this.usedBytes,
    required this.limitBytes,
    required this.remainingBytes,
    required this.remainingRatio,
    required this.usedRatio,
    required this.cloudinaryConfigured,
    required this.cloudinaryPlan,
    required this.collabBytes,
    required this.collabObjects,
    required this.chatMessages,
    required this.chatAttachments,
    required this.repositoryDocs,
    required this.meetingChats,
  });

  final int usedBytes;
  final int limitBytes;
  final int remainingBytes;
  final double remainingRatio;
  final double usedRatio;
  final bool cloudinaryConfigured;
  final String? cloudinaryPlan;
  final int collabBytes;
  final int collabObjects;
  final int chatMessages;
  final int chatAttachments;
  final int repositoryDocs;
  final int meetingChats;

  bool get hasLimit => limitBytes > 0;

  factory StorageUsage.fromJson(Map<String, dynamic> json) {
    final cloud = json['cloudinary'] is Map
        ? Map<String, dynamic>.from(json['cloudinary'] as Map)
        : const <String, dynamic>{};
    final collab = json['collab'] is Map
        ? Map<String, dynamic>.from(json['collab'] as Map)
        : const <String, dynamic>{};
    final counts = json['counts'] is Map
        ? Map<String, dynamic>.from(json['counts'] as Map)
        : const <String, dynamic>{};
    return StorageUsage(
      usedBytes: _asInt(json['usedBytes']),
      limitBytes: _asInt(json['limitBytes']),
      remainingBytes: _asInt(json['remainingBytes']),
      remainingRatio: _asDouble(json['remainingRatio']),
      usedRatio: _asDouble(json['usedRatio']),
      cloudinaryConfigured: cloud['configured'] == true,
      cloudinaryPlan: cloud['plan']?.toString(),
      collabBytes: _asInt(collab['bytes']),
      collabObjects: _asInt(collab['objectCount']),
      chatMessages: _asInt(counts['chatMessages']),
      chatAttachments: _asInt(counts['chatAttachments']),
      repositoryDocs: _asInt(counts['repositoryDocs']),
      meetingChats: _asInt(counts['meetingChats']),
    );
  }
}
