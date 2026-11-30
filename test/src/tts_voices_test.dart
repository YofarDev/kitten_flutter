import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_flutter/src/tts_model.dart';

void main() {
  group('TTSVoice', () {
    test('voices of every model and language carry their model size', () {
      for (final size in TTSModelSize.values) {
        final model = TTSModel(size);
        for (final lang in model.languages) {
          for (final v in model.voices(lang.code)) {
            expect(v.size, size);
            expect(v.language, lang.code);
            expect(v.key, isNotEmpty);
          }
        }
      }
    });

    test('keys are unique inside a language', () {
      for (final model in TTSModel.all) {
        for (final lang in model.languages) {
          final keys = model.voices(lang.code).map((v) => v.key).toList();
          expect(keys.toSet().length, keys.length,
              reason: '$model ${lang.code}');
        }
      }
    });

    test('nano has the 10 English voices and Juliette/Gabriel/Nicolas', () {
      expect(TTSModel.nano.voices('en').length, 10);
      expect(TTSModel.nano.voices('fr').map((v) => v.name),
          ['Juliette', 'Gabriel', 'Nicolas']);
    });
  });
}
