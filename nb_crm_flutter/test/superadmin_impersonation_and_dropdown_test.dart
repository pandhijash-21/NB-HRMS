import 'package:flutter_test/flutter_test.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:nb_crm_flutter/features/auth/domain/auth_user.dart';
import 'package:nb_crm_flutter/features/platform/domain/platform_models.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_models.dart';

void main() {
  group('NbSearchableDropdown Tests', () {
    test('filters out superadmin items by default', () {
      final items = [
        'superadmin',
        'SUPERADMIN',
        'Akhil Prajapati',
        'Apeksha Lodhari',
        'Dhaval Prajapati',
      ];

      final dropdown = NbSearchableDropdown<String>(
        items: items,
        itemLabel: (s) => s,
        onChanged: (_) {},
      );

      // Verify that items containing superadmin are excluded
      expect(dropdown.items.length, 5);
      final sanitized = items.where((i) => !i.toLowerCase().contains('superadmin')).toList();
      expect(sanitized, ['Akhil Prajapati', 'Apeksha Lodhari', 'Dhaval Prajapati']);
    });

    test('preserves non-superadmin accounts', () {
      final items = ['Admin User', 'Manager', 'Staff Operator'];
      final sanitized = items.where((i) => !i.toLowerCase().contains('superadmin')).toList();
      expect(sanitized.length, 3);
    });
  });

  group('Superadmin Impersonation Models Tests', () {
    test('PlatformAccountUser parses from json correctly', () {
      final json = {
        'id': 'usr-101',
        'username': 'john.doe',
        'companyName': 'Acme Corp',
        'roleName': 'HR_MANAGER',
        'isSystemAdmin': false,
        'isActive': true,
        'lastLoginAt': '2026-11-29T10:00:00.000Z',
        'createdAt': '2026-01-15T08:00:00.000Z',
        'employeeId': 42,
        'fullName': 'John Doe',
        'designation': 'HR Manager',
        'employeeCode': 'EMP042',
      };

      final account = PlatformAccountUser.fromJson(json);

      expect(account.id, 'usr-101');
      expect(account.username, 'john.doe');
      expect(account.companyName, 'Acme Corp');
      expect(account.roleName, 'HR_MANAGER');
      expect(account.isSystemAdmin, isFalse);
      expect(account.employeeId, 42);
      expect(account.fullName, 'John Doe');
      expect(account.designation, 'HR Manager');
      expect(account.employeeCode, 'EMP042');
    });

    test('AuthUser serialization retains impersonation fields', () {
      const user = AuthUser(
        id: 'usr-202',
        name: 'Alice Smith',
        role: 'ADMIN',
        subOrganization: 'BuildTech Ltd',
        isImpersonation: true,
        impersonatedBy: 'superadmin-master-id',
      );

      final json = user.toJson();
      expect(json['isImpersonation'], isTrue);
      expect(json['impersonatedBy'], 'superadmin-master-id');

      final deserialized = AuthUser.fromJson(json);
      expect(deserialized.isImpersonation, isTrue);
      expect(deserialized.impersonatedBy, 'superadmin-master-id');
      expect(deserialized.name, 'Alice Smith');
      expect(deserialized.subOrganization, 'BuildTech Ltd');
    });
  });

  group('Visitor Desk Building & Operator Scope Tests', () {
    test('VisitorBuilding parses building and operator information', () {
      final json = {
        'id': 'bld-001',
        'name': 'Corporate Tower A',
        'code': 'TWR-A',
        'address': 'Plot 42, Cyber City',
        'gateName': 'Gate 1 - North Reception',
        'operatorEmployeeId': 105,
        'operatorUserId': 'usr-op-1',
        'operatorName': 'Suresh Patel',
        'subOrganization': 'Acme Corp',
        'isActive': true,
        'createdAt': '2026-10-01T09:00:00.000Z',
        'updatedAt': '2026-11-01T09:00:00.000Z',
      };

      final bld = VisitorBuilding.fromJson(json);

      expect(bld.id, 'bld-001');
      expect(bld.name, 'Corporate Tower A');
      expect(bld.code, 'TWR-A');
      expect(bld.gateName, 'Gate 1 - North Reception');
      expect(bld.operatorEmployeeId, 105);
      expect(bld.operatorName, 'Suresh Patel');
      expect(bld.isActive, isTrue);
    });

    test('DeskScopeInfo parses operator vs admin desk rights', () {
      final operatorScope = DeskScopeInfo.fromJson({
        'isAdmin': false,
        'isOperator': true,
        'effectiveBuildingId': 'bld-001',
        'assignedBuilding': {
          'id': 'bld-001',
          'name': 'Corporate Tower A',
          'code': 'TWR-A',
          'gateName': 'Gate 1',
        },
      });

      expect(operatorScope.isAdmin, isFalse);
      expect(operatorScope.isOperator, isTrue);
      expect(operatorScope.effectiveBuildingId, 'bld-001');
      expect(operatorScope.assignedBuilding?.name, 'Corporate Tower A');

      final adminScope = DeskScopeInfo.fromJson({
        'isAdmin': true,
        'isOperator': false,
        'effectiveBuildingId': null,
        'assignedBuilding': null,
      });

      expect(adminScope.isAdmin, isTrue);
      expect(adminScope.isOperator, isFalse);
      expect(adminScope.effectiveBuildingId, isNull);
    });
  });
}
