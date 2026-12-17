import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late String pubspec;
  late String mainDart;
  late String releaseWorkflow;

  setUpAll(() {
    pubspec = File('pubspec.yaml').readAsStringSync();
    mainDart = File('lib/main.dart').readAsStringSync();
    releaseWorkflow = File('.github/workflows/release.yml').readAsStringSync();
  });

  test('pubspec does not bundle .env as an app asset', () {
    expect(
      RegExp(r'^\s*-\s*\.env\s*$', multiLine: true).hasMatch(pubspec),
      isFalse,
      reason: 'Bundling .env ships build-time configuration inside the app.',
    );
    expect(
      pubspec.contains('flutter_dotenv'),
      isFalse,
      reason: 'Runtime .env loading is no longer used; pass --dart-define.',
    );
  });

  test('app reads Google client ID from compile-time defines only', () {
    expect(mainDart.contains('dotenv'), isFalse);
    expect(mainDart.contains('String.fromEnvironment('), isTrue);
  });

  test('release builds receive .env values via --dart-define-from-file', () {
    final releaseLines = releaseWorkflow
        .split('\n')
        .where(
          (line) =>
              line.contains('flutter build appbundle --release') ||
              line.contains('flutter build apk --release'),
        )
        .toList();

    expect(releaseLines, hasLength(2));
    for (final line in releaseLines) {
      expect(
        line,
        contains('--dart-define-from-file=.env'),
        reason: 'Release build must get config at build time, not as asset.',
      );
    }
  });
}
