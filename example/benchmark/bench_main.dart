// On-device synthesis benchmark: median time per configuration, same phoneme
// input as the desktop Python benchmark (fixtures fr_short / fr_long_sentence).
//
// It runs as a plain app (no VM service needed) and writes its results to
// `<Documents>/bench.txt`. On a physical iPhone:
//
//   flutter build ios --profile -t benchmark/bench_main.dart
//   xcrun devicectl device install app --device <udid> build/ios/iphoneos/Runner.app
//   xcrun devicectl device process launch --device <udid> fr.yofardev.kittenFlutterExample
//   xcrun devicectl device copy from --device <udid> \
//     --domain-type appDataContainer --domain-identifier fr.yofardev.kittenFlutterExample \
//     --source Documents/bench.txt --destination bench.txt
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:kitten_flutter/kitten_flutter.dart';
import 'package:logger/logger.dart';
import 'package:path_provider/path_provider.dart';

final Logger _log = Logger(printer: SimplePrinter());

const _short = 'bɔ̃ʒˈuʁ, ʒə mapˈɛl ʒyljˈɛt.';
const _long =
    'kɑ̃ lə solˈɛj sə kˈuʃ dɛʁjˈɛʁ le kɔlˈin, lez abitˈɑ̃ dy vilˈaʒ sˈɔʁt syʁ '
    'lə pˈa də lœʁ pˈɔʁt, salˈy lœʁ vwazˈɛ̃, eʃˈɑ̃ʒ kˌɛlkə nuvˈɛl də la '
    'ʒuʁnˈe, pˈaʁl dy tˈɑ̃ kil fˈɛ, de ʁekˈɔlt ki sanˈɔ̃s bˈɔn sɛt anˈe, dez '
    'ɑ̃fˈɑ̃ ki ɡʁɑ̃dˈis tʁo vˈit, de vjˈø ʃəmˈɛ̃ kə ply pɛʁsˈɔn nɑ̃pʁˈœ̃t, e də '
    'la fˈɛt ki oʁˈa ljˈø dimˈɑ̃ʃ pʁoʃˈɛ̃ syʁ la ɡʁˈɑ̃d plˈas';
const _text = 'Bonjour, je m\'appelle Juliette.';

const _runs = 5;

final ValueNotifier<String> _status = ValueNotifier('starting');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MaterialApp(
      home: Scaffold(
        body: SafeArea(
          child: ValueListenableBuilder<String>(
            valueListenable: _status,
            builder: (_, s, _) => SingleChildScrollView(
              child: Text(s, style: const TextStyle(fontSize: 11)),
            ),
          ),
        ),
      ),
    ),
  );
  _runAll();
}

Future<void> _runAll() async {
  final docs = await getApplicationDocumentsDirectory();
  final out = File('${docs.path}/bench.txt');
  final lines = <String>[];

  Future<void> emit(String line) async {
    _log.i(line);
    lines.add(line);
    _status.value = lines.join('\n');
    await out.writeAsString('${lines.join('\n')}\n');
  }

  Future<void> measure(
    String label,
    String input,
    Future<TTSResult> Function() synth,
  ) async {
    await synth();
    await synth();
    final times = <int>[];
    late TTSResult r;
    for (var i = 0; i < _runs; i++) {
      final sw = Stopwatch()..start();
      r = await synth();
      times.add(sw.elapsedMicroseconds);
    }
    times.sort();
    final ms = times[times.length ~/ 2] / 1000;
    final rtf = ms / 1000 / r.duration;
    await emit(
      'BENCH ${label.padRight(30)} ${input.padRight(5)} '
      '${ms.toStringAsFixed(1).padLeft(8)} ms  audio ${r.duration.toStringAsFixed(2)} s  '
      'RTF ${rtf.toStringAsFixed(3)}  x${(1 / rtf).toStringAsFixed(1)}',
    );
  }

  Future<void> bench(
    String label,
    TTSModel model,
    TTSRuntimeOptions runtime, {
    bool long = true,
    bool text = false,
  }) async {
    final tts = KittenTTS(model: model, runtime: runtime);
    try {
      final sw = Stopwatch()..start();
      await tts.initialize(language: 'fr');
      await emit('INIT  $label ${sw.elapsedMilliseconds} ms');
      final voice = tts.voices('fr').first.name;
      await measure(
        label,
        'short',
        () => tts.synthesizeFromPhonemes(_short, voice: voice),
      );
      if (long) {
        await measure(
          label,
          'long',
          () => tts.synthesizeFromPhonemes(_long, voice: voice),
        );
      }
      if (text) {
        await measure(
          '$label +espeak',
          'text',
          () => tts.synthesize(_text, voice: voice),
        );
      }
    } catch (e) {
      await emit('BENCH $label FAILED $e');
    } finally {
      tts.dispose();
    }
  }

  const nano8 = TTSModel(TTSModelSize.nano);
  const nano4 = TTSModel(TTSModelSize.nano, TTSPrecision.int4);
  await emit('START ${Platform.operatingSystemVersion}');
  await bench(
    'nano int8 threads=auto',
    nano8,
    const TTSRuntimeOptions(),
    text: true,
  );
  await bench(
    'nano int8 threads=1',
    nano8,
    const TTSRuntimeOptions(intraOpNumThreads: 1),
  );
  await bench(
    'nano int8 threads=2',
    nano8,
    const TTSRuntimeOptions(intraOpNumThreads: 2),
  );
  await bench(
    'nano int8 threads=4',
    nano8,
    const TTSRuntimeOptions(intraOpNumThreads: 4),
  );
  await bench(
    'nano int8 XNNPACK',
    nano8,
    const TTSRuntimeOptions(providers: [OrtProvider.XNNPACK, OrtProvider.CPU]),
  );
  await bench('nano int4 threads=auto', nano4, const TTSRuntimeOptions());
  await bench(
    'nano int4 threads=2',
    nano4,
    const TTSRuntimeOptions(intraOpNumThreads: 2),
  );
  await bench(
    'nano int8 CoreML',
    nano8,
    const TTSRuntimeOptions(providers: [OrtProvider.CORE_ML, OrtProvider.CPU]),
    long: false,
  );
  await bench(
    'pico int8 threads=auto',
    const TTSModel(TTSModelSize.pico),
    const TTSRuntimeOptions(),
  );
  await bench(
    'mini int8 threads=auto',
    const TTSModel(TTSModelSize.mini),
    const TTSRuntimeOptions(),
  );
  await emit('DONE');
}
