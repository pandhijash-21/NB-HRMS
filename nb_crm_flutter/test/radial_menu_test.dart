import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nb_crm_flutter/core/theme/nb_icon.dart';
import 'package:nb_crm_flutter/core/widgets/radial_menu.dart';

void main() {
  testWidgets('RadialMenu keeps 4 suite items inside viewport bounds on desktop and mobile', (tester) async {
    for (final size in const [Size(1280, 720), Size(360, 640)]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                const SizedBox.expand(),
                RadialMenu(
                  items: [
                    RadialMenuItem(icon: Icons.groups_rounded, label: 'HRMS', onTap: () {}),
                    RadialMenuItem(icon: Icons.account_balance_rounded, label: 'ERP', onTap: () {}),
                    RadialMenuItem(icon: Icons.support_agent_rounded, label: 'CRM', onTap: () {}),
                    RadialMenuItem(icon: Icons.badge_outlined, label: 'Visitors', onTap: () {}),
                  ],
                ),
              ],
            ),
          ),
        ),
      );

      // Tap main FAB icon (NbIcon) to open the radial wheel and advance animation past settle.
      await tester.tap(find.byType(NbIcon).last);
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();

      for (final label in const ['HRMS', 'ERP', 'CRM', 'Visitors']) {
        final rect = tester.getRect(find.text(label));
        expect(rect.left, greaterThanOrEqualTo(0.0), reason: '$label clipped left on $size');
        expect(rect.right, lessThanOrEqualTo(size.width - 8.0), reason: '$label clipped right on $size');
        expect(rect.top, greaterThanOrEqualTo(0.0), reason: '$label clipped top on $size');
        expect(rect.bottom, lessThanOrEqualTo(size.height), reason: '$label clipped bottom on $size');
      }
    }
    await tester.binding.setSurfaceSize(null);
  });
}
