// End-to-end proof on a real device/desktop: downloads the French model,
// synthesizes sentences and writes WAV files.
//
//   flutter test integration_test -d macos
//
// The macOS sandbox forbids writing outside the app container, so the WAVs go
// to `<application support>/samples`; the path is printed (line `SAMPLES_DIR`).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kitten_tts_flutter/kitten_tts_flutter.dart';
import 'package:logger/logger.dart';
import 'package:path_provider/path_provider.dart';

final Logger _log = Logger(printer: SimplePrinter());

const List<({String file, String language, String voice, String text})> _cases =
    [
      (
        file: 'fr_juliette',
        language: 'fr',
        voice: 'juliette',
        text: 'Bonjour, comment allez-vous aujourd\'hui ?',
      ),
      (
        file: 'fr_gabriel',
        language: 'fr',
        voice: 'gabriel',
        text: 'Il y a 18,5 degrés dehors, et le soleil se couche sur la ville.',
      ),
      (
        file: 'fr_nicolas',
        language: 'fr',
        voice: 'nicolas',
        text: 'Les petits chats dorment tranquillement près de la fenêtre.',
      ),
      (
        file: 'en_eleanor',
        language: 'en',
        voice: 'eleanor',
        text: 'Hello, this is a test of the KittenTTS text-to-speech system.',
      ),
    ];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('downloads models and synthesizes French and English', (
    tester,
  ) async {
    final support = await getApplicationSupportDirectory();
    final out = Directory('${support.path}/samples')
      ..createSync(recursive: true);
    _log.i('SAMPLES_DIR=${out.path}');

    final tts = KittenTTS();
    await tester.runAsync(() async {
      for (final language in ['fr', 'en']) {
        var last = '';
        await tts.initialize(
          language: language,
          onProgress: (done, total, file, p) {
            final line = '$language $done/$total $file ${(p * 100).round()}%';
            if (file != last || p == 1.0) _log.i(line);
            last = file;
          },
        );
      }
      for (final c in _cases) {
        final watch = Stopwatch()..start();
        final result = await tts.synthesize(
          c.text,
          language: c.language,
          voice: c.voice,
        );
        watch.stop();
        File('${out.path}/${c.file}.wav').writeAsBytesSync(result.toWavBytes());
        _log.i(
          'SAMPLE ${c.file} duration=${result.duration.toStringAsFixed(3)}s '
          'synth=${watch.elapsedMilliseconds}ms '
          'phonemes=${tts.phonemize(c.text, language: c.language)}',
        );
        expect(result.duration, greaterThan(0.5));
        expect(result.sampleRate, 24000);
      }
    });
    tts.dispose();
  }, timeout: const Timeout(Duration(minutes: 10)));
}
