import 'package:dio/dio.dart';
import '../../../core/network/dio_client.dart';
import '../../profile/domain/profile_models.dart';
import '../domain/admin_models.dart';

class AdminRepository {
  final DioClient _dio;

  const AdminRepository({required DioClient dioClient}) : _dio = dioClient;

  /// Fetch workforce listing via GET `employees`.
  Future<Map<String, dynamic>> listEmployees({
    required int limit,
    required int offset,
    String? search,
    String? status,
  }) async {
    final queryParams = <String, dynamic>{
      'limit': limit,
      'offset': offset,
    };
    if (search != null && search.isNotEmpty) queryParams['search'] = search;
    if (status != null && status.isNotEmpty) queryParams['status'] = status;

    return _dio.getEnvelope<Map<String, dynamic>>(
      'employees',
      queryParameters: queryParams,
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid response format for employee list');
        }
        final list = (raw['items'] as List? ?? [])
            .whereType<Map>()
            .map((e) => EmployeeProfile.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        final totalRaw = raw['total'];
        final total = totalRaw is num ? totalRaw.toInt() : int.tryParse('$totalRaw') ?? list.length;
        return {
          'items': list,
          'total': total,
        };
      },
    );
  }

  /// Fetch approver picker list via GET `employees/names`.
  Future<List<EmployeeNameOption>> listEmployeeNames() async {
    return _dio.getEnvelope<List<EmployeeNameOption>>(
      'employees/names',
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid employee names response');
        }
        return raw
            .map((e) => EmployeeNameOption.fromJson(Map<String, dynamic>.from(e as Map)))
            .where((e) =>
                !e.fullName.toLowerCase().contains('superadmin') &&
                e.userId.toLowerCase() != 'superadmin' &&
                (e.employeeCode?.toLowerCase() != 'superadmin'))
            .toList();
      },
    );
  }

  /// Create an employee directly via POST `employees/full`.
  /// Returns profile plus generated initial password (DOB as DDMMYYYY).
  Future<({EmployeeProfile profile, String? initialPassword})> createEmployee(
    Map<String, dynamic> data,
  ) async {
    return _dio.postEnvelope<({EmployeeProfile profile, String? initialPassword})>(
      'employees/full',
      data: data,
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid response format for employee creation');
        }
        final map = Map<String, dynamic>.from(raw);
        final password = map['initialPassword']?.toString();
        return (
          profile: EmployeeProfile.fromJson(map),
          initialPassword: (password != null && password.isNotEmpty) ? password : null,
        );
      },
    );
  }

  /// Terminate (soft) or permanently purge an employee via DELETE `employees/{id}`.
  Future<void> deleteEmployee(int employeeId, {bool permanent = false}) async {
    try {
      final response = await _dio.dio.delete<Map<String, dynamic>>(
        'employees/$employeeId',
        queryParameters: permanent ? {'permanent': 'true'} : null,
      );
      final body = response.data;
      if (body == null || body['success'] != true) {
        throw Exception(body?['error'] ?? (permanent ? 'Permanent delete failed' : 'Deactivation failed'));
      }
    } on DioException catch (e) {
      throw _mapDioException(e);
    }
  }

  /// Fetch assignment history of an employee via GET `employees/{id}/assignments`.
  Future<List<EmployeeAssignment>> listAssignments(int employeeId) async {
    return _dio.getEnvelope<List<EmployeeAssignment>>(
      'employees/$employeeId/assignments',
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid assignment list format');
        }
        return raw
            .map((e) => EmployeeAssignment.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  /// Profile / field change audit trail via GET `employees/{id}/audit-log`.
  Future<List<EmployeeAuditLogEntry>> listAuditLogs(int employeeId) async {
    return _dio.getEnvelope<List<EmployeeAuditLogEntry>>(
      'employees/$employeeId/audit-log',
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid audit log format');
        }
        return raw
            .map((e) => EmployeeAuditLogEntry.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  /// Assign position to employee via PATCH `employees/{id}/position`.
  Future<void> assignPosition(int employeeId, String? positionDesignationId) async {
    try {
      final response = await _dio.dio.patch<Map<String, dynamic>>(
        'employees/$employeeId/position',
        data: {'positionDesignationId': positionDesignationId},
      );
      final body = response.data;
      if (body == null || body['success'] != true) {
        throw Exception(body?['error'] ?? 'Assign position failed');
      }
    } on DioException catch (e) {
      throw _mapDioException(e);
    }
  }

  /// Transfer employee to another institute via POST `employees/{id}/institute-transfer`.
  Future<void> instituteTransfer(int employeeId, Map<String, dynamic> data) async {
    await _dio.postEnvelope<dynamic>(
      'employees/$employeeId/institute-transfer',
      data: data,
      parse: (raw) => raw,
    );
  }

  /// Upgrade employee designation via POST `employees/{id}/designation-upgrade`.
  Future<void> designationUpgrade(int employeeId, Map<String, dynamic> data) async {
    await _dio.postEnvelope<dynamic>(
      'employees/$employeeId/designation-upgrade',
      data: data,
      parse: (raw) => raw,
    );
  }

  /// List profile change requests via GET `approvals`.
  Future<List<ChangeRequest>> listApprovals({String? status, int? employeeId}) async {
    final queryParams = <String, dynamic>{};
    if (status != null && status.isNotEmpty) queryParams['status'] = status;
    if (employeeId != null) queryParams['employeeId'] = employeeId;

    return _dio.getEnvelope<List<ChangeRequest>>(
      'approvals',
      queryParameters: queryParams,
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid approvals list format');
        }
        return raw
            .map((e) => ChangeRequest.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  /// Approve change request via POST `approvals/{id}/approve`.
  Future<void> approveRequest(String id) async {
    await _dio.postEnvelope<dynamic>(
      'approvals/$id/approve',
      parse: (raw) => raw,
    );
  }

  /// Reject change request via POST `approvals/{id}/reject`.
  Future<void> rejectRequest(String id) async {
    await _dio.postEnvelope<dynamic>(
      'approvals/$id/reject',
      parse: (raw) => raw,
    );
  }

  Future<StorageUsage> getStorageUsage() {
    return _dio.getEnvelope<StorageUsage>(
      'admin/storage',
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid storage usage response');
        }
        return StorageUsage.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<void> purgeStorage({required String password}) {
    return _dio.postEnvelope<dynamic>(
      'admin/storage/purge',
      data: {'password': password},
      sendTimeout: const Duration(minutes: 1),
      receiveTimeout: const Duration(minutes: 3),
      parse: (raw) => raw,
    );
  }

  /// Update platform login permissions (allowApp, allowBrowser, allowBrowserAfterPunchIn).
  Future<Map<String, dynamic>> updatePlatformAccess(
    int employeeId, {
    bool? allowApp,
    bool? allowBrowser,
    bool? allowBrowserAfterPunchIn,
  }) async {
    return _dio.patchEnvelope<Map<String, dynamic>>(
      'employees/$employeeId/platform-access',
      data: {
        if (allowApp != null) 'allowApp': allowApp,
        if (allowBrowser != null) 'allowBrowser': allowBrowser,
        if (allowBrowserAfterPunchIn != null) 'allowBrowserAfterPunchIn': allowBrowserAfterPunchIn,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Exception _mapDioException(DioException e) {
    final data = e.response?.data;
    if (data is Map) {
      final error = data['error'];
      if (error is String && error.isNotEmpty) {
        return Exception(error);
      }
      final message = data['message'];
      if (message is String && message.isNotEmpty) {
        return Exception(message);
      }
    }
    return Exception(e.message ?? 'Network request failed');
  }
}
