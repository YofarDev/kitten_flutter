import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_tts_flutter/src/tts_languages.dart';
import 'package:kitten_tts_flutter/src/tts_voices.dart';

void main() {
  final config = jsonDecode(
    File('test/fixtures/frontend/config.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final cfgVoices = config['voices'] as Map<String, dynamic>;

  group('TTSVoice', () {
    test('catalog matches config.json exactly', () {
      expect(TTSVoice.all.keys.toSet(), cfgVoices.keys.toSet());
      for (final lang in cfgVoices.keys) {
        final expected = (cfgVoices[lang] as List).cast<Map<String, dynamic>>();
        final actual = TTSVoice.forLanguage(lang);
        expect(actual.map((v) => v.key), expected.map((v) => v['key']));
        expect(actual.map((v) => v.name), expected.map((v) => v['name']));
        expect(actual.map((v) => v.description),
            expected.map((v) => v['description']));
        expect(actual.every((v) => v.language == lang), isTrue);
      }
    });

    test('every supported language has voices', () {
      for (final lang in TTSLanguage.all) {
        expect(TTSVoice.forLanguage(lang.code), isNotEmpty, reason: lang.code);
      }
    });

    test('French has Juliette, Gabriel and Nicolas', () {
      expect(TTSVoice.forLanguage('fr').map((v) => v.name),
          ['Juliette', 'Gabriel', 'Nicolas']);
      expect(TTSVoice.juliette.gender, TTSVoiceGender.female);
      expect(TTSVoice.gabriel.gender, TTSVoiceGender.male);
      expect(TTSVoice.nicolas.gender, TTSVoiceGender.male);
    });

    test('English has 10 voices', () {
      expect(TTSVoice.forLanguage('en').length, 10);
      expect(TTSVoice.eleanor.gender, TTSVoiceGender.female);
      expect(TTSVoice.otis.gender, TTSVoiceGender.male);
    });

    test('keys are unique across languages', () {
      final keys = [
        for (final list in TTSVoice.all.values) ...list.map((v) => v.key),
      ];
      expect(keys.toSet().length, keys.length);
    });

    test('defaultFor is the first voice, null for unknown languages', () {
      expect(TTSVoice.defaultFor('fr'), TTSVoice.juliette);
      expect(TTSVoice.defaultFor('xx'), isNull);
      expect(TTSVoice.forLanguage('xx'), isEmpty);
    });

    test('find matches key, name and description, case-insensitively', () {
      expect(TTSVoice.find('fr', 'juliette'), TTSVoice.juliette);
      expect(TTSVoice.find('fr', 'GABRIEL'), TTSVoice.gabriel);
      expect(
          TTSVoice.find('en', 'Somber historian (female)'), TTSVoice.eleanor);
      expect(TTSVoice.find(null, 'Anna'), TTSVoice.anna);
      expect(TTSVoice.find('fr', 'anna'), isNull);
    });

    test('toString is the key', () {
      expect(TTSVoice.juliette.toString(), 'juliette');
    });
  });
}
