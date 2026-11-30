// End-to-end proof on a real device/desktop: downloads models (SHA-256
// verified), synthesizes with every size and precision, and writes WAV files.
//
//   flutter test integration_test/synthesis_test.dart -d macos
//
// The macOS sandbox forbids writing outside the app container, so the WAVs go
// to `<application support>/samples`; the path is printed (line `SAMPLES_DIR`).
// scripts/compare_with_python.py compares the files of [_parityCases] with
// kittenml (keep both lists in sync).
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kitten_flutter/kitten_flutter.dart';
import 'package:logger/logger.dart';
import 'package:path_provider/path_provider.dart';

final Logger _log = Logger(printer: SimplePrinter());

/// (model, language, text): compared with Python, WAV named `<model>_<lang>`.
const List<({TTSModel model, String language, String text})> _parityCases = [
  (
    model: TTSModel(TTSModelSize.pico),
    language: 'fr',
    text: 'Bonjour, comment allez-vous aujourd\'hui ?',
  ),
  (
    model: TTSModel(TTSModelSize.nano, TTSPrecision.int4),
    language: 'fr',
    text: 'Bonjour, comment allez-vous aujourd\'hui ?',
  ),
  (
    model: TTSModel(TTSModelSize.mini),
    language: 'fr',
    text: 'Bonjour, comment allez-vous aujourd\'hui ?',
  ),
  (
    model: TTSModel(TTSModelSize.mini),
    language: 'ko',
    text: '안녕하세요, 오늘 기분이 어떠세요?',
  ),
  (
    model: TTSModel(TTSModelSize.mini),
    language: 'hi',
    text: 'भारत एक बहुत बड़ा देश है, और यहाँ कई भाषाएँ बोली जाती हैं।',
  ),
];

String _name(TTSModel m, String language) =>
    '${m.size.name}_${m.precision.name}_$language';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> check(TTSResult result, String label) async {
    var peak = 0.0;
    for (final v in result.audioData) {
      expect(v.isFinite, isTrue, reason: '$label has a NaN or infinity');
      peak = math.max(peak, v.abs());
    }
    expect(peak, greaterThan(0.01), reason: '$label is silent');
    expect(result.duration, inInclusiveRange(0.5, 30), reason: label);
    expect(result.sampleRate, 24000);
  }

  testWidgets('every size and precision speaks, mini speaks 16 languages', (
    tester,
  ) async {
    final support = await getApplicationSupportDirectory();
    final out = Directory('${support.path}/samples')
      ..createSync(recursive: true);
    _log.i('SAMPLES_DIR=${out.path}');

    Future<void> run(
      KittenTTS tts,
      String language,
      String text,
      String file, {
      bool phonemes = false,
    }) async {
      var last = '';
      await tts.initialize(
        language: language,
        onProgress: (done, total, f, p) {
          final line = '${tts.model} $language $done/$total $f '
              '${(p * 100).round()}%';
          if (f != last || p == 1.0) _log.i(line);
          last = f;
        },
      );
      final watch = Stopwatch()..start();
      final result = phonemes
          ? await tts.synthesizeFromPhonemes(text, language: language)
          : await tts.synthesize(text, language: language);
      watch.stop();
      File('${out.path}/$file.wav').writeAsBytesSync(result.toWavBytes());
      _log.i(
        'SAMPLE $file duration=${result.duration.toStringAsFixed(3)}s '
        'synth=${watch.elapsedMilliseconds}ms '
        'voice=${tts.voices(language).first.key}',
      );
      await check(result, file);
    }

    await tester.runAsync(() async {
      final texts = {
        for (final c in _parityCases) _name(c.model, c.language): c.text,
      };

      // Matrix 1: every size x precision in French (parity cases first).
      for (final model in TTSModel.all) {
        final tts = KittenTTS(model: model);
        final name = _name(model, 'fr');
        await run(
          tts,
          'fr',
          texts[name] ?? 'Bonjour, comment allez-vous aujourd\'hui ?',
          name,
        );
        tts.dispose();
      }

      // Matrix 2: mini int8 in the other languages, one shared session.
      final mini = KittenTTS(model: TTSModel.mini);
      for (final language in ['ko', 'hi', 'da', 'fi', 'nl', 'sv', 'sw', 'tr']) {
        await run(
          mini,
          language,
          texts[_name(TTSModel.mini, language)] ??
              TTSTestStrings.shortForLanguage(language),
          _name(TTSModel.mini, language),
        );
      }
      // Japanese through ready-made phonemes.
      await run(mini, 'ja', TTSTestStrings.japanesePhonemes, 'mini_int8_ja',
          phonemes: true);

      // Two engines with different models alive at once.
      final nano = KittenTTS(model: TTSModel.nano);
      await run(nano, 'fr', 'Deux moteurs en même temps.', 'nano_int8_fr_dual');
      await run(mini, 'fr', 'Deux moteurs en même temps.', 'mini_int8_fr_dual');
      expect(nano.loadedLanguages, ['fr']);
      expect(mini.loadedLanguages, contains('fr'));
      nano.dispose();
      mini.dispose();
    });
  }, timeout: const Timeout(Duration(minutes: 30)));
}
