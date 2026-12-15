import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/network/dio_client.dart';

class NotificationSettingsRepository {
  NotificationSettingsRepository({required DioClient dioClient}) : _dio = dioClient;

  final DioClient _dio;

  Future<List<Map<String, dynamic>>> list() async {
    final data = await _dio.getEnvelope<Object?>(
      'admin/notification-settings',
      parse: (raw) => raw,
    );
    if (data is! List) return const [];
    return data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>> updateChannels(
    String key, {
    bool? enabledInbox,
    bool? enabledPush,
    bool? enabledEmail,
  }) {
    return _dio.patchEnvelope<Map<String, dynamic>>(
      'admin/notification-settings/$key',
      data: {
        if (enabledInbox != null) 'enabledInbox': enabledInbox,
        if (enabledPush != null) 'enabledPush': enabledPush,
        if (enabledEmail != null) 'enabledEmail': enabledEmail,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> addRecipient(String key, {required String kind, required String value}) {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'admin/notification-settings/$key/recipients',
      data: {'kind': kind, 'value': value},
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<void> removeRecipient(String key, String recipientId) async {
    await _dio.deleteEnvelope<Map<String, dynamic>>(
      'admin/notification-settings/$key/recipients/$recipientId',
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<List<Map<String, dynamic>>> audits({int limit = 40}) async {
    final data = await _dio.getEnvelope<Object?>(
      'admin/notification-settings/audits',
      queryParameters: {'limit': limit},
      parse: (raw) => raw,
    );
    if (data is! List) return const [];
    return data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>> sendRichBroadcast(Map<String, dynamic> payload) {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'notifications/broadcast-rich',
      data: payload,
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<List<Map<String, dynamic>>> listAudienceLists() async {
    final data = await _dio.getEnvelope<Object?>(
      'notifications/audiences',
      parse: (raw) => raw,
    );
    if (data is! List) return const [];
    return data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>> createAudienceList({
    required String name,
    String? description,
  }) {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'notifications/audiences',
      data: {
        'name': name,
        if (description != null && description.trim().isNotEmpty) 'description': description.trim(),
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<void> deleteAudienceList(String id) async {
    await _dio.deleteEnvelope<Map<String, dynamic>>(
      'notifications/audiences/$id',
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> addAudienceMember(
    String listId, {
    String? name,
    required String email,
    String? phone,
    String? partnerRole,
  }) {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'notifications/audiences/$listId/members',
      data: {
        'members': [
          {
            if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
            'email': email.trim(),
            if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
            if (partnerRole != null && partnerRole.trim().isNotEmpty) 'partnerRole': partnerRole.trim(),
            'sourceType': 'MANUAL',
          },
        ],
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> importCsvToAudienceList(String listId, String csvText) {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'notifications/audiences/$listId/import-csv',
      data: {'csvText': csvText},
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<void> removeAudienceMember(String listId, String memberId) async {
    await _dio.deleteEnvelope<Map<String, dynamic>>(
      'notifications/audiences/$listId/members/$memberId',
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<List<Map<String, dynamic>>> listPartnersForTargeting({String? role}) async {
    final data = await _dio.getEnvelope<Object?>(
      'notifications/partners-targeting',
      queryParameters: {
        if (role != null && role.trim().isNotEmpty) 'role': role.trim(),
      },
      parse: (raw) => raw,
    );
    if (data is! List) return const [];
    return data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<List<Map<String, dynamic>>> listUsersForTargeting() async {
    final data = await _dio.getEnvelope<Object?>(
      'notifications/users-targeting',
      parse: (raw) => raw,
    );
    if (data is! List) return const [];
    return data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>> sendDirectEmail({
    required List<String> to,
    List<String> cc = const [],
    List<String> bcc = const [],
    required String subject,
    required String body,
    bool useBrandedShell = false,
  }) {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'notifications/direct-email',
      data: {
        'to': to,
        if (cc.isNotEmpty) 'cc': cc,
        if (bcc.isNotEmpty) 'bcc': bcc,
        'subject': subject,
        'body': body,
        'useBrandedShell': useBrandedShell,
      },
      parse: (raw) => Map<String, dynamic>.from(raw as Map? ?? {}),
    );
  }

  Future<({String url, String? fileName})> uploadNotificationImage({
    required Uint8List bytes,
    required String filename,
  }) async {
    final multipart = MultipartFile.fromBytes(bytes, filename: filename);
    final response = await _dio.dio.post<Map<String, dynamic>>(
      'notifications/upload-image',
      data: FormData.fromMap({'file': multipart}),
    );
    final body = response.data;
    if (body == null || body['success'] != true) {
      throw Exception(body?['error'] ?? 'Upload failed');
    }
    final data = Map<String, dynamic>.from(body['data'] as Map);
    return (
      url: data['url'] as String,
      fileName: data['fileName']?.toString(),
    );
  }
}
