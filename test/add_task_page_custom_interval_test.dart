import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cleaning_tracker/add_task_page.dart';

void main() {
  AddTaskPage.testingMode = true;

  testWidgets(
    'AddTaskPage shows custom interval fields when CUSTOM is selected',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const MaterialApp(home: AddTaskPage()));

      // Verify initial state
      expect(find.text('CUSTOM INTERVAL'), findsNothing);

      // Tap on CUSTOM interval button
      await tester.tap(find.text('CUSTOM'));
      await tester.pumpAndSettle();

      // Verify custom interval fields are shown
      expect(find.text('CUSTOM INTERVAL'), findsOneWidget);
      expect(
        find.byType(TextField),
        findsNWidgets(3),
      ); // Name, category, and custom interval field
      expect(find.text('14'), findsOneWidget); // Default value
      expect(find.text('DAYS'), findsOneWidget); // Default unit
    },
  );

  testWidgets('AddTaskPage allows changing custom interval unit', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(const MaterialApp(home: AddTaskPage()));

    await tester.tap(find.text('CUSTOM'));
    await tester.pumpAndSettle();

    // Tap on dropdown
    await tester.tap(find.text('DAYS'));
    await tester.pumpAndSettle();

    // Select MONTHS
    await tester.tap(find.text('MONTHS').last);
    await tester.pumpAndSettle();

    expect(find.text('MONTHS'), findsOneWidget);
  });

  for (final invalid in ['0', '-2', 'abc']) {
    testWidgets('AddTaskPage refuses custom interval "$invalid"', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      Map<String, String>? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await Navigator.of(context)
                      .push<Map<String, String>>(
                        MaterialPageRoute(builder: (_) => const AddTaskPage()),
                      );
                },
                child: const Text('OPEN'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('add_task_name_field')),
        'Vacuum',
      );
      await tester.tap(find.text('CUSTOM'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(2), invalid);
      await tester.ensureVisible(find.text('INITIALIZE TRACKER'));
      await tester.tap(find.text('INITIALIZE TRACKER'));
      await tester.pumpAndSettle();

      expect(result, isNull);
      expect(find.text('NEW SYSTEM'), findsOneWidget);
      expect(find.text('Enter a whole number of 1 or more'), findsOneWidget);
    });
  }

  testWidgets('AddTaskPage accepts a positive custom interval', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    Map<String, String>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                result = await Navigator.of(context).push<Map<String, String>>(
                  MaterialPageRoute(builder: (_) => const AddTaskPage()),
                );
              },
              child: const Text('OPEN'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('add_task_name_field')),
      'Vacuum',
    );
    await tester.tap(find.text('CUSTOM'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(2), '3');
    await tester.ensureVisible(find.text('INITIALIZE TRACKER'));
    await tester.tap(find.text('INITIALIZE TRACKER'));
    await tester.pumpAndSettle();

    expect(result?['interval'], '3 DAYS');
  });
}
