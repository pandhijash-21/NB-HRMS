import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/network/dio_client.dart';
import '../domain/attendance_models.dart';

class AttendanceRepository {
  const AttendanceRepository({required DioClient dioClient}) : _dio = dioClient;

  final DioClient _dio;

  Future<Map<String, AttendanceCalendarDay>> getMyCalendar({
    required String from,
    required String to,
  }) async {
    return _dio.getEnvelope<Map<String, AttendanceCalendarDay>>(
      'attendance/my/calendar',
      queryParameters: {'from': from, 'to': to},
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid calendar response');
        }
        final result = <String, AttendanceCalendarDay>{};
        raw.forEach((key, value) {
          if (value is Map) {
            result[key.toString()] = AttendanceCalendarDay.fromJson(
              Map<String, dynamic>.from(value),
            );
          }
        });
        return result;
      },
    );
  }

  Future<AttendanceMyDay> getMyDay({required String date}) async {
    return _dio.getEnvelope<AttendanceMyDay>(
      'attendance/my/day',
      queryParameters: {'date': date},
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid day response');
        }
        return AttendanceMyDay.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<List<AdminAttendanceEmployeeRow>> getAdminDay({
    required String date,
  }) async {
    return _dio.getEnvelope<List<AdminAttendanceEmployeeRow>>(
      'attendance/admin/day',
      queryParameters: {'date': date},
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid admin day response');
        }
        return raw
            .map((e) => AdminAttendanceEmployeeRow.fromJson(
                  Map<String, dynamic>.from(e as Map),
                ))
            .toList();
      },
    );
  }

  Future<AttendancePunch> createAdminPunch(Map<String, dynamic> body) async {
    return _dio.postEnvelope<AttendancePunch>(
      'attendance/admin/punch',
      data: body,
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid punch create response');
        }
        return AttendancePunch.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<AttendancePunch> updateAdminPunch(
    String id,
    Map<String, dynamic> body,
  ) async {
    return _dio.patchEnvelope<AttendancePunch>(
      'attendance/admin/punch/$id',
      data: body,
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid punch update response');
        }
        return AttendancePunch.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<AttendancePolicy> getAdminPolicy() async {
    return _dio.getEnvelope<AttendancePolicy>(
      'attendance/admin/policy',
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid policy response');
        }
        return AttendancePolicy.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<AttendancePolicy> updateAdminPolicy(Map<String, dynamic> body) async {
    return _dio.patchEnvelope<AttendancePolicy>(
      'attendance/admin/policy',
      data: body,
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid policy update response');
        }
        return AttendancePolicy.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<AttendancePolicyDayOverride?> getAdminPolicyDayOverride(String date) async {
    return _dio.getEnvelope<AttendancePolicyDayOverride?>(
      'attendance/admin/policy/day',
      queryParameters: {'date': date},
      parse: (raw) {
        if (raw == null) return null;
        if (raw is! Map) {
          throw const FormatException('Invalid day policy response');
        }
        return AttendancePolicyDayOverride.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<AttendancePolicyDayOverride> upsertAdminPolicyDayOverride(Map<String, dynamic> body) async {
    return _dio.putEnvelope<AttendancePolicyDayOverride>(
      'attendance/admin/policy/day',
      data: body,
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid day policy update response');
        }
        return AttendancePolicyDayOverride.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<void> deleteAdminPolicyDayOverride(String date) async {
    await _dio.deleteEnvelope(
      'attendance/admin/policy/day',
      queryParameters: {'date': date},
      parse: (_) => true,
    );
  }

  Future<AdminAttendanceEmployeeHistory> getAdminEmployeeHistory({
    required int employeeId,
    required String from,
    required String to,
  }) async {
    return _dio.getEnvelope<AdminAttendanceEmployeeHistory>(
      'attendance/admin/employee/$employeeId/history',
      queryParameters: {'from': from, 'to': to},
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid employee history response');
        }
        return AdminAttendanceEmployeeHistory.fromJson(
          Map<String, dynamic>.from(raw),
        );
      },
    );
  }

  Future<EmployeeAttendanceSettings> getEmployeeSettings(int employeeId) async {
    return _dio.getEnvelope<EmployeeAttendanceSettings>(
      'attendance/employee/$employeeId/settings',
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid settings response');
        return EmployeeAttendanceSettings.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<EmployeeAttendanceSettings> updateEmployeeSettings(
    int employeeId,
    Map<String, dynamic> body,
  ) async {
    return _dio.patchEnvelope<EmployeeAttendanceSettings>(
      'attendance/employee/$employeeId/settings',
      data: body,
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid settings update response');
        return EmployeeAttendanceSettings.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<AttendanceMonthlySummary> getEmployeeMonthlySummary({
    required int employeeId,
    required int year,
    required int month,
  }) async {
    return _dio.getEnvelope<AttendanceMonthlySummary>(
      'attendance/employee/$employeeId/monthly-summary',
      queryParameters: {'year': year, 'month': month},
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid monthly summary response');
        return AttendanceMonthlySummary.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<DeviceAttendanceStatus> getDeviceStatus() async {
    return _dio.getEnvelope<DeviceAttendanceStatus>(
      'attendance/admin/device/status',
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid device status response');
        }
        return DeviceAttendanceStatus.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<DevicePaytimeMeta> getDeviceMeta() async {
    return _dio.getEnvelope<DevicePaytimeMeta>(
      'attendance/admin/device/meta',
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid device meta response');
        }
        return DevicePaytimeMeta.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<List<DevicePunchPreviewRow>> getDevicePreview({
    required String from,
    required String to,
    String? empcode,
    String mode = 'raw',
  }) async {
    return _dio.getEnvelope<List<DevicePunchPreviewRow>>(
      'attendance/admin/device/preview',
      queryParameters: {
        'from': from,
        'to': to,
        'source': 'paytime',
        'mode': mode,
        if (empcode != null && empcode.isNotEmpty) 'empcode': empcode,
      },
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid device preview response');
        }
        return raw
            .map(
              (e) => DevicePunchPreviewRow.fromJson(
                Map<String, dynamic>.from(e as Map),
              ),
            )
            .toList();
      },
    );
  }

  Future<DeviceSyncResult> syncDeviceNow() async {
    return _dio.postEnvelope<DeviceSyncResult>(
      'attendance/admin/device/sync',
      data: const {},
      receiveTimeout: const Duration(minutes: 2),
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid device sync response');
        }
        return DeviceSyncResult.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<DeviceSyncResult> backfillDevice({
    required String from,
    required String to,
    String? empcode,
  }) async {
    return _dio.postEnvelope<DeviceSyncResult>(
      'attendance/admin/device/backfill',
      data: {
        'from': from,
        'to': to,
        if (empcode != null && empcode.isNotEmpty) 'empcode': empcode,
      },
      receiveTimeout: const Duration(minutes: 3),
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid device backfill response');
        }
        return DeviceSyncResult.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<void> resetEmployeeBiometrics(int employeeId) async {
    await _dio.postEnvelope<void>(
      'attendance/admin/reset-biometrics/$employeeId',
      data: const {},
      parse: (raw) {},
    );
  }

  /// Clears server-side fingerprint/Safari registration for all employees.
  Future<int> resetAllEmployeeBiometrics() async {
    return _dio.postEnvelope<int>(
      'attendance/admin/reset-biometrics-all',
      data: const {},
      parse: (raw) {
        if (raw is Map && raw['resetCount'] != null) {
          return int.tryParse('${raw['resetCount']}') ?? 0;
        }
        return 0;
      },
    );
  }

  Future<void> adminAddPunch({
    required int employeeId,
    required String punchAt,
    String? punchType,
    String? terminalId,
  }) async {
    await _dio.postEnvelope<void>(
      'attendance/admin/punch',
      data: {
        'employeeId': employeeId,
        'punchAt': punchAt,
        if (punchType != null) 'punchType': punchType,
        if (terminalId != null) 'terminalId': terminalId,
      },
      parse: (raw) {},
    );
  }

  Future<void> adminUpdatePunch({
    required String punchId,
    required String punchAt,
    String? punchType,
    String? terminalId,
    String? reason,
  }) async {
    await _dio.patchEnvelope<void>(
      'attendance/admin/punch/$punchId',
      data: {
        'punchAt': punchAt,
        if (punchType != null) 'punchType': punchType,
        if (terminalId != null) 'terminalId': terminalId,
        if (reason != null && reason.isNotEmpty) 'reason': reason,
      },
      parse: (raw) {},
    );
  }

  Future<void> adminDeletePunch(String punchId) async {
    await _dio.deleteEnvelope<void>(
      'attendance/admin/punch/$punchId',
      parse: (raw) {},
    );
  }

  Future<AttendanceReportMeta> getAttendanceReportMeta() {
    return _dio.getEnvelope<AttendanceReportMeta>(
      'attendance/admin/report/meta',
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid attendance report meta');
        }
        return AttendanceReportMeta.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<AttendanceExportResult> exportAttendanceReport({
    required String mode,
    required int year,
    required int month,
    List<String>? fields,
    List<int>? employeeIds,
    String format = 'excel',
    bool separate = false,
  }) async {
    final response = await _dio.dio.post<List<int>>(
      'attendance/admin/report/export',
      data: {
        'mode': mode,
        'year': year,
        'month': month,
        if (fields != null) 'fields': fields,
        if (employeeIds != null && employeeIds.isNotEmpty) 'employeeIds': employeeIds,
        'format': format,
        'separate': separate,
      },
      options: Options(responseType: ResponseType.bytes),
    );
    final ext = separate ? 'zip' : (format == 'pdf' ? 'pdf' : 'xlsx');
    final mime = separate
        ? 'application/zip'
        : (format == 'pdf'
            ? 'application/pdf'
            : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    return _parseExportResponse(
      response,
      fallbackName: 'Attendance_Report_$year-${month.toString().padLeft(2, '0')}.$ext',
      fallbackMime: mime,
    );
  }

  Future<AttendanceExportResult> exportSingleEmployeeReport({
    required int employeeId,
    required int year,
    required int month,
    String format = 'pdf',
  }) async {
    final response = await _dio.dio.get<List<int>>(
      'attendance/employee/$employeeId/report/export',
      queryParameters: {
        'year': year,
        'month': month,
        'format': format,
      },
      options: Options(responseType: ResponseType.bytes),
    );
    final ext = format == 'pdf' ? 'pdf' : 'xlsx';
    final mime = format == 'pdf'
        ? 'application/pdf'
        : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    return _parseExportResponse(
      response,
      fallbackName: 'Attendance_Report_Employee_${employeeId}_$year-${month.toString().padLeft(2, '0')}.$ext',
      fallbackMime: mime,
    );
  }

  AttendanceExportResult _parseExportResponse(
    Response<List<int>> response, {
    required String fallbackName,
    required String fallbackMime,
  }) {
    String fileName = fallbackName;
    final xName = response.headers.value('x-filename');
    if (xName != null && xName.trim().isNotEmpty) {
      fileName = Uri.decodeComponent(xName.trim());
    } else {
      final cd = response.headers.value('content-disposition');
      if (cd != null) {
        final match = RegExp(r'filename="?([^";]+)"?').firstMatch(cd);
        if (match != null && match.group(1) != null) {
          fileName = Uri.decodeComponent(match.group(1)!.trim());
        }
      }
    }

    final mimeType = response.headers.value('content-type') ?? fallbackMime;
    return AttendanceExportResult(
      bytes: Uint8List.fromList(response.data ?? []),
      fileName: fileName,
      mimeType: mimeType,
    );
  }
}

class AttendanceExportResult {
  const AttendanceExportResult({
    required this.bytes,
    required this.fileName,
    required this.mimeType,
  });

  final Uint8List bytes;
  final String fileName;
  final String mimeType;
}
