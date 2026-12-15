import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cleaning_tracker/privacy_policy_page.dart';

void main() {
  setUpAll(() {
    PrivacyPolicyPage.testingMode = true;
  });

  testWidgets('PrivacyPolicyPage renders correctly', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: PrivacyPolicyPage()));

    // Verify Title
    expect(find.text('PRIVACY POLICY'), findsOneWidget);

    // Verify Section Headers
    expect(find.text('01. DATA COLLECTION'), findsOneWidget);
    expect(find.text('02. LOCAL STORAGE & ENCRYPTION'), findsOneWidget);
    expect(find.text('03. GOOGLE DRIVE SYNC'), findsOneWidget);
    expect(find.text('04. THIRD-PARTY SERVICES'), findsOneWidget);
    expect(find.text('05. DATA RETENTION & DELETION'), findsOneWidget);
    expect(find.text('06. YOUR RIGHTS (CALIFORNIA)'), findsOneWidget);
    expect(find.text('07. CONTACT'), findsOneWidget);

    // Verify presence of some body text
    expect(
      find.textContaining(
        'Cleaning Tracker is designed with a "Local First" philosophy.',
      ),
      findsOneWidget,
    );

    // Verify footer
    expect(find.text('VERSION 2.0.0 - DECEMBER 2026'), findsOneWidget);
  });

  testWidgets('PrivacyPolicyPage discloses current integrations and rights', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: PrivacyPolicyPage()));

    // At-rest storage scope: local DB and Drive backup are plaintext.
    expect(find.textContaining('SQLite database'), findsOneWidget);
    expect(find.textContaining('not encrypted'), findsOneWidget);
    expect(find.textContaining('cleaning_tracker_backup.json'), findsOneWidget);

    // Drive sync is opt-in and uses the drive.file scope.
    expect(find.textContaining('opt-in'), findsOneWidget);
    expect(find.textContaining('drive.file'), findsOneWidget);

    // Fonts are bundled offline; reminders are local.
    expect(find.textContaining('bundled locally'), findsOneWidget);
    expect(find.textContaining('no runtime font requests'), findsOneWidget);

    // Retention and Android auto-backup.
    expect(find.textContaining('allowBackup'), findsNothing);
    expect(find.textContaining('auto-backup is disabled'), findsOneWidget);

    // California rights and contact channel.
    expect(find.textContaining('California'), findsOneWidget);
    expect(find.textContaining('Know, Delete, and Correct'), findsOneWidget);
    expect(find.textContaining('yilongwang05@gmail.com'), findsOneWidget);
    expect(find.textContaining('45 days'), findsOneWidget);
  });

  testWidgets('PrivacyPolicyPage back button works', (
    WidgetTester tester,
  ) async {
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => const PrivacyPolicyPage(),
                ),
              ),
              child: const Text('Go to Privacy Policy'),
            ),
          ),
        ),
      ),
    );

    // Navigate to PrivacyPolicyPage
    await tester.tap(find.text('Go to Privacy Policy'));
    await tester.pumpAndSettle();
    expect(find.byType(PrivacyPolicyPage), findsOneWidget);

    // Tap back button
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    // Verify we are back
    expect(find.byType(PrivacyPolicyPage), findsNothing);
  });
}
