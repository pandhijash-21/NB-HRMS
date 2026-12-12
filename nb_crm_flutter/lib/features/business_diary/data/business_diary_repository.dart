import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/network/dio_client.dart';
import '../domain/business_diary_models.dart';

class BusinessDiaryRepository {
  const BusinessDiaryRepository({required DioClient dioClient}) : _dio = dioClient;

  final DioClient _dio;

  Future<List<BusinessDiaryInboxItem>> listInbox() {
    return _dio.getEnvelope<List<BusinessDiaryInboxItem>>(
      'business-diary/inbox',
      parse: (raw) {
        if (raw is! List) return const [];
        return raw.map((e) => BusinessDiaryInboxItem.fromJson(Map<String, dynamic>.from(e as Map))).toList();
      },
    );
  }

  Future<BusinessDiaryEntry> shareVisitor({
    required String visitorId,
    required int assignedToEmployeeId,
    String? officeBranch,
    String? note,
  }) {
    return _dio.postEnvelope<BusinessDiaryEntry>(
      'business-diary/share-visitor',
      data: {
        'visitorId': visitorId,
        'assignedToEmployeeId': assignedToEmployeeId,
        if (officeBranch != null && officeBranch.isNotEmpty) 'officeBranch': officeBranch,
        if (note != null && note.isNotEmpty) 'note': note,
      },
      parse: (raw) => BusinessDiaryEntry.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<({int total, int page, int pageSize, List<BusinessDiaryEntry> rows})> list({
    String? search,
    String? department,
    String? city,
    int? year,
    String? rating,
    int? assignedToEmployeeId,
    String? officeBranch,
    int page = 1,
    int pageSize = 25,
    String sort = 'serialNo',
    String order = 'desc',
  }) {
    return _dio.getEnvelope(
      'business-diary',
      queryParameters: {
        if (search != null && search.isNotEmpty) 'search': search,
        if (department != null && department.isNotEmpty) 'department': department,
        if (city != null && city.isNotEmpty) 'city': city,
        if (year != null) 'year': year,
        if (rating != null && rating.isNotEmpty) 'rating': rating,
        if (assignedToEmployeeId != null) 'assignedToEmployeeId': assignedToEmployeeId,
        if (officeBranch != null && officeBranch.isNotEmpty) 'officeBranch': officeBranch,
        'page': page,
        'pageSize': pageSize,
        'sort': sort,
        'order': order,
      },
      parse: (raw) {
        final map = Map<String, dynamic>.from(raw as Map);
        final rowsRaw = map['rows'];
        final rows = rowsRaw is List
            ? rowsRaw.map((e) => BusinessDiaryEntry.fromJson(Map<String, dynamic>.from(e as Map))).toList()
            : <BusinessDiaryEntry>[];
        return (
          total: int.tryParse('${map['total']}') ?? rows.length,
          page: int.tryParse('${map['page']}') ?? page,
          pageSize: int.tryParse('${map['pageSize']}') ?? pageSize,
          rows: rows,
        );
      },
    );
  }

  Future<BusinessDiaryEntry> get(String id) {
    return _dio.getEnvelope(
      'business-diary/$id',
      parse: (raw) => BusinessDiaryEntry.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<BusinessDiaryEntry> create(Map<String, dynamic> data) {
    return _dio.postEnvelope(
      'business-diary',
      data: data,
      parse: (raw) => BusinessDiaryEntry.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<BusinessDiaryEntry> update(String id, Map<String, dynamic> data) {
    return _dio.patchEnvelope(
      'business-diary/$id',
      data: data,
      parse: (raw) => BusinessDiaryEntry.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<void> delete(String id) {
    return _dio.deleteEnvelope('business-diary/$id', parse: (_) => true);
  }

  Future<String> uploadCardImage({required Uint8List bytes, required String filename}) {
    return _dio.postMultipartEnvelope<String>(
      'business-diary/upload-card',
      data: FormData.fromMap({
        'file': MultipartFile.fromBytes(bytes, filename: filename),
      }),
      parse: (raw) {
        final map = Map<String, dynamic>.from(raw as Map);
        return map['url']?.toString() ?? '';
      },
    );
  }

  Future<Map<String, dynamic>> previewImport({
    required Uint8List bytes,
    required String filename,
    String? officeBranch,
  }) {
    return _dio.postMultipartEnvelope<Map<String, dynamic>>(
      'business-diary/import/preview',
      data: FormData.fromMap({
        'file': MultipartFile.fromBytes(bytes, filename: filename),
        if (officeBranch != null && officeBranch.isNotEmpty) 'officeBranch': officeBranch,
      }),
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Map<String, dynamic>> commitImport({
    required List<Map<String, dynamic>> rows,
    String onDuplicate = 'skip',
  }) {
    return _dio.postEnvelope(
      'business-diary/import/commit',
      data: {'rows': rows, 'onDuplicate': onDuplicate},
      parse: (raw) => Map<String, dynamic>.from(raw as Map),
    );
  }

  Future<Uint8List> downloadTemplate() async {
    final response = await _dio.dio.get<List<int>>(
      'business-diary/template.xlsx',
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data ?? const []);
  }

  Future<Uint8List> exportExcel({
    String? search,
    String? department,
    String? city,
    int? year,
    String? rating,
    String? officeBranch,
  }) async {
    final response = await _dio.dio.get<List<int>>(
      'business-diary/export.xlsx',
      queryParameters: {
        if (search != null && search.isNotEmpty) 'search': search,
        if (department != null && department.isNotEmpty) 'department': department,
        if (city != null && city.isNotEmpty) 'city': city,
        if (year != null) 'year': year,
        if (rating != null && rating.isNotEmpty) 'rating': rating,
        if (officeBranch != null && officeBranch.isNotEmpty) 'officeBranch': officeBranch,
      },
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data ?? const []);
  }
}
