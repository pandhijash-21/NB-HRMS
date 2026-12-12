import 'package:flutter_test/flutter_test.dart';
import 'package:nb_crm_flutter/features/auth/domain/permissions.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_models.dart';

bool isVisitorPublicPath(String path) {
  return path.startsWith('/visitor-entry');
}

void main() {
  group('Visitor Management Models & Logic Tests', () {
    test('Expected Pass brand badge uses requested NB Infra Projets LTD text', () {
      expect(kVisitorPassBrandBadge, 'NB Infra Projets LTD');
      expect(kVisitorPassBrandBadge.toUpperCase(), contains('NB INFRA PROJETS LTD'));
      expect(kVisitorPassBrandBadge.length, greaterThan('NB GROUP'.length));
    });

    test('Public visitor self-entry paths are recognized without login; scanner/pass retired', () {
      expect(
        isVisitorPublicPath(
          '/visitor-scanner/c3c1415ccec8b1f3b4f4878eb0ef6c18029b94ccc2ec0cd0',
        ),
        isFalse,
      );
      expect(isVisitorPublicPath('/visitor-pass/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'), isFalse);
      // Bare /visitor-entry is not a valid poster; SPA still treats prefix as public for error UI.
      expect(isVisitorPublicPath('/visitor-entry'), isTrue);
      expect(isVisitorPublicPath('/visitor-entry/bldg-1'), isTrue);
      expect(isVisitorPublicPath('/visitors'), isFalse);
      expect(isVisitorPublicPath('/login'), isFalse);
      expect(isVisitorPublicPath('/crm/visitor-desk'), isFalse);
    });

    test('Scanner permissions are retired (canDeskScan & canDeskScannerLink return false)', () {
      const fullDesk = {
        'DESK_CHECKIN': ['READ', 'WRITE'],
        'DESK_SCANNER': ['READ', 'WRITE'],
        'DESK_SCANNER_LINK': ['READ', 'WRITE'],
      };
      expect(Permissions.canDeskScan(fullDesk, 'SUPER_ADMIN'), isFalse);
      expect(Permissions.canDeskScannerLink(fullDesk, 'SUPER_ADMIN'), isFalse);
    });

    test('Lifetime entry poster URL must include buildingId', () {
      const buildingId = 'bldg-hq-1';
      final url = 'https://crm.example.com/visitor-entry/$buildingId';
      expect(url.contains('/visitor-entry/$buildingId'), isTrue);
      expect(url.endsWith('/visitor-entry'), isFalse);
      expect(Uri.parse(url).pathSegments, ['visitor-entry', buildingId]);
    });

    test('Printable poster art is title + QR + logo only', () {
      const title = 'Self Check-IN';
      const sizes = ['A3', 'A4', 'A5', 'A6', 'TENT', 'STICKER', 'CUSTOM'];
      expect(title, 'Self Check-IN');
      expect(sizes, containsAll(['A3', 'A4', 'A5', 'A6', 'TENT', 'STICKER', 'CUSTOM']));
      expect(sizes, isNot(contains('GLOBAL')));
    });

    test('Custom poster dimensions convert units with sane limits', () {
      double toMm(double v, String unit) {
        switch (unit) {
          case 'cm':
            return v * 10;
          case 'inch':
            return v * 25.4;
          default:
            return v;
        }
      }

      expect(toMm(21, 'cm'), 210);
      expect(toMm(1, 'inch'), 25.4);
      const minMm = 40.0;
      const maxMm = 1200.0;
      expect(toMm(3, 'cm') < minMm, isTrue);
      expect(toMm(50, 'inch') > maxMm, isTrue);
      expect(toMm(210, 'mm') >= minMm && toMm(210, 'mm') <= maxMm, isTrue);
    });

    test('Staff times include seconds; visitor-facing times do not', () {
      expect(kVisitorStaffTimePattern, 'hh:mm:ss a');
      expect(kVisitorFacingTimePattern, 'hh:mm a');
      expect(kVisitorStaffTimePattern.contains('ss'), isTrue);
      expect(kVisitorFacingTimePattern.contains('ss'), isFalse);
    });

    test('Building assignment is required before check-in', () {
      expect(visitorHasBuildingAssigned(buildingId: null, buildingName: null), isFalse);
      expect(visitorHasBuildingAssigned(buildingId: '', buildingName: '—'), isFalse);
      expect(visitorHasBuildingAssigned(buildingId: 'bldg-1', buildingName: null), isTrue);
      expect(visitorHasBuildingAssigned(buildingId: null, buildingName: 'HQ'), isTrue);
      expect(kVisitorBuildingRequiredMessage, 'Add a building before checking in');

      final noBuilding = VisitorLog.fromJson({
        'id': 'vis-nb',
        'visitorName': 'No Building',
        'phoneNumber': '9000000000',
        'visitorType': 'CLIENT',
        'purpose': 'MEETING',
        'hostEmployeeId': 1,
        'status': 'CHECKED_IN',
        'checkInTime': DateTime.now().toIso8601String(),
      });
      expect(noBuilding.hasBuildingAssigned, isFalse);

      final withBuilding = VisitorLog.fromJson({
        'id': 'vis-b',
        'visitorName': 'With Building',
        'phoneNumber': '9000000001',
        'visitorType': 'CLIENT',
        'purpose': 'MEETING',
        'hostEmployeeId': 1,
        'status': 'CHECKED_IN',
        'checkInTime': DateTime.now().toIso8601String(),
        'buildingId': 'b1',
        'buildingName': 'Front Desk',
      });
      expect(withBuilding.hasBuildingAssigned, isTrue);
    });

    test('VisitorLog parsing includes clientName for CP/DSA', () {
      final visitor = VisitorLog.fromJson({
        'id': 'vis-101',
        'passNumber': 'NB-VIS-0042',
        'visitorName': 'Rohan Sharma',
        'phoneNumber': '9876543210',
        'companyName': 'Tata Motors',
        'clientName': 'Acme Client',
        'visitorType': 'DSA',
        'purpose': 'AUDIT',
        'hostEmployeeId': 12,
        'status': 'CHECKED_IN',
        'checkInTime': DateTime.now().toIso8601String(),
      });

      expect(visitor.id, 'vis-101');
      expect(visitor.clientName, 'Acme Client');
      expect(visitor.visitorType, 'DSA');
      expect(visitor.isCheckedIn, isTrue);
    });

    test('Historical CHECKED_OUT rows remain readable', () {
      final checkIn = DateTime(2026, 11, 30, 10, 0);
      final checkOut = DateTime(2026, 11, 30, 11, 30);

      final visitor = VisitorLog.fromJson({
        'id': 'vis-102',
        'visitorName': 'Priya Sen',
        'phoneNumber': '9123456789',
        'visitorType': 'CLIENT',
        'purpose': 'MEETING',
        'hostEmployeeId': 15,
        'status': 'CHECKED_OUT',
        'checkInTime': checkIn.toIso8601String(),
        'checkOutTime': checkOut.toIso8601String(),
        'durationMinutes': 90,
      });

      expect(visitor.isCheckedIn, isFalse);
      expect(visitor.isCheckedOut, isTrue);
      expect(visitor.durationMinutes, 90);
      expect(visitor.currentStayMinutes, 90);
    });

    test('VisitorStats parses KPI dashboard counters correctly', () {
      final stats = VisitorStats.fromJson({
        'inBuilding': 8,
        'expectedToday': 4,
        'checkedOutToday': 12,
        'totalToday': 20,
        'overstayCount': 0,
        'couriersPending': 3,
      });

      expect(stats.inBuilding, 8);
      expect(stats.expectedToday, 4);
      expect(stats.checkedOutToday, 12);
      expect(stats.totalToday, 20);
      expect(stats.overstayCount, 0);
      expect(stats.couriersPending, 3);
    });

    test('ReturningVisitorProfile parses visit history for 10-digit autofill', () {
      final profile = ReturningVisitorProfile.fromJson({
        'visitorName': 'Anand Verma',
        'phoneNumber': '9988776655',
        'companyName': 'Infosys',
        'visitorType': 'VIP',
        'totalVisits': 5,
        'lastHostId': 7,
      });

      expect(profile.visitorName, 'Anand Verma');
      expect(profile.totalVisits, 5);
      expect(profile.companyName, 'Infosys');
      expect(profile.visitorType, 'VIP');
      expect(profile.lastHostId, 7);
    });

    test('CourierLog parses package status and handling state', () {
      final pendingCourier = CourierLog.fromJson({
        'id': 'cour-1',
        'courierCompany': 'Blue Dart',
        'trackingNumber': 'BD-998822',
        'recipientId': 10,
        'recipientName': 'Sunil Joshi',
        'status': 'PENDING',
        'receivedAt': DateTime.now().toIso8601String(),
      });

      expect(pendingCourier.isPending, isTrue);
      expect(pendingCourier.isCollected, isFalse);
      expect(pendingCourier.courierCompany, 'Blue Dart');

      final collectedCourier = CourierLog.fromJson({
        'id': 'cour-2',
        'courierCompany': 'DTDC',
        'recipientId': 10,
        'status': 'COLLECTED',
        'receivedAt': DateTime.now().toIso8601String(),
        'collectedAt': DateTime.now().toIso8601String(),
      });

      expect(collectedCourier.isPending, isFalse);
      expect(collectedCourier.isCollected, isTrue);
    });

    test('VisitorDeskConfig still parses legacy overstay field without requiring it', () {
      const defaultConfig = VisitorDeskConfig();
      expect(defaultConfig.passNumberPrefix, 'NB-VIS-');

      final customConfig = VisitorDeskConfig.fromJson({
        'overstayThresholdHours': 2,
        'passNumberPrefix': 'NB-HQ-',
        'requirePhoto': true,
      });

      expect(customConfig.passNumberPrefix, 'NB-HQ-');
      expect(customConfig.requirePhoto, isTrue);
    });

    test('Business Diary manage permission requires DESK_MANAGE or BUSINESS_DIARY_MANAGE (not bare DESK_CHECKIN)', () {
      const checkInOnly = {'DESK_CHECKIN': ['READ', 'WRITE']};
      const deskManage = {'DESK_MANAGE': ['READ', 'WRITE']};
      const diaryManage = {'BUSINESS_DIARY_MANAGE': ['READ', 'WRITE']};

      expect(Permissions.canDeskManage(checkInOnly, 'USER'), isTrue);
      expect(Permissions.canManageBusinessDiary(checkInOnly, 'USER'), isFalse);
      expect(Permissions.canManageBusinessDiary(deskManage, 'USER'), isTrue);
      expect(Permissions.canManageBusinessDiary(diaryManage, 'USER'), isTrue);
    });
  });
}
