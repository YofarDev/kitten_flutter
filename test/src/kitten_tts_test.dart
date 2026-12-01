import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_flutter/src/kitten_tts.dart';
import 'package:kitten_flutter/src/model_downloader.dart';
import 'package:kitten_flutter/src/phonemizer/espeak_g2p.dart';
import 'package:kitten_flutter/src/tts_config.dart';
import 'package:kitten_flutter/src/tts_model.dart';
import 'package:kitten_flutter/src/tts_phonemizer.dart';
import 'package:kitten_flutter/src/tts_result.dart';
import 'package:kitten_flutter/src/tts_runtime_options.dart';
import 'package:kitten_flutter/src/tts_voices.dart';

import 'phonemizer/espeak_test_env.dart';

Uint8List _npy(List<double> values, List<int> shape) {
  var header =
      "{'descr': '<f4', 'fortran_order': False, 'shape': (${shape.join(', ')}), }";
  final total = 10 + header.length + 1;
  header += ' ' * ((64 - total % 64) % 64) + '\n';
  final out = BytesBuilder()..add([0x93, 0x4e, 0x55, 0x4d, 0x50, 0x59, 1, 0]);
  final len = ByteData(2)..setUint16(0, header.length, Endian.little);
  out.add(len.buffer.asUint8List());
  out.add(latin1.encode(header));
  final data = ByteData(values.length * 4);
  for (var i = 0; i < values.length; i++) {
    data.setFloat32(i * 4, values[i], Endian.little);
  }
  out.add(data.buffer.asUint8List());
  return out.toBytes();
}

/// A voice pack with `bella` (every style value 0.2) and `rex` (0.6): 2 rows.
Uint8List _voicesNpz() {
  final archive = Archive()
    ..addFile(ArchiveFile.bytes(
        'bella.npy', _npy(List.filled(2 * 256, 0.2), [2, 256])))
    ..addFile(ArchiveFile.bytes(
        'rex.npy', _npy(List.filled(2 * 256, 0.6), [2, 256])));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

String _configFor(Iterable<String> languages) => jsonEncode({
      'sample_rate': 24000,
      'voices': {
        for (final l in languages)
          l: [
            {'key': 'bella', 'name': 'Bella', 'description': 'Female 1'},
            {'key': 'rex', 'name': 'Rex', 'description': 'Male 1'},
          ],
      },
    });

const String _config = '{"sample_rate": 24000}';
const String _vocab =
    '{"\$": 0, "a": 1, "b": 2, "A": 5, "…": 10, " ": 16, ".": 4}';

/// Fake `flutter_onnxruntime` platform side. A run returns `T * 10` samples,
/// all equal to the first style value, and `T` durations of 10 frames, so the
/// audio shows which style vector the engine fed.
class _FakeOrt {
  _FakeOrt() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('flutter_onnxruntime'), _handle);
  }

  final Set<String> openSessions = {};
  final Set<String> liveValues = {};
  final Map<String, Object?> _data = {};
  final List<Map<Object?, Object?>> sessionOptions = [];
  final List<String> sessionPaths = [];
  int _ids = 0;
  int createValueCalls = 0;
  int failCreateValueOnCall = -1;
  int runCalls = 0;
  double? lastSpeed;
  Float32List? lastStyle;
  Completer<void>? sessionGate;
  Completer<void>? runGate;
  final Completer<void> runStarted = Completer<void>();
  final Completer<void> sessionRequested = Completer<void>();

  void dispose() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('flutter_onnxruntime'), null);
  }

  Future<Object?> _handle(MethodCall call) async {
    final args = call.arguments as Map?;
    switch (call.method) {
      case 'createSession':
        if (!sessionRequested.isCompleted) sessionRequested.complete();
        await sessionGate?.future;
        final id = 's${_ids++}';
        openSessions.add(id);
        sessionPaths.add(args!['modelPath'] as String);
        sessionOptions.add((args['sessionOptions'] as Map?) ?? {});
        return {'sessionId': id, 'inputNames': [], 'outputNames': []};
      case 'closeSession':
        openSessions.remove(args!['sessionId']);
        return null;
      case 'createOrtValue':
        createValueCalls++;
        if (createValueCalls == failCreateValueOnCall) {
          throw PlatformException(code: 'boom');
        }
        final id = 'v${_ids++}';
        liveValues.add(id);
        _data[id] = args!['data'];
        return {
          'valueId': id,
          'dataType': args['sourceType'],
          'shape': args['shape'],
        };
      case 'runInference':
        runCalls++;
        if (!runStarted.isCompleted) runStarted.complete();
        await runGate?.future;
        final inputs = args!['inputs'] as Map;
        String idOf(String name) => (inputs[name] as Map)['valueId'] as String;
        final tokens = (_data[idOf('input_ids')]! as Int64List).length;
        final style = _data[idOf('style')]! as Float32List;
        lastStyle = style;
        lastSpeed = (_data[idOf('speed')]! as Float32List).first;
        final wave = 'v${_ids++}';
        final dur = 'v${_ids++}';
        liveValues
          ..add(wave)
          ..add(dur);
        _data[wave] = List<double>.filled(tokens * 10, style.first);
        _data[dur] = List<int>.filled(tokens, 10);
        return {
          'waveform': [
            wave,
            'float32',
            [tokens * 10]
          ],
          'durations': [
            dur,
            'int64',
            [tokens]
          ],
        };
      case 'getOrtValueData':
        return {'data': _data[args!['valueId']]};
      case 'releaseOrtValue':
        liveValues.remove(args!['valueId']);
        return null;
    }
    return null;
  }
}

/// Records what it is asked and answers with [answer].
class _FakePhonemizer implements TTSPhonemizer {
  _FakePhonemizer(this.answer);
  final String answer;
  final List<(String, String)> calls = [];

  @override
  Future<String> phonemize(String text, String language) async {
    calls.add((text, language));
    await Future<void>.delayed(Duration.zero);
    return answer;
  }
}

/// Speaks the text as if it already were phonemes.
class _Echo implements TTSPhonemizer {
  @override
  Future<String> phonemize(String text, String language) async => text;
}

/// Raw model output: no silence cut, no fades, no gap.
const TTSConfig _raw =
    TTSConfig(trimSilence: false, fadeDuration: 0, gapDuration: 0);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = EspeakTestEnv.resolve();
  final skip = env == null ? EspeakTestEnv.skipMessage : null;
  const nano = TTSModel.nano;
  const mini = TTSModel.mini;

  late Directory tmp;
  late _FakeOrt ort;
  late KittenTTS tts;
  final downloader = ModelDownloader.instance;

  /// Writes the cache files of [model] for [languages].
  void writeCache(
    TTSModel model,
    List<String> languages, {
    String? config,
  }) {
    final dir = Directory('${tmp.path}/${model.cacheDirName}')
      ..createSync(recursive: true);
    File('${dir.path}/config.json')
        .writeAsStringSync(config ?? _configFor(languages));
    File('${dir.path}/vocab.json').writeAsStringSync(_vocab);
    for (final l in languages) {
      File('${dir.path}/${model.modelFile(l)}').writeAsBytesSync([1, 2, 3]);
      File('${dir.path}/${model.voicesFile(l)}').writeAsBytesSync(_voicesNpz());
    }
  }

  String dataPath() => env?.dataPath ?? tmp.path;

  setUp(() {
    HttpOverrides.global = null;
    tmp = Directory.systemTemp.createTempSync('kitten_engine_');
    downloader.debugCacheDirOverride = tmp;
    downloader.verifyChecksums = false;
    ort = _FakeOrt();
    tts = KittenTTS()..debugEspeakLibraryPath = env?.libraryPath;
  });

  tearDown(() {
    tts.dispose();
    ort.dispose();
    downloader.debugCacheDirOverride = null;
    downloader.espeakDataPathOverride = null;
    downloader.verifyChecksums = true;
    downloader.modelBaseUrls.clear();
    tmp.deleteSync(recursive: true);
  });

  /// Serves [files] (path -> bytes) on loopback for every model size.
  Future<HttpServer> serve(Map<String, List<int>> files) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) {
      final body = files[req.uri.path];
      if (body == null) {
        req.response.statusCode = 404;
      } else {
        req.response.add(body);
      }
      req.response.close();
    });
    for (final size in TTSModelSize.values) {
      downloader.modelBaseUrls[size] = 'http://127.0.0.1:${server.port}';
    }
    return server;
  }

  /// A phonemizer-compatible check that no espeak-ng reference is leaked: a
  /// different data path can only be acquired once the runtime is released.
  Future<void> expectEspeakReleased() async {
    final parent = Directory.systemTemp.createTempSync('kitten_espeak_link_');
    try {
      Link('${parent.path}/espeak-ng-data').createSync(env!.dataPath);
      final g2p = await EspeakG2P.create(
        dataPath: parent.path,
        voice: 'en-us',
        libraryPath: env.libraryPath,
      );
      g2p.dispose();
    } finally {
      parent.deleteSync(recursive: true);
    }
  }

  group('KittenTTS.dispose during initialize', () {
    test('leaves nothing half-built and leaks no session or espeak ref',
        () async {
      writeCache(nano, ['en'], config: _config);
      ort.sessionGate = Completer<void>();
      final init =
          tts.initialize(language: 'en', espeakDataPath: env!.dataPath);
      final failure = expectLater(init, throwsStateError);
      await ort.sessionRequested.future;

      tts.dispose(); // while createSession is pending
      ort.sessionGate!.complete();
      await failure;

      expect(tts.isInitialized, isFalse);
      expect(tts.loadedLanguages, isEmpty);
      expect(tts.currentLanguage, isNull);
      expect(ort.openSessions, isEmpty, reason: 'session was closed');
      await expectEspeakReleased();

      // the engine is reusable afterwards
      ort.sessionGate = null;
      await tts.initialize(language: 'en', espeakDataPath: env.dataPath);
      expect(tts.isInitialized, isTrue);
      expect(ort.openSessions, hasLength(1));
    }, skip: skip);
  });

  group('inference inputs', () {
    test('a failing 2nd input tensor does not leak the 1st', () async {
      writeCache(nano, ['en'], config: _config);
      await tts.initialize(language: 'en', espeakDataPath: env!.dataPath);
      ort.createValueCalls = 0;
      ort.failCreateValueOnCall = 2;
      await expectLater(
        tts.synthesizeFromPhonemes('a…'),
        throwsA(isA<PlatformException>()),
      );
      expect(ort.createValueCalls, 2);
      expect(ort.liveValues, isEmpty);
    }, skip: skip);

    test('every tensor of a run is released', () async {
      writeCache(nano, ['en']);
      await tts.initialize(language: 'en', espeakDataPath: dataPath());
      await tts.synthesizeFromPhonemes('a…');
      expect(ort.runCalls, 1);
      expect(ort.liveValues, isEmpty);
    }, skip: skip);
  });

  group('corrupt cache handling', () {
    const dir = 'kitten-tts-2-nano_0843ae61';

    test('a corrupt config.json is replaced, not fatal', () async {
      writeCache(nano, ['en'], config: '{not json');
      final server = await serve({'/config.json': utf8.encode(_config)});
      addTearDown(() => server.close(force: true));
      await tts.initialize(language: 'en', espeakDataPath: env!.dataPath);
      expect(tts.isInitialized, isTrue);
      expect(File('${tmp.path}/$dir/config.json').readAsStringSync(), _config);
      expect(File('${tmp.path}/$dir/${nano.modelFile('en')}').existsSync(),
          isTrue);
    }, skip: skip);

    test(
        'still corrupt after the retry: the original error surfaces and '
        'good files survive', () async {
      writeCache(nano, ['en'], config: '{not json');
      final server = await serve({'/config.json': utf8.encode('{still bad')});
      addTearDown(() => server.close(force: true));
      await expectLater(
        tts.initialize(language: 'en', espeakDataPath: env!.dataPath),
        throwsA(isA<FormatException>()),
      );
      expect(File('${tmp.path}/$dir/${nano.modelFile('en')}').existsSync(),
          isTrue);
      expect(File('${tmp.path}/$dir/vocab.json').existsSync(), isTrue);
    }, skip: skip);

    test('an unrelated failure (espeak) deletes nothing', () async {
      writeCache(nano, ['en'], config: _config);
      tts.debugEspeakLibraryPath = '/nonexistent/libespeak-ng.dylib';
      await expectLater(
        tts.initialize(language: 'en', espeakDataPath: env!.dataPath),
        throwsA(anything),
      );
      for (final f in nano.filesFor('en')) {
        expect(File('${tmp.path}/$dir/$f').existsSync(), isTrue, reason: f);
      }
    }, skip: skip);
  });

  group('models and sessions', () {
    test('a language the model does not speak is rejected', () async {
      await expectLater(
        tts.initialize(language: 'ko', espeakDataPath: dataPath()),
        throwsArgumentError,
      );
      await expectLater(
        tts.initialize(language: 'xx', espeakDataPath: dataPath()),
        throwsArgumentError,
      );
      expect(tts.model, nano);
    });

    test('mini opens its single ONNX session once for every language',
        () async {
      final engine = KittenTTS(model: mini)
        ..debugEspeakLibraryPath = env?.libraryPath;
      addTearDown(engine.dispose);
      writeCache(mini, ['fr', 'ko', 'ja']);
      await Future.wait([
        engine.initialize(language: 'fr', espeakDataPath: dataPath()),
        engine.initialize(language: 'ko', espeakDataPath: dataPath()),
      ]);
      await engine.initialize(language: 'ja', espeakDataPath: dataPath());
      expect(ort.sessionPaths, hasLength(1));
      expect(ort.sessionPaths.single, endsWith('kitten_tts_2_mini.onnx'));
      expect(engine.loadedLanguages, unorderedEquals(['fr', 'ko', 'ja']));
      expect(engine.currentLanguage, 'ja');
      engine.dispose();
      expect(ort.openSessions, isEmpty);
    }, skip: skip);

    test('nano opens one session per language and int4 uses its own file',
        () async {
      const int4 = TTSModel(TTSModelSize.nano, TTSPrecision.int4);
      final engine = KittenTTS(model: int4)
        ..debugEspeakLibraryPath = env?.libraryPath;
      addTearDown(engine.dispose);
      writeCache(int4, ['fr', 'de']);
      await engine.initialize(language: 'fr', espeakDataPath: dataPath());
      await engine.initialize(language: 'de', espeakDataPath: dataPath());
      expect(ort.sessionPaths.map((p) => p.split('/').last),
          ['kitten_tts_2_nano_fr_int4.onnx', 'kitten_tts_2_nano_de_int4.onnx']);
      expect(ort.openSessions, hasLength(2));
    }, skip: skip);

    test('runtime options reach the ONNX session options', () async {
      final engine = KittenTTS(
        runtime: const TTSRuntimeOptions(
          intraOpNumThreads: 3,
          interOpNumThreads: 1,
          providers: [OrtProvider.XNNPACK, OrtProvider.CPU],
        ),
      )..debugEspeakLibraryPath = env?.libraryPath;
      addTearDown(engine.dispose);
      writeCache(nano, ['fr']);
      await engine.initialize(language: 'fr', espeakDataPath: dataPath());
      expect(ort.sessionOptions.single, {
        'intraOpNumThreads': 3,
        'interOpNumThreads': 1,
        'providers': ['XNNPACK', 'CPU'],
      });
    }, skip: skip);

    test('default runtime options send no session options', () async {
      writeCache(nano, ['fr']);
      await tts.initialize(language: 'fr', espeakDataPath: dataPath());
      expect(ort.sessionOptions.single, isEmpty);
      expect(const TTSRuntimeOptions().toSessionOptions(), isNull);
      final options =
          const TTSRuntimeOptions(intraOpNumThreads: 2).toSessionOptions()!;
      expect(options.intraOpNumThreads, 2);
      expect(options.providers, isNull);
    }, skip: skip);

    test('voices come from the loaded config.json, else from the catalog',
        () async {
      expect(tts.voices('fr').map((v) => v.key),
          ['juliette', 'gabriel', 'nicolas']);
      writeCache(nano, ['fr']);
      await tts.initialize(language: 'fr', espeakDataPath: dataPath());
      final voices = tts.voices('fr');
      expect(voices.map((v) => v.key), ['bella', 'rex']);
      expect(voices.map((v) => v.gender),
          [TTSVoiceGender.female, TTSVoiceGender.male]);
      expect(() => tts.voices('ko'), throwsArgumentError);
    }, skip: skip);

    test('two engines with different models are alive and both synthesize',
        () async {
      final nanoEngine = KittenTTS(model: nano)
        ..debugEspeakLibraryPath = env?.libraryPath;
      final miniEngine = KittenTTS(model: mini)
        ..debugEspeakLibraryPath = env?.libraryPath;
      writeCache(nano, ['fr']);
      writeCache(mini, ['fr', 'ko']);
      await nanoEngine.initialize(language: 'fr', espeakDataPath: dataPath());
      await miniEngine.initialize(language: 'ko', espeakDataPath: dataPath());
      await miniEngine.initialize(language: 'fr', espeakDataPath: dataPath());
      expect(ort.openSessions, hasLength(2));

      final a = await nanoEngine.synthesizeFromPhonemes('a…',
          voice: 'bella', config: _raw);
      final b = await miniEngine.synthesizeFromPhonemes('a…',
          voice: 'rex', language: 'ko', config: _raw);
      expect(a.audioData, isNotEmpty);
      expect(a.audioData.first, closeTo(0.2, 1e-6));
      expect(b.audioData.first, closeTo(0.6, 1e-6));

      // disposing one engine leaves the other (and the shared espeak) usable
      nanoEngine.dispose();
      expect(ort.openSessions, hasLength(1));
      final c = await miniEngine.synthesize('a', language: 'fr', config: _raw);
      expect(c.audioData, isNotEmpty);
      miniEngine.dispose();
      expect(ort.openSessions, isEmpty);
      await expectEspeakReleased();
    }, skip: skip);
  });

  group('voices and voiceMix', () {
    setUp(() async {
      writeCache(nano, ['en']);
      await tts.initialize(language: 'en', espeakDataPath: dataPath());
    });

    double first(TTSResult r) => r.audioData.first;

    test('default voice is the first one of the config', () async {
      final r = await tts.synthesizeFromPhonemes('a…', config: _raw);
      expect(first(r), closeTo(0.2, 1e-6));
    }, skip: skip);

    test('voice resolves keys, names and descriptions', () async {
      for (final (query, value) in [
        ('rex', 0.6),
        ('REX', 0.6),
        ('Male 1', 0.6),
        ('bella', 0.2),
        ('female 1', 0.2),
      ]) {
        final r =
            await tts.synthesizeFromPhonemes('a…', voice: query, config: _raw);
        expect(first(r), closeTo(value, 1e-6), reason: query);
      }
    }, skip: skip);

    test('voiceMix averages the style vectors with normalised weights',
        () async {
      final even = await tts.synthesizeFromPhonemes('a…',
          voiceMix: {'bella': 1, 'rex': 1}, config: _raw);
      expect(first(even), closeTo(0.4, 1e-6));
      expect(ort.lastStyle!.every((v) => (v - 0.4).abs() < 1e-6), isTrue);
      final skewed = await tts.synthesizeFromPhonemes('a…',
          voiceMix: {'bella': 3, 'rex': 1}, config: _raw);
      expect(first(skewed), closeTo(0.3, 1e-6));
      final names = await tts.synthesizeFromPhonemes('a…',
          voiceMix: {'Bella': 0.25, 'Male 1': 0.75}, config: _raw);
      expect(first(names), closeTo(0.5, 1e-6));
      final single = await tts.synthesizeFromPhonemes('a…',
          voiceMix: {'rex': 0.1}, config: _raw);
      expect(first(single), closeTo(0.6, 1e-6));
      // the same voice twice adds up
      final twice = await tts.synthesizeFromPhonemes('a…',
          voiceMix: {'rex': 1, 'Rex': 1, 'bella': 2}, config: _raw);
      expect(first(twice), closeTo(0.4, 1e-6));
      // a negative weight extrapolates away from that voice: 2 * 0.6 - 0.2
      final pushed = await tts.synthesizeFromPhonemes('a…',
          voiceMix: {'rex': 2, 'bella': -1}, config: _raw);
      expect(first(pushed), closeTo(1.0, 1e-6));
    }, skip: skip);

    test('voiceMix is validated', () async {
      Future<void> bad(Map<String, double>? mix, {String? voice}) =>
          expectLater(
            tts.synthesizeFromPhonemes('a…', voice: voice, voiceMix: mix),
            throwsArgumentError,
            reason: '$mix / $voice',
          );
      await bad({});
      await bad({'bella': -2, 'rex': 1});
      await bad({'bella': 0, 'rex': 0});
      await bad({'bella': double.infinity});
      await bad({'bella': double.nan});
      await bad({'nobody': 1});
      await bad({'bella': 1}, voice: 'rex');
      await expectLater(tts.synthesizeFromPhonemes('a…', voice: 'nobody'),
          throwsArgumentError);
    }, skip: skip);
  });

  group('TTSConfig knobs', () {
    // 'a…' -> tokens [0, 1, 10, 10, 0]: 50 samples, 5 durations of 10 frames
    // (spf = 1).
    late KittenTTS e;
    setUp(() async {
      e = KittenTTS(phonemizers: {'en': _Echo()});
      addTearDown(e.dispose);
      writeCache(nano, ['en']);
      await e.initialize(language: 'en', espeakDataPath: tmp.path);
    });

    test('defaults trim, fade and join like kittenml', () async {
      final r = await e.synthesizeFromPhonemes('a…');
      // the end token's frames are cut: (10 - 1) * spf
      expect(r.audioData.length, 41);
      expect(r.audioData.first, 0.0, reason: 'fade-in');
      expect(r.audioData.last, 0.0, reason: 'fade-out');
      expect(r.audioData[20], closeTo(0.2, 1e-6));
    });

    test('trim off, fade 0, gap 0 return the raw model output', () async {
      final r = await e.synthesizeFromPhonemes('a…', config: _raw);
      expect(r.audioData.length, 50);
      expect(r.audioData.every((v) => (v - 0.2).abs() < 1e-6), isTrue);
    });

    test('trim off alone keeps the end frames, fade off alone the full level',
        () async {
      final untrimmed = await e.synthesizeFromPhonemes('a…',
          config: const TTSConfig(trimSilence: false));
      expect(untrimmed.audioData.length, 50);
      expect(untrimmed.audioData.first, 0.0);
      final unfaded = await e.synthesizeFromPhonemes('a…',
          config: const TTSConfig(fadeDuration: 0));
      expect(unfaded.audioData.length, 41);
      expect(unfaded.audioData.first, closeTo(0.2, 1e-6));
    });

    test('fadeDuration sets the fade length (capped at an eighth)', () async {
      // 0.0001 s * 24000 = 2.4 -> 2 samples
      final r = await e.synthesizeFromPhonemes('a…',
          config: const TTSConfig(
              fadeDuration: 0.0001, trimSilence: false, gapDuration: 0));
      expect(r.audioData[0], 0.0);
      expect(r.audioData[1], closeTo(0.2, 1e-6));
      expect(r.audioData[48], closeTo(0.2, 1e-6));
      expect(r.audioData[49], 0.0);
    });

    test('speed is fed to the model', () async {
      await e.synthesizeFromPhonemes('a…', config: const TTSConfig(speed: 1.5));
      expect(ort.lastSpeed, 1.5);
    });

    test('maxPhonemesPerChunk cuts the text and gapDuration joins the chunks',
        () async {
      const text = 'aaaa. bbbb. aaaa.';
      final chunks = await e.phonemize(text,
          config: const TTSConfig(maxPhonemesPerChunk: 11));
      expect(chunks, ['aaaa. bbbb.', 'aaaa.']);
      const base = TTSConfig(
          maxPhonemesPerChunk: 11, trimSilence: false, fadeDuration: 0);
      final noGap =
          await e.synthesize(text, config: base.copyWith(gapDuration: 0));
      final withGap =
          await e.synthesize(text, config: base.copyWith(gapDuration: 0.5));
      expect(withGap.audioData.length - noGap.audioData.length, 12000);
      expect(ort.runCalls, 4);
      // the default limit keeps the text in one chunk
      expect(await e.phonemize(text), [text]);
    });

    test('dispose during synthesis waits for the run, then stops cleanly',
        () async {
      ort.runGate = Completer<void>();
      final future = e.synthesize('aaaa. bbbb. aaaa.',
          config: const TTSConfig(maxPhonemesPerChunk: 11));
      await ort.runStarted.future;
      e.dispose();
      // the session is not closed under the running chunk
      expect(ort.openSessions, isNotEmpty);
      ort.runGate!.complete();
      await expectLater(future, throwsStateError);
      await pumpEventQueue();
      expect(ort.openSessions, isEmpty);
      expect(ort.runCalls, 1);
    });

    test('synthesizeStream yields one result per chunk, no gap', () async {
      const config = TTSConfig(
          maxPhonemesPerChunk: 11, trimSilence: false, fadeDuration: 0);
      final results = await e
          .synthesizeStream('aaaa. bbbb. aaaa.', config: config)
          .toList();
      expect(results, hasLength(2));
      final whole = await e.synthesize('aaaa. bbbb. aaaa.',
          config: config.copyWith(gapDuration: 0));
      expect(results.fold<int>(0, (s, r) => s + r.audioData.length),
          whole.audioData.length);
      expect(results.every((r) => r.sampleRate == 24000), isTrue);
      expect(results.every((r) => r.duration > 0), isTrue);
    });
  });

  group('custom phonemizers', () {
    test('replace espeak and go through fold, filter and chunking', () async {
      final custom = _FakePhonemizer('a{b}€ a g.');
      final engine = KittenTTS(phonemizers: {'en': custom})
        // espeak must not be touched for a language with a custom phonemizer
        ..debugEspeakLibraryPath = '/nonexistent/libespeak-ng.dylib';
      addTearDown(engine.dispose);
      writeCache(nano, ['en']);
      await engine.initialize(language: 'en', espeakDataPath: tmp.path);

      // FOLD removes {}, the vocab filter drops € and g (not in the tiny vocab)
      expect(await engine.phonemize('Hello'), ['ab a .']);
      expect(custom.calls, [('Hello', 'en')]);

      final r = await engine.synthesize('Hello', config: _raw);
      expect(r.audioData, isNotEmpty);
      // 'ab a .' -> 6 phonemes + 3 = 9 tokens
      expect(r.audioData.length, 90);

      // chunking applies to the custom output as well
      final chunks = await engine.phonemize('Hello',
          config: const TTSConfig(maxPhonemesPerChunk: 4));
      expect(chunks, ['ab', 'a .']);
    });

    test('Japanese needs a phonemizer; phonemes always work', () async {
      final engine = KittenTTS(model: mini)
        ..debugEspeakLibraryPath = '/nonexistent/libespeak-ng.dylib';
      addTearDown(engine.dispose);
      writeCache(mini, ['ja']);
      await engine.initialize(language: 'ja', espeakDataPath: tmp.path);

      await expectLater(
        engine.synthesize('こんにちは'),
        throwsA(isA<UnsupportedError>().having((e) => e.message, 'message',
            allOf(contains('phonemizer'), contains('synthesizeFromPhonemes')))),
      );
      await expectLater(engine.phonemize('こんにちは'), throwsUnsupportedError);
      await expectLater(
          engine.synthesizeStream('こんにちは').toList(), throwsUnsupportedError);

      final r = await engine.synthesizeFromPhonemes('a…', config: _raw);
      expect(r.audioData, isNotEmpty);
    });

    test('Japanese text works with a custom phonemizer (v2 rules)', () async {
      final custom = _FakePhonemizer('a b\'.');
      final engine = KittenTTS(model: mini, phonemizers: {'ja': custom});
      addTearDown(engine.dispose);
      writeCache(mini, ['ja']);
      await engine.initialize(language: 'ja', espeakDataPath: tmp.path);
      // v2 FOLD_EXTRA: thin space -> space, ' removed
      expect(await engine.phonemize('こんにちは'), ['a b.']);
      expect(custom.calls.single.$2, 'ja');
      final r = await engine.synthesize('こんにちは', config: _raw);
      expect(r.audioData.length, 70); // 'a b.' + 3 marker tokens
    });

    test('v2 strips Latin capitals, digits and "-" from Japanese', () async {
      // "A" is in the vocab: only the CJK strip removes it.
      final engine = KittenTTS(
          model: mini, phonemizers: {'ja': _FakePhonemizer('aA1-b.')});
      addTearDown(engine.dispose);
      writeCache(mini, ['ja']);
      await engine.initialize(language: 'ja', espeakDataPath: tmp.path);
      expect(await engine.phonemize('KittenTTS'), ['ab.']);
    });
  });

  group('static helpers', () {
    test('preDownloadModels, modelsReady, cachedBytes and deleteModel',
        () async {
      final files = <String, List<int>>{
        '/config.json': utf8.encode(_config),
        '/vocab.json': utf8.encode(_vocab),
        '/kitten_tts_2_mini.onnx': List.filled(300, 1),
        '/voices_fr.npz': List.filled(200, 2),
        '/voices_ko.npz': List.filled(100, 3),
      };
      final server = await serve(files);
      addTearDown(() => server.close(force: true));
      downloader.espeakDataPathOverride = dataPath();

      expect(
          await KittenTTS.modelsReady(model: mini, languages: ['fr']), isFalse);
      await KittenTTS.preDownloadModels(model: mini, languages: ['fr', 'ko']);
      expect(await KittenTTS.modelsReady(model: mini, languages: ['fr', 'ko']),
          isTrue);
      expect(
          await KittenTTS.modelsReady(model: mini, languages: ['da']), isFalse);
      final dir = '${tmp.path}/${mini.cacheDirName}';
      for (final f in files.keys) {
        expect(File('$dir$f').existsSync(), isTrue, reason: f);
      }
      expect(await KittenTTS.cachedBytes(model: mini),
          files.values.fold<int>(0, (s, b) => s + b.length));
      expect(await KittenTTS.deleteModel(mini, languages: ['fr']), 200);
      expect(File('$dir/kitten_tts_2_mini.onnx').existsSync(), isTrue);
      final freed = await KittenTTS.deleteModel(mini);
      expect(freed, files.values.fold<int>(0, (s, b) => s + b.length) - 200);
      expect(Directory(dir).existsSync(), isFalse);
      expect(
          await KittenTTS.modelsReady(model: mini, languages: ['fr']), isFalse);
      await expectLater(
        KittenTTS.preDownloadModels(model: nano, languages: ['ko']),
        throwsArgumentError,
      );
    }, skip: env == null ? skip : null);
  });
}
