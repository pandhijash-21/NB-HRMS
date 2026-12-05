import '../../../core/network/dio_client.dart';
import '../../rbac/domain/rbac_models.dart';
import '../domain/app_version_policy.dart';
import '../domain/maintenance_policy.dart';
import '../domain/platform_models.dart';

class PlatformRepository {
  final DioClient _dio;

  const PlatformRepository({required DioClient dioClient}) : _dio = dioClient;

  Future<PlatformStats> getStats() async {
    return _dio.getEnvelope<PlatformStats>(
      'platform/stats',
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid platform stats response');
        return PlatformStats.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<List<ClientCompany>> listCompanies() async {
    return _dio.getEnvelope<List<ClientCompany>>(
      'platform/companies',
      parse: (raw) {
        if (raw is! List) throw const FormatException('Expected list of companies');
        return raw
            .whereType<Map>()
            .map((m) => ClientCompany.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      },
    );
  }

  Future<Map<String, dynamic>> onboardCompany(Map<String, dynamic> data) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'platform/companies',
      data: data,
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid onboard response');
        return Map<String, dynamic>.from(raw);
      },
    );
  }

  Future<Map<String, dynamic>> updateCompany(String id, Map<String, dynamic> data) async {
    return _dio.patchEnvelope<Map<String, dynamic>>(
      'platform/companies/$id',
      data: data,
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid update response');
        return Map<String, dynamic>.from(raw);
      },
    );
  }

  Future<List<PlatformAdminUser>> listAdmins() async {
    return _dio.getEnvelope<List<PlatformAdminUser>>(
      'platform/admins',
      parse: (raw) {
        if (raw is! List) throw const FormatException('Expected list of admins');
        return raw
            .whereType<Map>()
            .map((m) => PlatformAdminUser.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      },
    );
  }

  Future<({int total, List<PlatformAccountUser> accounts})> listAccounts({
    String? companyName,
    String? roleType,
    String? search,
    int limit = 100,
    int offset = 0,
  }) async {
    return _dio.getEnvelope<({int total, List<PlatformAccountUser> accounts})>(
      'platform/accounts',
      queryParameters: {
        if (companyName != null && companyName.isNotEmpty && companyName != 'ALL')
          'companyName': companyName,
        if (roleType != null && roleType.isNotEmpty && roleType != 'ALL')
          'roleType': roleType,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        'limit': limit,
        'offset': offset,
      },
      parse: (raw) {
        if (raw is! Map) {
          return (total: 0, accounts: <PlatformAccountUser>[]);
        }
        final total = raw['total'] as int? ?? 0;
        final list = (raw['accounts'] as List? ?? [])
            .whereType<Map>()
            .map((m) => PlatformAccountUser.fromJson(Map<String, dynamic>.from(m)))
            .toList();
        return (total: total, accounts: list);
      },
    );
  }

  Future<Map<String, dynamic>> impersonateUser(String targetUserId) async {
    return _dio.postEnvelope<Map<String, dynamic>>(
      'platform/impersonate',
      data: {'targetUserId': targetUserId},
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Expected impersonation session response');
        return Map<String, dynamic>.from(raw);
      },
    );
  }

  Future<void> revertImpersonation(String targetUserId) async {
    try {
      await _dio.postEnvelope<void>(
        'platform/revert-impersonation',
        data: {'targetUserId': targetUserId},
        parse: (_) {},
      );
    } catch (_) {}
  }

  Future<void> resetAdminPassword(String userId, String newPassword) async {
    await _dio.postEnvelope<void>(
      'platform/admins/$userId/reset-password',
      data: {'newPassword': newPassword},
      parse: (_) {},
    );
  }

  Future<void> unlockAdminAccount(String userId) async {
    await _dio.postEnvelope<void>(
      'platform/admins/$userId/unlock',
      data: const {},
      parse: (_) {},
    );
  }

  Future<void> trashCompany(String id, {String? superadminPassword}) async {
    await _dio.deleteEnvelope<void>(
      'platform/companies/$id',
      data: superadminPassword != null ? {'superadminPassword': superadminPassword} : null,
      parse: (_) {},
    );
  }

  Future<void> restoreCompany(String id) async {
    await _dio.postEnvelope<void>(
      'platform/companies/$id/restore',
      data: const {},
      parse: (_) {},
    );
  }

  Future<void> purgeCompany(String id, {String? superadminPassword}) async {
    await _dio.deleteEnvelope<void>(
      'platform/companies/$id/permanent',
      data: superadminPassword != null ? {'superadminPassword': superadminPassword} : null,
      parse: (_) {},
    );
  }

  Future<void> trashAdmin(String id, {String? superadminPassword}) async {
    await _dio.deleteEnvelope<void>(
      'platform/admins/$id',
      data: superadminPassword != null ? {'superadminPassword': superadminPassword} : null,
      parse: (_) {},
    );
  }

  Future<void> restoreAdmin(String id) async {
    await _dio.postEnvelope<void>(
      'platform/admins/$id/restore',
      data: const {},
      parse: (_) {},
    );
  }

  Future<void> purgeAdmin(String id, {String? superadminPassword}) async {
    await _dio.deleteEnvelope<void>(
      'platform/admins/$id/permanent',
      data: superadminPassword != null ? {'superadminPassword': superadminPassword} : null,
      parse: (_) {},
    );
  }

  Future<PlatformTrashData> getTrash() async {
    return _dio.getEnvelope<PlatformTrashData>(
      'platform/trash',
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Expected trash data map');
        return PlatformTrashData.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<void> emptyTrash({String? superadminPassword}) async {
    await _dio.deleteEnvelope<void>(
      'platform/trash/empty',
      data: superadminPassword != null ? {'superadminPassword': superadminPassword} : null,
      parse: (_) {},
    );
  }

  Future<List<ModulePermission>> getCompanyAdminPermissions(String companyId) async {
    return _dio.getEnvelope<List<ModulePermission>>(
      'platform/companies/$companyId/admin-permissions',
      parse: (raw) {
        if (raw is! List) throw const FormatException('Expected admin permissions list');
        return raw
            .whereType<Map>()
            .map((m) => ModulePermission.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      },
    );
  }

  Future<List<ModulePermission>> patchCompanyAdminPermission(
    String companyId,
    String moduleKey,
    Map<String, dynamic> data,
  ) async {
    return _dio.patchEnvelope<List<ModulePermission>>(
      'platform/companies/$companyId/admin-permissions/$moduleKey',
      data: data,
      parse: (raw) {
        if (raw is! List) throw const FormatException('Expected admin permissions list');
        return raw
            .whereType<Map>()
            .map((m) => ModulePermission.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      },
    );
  }

  Future<List<ModulePermission>> batchCompanyAdminPermissions(
    String companyId, {
    required String category,
    required bool enable,
  }) async {
    return _dio.postEnvelope<List<ModulePermission>>(
      'platform/companies/$companyId/admin-permissions/batch',
      data: {'category': category, 'enable': enable},
      parse: (raw) {
        if (raw is! List) throw const FormatException('Expected admin permissions list');
        return raw
            .whereType<Map>()
            .map((m) => ModulePermission.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      },
    );
  }

  Future<List<CompanyPerson>> listCompanyPeople(String companyId, {String? search}) async {
    return _dio.getEnvelope<List<CompanyPerson>>(
      'platform/companies/$companyId/people',
      queryParameters: {
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
      parse: (raw) {
        if (raw is! List) throw const FormatException('Expected company people list');
        return raw
            .whereType<Map>()
            .map((m) => CompanyPerson.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      },
    );
  }

  Future<List<CompanyPerson>> grantCompanyAdmin(String companyId, int employeeId) async {
    return _dio.postEnvelope<List<CompanyPerson>>(
      'platform/companies/$companyId/people/$employeeId/grant-admin',
      data: const {},
      parse: (raw) {
        if (raw is! List) throw const FormatException('Expected company people list');
        return raw
            .whereType<Map>()
            .map((m) => CompanyPerson.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      },
    );
  }

  Future<AppVersionPolicy> getAppVersionPolicy() async {
    return _dio.getEnvelope<AppVersionPolicy>(
      'platform/app-version',
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid app version policy');
        return AppVersionPolicy.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<AppVersionPolicy> saveAppVersionPolicy({
    required String minVersion,
    required String maxVersion,
    required String updateUrlWeb,
    required String updateUrlAndroid,
    required String updateUrlIos,
  }) async {
    return _dio.putEnvelope<AppVersionPolicy>(
      'platform/app-version',
      data: {
        'minVersion': minVersion,
        'maxVersion': maxVersion,
        'updateUrlWeb': updateUrlWeb,
        'updateUrlAndroid': updateUrlAndroid,
        'updateUrlIos': updateUrlIos,
      },
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid app version policy');
        return AppVersionPolicy.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<List<CompanyPerson>> revokeCompanyAdmin(String companyId, int employeeId) async {
    return _dio.postEnvelope<List<CompanyPerson>>(
      'platform/companies/$companyId/people/$employeeId/revoke-admin',
      data: const {},
      parse: (raw) {
        if (raw is! List) throw const FormatException('Expected company people list');
        return raw
            .whereType<Map>()
            .map((m) => CompanyPerson.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      },
    );
  }

  Future<MaintenancePolicy> getMaintenancePolicy() async {
    return _dio.getEnvelope<MaintenancePolicy>(
      'platform/maintenance',
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid maintenance policy response');
        return MaintenancePolicy.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }

  Future<MaintenancePolicy> saveMaintenancePolicy(MaintenancePolicy policy) async {
    return _dio.putEnvelope<MaintenancePolicy>(
      'platform/maintenance',
      data: policy.toJson(),
      parse: (raw) {
        if (raw is! Map) throw const FormatException('Invalid maintenance policy response');
        return MaintenancePolicy.fromJson(Map<String, dynamic>.from(raw));
      },
    );
  }
}
