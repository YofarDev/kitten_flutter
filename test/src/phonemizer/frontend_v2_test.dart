import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_flutter/src/frontend.dart';
import 'package:kitten_flutter/src/phonemizer/espeak_g2p.dart';
import 'package:kitten_flutter/src/tts_languages.dart';

import 'espeak_test_env.dart';

/// Phonemizer v2 (kitten-tts-2-mini): the Dart front end, fed by espeak-ng
/// with the **bundled** (trimmed) data, must give exactly the chunks kittenml's
/// `Frontend("v2", ...)` gives. Fixtures: scripts/make_phoneme_fixtures.py.
void main() {
  final env = EspeakTestEnv.resolve();
  final skip = env == null ? EspeakTestEnv.skipMessage : null;
  final vocab = parseVocab(
    jsonDecode(File('test/fixtures/frontend/vocab_v2.json').readAsStringSync())
        as Map<String, dynamic>,
  );
  final fixtures = (jsonDecode(
    File('test/fixtures/phonemizer/frontend_v2.json').readAsStringSync(),
  ) as List)
      .cast<Map<String, dynamic>>();

  final byLanguage = <String, List<Map<String, dynamic>>>{};
  for (final f in fixtures) {
    byLanguage.putIfAbsent(f['language'] as String, () => []).add(f);
  }

  test('fixtures cover the mini languages, with chunked texts', () {
    expect(byLanguage.keys.toSet(),
        {'da', 'fi', 'ko', 'nl', 'sv', 'sw', 'tr', 'hi', 'fr', 'de', 'ru'});
    for (final entry in byLanguage.entries) {
      expect(entry.value.length, greaterThanOrEqualTo(20), reason: entry.key);
      expect(entry.value.any((f) => (f['chunks'] as List).length > 1), isTrue,
          reason: entry.key);
    }
  });

  group('v2 front end equals kittenml', () {
    for (final entry in byLanguage.entries) {
      final code = entry.key;
      test('$code: ${entry.value.length} sentences', () async {
        final lang = TTSLanguage.fromCode(code);
        // Russian's dictionary is a download, not bundled: use the full data.
        final dataPath = code == 'ru' ? env!.dataPath : 'assets/espeak-ng-data';
        final g2p = await EspeakG2P.create(
          dataPath: dataPath,
          voice: lang.espeakVoice!,
          libraryPath: env!.libraryPath,
        );
        try {
          for (final f in entry.value) {
            final chunks = await frontEnd(
              f['text'] as String,
              g2p: g2p.call,
              vocab: vocab,
              version: 'v2',
              language: code,
            );
            expect(chunks, (f['chunks'] as List).cast<String>(),
                reason: '$code: ${f['text']}');
          }
        } finally {
          g2p.dispose();
        }
      }, skip: skip);
    }
  });
}
