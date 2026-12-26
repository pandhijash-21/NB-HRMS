/// Authenticated user returned from `POST /auth/login` (inside `data.user`).
class AuthUser {
  const AuthUser({
    required this.id,
    required this.name,
    required this.role,
    this.employeeId,
    this.employeeCode,
    this.username,
    this.photoUrl,
    this.subOrganization,
    this.employeeViewScope,
    this.companyAdminGranted = false,
    this.jobRole,
    this.softwareTourSeen = false,
    this.onTrip = false,
    this.enabledModules = const ['HRMS', 'CRM', 'ERP'],
    this.isImpersonation = false,
    this.impersonatedBy,
  });

  final String id;
  final String name;
  final String role;
  final int? employeeId;
  /// HR employee code shown to staff (e.g. 035). Not the database employee id.
  final String? employeeCode;
  final String? username;
  final String? photoUrl;
  final String? subOrganization;
  final String? employeeViewScope;
  final bool companyAdminGranted;
  /// Stored designation role (e.g. HR_HEAD) when company admin was granted.
  final String? jobRole;
  /// True once Mr NB guided tour has been completed (server-backed).
  final bool softwareTourSeen;
  /// True while this employee has a trip that has not ended.
  final bool onTrip;
  final List<String> enabledModules;
  final bool isImpersonation;
  final String? impersonatedBy;

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    final rawMods = json['enabledModules'];
    final List<String> mods = (rawMods is List)
        ? rawMods.map((e) => e.toString().toUpperCase().trim()).toList()
        : const ['HRMS', 'CRM', 'ERP'];

    final nameStr = json['name']?.toString().trim();
    final roleRaw = json['role'] ?? json['roleName'];
    final String roleStr = roleRaw is String
        ? roleRaw
        : (roleRaw is Map && roleRaw['name'] != null
            ? roleRaw['name'].toString()
            : (json['roleName']?.toString() ?? 'EMPLOYEE'));
    final granted = json['companyAdminGranted'] == true;
    final jobRole = json['jobRole']?.toString();
    final compact = roleStr.toUpperCase().replaceAll(RegExp(r'[\s_-]+'), '');
    final overlayAdmin = granted &&
        compact != 'SUPERADMIN' &&
        compact != 'SYSTEMADMIN' &&
        compact != 'SYSTEMADMINISTRATOR' &&
        compact != 'ADMIN';
    final effectiveRole = overlayAdmin
        ? 'ADMIN'
        : (roleStr.isNotEmpty ? roleStr : 'EMPLOYEE');

    return AuthUser(
      id: json['id']?.toString() ?? '',
      name: (nameStr != null && nameStr.isNotEmpty) ? nameStr : 'User',
      role: effectiveRole,
      employeeId: json['employeeId'] is int
          ? json['employeeId'] as int
          : int.tryParse('${json['employeeId'] ?? ''}'),
      employeeCode: json['employeeCode']?.toString(),
      username: json['username']?.toString(),
      photoUrl: json['photoUrl']?.toString(),
      subOrganization: json['subOrganization']?.toString(),
      employeeViewScope: json['employeeViewScope']?.toString(),
      companyAdminGranted: granted,
      jobRole: (jobRole != null && jobRole.isNotEmpty) ? jobRole : null,
      softwareTourSeen: json['softwareTourSeen'] == true,
      onTrip: json['onTrip'] == true,
      enabledModules: mods,
      isImpersonation: json['isImpersonation'] == true,
      impersonatedBy: json['impersonatedBy']?.toString(),
    );
  }

  AuthUser copyWith({
    String? id,
    String? name,
    String? role,
    int? employeeId,
    String? employeeCode,
    String? username,
    String? photoUrl,
    String? subOrganization,
    String? employeeViewScope,
    bool? companyAdminGranted,
    String? jobRole,
    bool? softwareTourSeen,
    bool? onTrip,
    List<String>? enabledModules,
    bool? isImpersonation,
    String? impersonatedBy,
  }) {
    return AuthUser(
      id: id ?? this.id,
      name: name ?? this.name,
      role: role ?? this.role,
      employeeId: employeeId ?? this.employeeId,
      employeeCode: employeeCode ?? this.employeeCode,
      username: username ?? this.username,
      photoUrl: photoUrl ?? this.photoUrl,
      subOrganization: subOrganization ?? this.subOrganization,
      employeeViewScope: employeeViewScope ?? this.employeeViewScope,
      companyAdminGranted: companyAdminGranted ?? this.companyAdminGranted,
      jobRole: jobRole ?? this.jobRole,
      softwareTourSeen: softwareTourSeen ?? this.softwareTourSeen,
      onTrip: onTrip ?? this.onTrip,
      enabledModules: enabledModules ?? this.enabledModules,
      isImpersonation: isImpersonation ?? this.isImpersonation,
      impersonatedBy: impersonatedBy ?? this.impersonatedBy,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'role': role,
        'employeeId': employeeId,
        'employeeCode': employeeCode,
        'username': username,
        'photoUrl': photoUrl,
        'subOrganization': subOrganization,
        'employeeViewScope': employeeViewScope,
        'companyAdminGranted': companyAdminGranted,
        'jobRole': jobRole,
        'softwareTourSeen': softwareTourSeen,
        'onTrip': onTrip,
        'enabledModules': enabledModules,
        'isImpersonation': isImpersonation,
        'impersonatedBy': impersonatedBy,
      };
}

class PendingEmail {
  const PendingEmail({
    required this.kind,
    required this.email,
    required this.verified,
    this.cooldownSeconds = 0,
  });

  final String kind; // personal | institute
  final String email;
  final bool verified;
  final int cooldownSeconds;

  String get label =>
      kind == 'institute' ? 'Official email' : 'Personal email';

  factory PendingEmail.fromJson(Map<String, dynamic> json) {
    return PendingEmail(
      kind: json['kind']?.toString() ?? 'personal',
      email: json['email']?.toString() ?? '',
      verified: json['verified'] == true,
      cooldownSeconds: json['cooldownSeconds'] is int
          ? json['cooldownSeconds'] as int
          : int.tryParse('${json['cooldownSeconds'] ?? 0}') ?? 0,
    );
  }
}

/// Full login payload inside `{ success, data }`.
class LoginResult {
  const LoginResult({
    required this.token,
    required this.isFirstLogin,
    required this.needsEmailVerification,
    required this.user,
    required this.permissions,
    this.needsEmergencyContact = false,
    this.pendingEmails = const [],
  });

  final String token;
  final bool isFirstLogin;
  final bool needsEmailVerification;
  final bool needsEmergencyContact;
  final AuthUser user;
  final Map<String, List<String>> permissions;
  final List<PendingEmail> pendingEmails;

  factory LoginResult.fromJson(Map<String, dynamic> json) {
    final permsRaw = json['permissions'];
    final permissions = <String, List<String>>{};
    if (permsRaw is Map) {
      permsRaw.forEach((key, value) {
        if (value is List) {
          permissions[key.toString()] =
              value.map((e) => e.toString()).toList();
        }
      });
    }

    final userMap = json['user'];
    if (userMap is! Map) {
      throw const FormatException('Login response missing user object');
    }

    final pendingRaw = json['pendingEmails'];
    final pending = <PendingEmail>[];
    if (pendingRaw is List) {
      for (final item in pendingRaw) {
        if (item is Map) {
          pending.add(PendingEmail.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }

    return LoginResult(
      token: json['token'] as String? ?? '',
      isFirstLogin: json['isFirstLogin'] == true,
      needsEmailVerification: json['needsEmailVerification'] == true,
      needsEmergencyContact: json['needsEmergencyContact'] == true,
      user: AuthUser.fromJson(Map<String, dynamic>.from(userMap)),
      permissions: permissions,
      pendingEmails: pending,
    );
  }
}
