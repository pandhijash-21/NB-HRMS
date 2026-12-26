import '../../../core/network/dio_client.dart';
import '../../../core/realtime/app_event_bus.dart';
import '../domain/lookup_models.dart';

class LookupRepository {
  LookupRepository({required DioClient dioClient}) : _dio = dioClient;

  final DioClient _dio;
  final Map<String, List<LookupOption>> _cache = {};

  List<LookupOption> getCached(String category) => _cache[category] ?? const [];
  void clearCache() => _cache.clear();
  void invalidateCategory(String category) => _cache.remove(category);

  Future<List<LookupCategoryGroup>> listGrouped({bool includeInactive = false}) async {
    return _dio.getEnvelope<List<LookupCategoryGroup>>(
      includeInactive ? 'admin/lookups' : 'lookups',
      queryParameters: includeInactive ? {'includeInactive': 'true'} : null,
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid lookups response');
        }
        return raw
            .map((e) => LookupCategoryGroup.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<List<LookupOption>> listByCategory(
    String category, {
    bool includeInactive = false,
  }) async {
    if (!includeInactive && _cache.containsKey(category)) {
      return _cache[category]!;
    }
    final result = await _dio.getEnvelope<List<LookupOption>>(
      includeInactive ? 'admin/lookups' : 'lookups',
      queryParameters: {
        'category': category,
        if (includeInactive) 'includeInactive': 'true',
      },
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid lookup options response');
        }
        return raw
            .map((e) => LookupOption.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
    if (!includeInactive) {
      _cache[category] = result;
    }
    return result;
  }

  Future<LookupOption> create({
    required String category,
    required String code,
    required String label,
    int? sortOrder,
  }) async {
    final created = await _dio.postEnvelope<LookupOption>(
      'admin/lookups',
      data: {
        'category': category,
        'code': code,
        'label': label,
        if (sortOrder != null) 'sortOrder': sortOrder,
      },
      parse: (raw) => LookupOption.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
    invalidateCategory(category);
    AppEventBus.instance.fireErpMutated(
      module: 'lookups',
      entityId: category,
      action: 'created',
    );
    return created;
  }

  Future<LookupOption> update(
    String id, {
    String? code,
    String? label,
    bool? isActive,
    int? sortOrder,
    String? category,
  }) async {
    final updated = await _dio.patchEnvelope<LookupOption>(
      'admin/lookups/$id',
      data: {
        if (code != null) 'code': code,
        if (label != null) 'label': label,
        if (isActive != null) 'isActive': isActive,
        if (sortOrder != null) 'sortOrder': sortOrder,
      },
      parse: (raw) => LookupOption.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
    final cat = category ?? updated.category;
    if (cat.isNotEmpty) {
      invalidateCategory(cat);
    } else {
      clearCache();
    }
    AppEventBus.instance.fireErpMutated(
      module: 'lookups',
      entityId: cat.isNotEmpty ? cat : 'all',
      action: 'updated',
    );
    return updated;
  }

  Future<void> delete(String id) async {
    await _dio.deleteEnvelope<void>(
      'admin/lookups/$id',
      parse: (_) {},
    );
    clearCache();
    AppEventBus.instance.fireErpMutated(
      module: 'lookups',
      entityId: 'all',
      action: 'deleted',
    );
  }
}
