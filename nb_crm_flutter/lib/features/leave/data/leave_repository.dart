import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/network/dio_client.dart';
import '../domain/leave_models.dart';

class LeaveRepository {
  const LeaveRepository({required DioClient dioClient}) : _dio = dioClient;

  final DioClient _dio;

  Future<List<LeaveBalance>> getMyBalances({int? year}) async {
    return _dio.getEnvelope<List<LeaveBalance>>(
      'leave/my/balances',
      queryParameters: year != null ? {'year': year} : null,
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid balances response');
        }
        return raw
            .map((e) => LeaveBalance.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<List<LeaveType>> getLeaveTypes() async {
    return _dio.getEnvelope<List<LeaveType>>(
      'leave/types',
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid leave types response');
        }
        return raw
            .map((e) => LeaveType.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<LeaveApplicationsPage> getMyApplications({
    String? status,
    int? year,
    int page = 0,
    int limit = 20,
  }) async {
    return _dio.getEnvelope<LeaveApplicationsPage>(
      'leave/my/applications',
      queryParameters: {
        if (status != null && status.isNotEmpty) 'status': status,
        if (year != null) 'year': year,
        'page': page,
        'limit': limit,
      },
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid applications response');
        }
        return LeaveApplicationsPage.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<List<LeaveApplication>> getPendingApprovals() async {
    return _dio.getEnvelope<List<LeaveApplication>>(
      'leave/my/pending-approvals',
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid pending approvals response');
        }
        return raw
            .map((e) =>
                LeaveApplication.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<LeaveApplication> applyLeave(Map<String, dynamic> body) async {
    return _dio.postEnvelope<LeaveApplication>(
      'leave/apply',
      data: body,
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid apply response');
        }
        return LeaveApplication.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  /// Upload supporting document for a leave application. Returns Cloudinary URL.
  Future<String> uploadLeaveDocument({
    required int employeeId,
    required Uint8List bytes,
    String? filename,
  }) async {
    final multipart = MultipartFile.fromBytes(
      bytes,
      filename: filename ?? 'leave-document.bin',
    );

    final response = await _dio.dio.post<Map<String, dynamic>>(
      'upload/leave-document',
      data: FormData.fromMap({
        'employeeId': employeeId,
        'file': multipart,
      }),
    );
    final body = response.data;
    if (body == null || body['success'] != true) {
      throw Exception(body?['error'] ?? 'Document upload failed');
    }
    final data = body['data'];
    if (data is Map && data['url'] is String) {
      return data['url'] as String;
    }
    throw const FormatException('Upload response missing URL');
  }

  Future<void> cancelApplication(String id) async {
    await _dio.postEnvelope<dynamic>(
      'leave/applications/$id/cancel',
      parse: (raw) => raw,
    );
  }

  Future<LeaveApplication> approveApplication(String id, {String? remarks}) async {
    return _dio.postEnvelope<LeaveApplication>(
      'leave/applications/$id/approve',
      data: {'remarks': remarks ?? ''},
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid approve response');
        }
        return LeaveApplication.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<LeaveApplication> rejectApplication(String id, {String? remarks}) async {
    return _dio.postEnvelope<LeaveApplication>(
      'leave/applications/$id/reject',
      data: {'remarks': remarks ?? ''},
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid reject response');
        }
        return LeaveApplication.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<LeaveApplicationsPage> getAdminApplications({
    int? employeeId,
    String? status,
    int? year,
    int page = 0,
    int limit = 20,
  }) async {
    return _dio.getEnvelope<LeaveApplicationsPage>(
      'leave/admin/applications',
      queryParameters: {
        if (employeeId != null) 'employeeId': employeeId,
        if (status != null && status.isNotEmpty) 'status': status,
        if (year != null) 'year': year,
        'page': page,
        'limit': limit,
      },
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid admin applications response');
        }
        return LeaveApplicationsPage.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<LeaveApplication> adminApplyLeave(Map<String, dynamic> body) async {
    return _dio.postEnvelope<LeaveApplication>(
      'leave/admin/apply',
      data: body,
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid admin apply response');
        }
        return LeaveApplication.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<List<LeaveType>> getAdminTypes() async {
    return _dio.getEnvelope<List<LeaveType>>(
      'leave/admin/types',
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid admin types response');
        }
        return raw
            .map((e) => LeaveType.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<List<LeaveBalance>> getAdminEmployeeBalances(
    int employeeId, {
    int? year,
  }) async {
    return _dio.getEnvelope<List<LeaveBalance>>(
      'leave/admin/balances/$employeeId',
      queryParameters: year != null ? {'year': year} : null,
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid admin balances response');
        }
        return raw
            .map((e) => LeaveBalance.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<LeaveType> upsertAdminType(Map<String, dynamic> body) async {
    return _dio.postEnvelope<LeaveType>(
      'leave/admin/types',
      data: body,
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid upsert type response');
        }
        return LeaveType.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<void> deleteAdminType(String code) async {
    await _dio.deleteEnvelope<dynamic>(
      'leave/admin/types/$code',
      parse: (raw) => raw,
    );
  }

  Future<List<LeaveSetting>> getAdminSettings() async {
    return _dio.getEnvelope<List<LeaveSetting>>(
      'leave/admin/settings',
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid settings response');
        }
        return raw
            .map((e) =>
                LeaveSetting.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<LeaveSetting> patchAdminSetting(String key, String value) async {
    return _dio.patchEnvelope<LeaveSetting>(
      'leave/admin/settings/$key',
      data: {'value': value},
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid setting patch response');
        }
        return LeaveSetting.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<Map<String, dynamic>> runYearEnd(int year) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'leave/admin/year-end',
      data: {'year': year},
      parse: (raw) {
        if (raw is Map) return Map<String, dynamic>.from(raw);
        return {'result': raw};
      },
    );
  }

  Future<List<PublicHoliday>> getAdminHolidays({int? year}) async {
    return _dio.getEnvelope<List<PublicHoliday>>(
      'leave/admin/holidays',
      queryParameters: year != null ? {'year': year} : null,
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid holidays response');
        }
        return raw
            .map((e) =>
                PublicHoliday.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<PublicHoliday> addAdminHoliday(Map<String, dynamic> body) async {
    return _dio.postEnvelope<PublicHoliday>(
      'leave/admin/holidays',
      data: body,
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid holiday create response');
        }
        return PublicHoliday.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<void> deleteAdminHoliday(String id) async {
    await _dio.deleteEnvelope<dynamic>(
      'leave/admin/holidays/$id',
      parse: (raw) => raw,
    );
  }

  // ─── Work From Home (WFH) ───────────────────────────────────────────────────

  Future<Map<String, dynamic>> getWfhEligibility() async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'leave/wfh/eligibility',
      parse: (raw) {
        if (raw is! Map) return {'eligible': false, 'isAdmin': false};
        return Map<String, dynamic>.from(raw);
      },
    );
  }

  Future<Map<String, dynamic>> getAdminWfhConfig() async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'leave/wfh/admin/config',
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid WFH config response');
        return Map<String, dynamic>.from(raw);
      },
    );
  }

  Future<void> updateAdminWfhConfig(List<int> employeeIds) async {
    await _dio.postEnvelope<dynamic>(
      'leave/wfh/admin/config',
      data: {'employeeIds': employeeIds},
      parse: (raw) => raw,
    );
  }

  Future<Map<String, dynamic>> getAdminWfhParallelApprovers() async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'leave/wfh/admin/parallel-approvers',
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid WFH parallel approvers response');
        return Map<String, dynamic>.from(raw);
      },
    );
  }

  Future<void> updateAdminWfhParallelApprovers(List<int> employeeIds) async {
    await _dio.postEnvelope<dynamic>(
      'leave/wfh/admin/parallel-approvers',
      data: {'employeeIds': employeeIds},
      parse: (raw) => raw,
    );
  }

  Future<LeaveApplication> applyWfh({
    required String fromDate,
    required String toDate,
    required String reason,
    bool isHalfDay = false,
    String? halfDaySession,
  }) async {
    return _dio.postEnvelope<LeaveApplication>(
      'leave/wfh/apply',
      data: {
        'fromDate': fromDate,
        'toDate': toDate,
        'reason': reason,
        'isHalfDay': isHalfDay,
        if (halfDaySession != null) 'halfDaySession': halfDaySession,
      },
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid WFH apply response');
        return LeaveApplication.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<LeaveApplication> updateWfh({
    required String applicationId,
    required String fromDate,
    required String toDate,
    required String reason,
    bool isHalfDay = false,
    String? halfDaySession,
  }) async {
    return _dio.putEnvelope<LeaveApplication>(
      'leave/wfh/$applicationId',
      data: {
        'fromDate': fromDate,
        'toDate': toDate,
        'reason': reason,
        'isHalfDay': isHalfDay,
        if (halfDaySession != null) 'halfDaySession': halfDaySession,
      },
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid WFH update response');
        return LeaveApplication.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<List<LeaveApplication>> getMyWfhApplications() async {
    return _dio.getEnvelope<List<LeaveApplication>>(
      'leave/wfh/my-applications',
      parse: (raw) {
        if (raw is! List) return [];
        return raw
            .map((e) => LeaveApplication.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }
}

