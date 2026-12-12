import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nb_crm_flutter/core/theme/app_breakpoints.dart';
import 'package:nb_crm_flutter/features/auth/domain/permissions.dart';
import 'package:nb_crm_flutter/features/business_diary/domain/business_diary_models.dart';

void main() {
  group('Business Diary models', () {
    test('parses API camelCase and snake_case payloads', () {
      final a = BusinessDiaryEntry.fromJson({
        'id': 'bd-1',
        'serialNo': 12,
        'officeBranch': 'MUMB',
        'departmentCategory': 'Sales',
        'assignedToEmployeeId': 7,
        'assignedToName': 'Ada',
        'contactName': 'Jane',
        'mobileNumber': '9876543210',
        'rating': 'GOOD',
      });
      expect(a.id, 'bd-1');
      expect(a.serialNo, 12);
      expect(a.officeBranch, 'MUMB');
      expect(a.assignedToEmployeeId, 7);
      expect(a.rating, 'GOOD');

      final b = BusinessDiaryEntry.fromJson({
        'id': 'bd-2',
        'serial_no': '3',
        'office_branch': 'PUNE',
        'department_category': 'Ops',
        'assigned_to_employee_id': '9',
        'contact_name': 'John',
        'mobile_number': '9123456780',
        'company_name': 'Beta',
        'year': '2026',
      });
      expect(b.serialNo, 3);
      expect(b.officeBranch, 'PUNE');
      expect(b.assignedToEmployeeId, 9);
      expect(b.year, 2026);
      expect(b.toJson()['companyName'], 'Beta');
    });

    test('inbox item tolerates missing host employee', () {
      final item = BusinessDiaryInboxItem.fromJson({
        'visitorId': 'v1',
        'visitorName': 'Walk-in',
        'phoneNumber': '9000000000',
      });
      expect(item.visitorId, 'v1');
      expect(item.hostEmployeeId, isNull);
    });
  });

  group('Business Diary RBAC helpers', () {
    test('admin/reception manage; employees soft-access only', () {
      expect(Permissions.canAccessBusinessDiary(null, 'EMPLOYEE'), isTrue);
      expect(Permissions.canManageBusinessDiary(null, 'ADMIN'), isTrue);
      expect(Permissions.canViewAllBusinessDiary(null, 'ADMIN'), isTrue);
      expect(Permissions.canManageBusinessDiary(null, 'EMPLOYEE'), isFalse);
      expect(Permissions.canViewAllBusinessDiary(null, 'EMPLOYEE'), isFalse);

      final receptionPerms = <String, List<String>>{
        'BUSINESS_DIARY_MANAGE': ['READ', 'WRITE'],
        'BUSINESS_DIARY': ['READ', 'WRITE'],
      };
      expect(Permissions.canManageBusinessDiary(receptionPerms, 'RECEPTION'), isTrue);
      expect(Permissions.canViewAllBusinessDiary(receptionPerms, 'RECEPTION'), isTrue);
    });
  });

  group('Business Diary responsive list shell', () {
    testWidgets('uses table layout on wide width and cards on phone width', (tester) async {
      final rows = [
        const BusinessDiaryEntry(
          id: '1',
          serialNo: 1,
          contactName: 'Jane Doe',
          companyName: 'Acme',
          mobileNumber: '9876543210',
          city: 'Mumbai',
          year: 2026,
          rating: 'BEST',
        ),
      ];

      Future<void> pumpAtWidth(double width) async {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: Size(width, 800)),
              child: Scaffold(
                body: Builder(
                  builder: (context) {
                    final wide = AppBreakpoints.isDesktop(context);
                    return wide
                        ? DataTable(
                            columns: const [
                              DataColumn(label: Text('SR')),
                              DataColumn(label: Text('Name')),
                            ],
                            rows: [
                              for (final e in rows)
                                DataRow(cells: [
                                  DataCell(Text('${e.serialNo}')),
                                  DataCell(Text(e.contactName ?? '')),
                                ]),
                            ],
                          )
                        : ListView(
                            children: [
                              for (final e in rows)
                                Card(
                                  child: ListTile(
                                    title: Text('SR ${e.serialNo} · ${e.contactName}'),
                                  ),
                                ),
                            ],
                          );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpAtWidth(1200);
      expect(find.byType(DataTable), findsOneWidget);
      expect(find.byType(Card), findsNothing);

      await pumpAtWidth(390);
      expect(find.byType(Card), findsOneWidget);
      expect(find.textContaining('Jane Doe'), findsOneWidget);
    });
  });
}
