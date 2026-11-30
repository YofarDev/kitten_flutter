import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_flutter/src/kitten_tts.dart';
import 'package:kitten_flutter/src/model_downloader.dart';
import 'package:kitten_flutter/src/phonemizer/espeak_g2p.dart';
import 'package:kitten_flutter/src/tts_languages.dart';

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

Uint8List _voicesNpz() {
  final archive = Archive()
    ..addFile(ArchiveFile.bytes(
        'bella.npy', _npy(List.filled(2 * 256, 0.5), [2, 256])));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

const String _config = '{"sample_rate": 24000}';
const String _vocab = '{"\$": 0, "a": 1, "…": 10}';

/// Fake `flutter_onnxruntime` platform side.
class _FakeOrt {
  _FakeOrt() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('flutter_onnxruntime'), _handle);
  }

  final Set<String> openSessions = {};
  final Set<String> liveValues = {};
  int _ids = 0;
  int createValueCalls = 0;
  int failCreateValueOnCall = -1;
  Completer<void>? sessionGate;
  final Completer<void> sessionRequested = Completer<void>();

  void dispose() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('flutter_onnxruntime'), null);
  }

  Future<Object?> _handle(MethodCall call) async {
    switch (call.method) {
      case 'createSession':
        if (!sessionRequested.isCompleted) sessionRequested.complete();
        await sessionGate?.future;
        final id = 's${_ids++}';
        openSessions.add(id);
        return {'sessionId': id, 'inputNames': [], 'outputNames': []};
      case 'closeSession':
        openSessions.remove((call.arguments as Map)['sessionId']);
        return null;
      case 'createOrtValue':
        createValueCalls++;
        if (createValueCalls == failCreateValueOnCall) {
          throw PlatformException(code: 'boom');
        }
        final id = 'v${_ids++}';
        liveValues.add(id);
        return {
          'valueId': id,
          'dataType': 'float32',
          'shape': (call.arguments as Map)['shape'],
        };
      case 'releaseOrtValue':
        liveValues.remove((call.arguments as Map)['valueId']);
        return null;
    }
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = EspeakTestEnv.resolve();
  final skip = env == null ? EspeakTestEnv.skipMessage : null;
  const lang = TTSLanguage.english;

  late Directory tmp;
  late _FakeOrt ort;
  late KittenTTS tts;
  final downloader = ModelDownloader.instance;

  void writeCache({String config = _config}) {
    File('${tmp.path}/config.json').writeAsStringSync(config);
    File('${tmp.path}/vocab.json').writeAsStringSync(_vocab);
    File('${tmp.path}/${lang.modelFile}').writeAsBytesSync([1, 2, 3]);
    File('${tmp.path}/${lang.voicesFile}').writeAsBytesSync(_voicesNpz());
  }

  setUp(() {
    HttpOverrides.global = null;
    tmp = Directory.systemTemp.createTempSync('kitten_engine_');
    downloader.debugCacheDirOverride = tmp;
    ort = _FakeOrt();
    tts = KittenTTS()..debugEspeakLibraryPath = env?.libraryPath;
  });

  tearDown(() {
    tts.dispose();
    ort.dispose();
    downloader.debugCacheDirOverride = null;
    downloader.espeakDataPathOverride = null;
    downloader.modelBaseUrl = ModelDownloader.huggingFaceBase;
    tmp.deleteSync(recursive: true);
  });

  /// Serves [files] (path -> bytes) on loopback and returns the server.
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
    downloader.modelBaseUrl = 'http://127.0.0.1:${server.port}';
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
      writeCache();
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
      writeCache();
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
  });

  group('corrupt cache handling', () {
    test('a corrupt config.json is replaced, not fatal', () async {
      writeCache(config: '{not json');
      final server = await serve({'/config.json': utf8.encode(_config)});
      addTearDown(() => server.close(force: true));
      await tts.initialize(language: 'en', espeakDataPath: env!.dataPath);
      expect(tts.isInitialized, isTrue);
      expect(File('${tmp.path}/config.json').readAsStringSync(), _config);
      expect(File('${tmp.path}/${lang.modelFile}').existsSync(), isTrue);
    }, skip: skip);

    test(
        'still corrupt after the retry: the original error surfaces and '
        'good files survive', () async {
      writeCache(config: '{not json');
      final server = await serve({'/config.json': utf8.encode('{still bad')});
      addTearDown(() => server.close(force: true));
      await expectLater(
        tts.initialize(language: 'en', espeakDataPath: env!.dataPath),
        throwsA(isA<FormatException>()),
      );
      expect(File('${tmp.path}/${lang.modelFile}').existsSync(), isTrue);
      expect(File('${tmp.path}/vocab.json').existsSync(), isTrue);
    }, skip: skip);

    test('an unrelated failure (espeak) deletes nothing', () async {
      writeCache();
      tts.debugEspeakLibraryPath = '/nonexistent/libespeak-ng.dylib';
      await expectLater(
        tts.initialize(language: 'en', espeakDataPath: env!.dataPath),
        throwsA(anything),
      );
      for (final f in ModelDownloader.languageFiles(lang)) {
        expect(File('${tmp.path}/$f').existsSync(), isTrue, reason: f);
      }
      expect(ort.openSessions, isEmpty, reason: 'session closed on failure');
    }, skip: skip);
  });
}
