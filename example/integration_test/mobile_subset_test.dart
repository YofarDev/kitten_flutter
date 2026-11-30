// Small subset of synthesis_test.dart for the iOS simulator and Android
// emulator: proves int4 (ONNX opset 21), the shared multilingual mini session
// and a per-language nano model on mobile.
//
//   flutter test integration_test/mobile_subset_test.dart -d <device id>
//
// The log lines `SAMPLE <name> duration=...` give the length of each WAV.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kitten_flutter/kitten_flutter.dart';
import 'package:logger/logger.dart';
import 'package:path_provider/path_provider.dart';

final Logger _log = Logger(printer: SimplePrinter());

const List<({TTSModel model, String language, String text})> _cases = [
  (
    model: TTSModel(TTSModelSize.pico, TTSPrecision.int4),
    language: 'fr',
    text: 'Bonjour, comment allez-vous aujourd\'hui ?',
  ),
  (
    model: TTSModel(TTSModelSize.mini),
    language: 'ko',
    text: '안녕하세요, 오늘 기분이 어떠세요?',
  ),
  (
    model: TTSModel(TTSModelSize.nano),
    language: 'fr',
    text: 'Bonjour, comment allez-vous aujourd\'hui ?',
  ),
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('pico int4 fr, mini int8 ko, nano int8 fr', (tester) async {
    final support = await getApplicationSupportDirectory();
    final out = Directory('${support.path}/samples')
      ..createSync(recursive: true);
    _log.i('SAMPLES_DIR=${out.path}');

    await tester.runAsync(() async {
      for (final c in _cases) {
        final name = '${c.model.size.name}_${c.model.precision.name}_'
            '${c.language}';
        final tts = KittenTTS(model: c.model);
        try {
          await tts.initialize(language: c.language);
          final watch = Stopwatch()..start();
          final result = await tts.synthesize(c.text, language: c.language);
          watch.stop();
          File('${out.path}/$name.wav').writeAsBytesSync(result.toWavBytes());
          _log.i('SAMPLE $name duration=${result.duration.toStringAsFixed(3)}s '
              'synth=${watch.elapsedMilliseconds}ms');

          var peak = 0.0;
          for (final v in result.audioData) {
            expect(v.isFinite, isTrue, reason: '$name has a NaN or infinity');
            peak = math.max(peak, v.abs());
          }
          expect(peak, greaterThan(0.01), reason: '$name is silent');
          expect(result.duration, inInclusiveRange(0.5, 30), reason: name);
          expect(result.sampleRate, 24000);
        } finally {
          tts.dispose();
        }
      }
    });
  }, timeout: const Timeout(Duration(minutes: 30)));
}
