import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_tts_flutter/src/tts_languages.dart';

void main() {
  group('TTSLanguage', () {
    test('all contains the 8 nano languages', () {
      expect(
        TTSLanguage.all.map((l) => l.code),
        unorderedEquals(['en', 'de', 'es', 'it', 'pt', 'ru', 'hi', 'fr']),
      );
    });

    test('espeak voices follow kittenml ESPEAK_VOICE', () {
      const expected = {
        'en': 'en-us',
        'de': 'de',
        'es': 'es',
        'it': 'it',
        'pt': 'pt-br',
        'ru': 'ru',
        'hi': 'hi',
        'fr': 'fr-fr',
      };
      for (final lang in TTSLanguage.all) {
        expect(lang.espeakVoice, expected[lang.code], reason: lang.code);
      }
    });

    test('file names match config.json of the model repository', () {
      final config = jsonDecode(
        File('test/fixtures/frontend/config.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final languages = config['languages'] as Map<String, dynamic>;
      expect(
          languages.keys.toSet(), TTSLanguage.all.map((l) => l.code).toSet());
      for (final lang in TTSLanguage.all) {
        final entry = languages[lang.code] as Map<String, dynamic>;
        expect(lang.modelFile, entry['model_file'], reason: lang.code);
        expect(lang.voicesFile, entry['voices'], reason: lang.code);
      }
    });

    test('no duplicate codes', () {
      final codes = TTSLanguage.all.map((l) => l.code).toList();
      expect(codes.toSet().length, codes.length);
    });

    test('french', () {
      expect(TTSLanguage.french.code, 'fr');
      expect(TTSLanguage.french.name, 'French');
      expect(TTSLanguage.french.nativeName, 'Français');
      expect(TTSLanguage.french.modelFile, 'kitten_tts_2_nano_fr.onnx');
      expect(TTSLanguage.french.voicesFile, 'voices_fr.npz');
    });

    test('default language is English', () {
      expect(TTSLanguage.defaultLanguage, TTSLanguage.english);
    });

    test('fromCode returns the language, tryFromCode null when unknown', () {
      expect(TTSLanguage.fromCode('de'), TTSLanguage.german);
      expect(TTSLanguage.tryFromCode('xx'), isNull);
    });

    test('fromCode throws for unsupported codes', () {
      expect(() => TTSLanguage.fromCode('ja'), throwsArgumentError);
    });

    test('toString is the code', () {
      expect(TTSLanguage.french.toString(), 'fr');
    });
  });

  group('TTSTestStrings', () {
    test('has a long and a short sample for every language', () {
      for (final lang in TTSLanguage.all) {
        expect(TTSTestStrings.forLanguage(lang.code), isNotEmpty);
        expect(TTSTestStrings.shortForLanguage(lang.code), isNotEmpty);
      }
    });

    test('falls back to English', () {
      expect(
          TTSTestStrings.forLanguage('zz'), TTSTestStrings.forLanguage('en'));
      expect(TTSTestStrings.shortForLanguage('zz'),
          TTSTestStrings.shortForLanguage('en'));
    });
  });
}
