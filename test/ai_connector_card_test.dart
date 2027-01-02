import 'package:cleaning_tracker/ai_connector.dart';
import 'package:cleaning_tracker/log_history_page.dart';
import 'package:cleaning_tracker/main.dart';
import 'package:cleaning_tracker/privacy_policy_page.dart';
import 'package:cleaning_tracker/settings_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _token = 'test-sync-token-0123456789-0123456789';
const _address = 'https://cleaning-tracker.example.com';

class _FakeConnector extends AiConnector {
  AiConnectorSettings? saved;
  AiConnectorPublication? publication;
  int publishes = 0;

  @override
  Future<AiConnectorSettings?> settings() async => saved;

  @override
  Future<AiConnectorPublication?> lastPublication() async => publication;

  @override
  Future<AiConnectorPublication> turnOn(AiConnectorSettings settings) async {
    saved = settings;
    publishes++;
    publication = AiConnectorPublication(chores: 2, at: DateTime.now());
    error.value = null;
    return publication!;
  }

  @override
  Future<AiConnectorPublication> publish() async {
    publishes++;
    publication = AiConnectorPublication(chores: 2, at: DateTime.now());
    error.value = null;
    return publication!;
  }

  @override
  Future<void> turnOff({bool evenIfUnreachable = false}) async {
    saved = null;
    publication = null;
    error.value = null;
  }
}

void main() {
  late _FakeConnector connector;

  setUpAll(() {
    LogHistoryPage.testingMode = true;
    PrivacyPolicyPage.testingMode = true;
    DashboardScreen.testingMode = true;
    TaskCard.testingMode = true;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    themeNotifier.value = ThemeMode.light;
    connector = _FakeConnector();
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SettingsTab(connector: connector)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  testWidgets('AI connector card starts off with its fields and disclosure', (
    tester,
  ) async {
    await open(tester);

    expect(find.text('AI connector'), findsNWidgets(2));
    expect(find.textContaining('Notes are never sent.'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('Turn on and publish'), findsOneWidget);
    expect(find.text('Publish now'), findsNothing);
    expect(find.text('Turn off and erase'), findsNothing);
  });

  testWidgets('a bad address is explained on the card before any request', (
    tester,
  ) async {
    await open(tester);

    await tester.enterText(find.byType(TextField).first, 'http://example.com');
    await tester.tap(find.text('Turn on and publish'));
    await tester.pumpAndSettle();

    expect(find.textContaining('starting with https://'), findsOneWidget);
    expect(connector.publishes, 0);
    expect(connector.saved, isNull);
  });

  testWidgets('turning on, publishing now and turning off update the card', (
    tester,
  ) async {
    await open(tester);

    await tester.enterText(find.byType(TextField).first, '$_address/mcp');
    await tester.enterText(find.byType(TextField).last, _token);
    await tester.tap(find.text('Turn on and publish'));
    await settle(tester);

    expect(connector.saved, isNotNull);
    expect(connector.publishes, 1);
    expect(find.text('Address: $_address'), findsOneWidget);
    expect(find.textContaining('Last published:'), findsOneWidget);
    expect(find.text('Publish now'), findsOneWidget);
    expect(find.text('Turn off and erase'), findsOneWidget);

    await tester.tap(find.text('Publish now'));
    await settle(tester);
    expect(connector.publishes, 2);

    await tester.tap(find.text('Turn off and erase'));
    await settle(tester);
    expect(connector.saved, isNull);
    expect(find.text('Turn on and publish'), findsOneWidget);
    expect(find.text('Publish now'), findsNothing);
  });

  testWidgets('a background publish failure is shown on the card', (
    tester,
  ) async {
    await open(tester);

    connector.error.value = 'Could not reach the connector.';
    await tester.pumpAndSettle();
    expect(find.text('Could not reach the connector.'), findsOneWidget);

    connector.error.value = null;
    await tester.pumpAndSettle();
    expect(find.text('Could not reach the connector.'), findsNothing);
  });
}
