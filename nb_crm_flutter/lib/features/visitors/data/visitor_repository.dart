import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/transport_crypto.dart';
import '../domain/visitor_models.dart';

class VisitorRepository {
  const VisitorRepository({required DioClient dioClient}) : _dio = dioClient;

  final DioClient _dio;

  Future<List<VisitorLog>> listVisitors({
    String? status,
    String? search,
    String? subOrganization,
    String? buildingId,
  }) async {
    return _dio.getEnvelope<List<VisitorLog>>(
      'visitors',
      queryParameters: {
        if (status != null && status.isNotEmpty && status != 'ALL') 'status': status,
        if (search != null && search.isNotEmpty) 'search': search,
        if (subOrganization != null && subOrganization.isNotEmpty) 'subOrganization': subOrganization,
        if (buildingId != null && buildingId.isNotEmpty && buildingId != 'ALL') 'buildingId': buildingId,
      },
      parse: (raw) {
        if (raw is! List) return const <VisitorLog>[];
        return raw
            .map((e) => VisitorLog.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<VisitorStats> getStats({String? subOrganization, String? buildingId}) async {
    return _dio.getEnvelope<VisitorStats>(
      'visitors/stats',
      queryParameters: {
        if (subOrganization != null && subOrganization.isNotEmpty) 'subOrganization': subOrganization,
        if (buildingId != null && buildingId.isNotEmpty && buildingId != 'ALL') 'buildingId': buildingId,
      },
      parse: (raw) {
        if (raw is! Map) return const VisitorStats();
        return VisitorStats.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<List<ChannelPartnerOption>> listChannelPartners() async {
    try {
      return await _dio.getEnvelope<List<ChannelPartnerOption>>(
        'visitors/channel-partners',
        parse: (raw) {
          if (raw is! List) return const <ChannelPartnerOption>[];
          return raw
              .map((e) => ChannelPartnerOption.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
        },
      );
    } catch (e) {
      debugPrint('Channel partners fetch error: $e');
      return const <ChannelPartnerOption>[];
    }
  }

  Future<List<VisitorCpOption>> listVisitorCps({String? search}) async {
    try {
      return await _dio.getEnvelope<List<VisitorCpOption>>(
        'visitors/visitor-cps',
        queryParameters: {
          if (search != null && search.isNotEmpty) 'search': search,
        },
        parse: (raw) {
          if (raw is! List) return const <VisitorCpOption>[];
          return raw
              .map((e) => VisitorCpOption.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
        },
      );
    } catch (e) {
      debugPrint('Visitor CPs fetch error: $e');
      return const <VisitorCpOption>[];
    }
  }

  Future<CpCustomerMatch?> matchCpCustomer({
    String? phoneNumber,
    String? visitorName,
    String? email,
    String? companyName,
    String? cpId,
  }) async {
    try {
      return await _dio.postEnvelope<CpCustomerMatch?>(
        'visitors/cp-match',
        data: {
          if (phoneNumber != null && phoneNumber.isNotEmpty) 'phoneNumber': phoneNumber,
          if (visitorName != null && visitorName.isNotEmpty) 'visitorName': visitorName,
          if (email != null && email.isNotEmpty) 'email': email,
          if (companyName != null && companyName.isNotEmpty) 'companyName': companyName,
          if (cpId != null && cpId.isNotEmpty) 'cpId': cpId,
        },
        parse: (raw) {
          if (raw == null || raw is! Map) return null;
          return CpCustomerMatch.fromJson(Map<String, dynamic>.from(raw));
        },
      );
    } catch (e) {
      debugPrint('CP customer match error: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>> transferCustomerToCp({
    required String leadId,
    required String toCpId,
    String? toCpName,
    String? remarks,
  }) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'visitors/cp-transfer',
      data: {
        'leadId': leadId,
        'toCpId': toCpId,
        if (toCpName != null && toCpName.isNotEmpty) 'toCpName': toCpName,
        if (remarks != null && remarks.isNotEmpty) 'remarks': remarks,
      },
      parse: (raw) {
        if (raw is Map) return Map<String, dynamic>.from(raw);
        return <String, dynamic>{};
      },
    );
  }

  Future<List<VisitorTypeWorkflowConfig>> getWorkflows({String? subOrganization}) async {
    try {
      return await _dio.getEnvelope<List<VisitorTypeWorkflowConfig>>(
        'visitors/workflows',
        queryParameters: {
          if (subOrganization != null && subOrganization.isNotEmpty) 'subOrganization': subOrganization,
        },
        parse: (raw) {
          if (raw is! List) return const <VisitorTypeWorkflowConfig>[];
          return raw
              .map((e) => VisitorTypeWorkflowConfig.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
        },
      );
    } catch (e) {
      debugPrint('Visitor workflows fetch error: $e');
      return const <VisitorTypeWorkflowConfig>[];
    }
  }

  Future<ReturningVisitorProfile?> lookupVisitorOrCp({
    String? phoneNumber,
    String? visitorName,
    String? email,
    String? companyName,
    String? clientName,
  }) async {
    try {
      return await _dio.postEnvelope<ReturningVisitorProfile?>(
        'visitors/lookup',
        data: {
          if (phoneNumber != null && phoneNumber.isNotEmpty) 'phoneNumber': phoneNumber,
          if (visitorName != null && visitorName.isNotEmpty) 'visitorName': visitorName,
          if (email != null && email.isNotEmpty) 'email': email,
          if (companyName != null && companyName.isNotEmpty) 'companyName': companyName,
          if (clientName != null && clientName.isNotEmpty) 'clientName': clientName,
        },
        parse: (raw) {
          if (raw == null || raw is! Map) return null;
          return ReturningVisitorProfile.fromJson(Map<String, dynamic>.from(raw));
        },
      );
    } catch (e) {
      debugPrint('Visitor multi-field lookup error: $e');
      return null;
    }
  }

  Future<ReturningVisitorProfile?> lookupPhone(String phone) async {
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    if (cleanPhone.length < 10) return null;
    try {
      return await _dio.getEnvelope<ReturningVisitorProfile?>(
        'visitors/lookup/$cleanPhone',
        parse: (raw) {
          if (raw == null || raw is! Map) return null;
          return ReturningVisitorProfile.fromJson(Map<String, dynamic>.from(raw));
        },
      );
    } catch (e) {
      debugPrint('Visitor phone lookup error: $e');
      return null;
    }
  }

  Future<VisitorLog> checkIn(Map<String, dynamic> data) async {
    return _dio.postEnvelope<VisitorLog>(
      'visitors/check-in',
      data: data,
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid check-in response');
        return VisitorLog.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<Map<String, dynamic>> getPublicEntryMeta({required String buildingId}) async {
    final id = buildingId.trim();
    if (id.isEmpty) {
      throw ArgumentError('buildingId is required for the building-specific entry page');
    }
    return _dio.getEnvelope<Map<String, dynamic>>(
      'visitors/public/entry/meta/$id',
      parse: (raw) {
        if (raw is Map) return Map<String, dynamic>.from(raw);
        return <String, dynamic>{};
      },
    );
  }

  Future<List<Map<String, dynamic>>> searchPublicHosts({
    required String buildingId,
    String? q,
    int limit = 25,
  }) async {
    return _dio.getEnvelope<List<Map<String, dynamic>>>(
      'visitors/public/entry/hosts',
      queryParameters: {
        'buildingId': buildingId,
        if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
        'limit': limit,
      },
      parse: (raw) {
        if (raw is! List) return const <Map<String, dynamic>>[];
        return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );
  }

  Future<Map<String, dynamic>> publicLookupPartner({
    required String buildingId,
    String? phoneNumber,
    String? visitorName,
    String? companyName,
    String? partnerRole,
  }) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'visitors/public/entry/lookup',
      data: {
        'buildingId': buildingId,
        if (phoneNumber != null && phoneNumber.trim().isNotEmpty) 'phoneNumber': phoneNumber.trim(),
        if (visitorName != null && visitorName.trim().isNotEmpty) 'visitorName': visitorName.trim(),
        if (companyName != null && companyName.trim().isNotEmpty) 'companyName': companyName.trim(),
        if (partnerRole != null && partnerRole.trim().isNotEmpty) 'partnerRole': partnerRole.trim(),
      },
      parse: (raw) {
        if (raw is Map) return Map<String, dynamic>.from(raw);
        return <String, dynamic>{'matched': false};
      },
    );
  }

  Future<VisitorLog> publicSelfCheckIn(Map<String, dynamic> data) async {
    return _dio.postEnvelope<VisitorLog>(
      'visitors/public/entry/check-in',
      data: data,
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid public check-in response');
        return VisitorLog.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<VisitorScanResult> redeemEntryCode({required String code, required String buildingId}) async {
    return _dio.postEnvelope<VisitorScanResult>(
      'visitors/public/entry/redeem-code',
      data: {
        'code': code,
        'buildingId': buildingId,
      },
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid redeem response');
        return VisitorScanResult.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<Map<String, dynamic>> getEntryPoster({required String buildingId}) async {
    final id = buildingId.trim();
    if (id.isEmpty) {
      throw ArgumentError('buildingId is required to download a building entry poster');
    }
    return _dio.getEnvelope<Map<String, dynamic>>(
      'visitors/entry-poster',
      queryParameters: {'buildingId': id},
      parse: (raw) {
        if (raw is Map) return Map<String, dynamic>.from(raw);
        return <String, dynamic>{};
      },
    );
  }

  /// Printable art PNG/PDF: title + QR + NB logo only (building-specific lifetime URL encoded in QR).
  Future<Uint8List> downloadEntryPoster({
    required String buildingId,
    required String size,
    required String format,
    double? width,
    double? height,
    String unit = 'mm',
  }) async {
    final id = buildingId.trim();
    if (id.isEmpty) {
      throw ArgumentError('buildingId is required to download a building entry poster');
    }
    try {
      final response = await _dio.dio.get<List<int>>(
        'visitors/entry-poster/download',
        queryParameters: {
          'buildingId': id,
          'size': size,
          'format': format,
          if (size.toUpperCase() == 'CUSTOM' && width != null) 'width': width,
          if (size.toUpperCase() == 'CUSTOM' && height != null) 'height': height,
          if (size.toUpperCase() == 'CUSTOM') 'unit': unit,
        },
        options: Options(responseType: ResponseType.bytes),
      );
      return Uint8List.fromList(response.data ?? const []);
    } on DioException catch (e) {
      final raw = e.response?.data;
      if (raw is List<int>) {
        try {
          final decoded = jsonDecode(utf8.decode(raw));
          final unwrapped = await unwrapTransportBody(decoded);
          if (unwrapped is Map) {
            final msg = unwrapped['error']?.toString() ?? unwrapped['message']?.toString();
            if (msg != null && msg.isNotEmpty) {
              throw ApiException(msg, statusCode: e.response?.statusCode);
            }
          }
        } catch (inner) {
          if (inner is ApiException) rethrow;
        }
      }
      throw ApiException(e.message ?? 'Failed to download poster', statusCode: e.response?.statusCode);
    }
  }

  Future<VisitorLog> updateVisitor(String id, Map<String, dynamic> data) async {
    return _dio.patchEnvelope<VisitorLog>(
      'visitors/$id',
      data: data,
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid visitor update response');
        return VisitorLog.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<VisitorLog> addVisitorComment(String id, String comment) async {
    return _dio.postEnvelope<VisitorLog>(
      'visitors/$id/comments',
      data: {'comment': comment.trim()},
      parse: (raw) {
        if (raw is Map && raw['visitor'] is Map) {
          return VisitorLog.fromJson(Map<String, dynamic>.from(raw['visitor'] as Map));
        }
        throw const FormatException('Invalid comment response');
      },
    );
  }

  Future<VisitorLog> cancelScheduled(String id, {String? remarks}) async {
    return _dio.postEnvelope<VisitorLog>(
      'visitors/$id/cancel',
      data: {
        if (remarks != null && remarks.isNotEmpty) 'remarks': remarks,
      },
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid cancel response');
        return VisitorLog.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<VisitorLog> rescheduleVisitor(String id, {required String expectedAt, bool sendWhatsApp = true}) async {
    return _dio.postEnvelope<VisitorLog>(
      'visitors/$id/reschedule',
      data: {
        'expectedAt': expectedAt,
        'sendWhatsApp': sendWhatsApp,
      },
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid reschedule response');
        return VisitorLog.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<Map<String, dynamic>> resendEntryCode(String id) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'visitors/$id/resend-code',
      data: const {},
      parse: (raw) {
        if (raw is Map) return Map<String, dynamic>.from(raw);
        return <String, dynamic>{};
      },
    );
  }

  Future<VisitorLog> checkInExpected(
    String id, {
    String? buildingId,
    String? buildingName,
  }) async {
    return _dio.patchEnvelope<VisitorLog>(
      'visitors/$id/check-in',
      data: {
        'via': 'DESK',
        if (buildingId != null && buildingId.isNotEmpty) 'buildingId': buildingId,
        if (buildingName != null && buildingName.isNotEmpty) 'buildingName': buildingName,
      },
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid check-in response');
        return VisitorLog.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<VisitorLog> preRegister(Map<String, dynamic> data) async {
    return _dio.postEnvelope<VisitorLog>(
      'visitors/pre-register',
      data: data,
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid pre-register response');
        return VisitorLog.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<List<CourierLog>> listCouriers({
    String? status,
    String? subOrganization,
    String? buildingId,
  }) async {
    return _dio.getEnvelope<List<CourierLog>>(
      'visitors/couriers',
      queryParameters: {
        if (status != null && status.isNotEmpty && status != 'ALL') 'status': status,
        if (subOrganization != null && subOrganization.isNotEmpty) 'subOrganization': subOrganization,
        if (buildingId != null && buildingId.isNotEmpty && buildingId != 'ALL') 'buildingId': buildingId,
      },
      parse: (raw) {
        if (raw is! List) return const <CourierLog>[];
        return raw
            .map((e) => CourierLog.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  // ── Buildings & Desk Operators ───────────────────────────────────────────

  Future<DeskScopeInfo> getMyDeskScope() async {
    return _dio.getEnvelope<DeskScopeInfo>(
      'visitors/my-desk',
      parse: (raw) {
        if (raw is! Map) return const DeskScopeInfo();
        return DeskScopeInfo.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<List<VisitorBuilding>> listBuildings({String? subOrganization}) async {
    return _dio.getEnvelope<List<VisitorBuilding>>(
      'visitors/buildings',
      queryParameters: {
        if (subOrganization != null && subOrganization.isNotEmpty) 'subOrganization': subOrganization,
      },
      parse: (raw) {
        if (raw is! List) return const <VisitorBuilding>[];
        return raw
            .map((e) => VisitorBuilding.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<VisitorBuilding> createBuilding(Map<String, dynamic> data) async {
    return _dio.postEnvelope<VisitorBuilding>(
      'visitors/buildings',
      data: data,
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid building response');
        return VisitorBuilding.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<VisitorBuilding> updateBuilding(String id, Map<String, dynamic> data) async {
    return _dio.patchEnvelope<VisitorBuilding>(
      'visitors/buildings/$id',
      data: data,
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid building response');
        return VisitorBuilding.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<VisitorBuilding> deleteBuilding(String id) async {
    return _dio.deleteEnvelope<VisitorBuilding>(
      'visitors/buildings/$id',
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid building response');
        return VisitorBuilding.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<List<Map<String, dynamic>>> listAttendanceLocations({bool includeDeleted = false}) async {
    return _dio.getEnvelope<List<Map<String, dynamic>>>(
      'attendance/admin/locations',
      queryParameters: {
        if (includeDeleted) 'includeDeleted': 'true',
      },
      parse: (raw) {
        if (raw is! List) return const <Map<String, dynamic>>[];
        return raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );
  }

  Future<CourierLog> createCourier(Map<String, dynamic> data) async {
    return _dio.postEnvelope<CourierLog>(
      'visitors/couriers',
      data: data,
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid courier response');
        return CourierLog.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<CourierLog> collectCourier(String id, {String? remarks}) async {
    return _dio.patchEnvelope<CourierLog>(
      'visitors/couriers/$id/collect',
      data: {
        if (remarks != null && remarks.isNotEmpty) 'remarks': remarks,
      },
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid courier collection response');
        return CourierLog.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<VisitorDeskConfig> getConfig({String? subOrganization}) async {
    return _dio.getEnvelope<VisitorDeskConfig>(
      'visitors/config',
      queryParameters: {
        if (subOrganization != null && subOrganization.isNotEmpty) 'subOrganization': subOrganization,
      },
      parse: (raw) {
        if (raw is! Map) return const VisitorDeskConfig();
        return VisitorDeskConfig.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<VisitorDeskConfig> updateConfig(Map<String, dynamic> data, {String? subOrganization}) async {
    return _dio.patchEnvelope<VisitorDeskConfig>(
      'visitors/config',
      data: data,
      queryParameters: {
        if (subOrganization != null && subOrganization.isNotEmpty) 'subOrganization': subOrganization,
      },
      parse: (raw) {
        if (raw is! Map) return const VisitorDeskConfig();
        return VisitorDeskConfig.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }
}
