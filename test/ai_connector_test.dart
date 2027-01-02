import 'dart:convert';

import 'package:cleaning_tracker/ai_connector.dart';
import 'package:cleaning_tracker/database_service.dart';
import 'package:cleaning_tracker/models.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _token = 'test-sync-token-0123456789-0123456789';
const _address = 'https://cleaning-tracker.example.com';

/// Stands in for the Worker in `mcp/`.
class _FakeWorker {
  final List<http.Request> requests = [];
  List<Map<String, dynamic>>? snapshot;
  http.Response? answer;
  bool isOffline = false;

  late final client = MockClient((request) async {
    requests.add(request);
    if (isOffline) throw http.ClientException('offline');
    if (answer != null) return answer!;
    if (request.headers['authorization'] != 'Bearer $_token') {
      return _json({'error': 'The sync token was not accepted.'}, 401);
    }
    switch ('${request.method} ${request.url.path}') {
      case 'PUT /sync':
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        snapshot = List<Map<String, dynamic>>.from(body['chores'] as List);
        return _json({
          'chores': snapshot!.length,
          'publishedAt': DateTime.now().toUtc().toIso8601String(),
        });
      case 'DELETE /sync':
        snapshot = null;
        return _json({'erased': true, 'disconnected': 1});
    }
    return _json({'error': 'Not found.'}, 404);
  });

  http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: {'content-type': 'application/json'},
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeWorker worker;
  late AiConnector connector;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    DatabaseService.testingMode = true;
    DatabaseService.mockTasks = [];
    worker = _FakeWorker();
    connector = AiConnector(client: worker.client);
  });

  tearDown(() {
    DatabaseService.mockTasks = null;
  });

  AiConnectorSettings settings([String url = _address]) =>
      AiConnectorSettings.parse(url, _token);

  Task task({
    int id = 1,
    String title = 'Vacuum',
    String interval = '7 DAYS',
    String category = 'BEDROOM',
    String notes = '',
    DateTime? lastCompleted,
    List<DateTime> completions = const [],
    DateTime? snoozedUntil,
  }) => Task(
    id: id,
    title: title,
    interval: interval,
    category: category,
    notes: notes,
    lastCompleted: lastCompleted ?? DateTime(2026, 3, 1),
    completions: completions,
    snoozedUntil: snoozedUntil,
  );

  test('accepts the address with or without /mcp and refuses unsafe ones', () {
    for (final url in [
      _address,
      ' $_address/ ',
      '$_address/mcp',
      '$_address/mcp/',
    ]) {
      expect('${settings(url).baseUrl}', _address);
    }
    for (final url in [
      '',
      'cleaning-tracker.example.com',
      'http://cleaning-tracker.example.com',
      'https://user@cleaning-tracker.example.com',
      'https://cleaning-tracker.example.com/other',
      'https://cleaning-tracker.example.com?x=1',
      'https://cleaning-tracker.example.com#x',
    ]) {
      expect(
        () => settings(url),
        throwsA(isA<AiConnectorException>()),
        reason: url,
      );
    }
    expect(
      () => AiConnectorSettings.parse(_address, 'short'),
      throwsA(isA<AiConnectorException>()),
    );
  });

  test('is off by default, so background publish sends nothing', () async {
    expect(await connector.settings(), isNull);
    await connector.publishIfChanged();
    expect(worker.requests, isEmpty);
    await expectLater(
      connector.publish(),
      throwsA(isA<AiConnectorException>()),
    );
    expect(worker.requests, isEmpty);
  });

  test('publishes exactly the seven fields and never notes', () async {
    DatabaseService.mockTasks = [
      task(
        notes: 'secret-note',
        completions: [DateTime(2026, 3, 1), DateTime(2026, 3, 8)],
        snoozedUntil: DateTime(2026, 3, 9, 7, 15),
      ),
    ];

    final publication = await connector.turnOn(settings());

    expect(publication.chores, 1);
    expect(publication.at, isA<DateTime>());
    expect(worker.snapshot, [
      {
        'id': 1,
        'title': 'Vacuum',
        'room': 'BEDROOM',
        'every_days': 7,
        'due_on': '2026-03-08',
        'snoozed_until': '2026-03-09',
        'done': ['2026-03-01', '2026-03-08'],
      },
    ]);
    expect(worker.snapshot!.single.keys.toList()..sort(), [
      'done',
      'due_on',
      'every_days',
      'id',
      'room',
      'snoozed_until',
      'title',
    ]);
    expect(worker.requests.single.body, isNot(contains('notes')));
    expect(worker.requests.single.body, isNot(contains('secret-note')));
    expect((await connector.lastPublication())!.chores, 1);
    expect(await connector.settings(), isNotNull);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getKeys().where((key) => key.contains('connector')),
      isEmpty,
      reason: 'The connector belongs in secure storage, not prefs.',
    );
  });

  test(
    'a chore added but never done is sent with an empty done list',
    () async {
      DatabaseService.mockTasks = [task(lastCompleted: DateTime(2026, 3, 8))];

      await connector.turnOn(settings());

      expect(worker.snapshot!.single['done'], isEmpty);
      expect(worker.snapshot!.single['due_on'], '2026-03-15');
    },
  );

  test(
    'sends at least one day for a chore with a zero or invalid interval',
    () async {
      DatabaseService.mockTasks = [
        task(id: 1, interval: '0 DAYS'),
        task(id: 2, interval: '-3 DAYS'),
        task(id: 3, interval: 'abc DAYS'),
      ];

      await connector.turnOn(settings());

      expect(
        worker.snapshot!.map((chore) => chore['every_days']),
        everyElement(1),
      );
    },
  );

  test('a completion at 23:30 local time is sent as that local day', () async {
    DatabaseService.mockTasks = [
      task(
        completions: [DateTime(2026, 1, 5, 8), DateTime(2026, 1, 5, 23, 30)],
      ),
    ];

    await connector.turnOn(settings());

    expect(worker.snapshot!.single['done'], ['2026-01-05']);
  });

  test(
    'background publish sends once per change and publishes undone state',
    () async {
      DatabaseService.mockTasks = [
        task(completions: [DateTime(2026, 3, 1)]),
      ];
      await connector.turnOn(settings());
      expect(worker.requests, hasLength(1));
      expect(worker.snapshot!.single['done'], ['2026-03-01']);

      // Going to the background twice with no change sends nothing more.
      await connector.publishIfChanged();
      await connector.publishIfChanged();
      expect(worker.requests, hasLength(1));

      // Marking a chore done changes the snapshot; the next background sends it.
      DatabaseService.mockTasks = [
        task(completions: [DateTime(2026, 3, 1), DateTime(2026, 3, 8)]),
      ];
      await connector.publishIfChanged();
      await connector.publishIfChanged();
      expect(worker.requests, hasLength(2));
      expect(worker.snapshot!.single['done'], ['2026-03-01', '2026-03-08']);

      // Undoing removes the completion, and that undone state is published.
      DatabaseService.mockTasks = [
        task(completions: [DateTime(2026, 3, 1)]),
      ];
      await connector.publishIfChanged();
      expect(worker.requests, hasLength(3));
      expect(worker.snapshot!.single['done'], ['2026-03-01']);
      expect(
        worker.requests.map(
          (request) => '${request.method} ${request.url.path}',
        ),
        everyElement('PUT /sync'),
      );
    },
  );

  test(
    'a failed background publish shows an error and a later success clears it',
    () async {
      DatabaseService.mockTasks = [task()];
      await connector.turnOn(settings());
      DatabaseService.mockTasks = [
        task(completions: [DateTime(2026, 3, 1)]),
      ];
      worker.isOffline = true;

      await expectLater(
        connector.publishIfChanged(),
        throwsA(isA<AiConnectorException>()),
      );
      expect(connector.error.value, contains('Could not reach'));
      expect(await connector.settings(), isNotNull);

      worker.isOffline = false;
      await connector.publishIfChanged();
      expect(connector.error.value, isNull);
      expect(worker.snapshot!.single['done'], ['2026-03-01']);
    },
  );

  test('stays off when the first publish fails and reports why', () async {
    Matcher failure(String text) => throwsA(
      isA<AiConnectorException>().having(
        (failure) => failure.message,
        'message',
        contains(text),
      ),
    );

    worker.isOffline = true;
    await expectLater(connector.turnOn(settings()), failure('Could not reach'));
    expect(await connector.settings(), isNull);

    worker.isOffline = false;
    await expectLater(
      connector.turnOn(
        AiConnectorSettings.parse(
          _address,
          'another-token-that-is-long-enough-0000',
        ),
      ),
      failure('sync token was not accepted'),
    );
    expect(await connector.settings(), isNull);

    worker.answer = http.Response('<html>', 502);
    await expectLater(connector.turnOn(settings()), failure('502'));
    worker.answer = http.Response(
      '',
      302,
      headers: {'location': 'https://elsewhere.example.com/sync'},
    );
    await expectLater(connector.turnOn(settings()), failure('302'));
    expect(worker.requests.map((request) => request.url.host).toSet(), {
      'cleaning-tracker.example.com',
    });
  });

  test('turning off erases the copy and forgets the settings', () async {
    DatabaseService.mockTasks = [
      task(completions: [DateTime(2026, 3, 1)]),
    ];
    await connector.turnOn(settings());
    expect(await connector.settings(), isNotNull);

    await connector.turnOff();

    expect(worker.snapshot, isNull);
    expect(await connector.settings(), isNull);
    expect(await connector.lastPublication(), isNull);
    expect(worker.requests.last.method, 'DELETE');

    // Unreachable keeps the settings unless the user chooses to forget them.
    await connector.turnOn(settings());
    worker.isOffline = true;
    await expectLater(
      connector.turnOff(),
      throwsA(isA<AiConnectorException>()),
    );
    expect(await connector.settings(), isNotNull);
    await connector.turnOff(evenIfUnreachable: true);
    expect(await connector.settings(), isNull);
  });
}
