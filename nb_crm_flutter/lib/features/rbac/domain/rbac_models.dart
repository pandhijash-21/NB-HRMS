// RBAC domain models for user accounts, roles, and permission matrix v2.
enum EmployeeViewScope { none, self, institute, university }

EmployeeViewScope employeeViewScopeFromJson(String? raw) {
  switch (raw?.toUpperCase()) {
    case 'SELF':
      return EmployeeViewScope.self;
    case 'INSTITUTE':
      return EmployeeViewScope.institute;
    case 'UNIVERSITY':
      return EmployeeViewScope.university;
    default:
      return EmployeeViewScope.none;
  }
}

String employeeViewScopeToJson(EmployeeViewScope scope) {
  switch (scope) {
    case EmployeeViewScope.self:
      return 'SELF';
    case EmployeeViewScope.institute:
      return 'INSTITUTE';
    case EmployeeViewScope.university:
      return 'UNIVERSITY';
    case EmployeeViewScope.none:
      return 'NONE';
  }
}

/// Per-action override on a user relative to their role baseline.
enum PermissionOverrideEffect { inherit, allow, deny }

PermissionOverrideEffect permissionOverrideEffectFromJson(String? raw) {
  switch (raw?.toUpperCase()) {
    case 'ALLOW':
      return PermissionOverrideEffect.allow;
    case 'DENY':
      return PermissionOverrideEffect.deny;
    default:
      return PermissionOverrideEffect.inherit;
  }
}

String permissionOverrideEffectToJson(PermissionOverrideEffect effect) {
  switch (effect) {
    case PermissionOverrideEffect.allow:
      return 'ALLOW';
    case PermissionOverrideEffect.deny:
      return 'DENY';
    case PermissionOverrideEffect.inherit:
      return 'INHERIT';
  }
}

/// Column keys shared by role + employee matrix UIs.
class PermissionActionColumn {
  const PermissionActionColumn({
    required this.flagKey,
    required this.effectKey,
    required this.action,
    required this.label,
  });

  final String flagKey;
  final String effectKey;
  final String action;
  final String label;

  static const columns = [
    PermissionActionColumn(
      flagKey: 'canRead',
      effectKey: 'readEffect',
      action: 'READ',
      label: 'Read',
    ),
    PermissionActionColumn(
      flagKey: 'canWrite',
      effectKey: 'writeEffect',
      action: 'WRITE',
      label: 'Write',
    ),
    PermissionActionColumn(
      flagKey: 'canApprove',
      effectKey: 'approveEffect',
      action: 'APPROVE',
      label: 'Approve',
    ),
    PermissionActionColumn(
      flagKey: 'canDelete',
      effectKey: 'deleteEffect',
      action: 'DELETE',
      label: 'Delete',
    ),
    PermissionActionColumn(
      flagKey: 'canExport',
      effectKey: 'exportEffect',
      action: 'EXPORT',
      label: 'Export',
    ),
    PermissionActionColumn(
      flagKey: 'canAssign',
      effectKey: 'assignEffect',
      action: 'ASSIGN',
      label: 'Assign',
    ),
    PermissionActionColumn(
      flagKey: 'canConfig',
      effectKey: 'configEffect',
      action: 'CONFIG',
      label: 'Config',
    ),
  ];
}

class RoleRef {
  const RoleRef({required this.id, required this.name});

  final String id;
  final String name;

  factory RoleRef.fromJson(Map<String, dynamic> json) {
    return RoleRef(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
    );
  }
}

class UserEmployeeInfo {
  const UserEmployeeInfo({
    this.employeeCode,
    this.fullName,
    this.photoUrl,
    this.designation,
    this.department,
    this.generalInfo,
  });

  final String? employeeCode;
  final String? fullName;
  final String? photoUrl;
  final String? designation;
  final String? department;
  final Map<String, dynamic>? generalInfo;

  factory UserEmployeeInfo.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const UserEmployeeInfo();
    final gi = json['generalInfo'];
    return UserEmployeeInfo(
      employeeCode: json['employeeCode']?.toString() ??
          (gi is Map ? gi['employeeCode']?.toString() : null),
      fullName: json['fullName']?.toString() ??
          (gi is Map ? gi['fullName']?.toString() : null),
      photoUrl: json['photoUrl']?.toString(),
      designation: json['designation']?.toString() ??
          (gi is Map ? gi['designation']?.toString() : null),
      department: json['department']?.toString() ??
          (gi is Map ? gi['department']?.toString() : null),
      generalInfo: gi is Map ? Map<String, dynamic>.from(gi) : null,
    );
  }
}

class PositionSlotInfo {
  const PositionSlotInfo({
    required this.code,
    required this.name,
    this.designationName,
  });

  final String code;
  final String name;
  final String? designationName;

  factory PositionSlotInfo.fromJson(Map<String, dynamic>? json) {
    if (json == null) {
      return const PositionSlotInfo(code: '', name: '');
    }
    final des = json['designation'];
    return PositionSlotInfo(
      code: json['code']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      designationName: des is Map ? des['name']?.toString() : null,
    );
  }
}

class UserAccount {
  const UserAccount({
    required this.id,
    this.employeeId,
    this.username,
    required this.isActive,
    required this.roleId,
    required this.role,
    this.employee,
    this.positionSlot,
    this.lastLoginAt,
    this.createdAt,
    this.updatedAt,
    this.loginBlocked = false,
    this.loginTemporarilyLocked = false,
    this.loginLockedUntil,
    this.loginLockStage = 0,
    this.loginFailCount = 0,
  });

  final String id;
  final int? employeeId;
  final String? username;
  final bool isActive;
  final String roleId;
  final RoleRef role;
  final UserEmployeeInfo? employee;
  final PositionSlotInfo? positionSlot;
  final DateTime? lastLoginAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final bool loginBlocked;
  final bool loginTemporarilyLocked;
  final DateTime? loginLockedUntil;
  final int loginLockStage;
  final int loginFailCount;

  bool get isLoginLocked => loginBlocked || loginTemporarilyLocked;

  String get displayName {
    final empName = employee?.fullName;
    if (empName != null && empName.isNotEmpty) return empName;
    if (positionSlot != null && positionSlot!.name.isNotEmpty) {
      return positionSlot!.name;
    }
    if (username != null && username!.isNotEmpty) return username!;
    return 'Unknown';
  }

  String get displaySubtitle {
    final code = employee?.employeeCode;
    if (code != null && code.isNotEmpty) return code;
    if (positionSlot != null) {
      final des = positionSlot!.designationName ?? positionSlot!.code;
      return 'ALIAS · $des';
    }
    if (username != null && username!.isNotEmpty) return 'POSITION';
    return '—';
  }

  factory UserAccount.fromJson(Map<String, dynamic> json) {
    final roleRaw = json['role'];
    final empRaw = json['employee'];
    final slotRaw = json['positionSlot'];

    return UserAccount(
      id: json['id']?.toString() ?? '',
      employeeId: _parseInt(json['employeeId']),
      username: json['username']?.toString(),
      isActive: json['isActive'] == true,
      roleId: json['roleId']?.toString() ??
          (roleRaw is Map ? roleRaw['id']?.toString() : null) ??
          '',
      role: roleRaw is Map
          ? RoleRef.fromJson(Map<String, dynamic>.from(roleRaw))
          : const RoleRef(id: '', name: ''),
      employee: empRaw is Map
          ? UserEmployeeInfo.fromJson(Map<String, dynamic>.from(empRaw))
          : null,
      positionSlot: slotRaw is Map
          ? PositionSlotInfo.fromJson(Map<String, dynamic>.from(slotRaw))
          : null,
      lastLoginAt: _parseDate(json['lastLoginAt']),
      createdAt: _parseDate(json['createdAt']),
      updatedAt: _parseDate(json['updatedAt']),
      loginBlocked: json['loginBlocked'] == true,
      loginTemporarilyLocked: json['loginTemporarilyLocked'] == true,
      loginLockedUntil: _parseDate(json['loginLockedUntil']),
      loginLockStage: _parseInt(json['loginLockStage']) ?? 0,
      loginFailCount: _parseInt(json['loginFailCount']) ?? 0,
    );
  }
}

class RoleSummary {
  const RoleSummary({
    required this.id,
    required this.name,
    this.description,
    this.positionName,
    this.userCount = 0,
    this.isSystem = false,
    this.isActive = true,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String? description;
  final String? positionName;
  final int userCount;
  final bool isSystem;
  final bool isActive;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory RoleSummary.fromJson(Map<String, dynamic> json) {
    final countRaw = json['userCount'] ?? json['_count'];
    int count = 0;
    if (countRaw is int) {
      count = countRaw;
    } else if (countRaw is Map) {
      count = _parseInt(countRaw['users']) ?? 0;
    }

    return RoleSummary(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      description: json['description']?.toString(),
      positionName: json['positionName']?.toString(),
      userCount: count,
      isSystem: json['isSystem'] == true,
      isActive: json['isActive'] != false,
      createdAt: _parseDate(json['createdAt']),
      updatedAt: _parseDate(json['updatedAt']),
    );
  }
}

class SystemModule {
  const SystemModule({
    required this.key,
    required this.name,
    this.description,
    this.category = 'HRMS',
    this.sortOrder = 0,
    this.isActive = true,
    this.parentKey,
    this.isFeature = false,
  });

  final String key;
  final String name;
  final String? description;
  final String category;
  final int sortOrder;
  final bool isActive;
  final String? parentKey;
  final bool isFeature;

  static String inferCategory(String key, String? raw) {
    final up = raw?.trim().toUpperCase();
    if (up == 'HRMS' ||
        up == 'CRM' ||
        up == 'ERP' ||
        up == 'COLLABORATION' ||
        up == 'SYSTEM') {
      return up!;
    }
    if (up != null && up.isNotEmpty && up != 'GENERAL') {
      return up;
    }
    final k = key.trim().toUpperCase();
    if (k.startsWith('COLLAB_') ||
        const ['CHAT', 'MEETINGS', 'TASKS', 'ORG_TREE', 'SUPPORT', 'COLLABORATION']
            .contains(k)) {
      return 'COLLABORATION';
    }
    if (k.startsWith('ERP_') ||
        const [
          'PROJECTS',
          'WORK_ORDERS',
          'BOQ',
          'STORE',
          'PURCHASE',
          'DPR',
          'TENDERS',
          'TENDER_APPLICATIONS',
          'CONTRACTORS',
          'ERP_CONFIGURATIONS',
        ].contains(k)) {
      return 'ERP';
    }
    if (k.startsWith('CRM_') ||
        k.startsWith('FIN_CRM_') ||
        const [
          'CRM',
          'CRM_PRE_SALES',
          'CRM_SALES',
          'CRM_VISITOR_DESK',
          'CRM_PARTNERS',
          'SALES',
          'CRM_POST_SALES',
          'CRM_HEADERS',
          'CRM_BIN',
          'CRM_SETTINGS',
          'CRM_DASHBOARD',
        ].contains(k)) {
      return 'CRM';
    }
    return 'HRMS';
  }

  factory SystemModule.fromJson(Map<String, dynamic> json) {
    final key = json['key']?.toString() ?? '';
    final catRaw = json['category']?.toString();
    return SystemModule(
      key: key,
      name: json['name']?.toString() ?? json['moduleName']?.toString() ?? '',
      description: json['description']?.toString(),
      category: inferCategory(key, catRaw),
      sortOrder: _parseInt(json['sortOrder'] ?? json['sort_order']) ?? 0,
      isActive: json['isActive'] != false,
      parentKey: json['parentKey']?.toString(),
      isFeature: json['isFeature'] == true,
    );
  }
}

class PermissionCatalogNode {
  const PermissionCatalogNode({
    required this.key,
    required this.name,
    this.description,
    this.category = 'HRMS',
    this.parentKey,
    this.isFeature = false,
    this.sortOrder = 0,
    this.children = const [],
  });

  final String key;
  final String name;
  final String? description;
  final String category;
  final String? parentKey;
  final bool isFeature;
  final int sortOrder;
  final List<PermissionCatalogNode> children;

  factory PermissionCatalogNode.fromJson(Map<String, dynamic> json) {
    final key = json['key']?.toString() ?? '';
    final catRaw = json['category']?.toString();
    final childrenRaw = json['children'];
    return PermissionCatalogNode(
      key: key,
      name: json['name']?.toString() ?? key,
      description: json['description']?.toString(),
      category: SystemModule.inferCategory(key, catRaw),
      parentKey: json['parentKey']?.toString(),
      isFeature: json['isFeature'] == true,
      sortOrder: _parseInt(json['sortOrder']) ?? 0,
      children: childrenRaw is List
          ? childrenRaw
              .whereType<Map>()
              .map((e) =>
                  PermissionCatalogNode.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
    );
  }

  SystemModule toSystemModule() {
    return SystemModule(
      key: key,
      name: name,
      description: description,
      category: category,
      sortOrder: sortOrder,
      parentKey: parentKey,
      isFeature: isFeature,
    );
  }
}

class PermissionCatalogCategory {
  const PermissionCatalogCategory({
    required this.category,
    required this.modules,
  });

  final String category;
  final List<PermissionCatalogNode> modules;

  factory PermissionCatalogCategory.fromJson(Map<String, dynamic> json) {
    final modulesRaw = json['modules'];
    return PermissionCatalogCategory(
      category: json['category']?.toString() ?? 'HRMS',
      modules: modulesRaw is List
          ? modulesRaw
              .whereType<Map>()
              .map((e) =>
                  PermissionCatalogNode.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
    );
  }
}

class PermissionCatalogTree {
  const PermissionCatalogTree({this.categories = const []});

  final List<PermissionCatalogCategory> categories;

  factory PermissionCatalogTree.fromJson(Map<String, dynamic> json) {
    final cats = json['categories'];
    return PermissionCatalogTree(
      categories: cats is List
          ? cats
              .whereType<Map>()
              .map((e) => PermissionCatalogCategory.fromJson(
                    Map<String, dynamic>.from(e),
                  ))
              .toList()
          : const [],
    );
  }

  /// Flat list of every module/feature node in catalog order.
  List<PermissionCatalogNode> get flattened {
    final out = <PermissionCatalogNode>[];
    void walk(PermissionCatalogNode n) {
      out.add(n);
      for (final c in n.children) {
        walk(c);
      }
    }

    for (final cat in categories) {
      for (final m in cat.modules) {
        walk(m);
      }
    }
    return out;
  }
}

class ModulePermission {
  const ModulePermission({
    this.id,
    required this.moduleKey,
    this.category = 'HRMS',
    required this.canRead,
    required this.canWrite,
    required this.canApprove,
    required this.canDelete,
    required this.canExport,
    this.canAssign = false,
    this.canConfig = false,
    this.employeeViewScope = EmployeeViewScope.none,
    this.parentKey,
    this.isFeature = false,
    this.sortOrder = 0,
    this.module,
  });

  final String? id;
  final String moduleKey;
  final String category;
  final bool canRead;
  final bool canWrite;
  final bool canApprove;
  final bool canDelete;
  final bool canExport;
  final bool canAssign;
  final bool canConfig;
  final EmployeeViewScope employeeViewScope;
  final String? parentKey;
  final bool isFeature;
  final int sortOrder;
  final SystemModule? module;

  bool flagFor(String flagKey) {
    switch (flagKey) {
      case 'canRead':
        return canRead;
      case 'canWrite':
        return canWrite;
      case 'canApprove':
        return canApprove;
      case 'canDelete':
        return canDelete;
      case 'canExport':
        return canExport;
      case 'canAssign':
        return canAssign;
      case 'canConfig':
        return canConfig;
      default:
        return false;
    }
  }

  bool get hasAny =>
      canRead ||
      canWrite ||
      canApprove ||
      canDelete ||
      canExport ||
      canAssign ||
      canConfig;

  bool get hasAll =>
      canRead &&
      canWrite &&
      canApprove &&
      canDelete &&
      canExport &&
      canAssign &&
      canConfig;

  ModulePermission copyWith({
    String? category,
    bool? canRead,
    bool? canWrite,
    bool? canApprove,
    bool? canDelete,
    bool? canExport,
    bool? canAssign,
    bool? canConfig,
    EmployeeViewScope? employeeViewScope,
    String? parentKey,
    bool? isFeature,
    int? sortOrder,
  }) {
    return ModulePermission(
      id: id,
      moduleKey: moduleKey,
      category: category ?? this.category,
      canRead: canRead ?? this.canRead,
      canWrite: canWrite ?? this.canWrite,
      canApprove: canApprove ?? this.canApprove,
      canDelete: canDelete ?? this.canDelete,
      canExport: canExport ?? this.canExport,
      canAssign: canAssign ?? this.canAssign,
      canConfig: canConfig ?? this.canConfig,
      employeeViewScope: employeeViewScope ?? this.employeeViewScope,
      parentKey: parentKey ?? this.parentKey,
      isFeature: isFeature ?? this.isFeature,
      sortOrder: sortOrder ?? this.sortOrder,
      module: module,
    );
  }

  factory ModulePermission.fromJson(Map<String, dynamic> json) {
    final moduleRaw = json['module'];
    final key = json['moduleKey']?.toString() ??
        (moduleRaw is Map ? moduleRaw['key']?.toString() : null) ??
        '';
    final rawCategory = json['category']?.toString() ??
        (moduleRaw is Map ? moduleRaw['category']?.toString() : null);

    return ModulePermission(
      id: json['id']?.toString(),
      moduleKey: key,
      category: SystemModule.inferCategory(key, rawCategory),
      canRead: json['canRead'] == true,
      canWrite: json['canWrite'] == true,
      canApprove: json['canApprove'] == true,
      canDelete: json['canDelete'] == true,
      canExport: json['canExport'] == true,
      canAssign: json['canAssign'] == true,
      canConfig: json['canConfig'] == true,
      employeeViewScope: employeeViewScopeFromJson(
        json['employeeViewScope']?.toString(),
      ),
      parentKey: json['parentKey']?.toString() ??
          (moduleRaw is Map ? moduleRaw['parentKey']?.toString() : null),
      isFeature: json['isFeature'] == true ||
          (moduleRaw is Map && moduleRaw['isFeature'] == true),
      sortOrder: _parseInt(json['sortOrder']) ??
          (moduleRaw is Map ? _parseInt(moduleRaw['sortOrder']) : null) ??
          0,
      module: moduleRaw is Map
          ? SystemModule.fromJson(Map<String, dynamic>.from(moduleRaw))
          : (json['moduleName'] != null
              ? SystemModule(
                  key: key,
                  name: json['moduleName']?.toString() ?? key,
                  category: SystemModule.inferCategory(key, rawCategory),
                  parentKey: json['parentKey']?.toString(),
                  isFeature: json['isFeature'] == true,
                )
              : null),
    );
  }

  static ModulePermission empty(String moduleKey, {String category = 'HRMS'}) {
    return ModulePermission(
      moduleKey: moduleKey,
      category: category,
      canRead: false,
      canWrite: false,
      canApprove: false,
      canDelete: false,
      canExport: false,
    );
  }
}

class UserModuleOverride {
  const UserModuleOverride({
    required this.moduleKey,
    this.readEffect = PermissionOverrideEffect.inherit,
    this.writeEffect = PermissionOverrideEffect.inherit,
    this.approveEffect = PermissionOverrideEffect.inherit,
    this.deleteEffect = PermissionOverrideEffect.inherit,
    this.exportEffect = PermissionOverrideEffect.inherit,
    this.assignEffect = PermissionOverrideEffect.inherit,
    this.configEffect = PermissionOverrideEffect.inherit,
    this.employeeViewScope,
  });

  final String moduleKey;
  final PermissionOverrideEffect readEffect;
  final PermissionOverrideEffect writeEffect;
  final PermissionOverrideEffect approveEffect;
  final PermissionOverrideEffect deleteEffect;
  final PermissionOverrideEffect exportEffect;
  final PermissionOverrideEffect assignEffect;
  final PermissionOverrideEffect configEffect;
  final EmployeeViewScope? employeeViewScope;

  PermissionOverrideEffect effectFor(String effectKey) {
    switch (effectKey) {
      case 'readEffect':
        return readEffect;
      case 'writeEffect':
        return writeEffect;
      case 'approveEffect':
        return approveEffect;
      case 'deleteEffect':
        return deleteEffect;
      case 'exportEffect':
        return exportEffect;
      case 'assignEffect':
        return assignEffect;
      case 'configEffect':
        return configEffect;
      default:
        return PermissionOverrideEffect.inherit;
    }
  }

  factory UserModuleOverride.fromJson(Map<String, dynamic> json) {
    final scopeRaw = json['employeeViewScope'];
    return UserModuleOverride(
      moduleKey: json['moduleKey']?.toString() ?? '',
      readEffect: permissionOverrideEffectFromJson(json['readEffect']?.toString()),
      writeEffect:
          permissionOverrideEffectFromJson(json['writeEffect']?.toString()),
      approveEffect:
          permissionOverrideEffectFromJson(json['approveEffect']?.toString()),
      deleteEffect:
          permissionOverrideEffectFromJson(json['deleteEffect']?.toString()),
      exportEffect:
          permissionOverrideEffectFromJson(json['exportEffect']?.toString()),
      assignEffect:
          permissionOverrideEffectFromJson(json['assignEffect']?.toString()),
      configEffect:
          permissionOverrideEffectFromJson(json['configEffect']?.toString()),
      employeeViewScope: scopeRaw == null
          ? null
          : employeeViewScopeFromJson(scopeRaw.toString()),
    );
  }

  static UserModuleOverride empty(String moduleKey) {
    return UserModuleOverride(moduleKey: moduleKey);
  }
}

class UserPermissionMatrix {
  const UserPermissionMatrix({
    required this.userId,
    required this.roleId,
    this.roleName,
    this.rolePermissions = const {},
    this.overrides = const [],
    this.effective = const {},
    this.employeeViewScope = EmployeeViewScope.none,
    this.roleScope = EmployeeViewScope.none,
  });

  final String userId;
  final String roleId;
  final String? roleName;
  final Map<String, List<String>> rolePermissions;
  final List<UserModuleOverride> overrides;
  final Map<String, List<String>> effective;
  final EmployeeViewScope employeeViewScope;
  final EmployeeViewScope roleScope;

  Map<String, UserModuleOverride> get overridesByKey => {
        for (final o in overrides) o.moduleKey: o,
      };

  bool roleHas(String moduleKey, String action) {
    return rolePermissions[moduleKey]?.contains(action) ?? false;
  }

  bool effectiveHas(String moduleKey, String action) {
    return effective[moduleKey]?.contains(action) ?? false;
  }

  factory UserPermissionMatrix.fromJson(Map<String, dynamic> json) {
    return UserPermissionMatrix(
      userId: json['userId']?.toString() ?? '',
      roleId: json['roleId']?.toString() ?? '',
      roleName: json['roleName']?.toString(),
      rolePermissions: _parseActionMap(json['rolePermissions']),
      overrides: (json['overrides'] is List)
          ? (json['overrides'] as List)
              .whereType<Map>()
              .map((e) =>
                  UserModuleOverride.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
      effective: _parseActionMap(json['effective']),
      employeeViewScope:
          employeeViewScopeFromJson(json['employeeViewScope']?.toString()),
      roleScope: employeeViewScopeFromJson(json['roleScope']?.toString()),
    );
  }
}

class AccountCredentials {
  const AccountCredentials({
    required this.userId,
    this.loginId,
    required this.accountType,
    required this.isFirstLogin,
    this.password,
    required this.passwordNote,
    required this.canLogin,
  });

  final String userId;
  final String? loginId;
  final String accountType;
  final bool isFirstLogin;
  final String? password;
  final String passwordNote;
  final bool canLogin;

  factory AccountCredentials.fromJson(Map<String, dynamic> json) {
    return AccountCredentials(
      userId: json['userId']?.toString() ?? '',
      loginId: json['loginId']?.toString(),
      accountType: json['accountType']?.toString() ?? 'SYSTEM',
      isFirstLogin: json['isFirstLogin'] == true,
      password: json['password']?.toString(),
      passwordNote: json['passwordNote']?.toString() ?? '',
      canLogin: json['canLogin'] == true,
    );
  }
}

class PasswordResetResult {
  const PasswordResetResult({
    this.loginId,
    required this.password,
    this.message,
  });

  final String? loginId;
  final String password;
  final String? message;

  factory PasswordResetResult.fromJson(Map<String, dynamic> json) {
    return PasswordResetResult(
      loginId: json['loginId']?.toString(),
      password: json['password']?.toString() ?? '',
      message: json['message']?.toString(),
    );
  }
}

Map<String, List<String>> _parseActionMap(Object? raw) {
  final map = <String, List<String>>{};
  if (raw is Map) {
    raw.forEach((key, value) {
      if (value is List) {
        map[key.toString()] = value.map((e) => e.toString()).toList();
      }
    });
  }
  return map;
}

int? _parseInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString());
}

DateTime? _parseDate(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  return DateTime.tryParse(value.toString());
}
