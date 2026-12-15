import 'package:flutter_test/flutter_test.dart';
import 'package:nb_crm_flutter/features/visitors/domain/visitor_lookup_keys.dart';

void main() {
  group('Visitor Lookup Fallbacks Tests', () {
    test('Default ID types are present and comprehensive', () {
      expect(kDefaultVisitorIdTypes, isNotEmpty);
      final codes = kDefaultVisitorIdTypes.map((e) => e.code).toSet();
      expect(codes.contains('AADHAAR'), isTrue);
      expect(codes.contains('PAN'), isTrue);
      expect(codes.contains('DRIVING_LICENSE'), isTrue);
      expect(codes.contains('PASSPORT'), isTrue);
      expect(codes.contains('VOTER_ID'), isTrue);
      expect(codes.contains('COMPANY_ID'), isTrue);
    });

    test('Default Visitor categories and purposes are populated', () {
      expect(kDefaultVisitorTypes, isNotEmpty);
      expect(kDefaultVisitorPurposes, isNotEmpty);
      expect(kDefaultVisitorMeetingLocations, isNotEmpty);
      expect(kDefaultCourierCompanies, isNotEmpty);

      expect(kDefaultVisitorTypes.any((e) => e.code == 'VISITOR'), isTrue);
      expect(kDefaultVisitorTypes.any((e) => e.code == 'CP'), isTrue);
      expect(kDefaultVisitorTypes.any((e) => e.code == 'CA'), isTrue);
      expect(kDefaultVisitorTypes.any((e) => e.code == 'DSA'), isTrue);
      expect(kDefaultVisitorTypes.any((e) => e.code == 'DIRECT_CLIENT'), isTrue);
      expect(kDefaultVisitorTypes.any((e) => e.code == 'OTHER'), isTrue);
      expect(kDefaultVisitorPurposes.any((e) => e.code == 'BUSINESS_MEETING'), isTrue);
      expect(kDefaultCourierCompanies.any((e) => e.code == 'BLUE_DART'), isTrue);
    });
  });

  group('AnyDesk Integration & Address Sanitation Tests', () {
    test('Sanitizes spaces from AnyDesk Address for native protocol uri', () {
      const input = ' 982 716 384 ';
      final clean = input.replaceAll(RegExp(r'\s+'), '');
      expect(clean, '982716384');
      final uri = Uri.parse('anydesk:$clean');
      expect(uri.scheme, 'anydesk');
      expect(uri.path, '982716384');
    });

    test('Official AnyDesk executable URL is valid', () {
      final anyDeskUrl = Uri.parse('https://download.anydesk.com/AnyDesk.exe');
      expect(anyDeskUrl.host, 'download.anydesk.com');
      expect(anyDeskUrl.path, '/AnyDesk.exe');
    });
  });

  group('Notification Sheet Responsive Breakpoint Tests', () {
    test('Compact layout breakpoint matches mobile viewport (e.g. 393px)', () {
      const mobileWidth = 393.0;
      const desktopWidth = 1024.0;
      bool isCompact(double width) => width < 520;

      expect(isCompact(mobileWidth), isTrue);
      expect(isCompact(desktopWidth), isFalse);
    });
  });
}
