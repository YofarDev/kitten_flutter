import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_flutter/src/tts_languages.dart';
import 'package:kitten_flutter/src/tts_model.dart';

void main() {
  group('TTSLanguage', () {
    test('all contains the 16 KittenTTS 2 languages', () {
      expect(
        TTSLanguage.all.map((l) => l.code),
        unorderedEquals([
          'en', 'de', 'es', 'it', 'pt', 'ru', 'hi', 'fr', //
          'da', 'fi', 'ja', 'ko', 'nl', 'sv', 'sw', 'tr',
        ]),
      );
    });

    test('espeak voices follow kittenml ESPEAK_VOICE (v2 adds ko)', () {
      const expected = {
        'en': 'en-us',
        'de': 'de',
        'es': 'es',
        'it': 'it',
        'pt': 'pt-br',
        'ru': 'ru',
        'hi': 'hi',
        'fr': 'fr-fr',
        'da': 'da',
        'fi': 'fi',
        'ja': null, // misaki, not espeak
        'ko': 'ko',
        'nl': 'nl',
        'sv': 'sv',
        'sw': 'sw',
        'tr': 'tr',
      };
      for (final lang in TTSLanguage.all) {
        expect(lang.espeakVoice, expected[lang.code], reason: lang.code);
      }
    });

    test('pico and nano speak the first 8, mini all 16', () {
      for (final model in [TTSModel.pico, TTSModel.nano]) {
        expect(model.languages.map((l) => l.code),
            ['en', 'de', 'es', 'it', 'pt', 'ru', 'hi', 'fr']);
      }
      expect(TTSModel.mini.languages, TTSLanguage.all);
    });

    test('no duplicate codes', () {
      final codes = TTSLanguage.all.map((l) => l.code).toList();
      expect(codes.toSet().length, codes.length);
    });

    test('french and korean', () {
      expect(TTSLanguage.french.code, 'fr');
      expect(TTSLanguage.french.name, 'French');
      expect(TTSLanguage.french.nativeName, 'Français');
      expect(TTSLanguage.korean.nativeName, '한국어');
      expect(TTSLanguage.japanese.espeakVoice, isNull);
    });

    test('default language is English', () {
      expect(TTSLanguage.defaultLanguage, TTSLanguage.english);
    });

    test('fromCode returns the language, tryFromCode null when unknown', () {
      expect(TTSLanguage.fromCode('de'), TTSLanguage.german);
      expect(TTSLanguage.fromCode('ja'), TTSLanguage.japanese);
      expect(TTSLanguage.tryFromCode('xx'), isNull);
    });

    test('fromCode throws for unsupported codes', () {
      expect(() => TTSLanguage.fromCode('zh'), throwsArgumentError);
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
        if (lang.code != 'en') {
          expect(TTSTestStrings.forLanguage(lang.code),
              isNot(TTSTestStrings.forLanguage('en')),
              reason: lang.code);
        }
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
