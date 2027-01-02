import 'dart:convert';

import 'package:cleaning_tracker/ai_connector.dart';
import 'package:cleaning_tracker/database_service.dart';
import 'package:cleaning_tracker/drive_service.dart';
import 'package:cleaning_tracker/models.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDriveApi mockDriveApi;
  late MockFilesResource mockFilesResource;
  late DriveService driveService;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    DatabaseService.testingMode = true;
    DatabaseService.mockTasks = [
      Task(
        id: 1,
        title: 'Vacuum',
        interval: '7 DAYS',
        category: 'BEDROOM',
        lastCompleted: DateTime(2026, 3, 1),
        completions: [DateTime(2026, 3, 1)],
      ),
    ];
    mockDriveApi = MockDriveApi();
    mockFilesResource = MockFilesResource();
    when(mockDriveApi.files).thenReturn(mockFilesResource);
    driveService = DriveService();
    driveService.driveApi = mockDriveApi;
    driveService.isDriveSyncEnabled = true;
  });

  tearDown(() {
    DatabaseService.mockTasks = null;
  });

  test('Drive backup JSON holds neither the address nor the token', () async {
    final client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer $_token');
      return http.Response.bytes(
        utf8.encode(jsonEncode({'chores': 1})),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final connector = AiConnector(client: client);
    await connector.turnOn(AiConnectorSettings.parse(_address, _token));

    String? uploaded;
    when(
      mockFilesResource.list(q: anyNamed('q'), spaces: anyNamed('spaces')),
    ).thenAnswer((_) async => drive.FileList()..files = []);
    when(
      mockFilesResource.create(any, uploadMedia: anyNamed('uploadMedia')),
    ).thenAnswer((invocation) async {
      final media = invocation.namedArguments[#uploadMedia] as drive.Media;
      final bytes = <int>[];
      await for (final chunk in media.stream) {
        bytes.addAll(chunk);
      }
      uploaded = utf8.decode(bytes);
      return drive.File();
    });

    await driveService.syncFiles();

    expect(uploaded, isNotNull);
    expect(uploaded, contains('db_tasks'));
    expect(uploaded, contains('Vacuum'));
    expect(uploaded, isNot(contains(_address)));
    expect(uploaded, isNot(contains('cleaning-tracker.example.com')));
    expect(uploaded, isNot(contains(_token)));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().where((key) => key.contains('connector')), isEmpty);
  });
}
