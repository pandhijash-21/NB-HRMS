import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../../core/network/dio_client.dart';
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

  Future<VisitorScanResult> scan({String? qrToken, String? entryCode, String? code, String? buildingId}) async {
    return _dio.postEnvelope<VisitorScanResult>(
      'visitors/scan',
      data: {
        if (code != null && code.isNotEmpty) 'code': code,
        if (qrToken != null && qrToken.isNotEmpty) 'qrToken': qrToken,
        if (entryCode != null && entryCode.isNotEmpty) 'entryCode': entryCode,
        if (buildingId != null && buildingId.isNotEmpty) 'buildingId': buildingId,
      },
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid scan response');
        return VisitorScanResult.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<Map<String, dynamic>> getPass(String qrToken) async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'visitors/pass/$qrToken',
      parse: (raw) {
        if (raw is Map) return Map<String, dynamic>.from(raw);
        return <String, dynamic>{};
      },
    );
  }

  Future<List<VisitorScannerLink>> listScannerLinks({String? buildingId, bool includeRevoked = false}) async {
    return _dio.getEnvelope<List<VisitorScannerLink>>(
      'visitors/scanner-links',
      queryParameters: {
        if (buildingId != null && buildingId.isNotEmpty) 'buildingId': buildingId,
        if (includeRevoked) 'includeRevoked': 'true',
      },
      parse: (raw) {
        if (raw is! List) return const <VisitorScannerLink>[];
        return raw
            .map((e) => VisitorScannerLink.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<VisitorScannerLink> createScannerLink({
    required String pin,
    String? label,
    String? buildingId,
  }) async {
    return _dio.postEnvelope<VisitorScannerLink>(
      'visitors/scanner-links',
      data: {
        'pin': pin,
        if (label != null && label.isNotEmpty) 'label': label,
        if (buildingId != null && buildingId.isNotEmpty) 'buildingId': buildingId,
      },
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid scanner link response');
        return VisitorScannerLink.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<VisitorScannerLink> revokeScannerLink(String id) async {
    return _dio.deleteEnvelope<VisitorScannerLink>(
      'visitors/scanner-links/$id',
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid scanner link response');
        return VisitorScannerLink.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  // ── Public scanner (no auth) ───────────────────────────────────────────────

  Future<Map<String, dynamic>> getPublicScannerMeta(String token) async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'visitors/public/scanner/$token',
      parse: (raw) {
        if (raw is Map) return Map<String, dynamic>.from(raw);
        return <String, dynamic>{};
      },
    );
  }

  Future<Map<String, dynamic>> unlockPublicScanner(String token, String pin) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'visitors/public/scanner/$token/unlock',
      data: {'pin': pin},
      parse: (raw) {
        if (raw is Map) return Map<String, dynamic>.from(raw);
        return <String, dynamic>{};
      },
    );
  }

  Future<VisitorScanResult> publicSessionScan({
    required String sessionToken,
    required String code,
  }) async {
    return _dio.postEnvelope<VisitorScanResult>(
      'visitors/public/scanner/session/scan',
      data: {
        'sessionToken': sessionToken,
        'code': code,
      },
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid scan response');
        return VisitorScanResult.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<Map<String, dynamic>> getPublicPass(String qrToken) async {
    return _dio.getEnvelope<Map<String, dynamic>>(
      'visitors/public/pass/$qrToken',
      parse: (raw) {
        if (raw is Map) return Map<String, dynamic>.from(raw);
        return <String, dynamic>{};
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

  Future<VisitorLog> checkOut(String id, {String? remarks}) async {
    return _dio.patchEnvelope<VisitorLog>(
      'visitors/$id/check-out',
      data: {
        if (remarks != null && remarks.isNotEmpty) 'remarks': remarks,
      },
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid check-out response');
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
