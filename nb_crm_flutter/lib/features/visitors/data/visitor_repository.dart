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
