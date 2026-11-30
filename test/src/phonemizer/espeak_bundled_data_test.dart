import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_flutter/src/phonemizer/espeak_g2p.dart';

import 'espeak_test_env.dart';

/// Voices whose data ships in `assets/espeak-ng-data` (Russian is downloaded).
const List<String> bundledVoices = [
  'en-us',
  'de',
  'es',
  'it',
  'pt-br',
  'hi',
  'fr-fr',
  'da',
  'fi',
  'ko',
  'nl',
  'sv',
  'sw',
  'tr',
];

void main() {
  final env = EspeakTestEnv.resolve();
  final skip = env == null ? EspeakTestEnv.skipMessage : null;
  const dataPath = 'assets/espeak-ng-data';
  final raw =
      File('test/fixtures/phonemizer/espeak_g2p.json').readAsStringSync();
  final fixtures = [
    for (final e in (jsonDecode(raw) as List).cast<Map<String, dynamic>>())
      if (bundledVoices.contains(e['voice']))
        (
          voice: e['voice'] as String,
          text: e['text'] as String,
          expected: e['expected'] as String,
        ),
  ];

  group('trimmed bundled espeak-ng data (${fixtures.length} fixtures)', () {
    test('the bundled folder exists and is small', () {
      expect(File('$dataPath/phontab').existsSync(), isTrue);
      final size = Directory(dataPath)
          .listSync(recursive: true)
          .whereType<File>()
          .fold<int>(0, (s, f) => s + f.lengthSync());
      expect(size, lessThan(2 * 1024 * 1024));
      // Russian is not bundled.
      expect(File('$dataPath/ru_dict').existsSync(), isFalse);
    });

    test('every bundled voice has fixtures', () {
      expect(fixtures.map((f) => f.voice).toSet(), bundledVoices.toSet());
    });

    test('phonemes are 100% equal to kittenml with the trimmed data', () async {
      final g2ps = <String, EspeakG2P>{};
      try {
        for (final f in fixtures) {
          final g2p = g2ps[f.voice] ??= await EspeakG2P.create(
            dataPath: dataPath,
            voice: f.voice,
            libraryPath: env!.libraryPath,
          );
          expect(g2p(f.text), f.expected, reason: '${f.voice}: ${f.text}');
        }
      } finally {
        for (final g in g2ps.values) {
          g.dispose();
        }
      }
    }, skip: skip);
  });
}
