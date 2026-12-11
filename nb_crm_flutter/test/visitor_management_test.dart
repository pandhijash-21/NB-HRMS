import 'package:flutter_test/flutter_test.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_models.dart';

bool isVisitorPublicPath(String path) {
  return path.startsWith('/visitor-scanner') || path.startsWith('/visitor-pass');
}

void main() {
  group('Visitor Management Models & Logic Tests', () {
    test('Expected Pass brand badge uses requested NB Infra Projets LTD text', () {
      expect(kVisitorPassBrandBadge, 'NB Infra Projets LTD');
      expect(kVisitorPassBrandBadge.toUpperCase(), contains('NB INFRA PROJETS LTD'));
      expect(kVisitorPassBrandBadge.length, greaterThan('NB GROUP'.length));
    });

    test('Public visitor scanner/pass paths are recognized without login', () {
      expect(
        isVisitorPublicPath(
          '/visitor-scanner/c3c1415ccec8b1f3b4f4878eb0ef6c18029b94ccc2ec0cd0',
        ),
        isTrue,
      );
      expect(isVisitorPublicPath('/visitor-pass/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'), isTrue);
      expect(isVisitorPublicPath('/visitors'), isFalse);
      expect(isVisitorPublicPath('/login'), isFalse);
      expect(isVisitorPublicPath('/crm/visitor-desk'), isFalse);
    });

    test('Staff times include seconds; visitor-facing times do not', () {
      expect(kVisitorStaffTimePattern, 'hh:mm:ss a');
      expect(kVisitorFacingTimePattern, 'hh:mm a');
      expect(kVisitorStaffTimePattern.contains('ss'), isTrue);
      expect(kVisitorFacingTimePattern.contains('ss'), isFalse);
    });

    test('Building assignment is required before check-in/out', () {
      expect(visitorHasBuildingAssigned(buildingId: null, buildingName: null), isFalse);
      expect(visitorHasBuildingAssigned(buildingId: '', buildingName: '—'), isFalse);
      expect(visitorHasBuildingAssigned(buildingId: 'bldg-1', buildingName: null), isTrue);
      expect(visitorHasBuildingAssigned(buildingId: null, buildingName: 'HQ'), isTrue);
      expect(kVisitorBuildingRequiredMessage, 'Add a building before checking in/out');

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

    test('VisitorLog parsing and stay duration calculation', () {
      final now = DateTime.now();
      final oneHourAgo = now.subtract(const Duration(minutes: 75));

      final visitor = VisitorLog.fromJson({
        'id': 'vis-101',
        'passNumber': 'NB-VIS-0042',
        'visitorName': 'Rohan Sharma',
        'phoneNumber': '9876543210',
        'companyName': 'Tata Motors',
        'visitorType': 'VENDOR',
        'purpose': 'AUDIT',
        'meetingLocation': 'Conference Room B',
        'hostEmployeeId': 12,
        'hostEmployeeName': 'Amit Verma',
        'status': 'CHECKED_IN',
        'checkInTime': oneHourAgo.toIso8601String(),
      });

      expect(visitor.id, 'vis-101');
      expect(visitor.passNumber, 'NB-VIS-0042');
      expect(visitor.visitorName, 'Rohan Sharma');
      expect(visitor.isCheckedIn, isTrue);
      expect(visitor.isCheckedOut, isFalse);
      expect(visitor.currentStayMinutes, greaterThanOrEqualTo(74));
      // With a 4-hour threshold, 75 mins should NOT be overstay
      expect(visitor.isOverstay(4), isFalse);
      // With a 1-hour threshold (60 mins), 75 mins SHOULD be overstay
      expect(visitor.isOverstay(1), isTrue);
    });

    test('VisitorLog calculates checkout duration correctly', () {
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
      expect(visitor.isOverstay(4), isFalse);
    });

    test('VisitorStats parses KPI dashboard counters correctly', () {
      final stats = VisitorStats.fromJson({
        'inBuilding': 8,
        'expectedToday': 4,
        'checkedOutToday': 12,
        'totalToday': 20,
        'overstayCount': 1,
        'couriersPending': 3,
      });

      expect(stats.inBuilding, 8);
      expect(stats.expectedToday, 4);
      expect(stats.checkedOutToday, 12);
      expect(stats.totalToday, 20);
      expect(stats.overstayCount, 1);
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

    test('VisitorDeskConfig handles custom threshold configurations', () {
      const defaultConfig = VisitorDeskConfig();
      expect(defaultConfig.overstayThresholdHours, 4);
      expect(defaultConfig.passNumberPrefix, 'NB-VIS-');

      final customConfig = VisitorDeskConfig.fromJson({
        'overstayThresholdHours': 2,
        'passNumberPrefix': 'NB-HQ-',
        'requirePhoto': true,
      });

      expect(customConfig.overstayThresholdHours, 2);
      expect(customConfig.passNumberPrefix, 'NB-HQ-');
      expect(customConfig.requirePhoto, isTrue);
    });
  });
}
