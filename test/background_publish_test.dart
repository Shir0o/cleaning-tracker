import 'dart:convert';

import 'package:cleaning_tracker/ai_connector.dart';
import 'package:cleaning_tracker/database_service.dart';
import 'package:cleaning_tracker/drive_service.dart';
import 'package:cleaning_tracker/main.dart';
import 'package:cleaning_tracker/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mockito/mockito.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'drive_service_unit_test.mocks.dart';

const _token = 'test-sync-token-0123456789-0123456789';
const _address = 'https://cleaning-tracker.example.com';

/// Stands in for the Worker in `mcp/`.
class _FakeWorker {
  final List<http.Request> requests = [];
  bool isOffline = false;

  late final client = MockClient((request) async {
    requests.add(request);
    if (isOffline) throw http.ClientException('offline');
    if ('${request.method} ${request.url.path}' == 'PUT /sync') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response.bytes(
        utf8.encode(jsonEncode({'chores': (body['chores'] as List).length})),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response.bytes(
      utf8.encode(jsonEncode({'error': 'Not found.'})),
      404,
      headers: {'content-type': 'application/json'},
    );
  });
}

Task _vacuum({List<DateTime> completions = const []}) => Task(
  id: 1,
  title: 'Vacuum',
  interval: '7 DAYS',
  category: 'BEDROOM',
  lastCompleted: DateTime(2026, 3, 1),
  completions: completions,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeWorker worker;
  late AiConnector connector;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    DashboardScreen.testingMode = true;
    DatabaseService.testingMode = true;
    DatabaseService.mockTasks = [
      _vacuum(completions: [DateTime(2026, 3, 1)]),
    ];
    DriveService().isDriveSyncEnabled = false;
    DriveService().driveApi = null;
    worker = _FakeWorker();
    connector = AiConnector(client: worker.client);
  });

  tearDown(() {
    DatabaseService.mockTasks = null;
    DriveService().isDriveSyncEnabled = false;
    DriveService().driveApi = null;
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(CleaningTrackerApp(connector: connector));
    await tester.pump();
  }

  Future<void> pauseApp(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    // Let background storage and HTTP futures settle before asserting.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  Iterable<http.Request> putSyncs() =>
      worker.requests.where((r) => '${r.method} ${r.url.path}' == 'PUT /sync');

  testWidgets(
    'connector on, a chore changed, app paused: exactly one PUT /sync',
    (tester) async {
      await tester.runAsync(
        () => connector.turnOn(AiConnectorSettings.parse(_address, _token)),
      );
      expect(putSyncs(), hasLength(1));
      DatabaseService.mockTasks = [
        _vacuum(completions: [DateTime(2026, 3, 1), DateTime(2026, 3, 8)]),
      ];

      await pumpApp(tester);
      await pauseApp(tester);

      expect(putSyncs(), hasLength(2));
    },
  );

  testWidgets('connector off, app paused: no request', (tester) async {
    await pumpApp(tester);
    await pauseApp(tester);

    expect(worker.requests, isEmpty);
  });

  testWidgets('Drive sync failing still publishes', (tester) async {
    final mockDriveApi = MockDriveApi();
    final mockFiles = MockFilesResource();
    when(mockDriveApi.files).thenReturn(mockFiles);
    when(
      mockFiles.list(q: anyNamed('q'), spaces: anyNamed('spaces')),
    ).thenAnswer((_) async => throw Exception('drive down'));
    DriveService().isDriveSyncEnabled = true;
    DriveService().driveApi = mockDriveApi;

    await tester.runAsync(
      () => connector.turnOn(AiConnectorSettings.parse(_address, _token)),
    );
    expect(putSyncs(), hasLength(1));
    DatabaseService.mockTasks = [
      _vacuum(completions: [DateTime(2026, 3, 1), DateTime(2026, 3, 8)]),
    ];

    await pumpApp(tester);
    await pauseApp(tester);

    expect(putSyncs(), hasLength(2));
  });

  testWidgets('a failed publish still lets Drive sync run', (tester) async {
    final mockDriveApi = MockDriveApi();
    final mockFiles = MockFilesResource();
    when(mockDriveApi.files).thenReturn(mockFiles);
    when(
      mockFiles.list(q: anyNamed('q'), spaces: anyNamed('spaces')),
    ).thenAnswer((_) async => drive.FileList()..files = []);
    when(
      mockFiles.create(any, uploadMedia: anyNamed('uploadMedia')),
    ).thenAnswer((_) async => drive.File());
    DriveService().isDriveSyncEnabled = true;
    DriveService().driveApi = mockDriveApi;

    await tester.runAsync(
      () => connector.turnOn(AiConnectorSettings.parse(_address, _token)),
    );
    worker.isOffline = true;
    DatabaseService.mockTasks = [
      _vacuum(completions: [DateTime(2026, 3, 1), DateTime(2026, 3, 8)]),
    ];

    await pumpApp(tester);
    await pauseApp(tester);

    expect(worker.requests, hasLength(2));
    verify(
      mockFiles.list(q: anyNamed('q'), spaces: anyNamed('spaces')),
    ).called(1);
  });
}
