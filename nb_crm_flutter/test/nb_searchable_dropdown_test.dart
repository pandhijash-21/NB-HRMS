import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nb_crm_flutter/core/theme/app_breakpoints.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> setSurface(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget wrap(Widget child) {
    return MaterialApp(
      home: Scaffold(
        body: Form(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: child,
          ),
        ),
      ),
    );
  }

  group('threshold behaviour', () {
    testWidgets('≤10 items keeps native dropdown (no search field)',
        (tester) async {
      await setSurface(tester, const Size(390, 844));
      final items = List.generate(10, (i) => 'Item ${i + 1}');
      await tester.pumpWidget(
        wrap(
          NbSearchableDropdown<String>(
            items: items,
            itemLabel: (s) => s,
            onChanged: (_) {},
            label: 'Ten Items',
            filterSuperadmin: false,
            constrainWidth: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
      expect(find.text('Tap to search & select...'), findsNothing);
      expect(find.byIcon(Icons.search_rounded), findsNothing);
    });

    testWidgets('>10 items shows searchable field affordance', (tester) async {
      await setSurface(tester, const Size(390, 844));
      final items = List.generate(12, (i) => 'Option ${i + 1}');
      await tester.pumpWidget(
        wrap(
          NbSearchableDropdown<String>(
            items: items,
            itemLabel: (s) => s,
            onChanged: (_) {},
            label: 'Many Items',
            filterSuperadmin: false,
            constrainWidth: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DropdownButtonFormField<String>), findsNothing);
      expect(find.byIcon(Icons.search_rounded), findsWidgets);
      expect(find.text('12'), findsOneWidget);
    });
  });

  group('search + selection', () {
    testWidgets('filters case-insensitively and selects a match',
        (tester) async {
      await setSurface(tester, const Size(390, 844));
      String? selected;
      final items = List.generate(15, (i) => 'City ${i + 1}');
      items[7] = 'Ahmedabad Hub';

      await tester.pumpWidget(
        wrap(
          StatefulBuilder(
            builder: (context, setState) {
              return NbSearchableDropdown<String>(
                items: items,
                itemLabel: (s) => s,
                value: selected,
                onChanged: (v) => setState(() => selected = v),
                label: 'City',
                filterSuperadmin: false,
                constrainWidth: false,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Tap to search & select...'));
      await tester.pumpAndSettle();

      expect(find.text('Type to search…'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'ahmed');
      await tester.pumpAndSettle();

      expect(find.text('Ahmedabad Hub'), findsOneWidget);
      expect(find.text('City 1'), findsNothing);

      await tester.tap(find.text('Ahmedabad Hub'));
      await tester.pumpAndSettle();

      expect(selected, 'Ahmedabad Hub');
      expect(find.text('Ahmedabad Hub'), findsOneWidget);
    });

    testWidgets('shows empty state when nothing matches', (tester) async {
      await setSurface(tester, const Size(390, 844));
      await tester.pumpWidget(
        wrap(
          NbSearchableDropdown<String>(
            items: List.generate(11, (i) => 'Alpha $i'),
            itemLabel: (s) => s,
            onChanged: (_) {},
            label: 'Alpha',
            filterSuperadmin: false,
            constrainWidth: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tap to search & select...'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'zzz-nope');
      await tester.pumpAndSettle();

      expect(find.text('No matching items found'), findsOneWidget);
    });
  });

  group('form validation', () {
    testWidgets('validator still fires on searchable field', (tester) async {
      final formKey = GlobalKey<FormState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Form(
              key: formKey,
              child: NbSearchableDropdown<String>(
                items: List.generate(11, (i) => 'Req $i'),
                itemLabel: (s) => s,
                onChanged: (_) {},
                label: 'Required',
                filterSuperadmin: false,
                constrainWidth: false,
                validator: (v) =>
                    v == null || v.isEmpty ? 'Required is required' : null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(formKey.currentState!.validate(), isFalse);
      await tester.pumpAndSettle();
      expect(find.text('Required is required'), findsOneWidget);
    });

    testWidgets('NbDropdownButtonFormField preserves validator for ≤10',
        (tester) async {
      final formKey = GlobalKey<FormState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Form(
              key: formKey,
              child: NbDropdownButtonFormField<String>(
                items: const [
                  DropdownMenuItem(value: 'a', child: Text('A')),
                  DropdownMenuItem(value: 'b', child: Text('B')),
                ],
                decoration: const InputDecoration(labelText: 'Pick'),
                validator: (v) => v == null ? 'Pick one' : null,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(formKey.currentState!.validate(), isFalse);
      await tester.pumpAndSettle();
      expect(find.text('Pick one'), findsOneWidget);
    });
  });

  group('responsive widths', () {
    Future<void> openSearchable(WidgetTester tester, Size size) async {
      await setSurface(tester, size);
      await tester.pumpWidget(
        wrap(
          NbSearchableDropdown<String>(
            items: List.generate(14, (i) => 'Wide $i'),
            itemLabel: (s) => s,
            onChanged: (_) {},
            label: 'Responsive',
            filterSuperadmin: false,
            constrainWidth: true,
            maxWidth: 360,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tap to search & select...'));
      await tester.pumpAndSettle();
    }

    testWidgets('phone width uses bottom-sheet style picker', (tester) async {
      await openSearchable(tester, const Size(390, 844));
      expect(find.text('Type to search…'), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      expect(tester.takeException(), isNull);
      expect(AppBreakpoints.phone, 600);
    });

    testWidgets('tablet width opens dialog-style picker', (tester) async {
      await openSearchable(tester, const Size(800, 1024));
      expect(find.text('Type to search…'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('desktop width opens constrained dialog picker',
        (tester) async {
      await openSearchable(tester, const Size(1440, 900));
      expect(find.text('Type to search…'), findsOneWidget);
      expect(find.byType(Dialog), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('narrow form width does not overflow field', (tester) async {
      await setSurface(tester, const Size(390, 844));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 280,
              child: NbDropdownButtonFormField<String>(
                isExpanded: true,
                constrainWidth: true,
                maxWidth: 360,
                decoration: const InputDecoration(labelText: 'Narrow'),
                items: [
                  for (var i = 0; i < 12; i++)
                    DropdownMenuItem(
                      value: 'n$i',
                      child: Text('Narrow option number $i with long label'),
                    ),
                ],
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.search_rounded), findsWidgets);
    });
  });

  group('constants', () {
    test('shared threshold is 10', () {
      expect(kNbDropdownSearchThreshold, 10);
    });

    test('nbDropdownItemLabel extracts nested Text', () {
      expect(
        nbDropdownItemLabel(
          const Row(
            children: [
              Icon(Icons.person),
              Text('Ada Lovelace'),
            ],
          ),
        ),
        'Ada Lovelace',
      );
    });
  });
}
