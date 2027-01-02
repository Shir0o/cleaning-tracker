import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'database_service.dart';
import 'models.dart';

/// A connector problem worded for the user. Never carries chore data.
class AiConnectorException implements Exception {
  const AiConnectorException(this.message, {this.isGone = false});

  final String message;

  /// Nothing answers for a connector at that address any more.
  final bool isGone;

  @override
  String toString() => message;
}

/// Where the user's own connector runs and the token the app sends to it.
class AiConnectorSettings {
  const AiConnectorSettings._(this.baseUrl, this.token);

  /// Accepts the Worker's address with or without the `/mcp` that AI apps use.
  factory AiConnectorSettings.parse(String url, String token) {
    var text = url.trim().replaceFirst(RegExp(r'/+$'), '');
    if (text.endsWith('/mcp')) text = text.substring(0, text.length - 4);
    final uri = Uri.tryParse(text);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.path.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const AiConnectorException(
        'Enter the connector address, starting with https://',
      );
    }
    final trimmed = token.trim();
    if (trimmed.length < 32) {
      throw const AiConnectorException(
        'The sync token needs at least 32 characters.',
      );
    }
    return AiConnectorSettings._(uri, trimmed);
  }

  final Uri baseUrl;
  final String token;
}

/// The last snapshot this device published.
class AiConnectorPublication {
  const AiConnectorPublication({required this.chores, required this.at});

  final int chores;
  final DateTime at;
}

/// The optional AI connector: publishes chore names, rooms, intervals, due days
/// and completion days to the user's own Cloudflare Worker (`mcp/`), where AI
/// apps can read them.
///
/// Off until the user turns it on. Chore notes are never read for publishing.
/// The address, sync token and last-publication state live in secure storage,
/// never in SharedPreferences (which the plain Drive backup copies).
class AiConnector {
  AiConnector({
    http.Client? client,
    FlutterSecureStorage storage = const FlutterSecureStorage(),
  }) : _client = client,
       _storage = storage;

  static final AiConnector instance = AiConnector();

  static const _urlKey = 'ai_connector_url';
  static const _tokenKey = 'ai_connector_sync_token';
  static const _publishedAtKey = 'ai_connector_published_at';
  static const _publishedCountKey = 'ai_connector_published_count';
  static const _publishedDigestKey = 'ai_connector_published_digest';
  static const _timeout = Duration(seconds: 20);

  final http.Client? _client;
  final FlutterSecureStorage _storage;

  /// The latest connector problem, for the Settings card to show.
  final ValueNotifier<String?> error = ValueNotifier<String?>(null);

  /// The saved settings, or null while the connector is off.
  Future<AiConnectorSettings?> settings() async {
    final url = await _storage.read(key: _urlKey);
    final token = await _storage.read(key: _tokenKey);
    if (url == null || token == null) return null;
    return AiConnectorSettings.parse(url, token);
  }

  Future<AiConnectorPublication?> lastPublication() async {
    final at = DateTime.tryParse(
      await _storage.read(key: _publishedAtKey) ?? '',
    );
    final count = int.tryParse(
      await _storage.read(key: _publishedCountKey) ?? '',
    );
    if (at == null || count == null) return null;
    return AiConnectorPublication(chores: count, at: at);
  }

  /// Publishes with [settings] and, once that worked, keeps them.
  Future<AiConnectorPublication> turnOn(AiConnectorSettings settings) async {
    try {
      final publication = await _publish(settings);
      await _storage.write(key: _urlKey, value: settings.baseUrl.toString());
      await _storage.write(key: _tokenKey, value: settings.token);
      error.value = null;
      return publication;
    } on AiConnectorException catch (failure) {
      error.value = failure.message;
      rethrow;
    } catch (_) {
      error.value = _genericError;
      rethrow;
    }
  }

  /// Replaces the published snapshot with the chores as they are now.
  Future<AiConnectorPublication> publish() async {
    try {
      final publication = await _publish(await _required());
      error.value = null;
      return publication;
    } on AiConnectorException catch (failure) {
      error.value = failure.message;
      rethrow;
    } catch (_) {
      error.value = _genericError;
      rethrow;
    }
  }

  /// Sends at most one request, and only when the connector is on and the
  /// chores differ from the last snapshot published.
  Future<void> publishIfChanged() async {
    try {
      final saved = await settings();
      if (saved == null) return;
      final chores = await _publishedChores();
      final digest = _digest(chores);
      if (await _storage.read(key: _publishedDigestKey) == digest) return;
      await _sendSnapshot(saved, chores, digest);
      error.value = null;
    } on AiConnectorException catch (failure) {
      error.value = failure.message;
      rethrow;
    } catch (_) {
      error.value = _genericError;
      rethrow;
    }
  }

  Future<AiConnectorPublication> _publish(AiConnectorSettings settings) async {
    final chores = await _publishedChores();
    final digest = _digest(chores);
    return _sendSnapshot(settings, chores, digest);
  }

  Future<AiConnectorPublication> _sendSnapshot(
    AiConnectorSettings settings,
    List<Map<String, Object?>> chores,
    String digest,
  ) async {
    await _send(settings, 'PUT', '/sync', {'chores': chores});
    final publication = AiConnectorPublication(
      chores: chores.length,
      at: DateTime.now(),
    );
    await _storage.write(
      key: _publishedAtKey,
      value: publication.at.toUtc().toIso8601String(),
    );
    await _storage.write(key: _publishedCountKey, value: '${chores.length}');
    await _storage.write(key: _publishedDigestKey, value: digest);
    return publication;
  }

  /// The data boundary: only these seven fields are ever read to publish.
  Future<List<Map<String, Object?>>> _publishedChores() async {
    final tasks = await DatabaseService().getTasks();
    final chores = <Map<String, Object?>>[];
    for (final task in tasks) {
      final id = task.id;
      if (id == null) continue;
      chores.add(_publishedChore(task, id));
    }
    chores.sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));
    return chores;
  }

  static Map<String, Object?> _publishedChore(Task task, int id) {
    // Two completions on one local day count as one.
    final done = task.completions.map(_localDay).toSet().toList()..sort();
    final dueOn = task.lastCompleted.add(task.intervalDuration);
    return {
      'id': id,
      'title': task.title,
      'room': task.category,
      'every_days': task.intervalDuration.inDays,
      'due_on': _localDay(dueOn),
      'snoozed_until': task.snoozedUntil == null
          ? null
          : _localDay(task.snoozedUntil!),
      'done': done,
    };
  }

  static String _localDay(DateTime date) {
    final local = date.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-${two(local.day)}';
  }

  static String _digest(List<Map<String, Object?>> chores) =>
      sha256.convert(utf8.encode(jsonEncode(chores))).toString();

  /// Erases the published copy, disconnects every AI app and forgets the
  /// settings. Throws, and stays on, when the connector can't be reached,
  /// unless [evenIfUnreachable].
  Future<void> turnOff({bool evenIfUnreachable = false}) async {
    try {
      try {
        final saved = await settings();
        if (saved != null) await _send(saved, 'DELETE', '/sync');
      } on AiConnectorException catch (failure) {
        if (!failure.isGone && !evenIfUnreachable) rethrow;
      }
      await _storage.delete(key: _urlKey);
      await _storage.delete(key: _tokenKey);
      await _storage.delete(key: _publishedAtKey);
      await _storage.delete(key: _publishedCountKey);
      await _storage.delete(key: _publishedDigestKey);
      error.value = null;
    } on AiConnectorException catch (failure) {
      error.value = failure.message;
      rethrow;
    } catch (_) {
      error.value = _genericError;
      rethrow;
    }
  }

  static const _genericError =
      'Something went wrong on this device. Try again.';

  Future<AiConnectorSettings> _required() async =>
      await settings() ??
      (throw const AiConnectorException('The AI connector is off.'));

  Future<Map<String, dynamic>> _send(
    AiConnectorSettings settings,
    String method,
    String path, [
    Object? body,
  ]) async {
    final request = http.Request(method, settings.baseUrl.replace(path: path))
      ..followRedirects =
          false // The token goes to this address only.
      ..headers['authorization'] = 'Bearer ${settings.token}';
    if (body != null) {
      request
        ..headers['content-type'] = 'application/json'
        ..body = jsonEncode(body);
    }

    final client = _client ?? http.Client();
    final http.Response response;
    try {
      response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(_timeout);
    } on Exception {
      throw const AiConnectorException(
        'Could not reach the connector. Check the address and your connection.',
      );
    } finally {
      if (_client == null) client.close();
    }

    Object? decoded;
    try {
      decoded = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      );
    } on FormatException {
      decoded = null;
    }
    if (response.statusCode == 200 && decoded is Map<String, dynamic>) {
      return decoded;
    }
    final error = decoded is Map ? decoded['error'] : null;
    throw AiConnectorException(
      error is String
          ? error
          : 'The connector answered ${response.statusCode}.',
      isGone: response.statusCode == 404 && error is! String,
    );
  }
}
