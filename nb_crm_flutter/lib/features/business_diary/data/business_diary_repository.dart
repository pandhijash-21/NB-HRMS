import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/transport_crypto.dart';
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
    int? assignedToEmployeeId,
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

  Future<Uint8List> _downloadBytes(String path, {Map<String, dynamic>? queryParameters}) async {
    try {
      final response = await _dio.dio.get<List<int>>(
        path,
        queryParameters: queryParameters,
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
      throw ApiException(e.message ?? 'Download failed', statusCode: e.response?.statusCode);
    }
  }

  Future<Uint8List> downloadTemplate() => _downloadBytes('business-diary/template.xlsx');

  Map<String, dynamic> _diaryQuery({
    String? search,
    String? department,
    String? city,
    int? year,
    String? rating,
    String? officeBranch,
    List<String>? columns,
  }) =>
      {
        if (search != null && search.isNotEmpty) 'search': search,
        if (department != null && department.isNotEmpty) 'department': department,
        if (city != null && city.isNotEmpty) 'city': city,
        if (year != null) 'year': year,
        if (rating != null && rating.isNotEmpty) 'rating': rating,
        if (officeBranch != null && officeBranch.isNotEmpty) 'officeBranch': officeBranch,
        if (columns != null && columns.isNotEmpty) 'columns': columns.join(','),
      };

  Future<Uint8List> exportExcel({
    String? search,
    String? department,
    String? city,
    int? year,
    String? rating,
    String? officeBranch,
    List<String>? columns,
  }) =>
      _downloadBytes(
        'business-diary/export.xlsx',
        queryParameters: _diaryQuery(
          search: search,
          department: department,
          city: city,
          year: year,
          rating: rating,
          officeBranch: officeBranch,
          columns: columns,
        ),
      );

  Future<Uint8List> exportPdf({
    String? search,
    String? department,
    String? city,
    int? year,
    String? rating,
    String? officeBranch,
    List<String>? columns,
  }) =>
      _downloadBytes(
        'business-diary/export.pdf',
        queryParameters: _diaryQuery(
          search: search,
          department: department,
          city: city,
          year: year,
          rating: rating,
          officeBranch: officeBranch,
          columns: columns,
        ),
      );

  Map<String, dynamic> _visitorQuery({
    String? search,
    String? status,
    String? visitorType,
    String? buildingId,
    String? from,
    String? to,
    List<String>? columns,
  }) =>
      {
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (status != null && status.isNotEmpty) 'status': status,
        if (visitorType != null && visitorType.isNotEmpty) 'visitorType': visitorType,
        if (buildingId != null && buildingId.isNotEmpty) 'buildingId': buildingId,
        if (from != null && from.isNotEmpty) 'from': from,
        if (to != null && to.isNotEmpty) 'to': to,
        if (columns != null && columns.isNotEmpty) 'columns': columns.join(','),
      };

  Future<({int total, int page, int pageSize, List<BusinessDiaryVisitorRow> rows})> listVisitors({
    String? search,
    String? status,
    String? visitorType,
    String? buildingId,
    String? from,
    String? to,
    int page = 1,
    int pageSize = 25,
  }) {
    return _dio.getEnvelope(
      'business-diary/visitors',
      queryParameters: {
        ..._visitorQuery(
          search: search,
          status: status,
          visitorType: visitorType,
          buildingId: buildingId,
          from: from,
          to: to,
        ),
        'page': page,
        'pageSize': pageSize,
      },
      parse: (raw) {
        final map = Map<String, dynamic>.from(raw as Map);
        final rowsRaw = map['rows'];
        final rows = rowsRaw is List
            ? rowsRaw.map((e) => BusinessDiaryVisitorRow.fromJson(Map<String, dynamic>.from(e as Map))).toList()
            : <BusinessDiaryVisitorRow>[];
        return (
          total: int.tryParse('${map['total']}') ?? rows.length,
          page: int.tryParse('${map['page']}') ?? page,
          pageSize: int.tryParse('${map['pageSize']}') ?? pageSize,
          rows: rows,
        );
      },
    );
  }

  Future<Uint8List> exportVisitorsExcel({
    String? search,
    String? status,
    String? visitorType,
    String? buildingId,
    String? from,
    String? to,
    List<String>? columns,
  }) =>
      _downloadBytes(
        'business-diary/visitors/export.xlsx',
        queryParameters: _visitorQuery(
          search: search,
          status: status,
          visitorType: visitorType,
          buildingId: buildingId,
          from: from,
          to: to,
          columns: columns,
        ),
      );

  Future<Uint8List> exportVisitorsPdf({
    String? search,
    String? status,
    String? visitorType,
    String? buildingId,
    String? from,
    String? to,
    List<String>? columns,
  }) =>
      _downloadBytes(
        'business-diary/visitors/export.pdf',
        queryParameters: _visitorQuery(
          search: search,
          status: status,
          visitorType: visitorType,
          buildingId: buildingId,
          from: from,
          to: to,
          columns: columns,
        ),
      );
}
