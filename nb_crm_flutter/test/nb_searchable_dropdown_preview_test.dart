import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Saves a visual preview of the searchable dropdown picker for the report.
void main() {
  testWidgets('save searchable dropdown preview png', (tester) async {
    final liveKey = GlobalKey();
    tester.view.physicalSize = const Size(420, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final searchCtrl = TextEditingController(text: 'tower 1');
    addTearDown(searchCtrl.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          fontFamily: 'Roboto',
          useMaterial3: true,
        ),
        home: Scaffold(
          backgroundColor: Colors.black54,
          body: Center(
            child: RepaintBoundary(
              key: liveKey,
              child: Material(
                color: Colors.white,
                elevation: 10,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(20)),
                child: SizedBox(
                  width: 390,
                  height: 520,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 10),
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.black26,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                        child: Row(
                          children: [
                            const Icon(Icons.search, color: Color(0xFFE5A93C)),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Project',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE5A93C)
                                    .withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                '2 of 18',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFE5A93C),
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () {},
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: TextField(
                          controller: searchCtrl,
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            border: OutlineInputBorder(),
                            isDense: true,
                            filled: true,
                            fillColor: Color(0xFFF3F4F6),
                          ),
                        ),
                      ),
                      const Divider(height: 16),
                      const ListTile(
                        title: Text(
                          'Project Tower 1',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        trailing: Icon(Icons.check_circle,
                            color: Color(0xFFE5A93C)),
                      ),
                      const Divider(height: 1),
                      const ListTile(title: Text('Project Tower 10')),
                      const Divider(height: 1),
                      const ListTile(title: Text('Project Tower 11')),
                      const Divider(height: 1),
                      const ListTile(title: Text('Project Tower 12')),
                      const Spacer(),
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                          'Phone bottom sheet · threshold 10 · contains-match',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 11, color: Colors.black54),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      final mediaDir = Directory(
        r'C:\Users\DELL\AppData\Local\Cursor\AgentStores\cursor_agent_stores\bc-941bcb1f-eccc-459e-9d50-2e34afa77e9c\files\media',
      );
      if (!mediaDir.existsSync()) {
        mediaDir.createSync(recursive: true);
      }

      final preview =
          tester.renderObject<RenderRepaintBoundary>(find.byKey(liveKey));
      final image = await preview.toImage(pixelRatio: 2.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File(
        r'C:\Users\DELL\AppData\Local\Cursor\AgentStores\cursor_agent_stores\bc-941bcb1f-eccc-459e-9d50-2e34afa77e9c\files\media\dropdown-search-preview.png',
      );
      await out.writeAsBytes(bytes!.buffer.asUint8List());
      expect(out.existsSync(), isTrue);
      expect(out.lengthSync(), greaterThan(5000));
    });
  });
}
