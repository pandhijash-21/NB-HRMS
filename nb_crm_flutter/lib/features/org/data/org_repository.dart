import '../../../core/network/dio_client.dart';
import '../../../core/realtime/app_event_bus.dart';
import '../domain/org_models.dart';

void _fireOrgMutated(String module, {String? entityId, String? action}) {
  AppEventBus.instance.fireErpMutated(
    module: module,
    entityId: entityId,
    action: action,
  );
}

class OrgRepository {
  const OrgRepository({required DioClient dioClient}) : _dio = dioClient;

  final DioClient _dio;

  Future<List<Organization>> listOrganizations({bool includeInactive = true}) async {
    return _dio.getEnvelope<List<Organization>>(
      'admin/organizations',
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid organizations response');
        }
        return raw
            .map((e) => Organization.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<List<Organization>> listActiveOrganizations() async {
    return _dio.getEnvelope<List<Organization>>(
      'organizations',
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid organizations response');
        }
        return raw
            .map((e) => Organization.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<Organization> createOrganization(Map<String, dynamic> body) async {
    final created = await _dio.postEnvelope<Organization>(
      'admin/organizations',
      data: body,
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid organization create response');
        }
        return Organization.fromJson(Map<String, dynamic>.from(raw));
      },
    );
    _fireOrgMutated('organizations', entityId: created.id, action: 'created');
    return created;
  }

  Future<Organization> updateOrganization(String id, Map<String, dynamic> body) async {
    final updated = await _dio.patchEnvelope<Organization>(
      'admin/organizations/$id',
      data: body,
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid organization update response');
        }
        return Organization.fromJson(Map<String, dynamic>.from(raw));
      },
    );
    _fireOrgMutated('organizations', entityId: id, action: 'updated');
    return updated;
  }

  Future<void> deleteOrganization(String id) async {
    await _dio.deleteEnvelope<void>(
      'admin/organizations/$id',
      parse: (_) {},
    );
    _fireOrgMutated('organizations', entityId: id, action: 'deleted');
  }

  Future<List<Institute>> listInstitutes({bool includeInactive = true}) async {
    try {
      return await _dio.getEnvelope<List<Institute>>(
        'institutes',
        queryParameters: includeInactive ? {'includeInactive': 'true'} : null,
        parse: (raw) {
          if (raw is! List) {
            throw const FormatException('Invalid institutes response');
          }
          return raw
              .map((e) => Institute.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
        },
      );
    } catch (_) {
      try {
        return await _dio.getEnvelope<List<Institute>>(
          'admin/institutes',
          queryParameters: includeInactive ? {'includeInactive': 'true'} : null,
          parse: (raw) {
            if (raw is! List) {
              throw const FormatException('Invalid institutes response');
            }
            return raw
                .map((e) => Institute.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList();
          },
        );
      } catch (_) {
        return listActiveInstitutes().catchError((_) => <Institute>[]);
      }
    }
  }

  Future<List<Institute>> listActiveInstitutes() async {
    return _dio.getEnvelope<List<Institute>>(
      'institutes',
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid institutes response');
        }
        return raw
            .map((e) => Institute.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<Institute> createInstitute(Map<String, dynamic> body) async {
    final created = await _dio.postEnvelope<Institute>(
      'admin/institutes',
      data: body,
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid institute create response');
        }
        return Institute.fromJson(Map<String, dynamic>.from(raw));
      },
    );
    _fireOrgMutated('institutes', entityId: created.id, action: 'created');
    return created;
  }

  Future<Institute> updateInstitute(String id, Map<String, dynamic> body) async {
    final updated = await _dio.patchEnvelope<Institute>(
      'admin/institutes/$id',
      data: body,
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid institute update response');
        }
        return Institute.fromJson(Map<String, dynamic>.from(raw));
      },
    );
    _fireOrgMutated('institutes', entityId: id, action: 'updated');
    return updated;
  }

  Future<InstituteMembersPayload> getInstituteMembers(String id) async {
    return _dio.getEnvelope<InstituteMembersPayload>(
      'admin/institutes/$id/members',
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid institute members response');
        }
        return InstituteMembersPayload.fromJson(
          Map<String, dynamic>.from(raw),
        );
      },
    );
  }

  Future<void> deleteInstitute(String id) async {
    await _dio.deleteEnvelope<void>(
      'admin/institutes/$id',
      parse: (_) {},
    );
    _fireOrgMutated('institutes', entityId: id, action: 'deleted');
  }

  Future<List<Designation>> listDesignations({
    bool? isAlias,
    bool includeInactive = false,
  }) async {
    final params = <String, dynamic>{};
    if (isAlias != null) params['isAlias'] = isAlias.toString();
    if (includeInactive) params['includeInactive'] = 'true';

    return _dio.getEnvelope<List<Designation>>(
      'admin/designations',
      queryParameters: params.isEmpty ? null : params,
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid designations response');
        }
        return raw
            .map((e) =>
                Designation.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<Designation> createDesignation({
    required String name,
    bool isAlias = false,
    String? linkedRoleId,
  }) async {
    final created = await _dio.postEnvelope<Designation>(
      'admin/designations',
      data: {
        'name': name,
        if (isAlias) 'isAlias': isAlias,
        if (linkedRoleId != null) 'linkedRoleId': linkedRoleId,
      },
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid designation create response');
        }
        return Designation.fromJson(Map<String, dynamic>.from(raw));
      },
    );
    _fireOrgMutated('designations', entityId: created.id, action: 'created');
    _fireOrgMutated('roles', entityId: created.linkedRoleId, action: 'created');
    return created;
  }

  Future<Designation> updateDesignation(
    String id, {
    String? name,
    bool? isActive,
    String? linkedRoleId,
  }) async {
    final updated = await _dio.patchEnvelope<Designation>(
      'admin/designations/$id',
      data: {
        if (name != null) 'name': name,
        if (isActive != null) 'isActive': isActive,
        if (linkedRoleId != null) 'linkedRoleId': linkedRoleId,
      },
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid designation update response');
        }
        return Designation.fromJson(Map<String, dynamic>.from(raw));
      },
    );
    _fireOrgMutated('designations', entityId: id, action: 'updated');
    _fireOrgMutated('roles', entityId: updated.linkedRoleId, action: 'updated');
    return updated;
  }

  Future<void> deleteDesignation(String id) async {
    await _dio.deleteEnvelope<void>(
      'admin/designations/$id',
      parse: (_) {},
    );
    _fireOrgMutated('designations', entityId: id, action: 'deleted');
    _fireOrgMutated('roles', action: 'updated');
  }

  Future<List<Position>> listPositions() async {
    return _dio.getEnvelope<List<Position>>(
      'admin/positions',
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid positions response');
        }
        return raw
            .map((e) => Position.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<CreatePositionResult> createPosition({
    required String displayName,
    required String roleName,
    String? description,
  }) async {
    final created = await _dio.postEnvelope<CreatePositionResult>(
      'admin/positions',
      data: {
        'displayName': displayName,
        'roleName': roleName,
        if (description != null && description.isNotEmpty) 'description': description,
      },
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid position create response');
        }
        return CreatePositionResult.fromJson(Map<String, dynamic>.from(raw));
      },
    );
    _fireOrgMutated('designations', action: 'created');
    _fireOrgMutated('roles', action: 'created');
    return created;
  }

  Future<List<PositionSlot>> listPositionSlots() async {
    return _dio.getEnvelope<List<PositionSlot>>(
      'admin/position-slots',
      parse: (raw) {
        if (raw is! List) {
          throw const FormatException('Invalid position slots response');
        }
        return raw
            .map((e) =>
                PositionSlot.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      },
    );
  }

  Future<CreatePositionSlotResult> createPositionSlot({
    required String code,
    required String name,
    required String designationId,
    String? linkedRoleId,
    String? instituteId,
    String? subOrganization,
    required String password,
    bool grantUniversityAccess = false,
  }) async {
    return _dio.postEnvelope<CreatePositionSlotResult>(
      'admin/position-slots',
      data: {
        'code': code,
        'name': name,
        'designationId': designationId,
        if (linkedRoleId != null) 'linkedRoleId': linkedRoleId,
        if (instituteId != null) 'instituteId': instituteId,
        if (subOrganization != null) 'subOrganization': subOrganization,
        'password': password,
        if (grantUniversityAccess) 'grantUniversityAccess': true,
      },
      parse: (raw) {
        if (raw is! Map) {
          throw const FormatException('Invalid position slot create response');
        }
        return CreatePositionSlotResult.fromJson(
          Map<String, dynamic>.from(raw),
        );
      },
    );
  }

  Future<dynamic> assignPositionSlot({
    required String slotId,
    required int holderEmployeeId,
    required String effectiveFrom,
  }) async {
    return _dio.postEnvelope<dynamic>(
      'admin/position-slots/$slotId/assign',
      data: {
        'holderEmployeeId': holderEmployeeId,
        'effectiveFrom': effectiveFrom,
      },
      parse: (raw) => raw,
    );
  }
}
