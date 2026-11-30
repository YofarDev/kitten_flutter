import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_flutter/src/model_downloader.dart';
import 'package:kitten_flutter/src/tts_languages.dart';

Uint8List wheelOf(Map<String, String> files) {
  final archive = Archive();
  files.forEach((name, content) {
    archive.addFile(ArchiveFile.bytes(name, utf8.encode(content)));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

String shaOf(Uint8List bytes) => sha256.convert(bytes).toString();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ModelDownloader constants', () {
    test('the model revision is pinned and tied to the cache folder', () {
      expect(ModelDownloader.modelRevision,
          '0843ae614780b04e4260c91b601e374c4b81250d');
      expect(ModelDownloader.huggingFaceBase,
          endsWith('/resolve/${ModelDownloader.modelRevision}'));
      expect(ModelDownloader.modelDirName,
          endsWith(ModelDownloader.modelRevision.substring(0, 8)));
    });

    test('URLs point to the expected sources', () {
      expect(
          ModelDownloader.huggingFaceBase,
          'https://huggingface.co/KittenML/kitten-tts-2-nano/resolve/'
          '0843ae614780b04e4260c91b601e374c4b81250d');
      expect(
          ModelDownloader.defaultEspeakWheelUrl,
          startsWith('https://files.pythonhosted.org/packages/a8/26/'
              '258c0cd43b9bc1043301c5f61767d6a6c3b679df82790c9cb43a3277b865/'));
      expect(ModelDownloader.defaultEspeakWheelUrl,
          endsWith('espeakng_loader-0.2.4-py3-none-macosx_11_0_arm64.whl'));
      expect(ModelDownloader.defaultEspeakWheelSha256, hasLength(64));
    });

    test('languageFiles lists config, vocab, model and voices', () {
      expect(ModelDownloader.languageFiles(TTSLanguage.french), [
        'config.json',
        'vocab.json',
        'kitten_tts_2_nano_fr.onnx',
        'voices_fr.npz',
      ]);
    });
  });

  group('extractEspeakExtrasFromWheel', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('kitten_wheel_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    final wheel = wheelOf({
      'espeakng_loader/__init__.py': 'code',
      'espeakng_loader/espeak-ng-data/ru_dict': 'RU',
      'espeakng_loader/espeak-ng-data/lang/zle/ru': 'name Russian',
      'espeakng_loader/espeak-ng-data/fr_dict': 'FR',
    });

    test('extracts only the wanted files after verifying the checksum', () {
      ModelDownloader.extractEspeakExtrasFromWheel(
        wheel,
        '${tmp.path}/out',
        ['ru_dict', 'lang/zle/ru'],
        expectedSha256: shaOf(wheel),
      );
      expect(File('${tmp.path}/out/ru_dict').readAsStringSync(), 'RU');
      expect(File('${tmp.path}/out/lang/zle/ru').readAsStringSync(),
          'name Russian');
      expect(File('${tmp.path}/out/fr_dict').existsSync(), isFalse);
      expect(File('${tmp.path}/out/ru_dict.tmp').existsSync(), isFalse);
    });

    test('rejects a checksum mismatch and writes nothing', () {
      expect(
        () => ModelDownloader.extractEspeakExtrasFromWheel(
          wheel,
          '${tmp.path}/out',
          ['ru_dict'],
          expectedSha256: '0' * 64,
        ),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', contains('checksum'))),
      );
      expect(Directory('${tmp.path}/out').existsSync(), isFalse);
    });

    test('refuses a link entry and writes nothing', () {
      final archive = Archive()
        ..addFile(ArchiveFile.symlink(
            'espeakng_loader/espeak-ng-data/ru_dict', '/etc/passwd'));
      final bytes = Uint8List.fromList(ZipEncoder().encode(archive));
      expect(
        () => ModelDownloader.extractEspeakExtrasFromWheel(
          bytes,
          '${tmp.path}/out',
          ['ru_dict'],
          expectedSha256: shaOf(bytes),
        ),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', contains('link'))),
      );
      expect(Directory('${tmp.path}/out').existsSync(), isFalse);
    });

    test('rejects absolute and parent-relative wanted paths', () {
      for (final bad in ['../evil', '/abs/path', 'a/../../b', 'a//b', '']) {
        expect(
          () => ModelDownloader.extractEspeakExtrasFromWheel(
            wheel,
            '${tmp.path}/out',
            [bad],
            expectedSha256: shaOf(wheel),
          ),
          throwsArgumentError,
          reason: bad,
        );
      }
      expect(Directory('${tmp.path}/out').existsSync(), isFalse);
    });

    test('throws when the wheel lacks a wanted file', () {
      expect(
        () => ModelDownloader.extractEspeakExtrasFromWheel(
          wheel,
          '${tmp.path}/out',
          ['ru_dict', 'lang/zle/missing'],
          expectedSha256: shaOf(wheel),
        ),
        throwsFormatException,
      );
      expect(File('${tmp.path}/out/ru_dict').existsSync(), isFalse);
    });

    test('downloadEspeakExtras fetches, verifies and extracts a wheel',
        () async {
      HttpOverrides.global = null; // allow real loopback HTTP in this test
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) {
        req.response.add(wheel);
        req.response.close();
      });
      final downloader = ModelDownloader.instance;
      downloader.debugCacheDirOverride = tmp;
      downloader.espeakWheelUrl =
          'http://${server.address.host}:${server.port}/x.whl';
      downloader.espeakWheelSha256 = shaOf(wheel);
      try {
        expect(await downloader.espeakDataReady(TTSLanguage.russian), isFalse);
        Directory('${tmp.path}/espeak-ng-data').createSync();
        File('${tmp.path}/espeak-ng-data/phontab').writeAsStringSync('x');
        expect(await downloader.espeakDataReady(TTSLanguage.russian), isFalse);
        expect(await downloader.espeakDataReady(TTSLanguage.french), isTrue);

        await downloader.downloadEspeakExtras(TTSLanguage.russian);
        expect(await downloader.espeakDataReady(TTSLanguage.russian), isTrue);
        expect(File('${tmp.path}/espeak-ng-data/ru_dict').readAsStringSync(),
            'RU');
        expect(File('${tmp.path}/espeak-ng-data.wheel').existsSync(), isFalse);

        // wrong checksum: rejected, wheel removed
        downloader.espeakWheelSha256 = '1' * 64;
        File('${tmp.path}/espeak-ng-data/ru_dict').deleteSync();
        await expectLater(
          downloader.downloadEspeakExtras(TTSLanguage.russian),
          throwsA(isA<FormatException>()),
        );
        expect(File('${tmp.path}/espeak-ng-data.wheel').existsSync(), isFalse);
        expect(
            File('${tmp.path}/espeak-ng-data/ru_dict').existsSync(), isFalse);
      } finally {
        downloader.debugCacheDirOverride = null;
        downloader.espeakWheelUrl = ModelDownloader.defaultEspeakWheelUrl;
        downloader.espeakWheelSha256 = ModelDownloader.defaultEspeakWheelSha256;
        await server.close(force: true);
      }
    });

    test('languages other than Russian need no extras', () {
      expect(ModelDownloader.espeakExtraFiles(TTSLanguage.french), isEmpty);
      expect(ModelDownloader.espeakExtraFiles(TTSLanguage.russian),
          ['ru_dict', 'lang/zle/ru']);
    });
  });

  group('ensureEspeakData (bundled assets)', () {
    late Directory tmp;
    final downloader = ModelDownloader.instance;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('kitten_bundle_');
      downloader.debugCacheDirOverride = tmp;
    });
    tearDown(() {
      downloader.debugCacheDirOverride = null;
      downloader.espeakDataPathOverride = null;
      tmp.deleteSync(recursive: true);
    });

    test('copies the bundled data once and marks the version', () async {
      expect(await downloader.ensureEspeakData(), isTrue);
      final data = '${tmp.path}/espeak-ng-data';
      for (final f in ['phontab', 'phondata', 'phonindex', 'intonations']) {
        expect(File('$data/$f').existsSync(), isTrue, reason: f);
      }
      expect(File('$data/fr_dict').existsSync(), isTrue);
      expect(File('$data/lang/roa/fr').existsSync(), isTrue);
      expect(File('$data/ru_dict').existsSync(), isFalse);
      expect(File('$data/.bundled_version').readAsStringSync(),
          ModelDownloader.bundledEspeakDataVersion);
      expect(Directory('${tmp.path}/espeak-ng-data.partial').existsSync(),
          isFalse);

      // second call does not copy again
      File('$data/sentinel').writeAsStringSync('keep');
      expect(await downloader.ensureEspeakData(), isTrue);
      expect(File('$data/sentinel').existsSync(), isTrue);

      // a version bump refreshes the folder
      File('$data/.bundled_version').writeAsStringSync('old');
      expect(await downloader.ensureEspeakData(), isTrue);
      expect(File('$data/sentinel').existsSync(), isFalse);
      expect(File('$data/phontab').existsSync(), isTrue);
    });

    test('is a no-op with espeakDataPathOverride', () async {
      final custom = Directory('${tmp.path}/custom')..createSync();
      File('${custom.path}/phontab').writeAsStringSync('x');
      downloader.espeakDataPathOverride = custom.path;
      expect(await downloader.ensureEspeakData(), isTrue);
      expect(Directory('${tmp.path}/espeak-ng-data').existsSync(), isFalse);
    });
  });

  group('cache queries', () {
    late Directory tmp;
    final downloader = ModelDownloader.instance;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('kitten_cache_');
      downloader.debugCacheDirOverride = tmp;
    });
    tearDown(() {
      downloader.debugCacheDirOverride = null;
      downloader.espeakDataPathOverride = null;
      tmp.deleteSync(recursive: true);
    });

    test('nothing is ready on an empty cache', () async {
      expect(await downloader.languageFilesExist(TTSLanguage.french), isFalse);
      expect(await downloader.espeakDataExists(), isFalse);
      expect(await downloader.allFilesExist(TTSLanguage.french), isFalse);
    });

    test('allFilesExist needs model files and espeak data', () async {
      for (final f in ModelDownloader.languageFiles(TTSLanguage.french)) {
        File('${tmp.path}/$f').writeAsStringSync('x');
      }
      expect(await downloader.languageFilesExist(TTSLanguage.french), isTrue);
      expect(await downloader.languageFilesExist(TTSLanguage.german), isFalse);
      expect(await downloader.allFilesExist(TTSLanguage.french), isFalse);

      Directory('${tmp.path}/espeak-ng-data').createSync();
      File('${tmp.path}/espeak-ng-data/phontab').writeAsStringSync('x');
      expect(await downloader.allFilesExist(TTSLanguage.french), isTrue);
    });

    test('espeakDataPathOverride replaces the cached folder', () async {
      final custom = Directory('${tmp.path}/custom')..createSync();
      File('${custom.path}/phontab').writeAsStringSync('x');
      downloader.espeakDataPathOverride = custom.path;
      expect(await downloader.espeakDataPath, custom.path);
      expect(await downloader.espeakDataExists(), isTrue);
    });

    test('deleteLanguage removes model and voices only', () async {
      for (final f in ModelDownloader.languageFiles(TTSLanguage.french)) {
        File('${tmp.path}/$f').writeAsStringSync('x');
      }
      await downloader.deleteLanguage(TTSLanguage.french);
      expect(
          File('${tmp.path}/kitten_tts_2_nano_fr.onnx').existsSync(), isFalse);
      expect(File('${tmp.path}/voices_fr.npz').existsSync(), isFalse);
      expect(File('${tmp.path}/config.json').existsSync(), isTrue);
    });
  });

  group('downloads over loopback HTTP', () {
    late Directory tmp;
    late HttpServer server;
    final hits = <String, int>{};
    final downloader = ModelDownloader.instance;
    final wheel = wheelOf({
      'espeakng_loader/espeak-ng-data/ru_dict': 'RU',
      'espeakng_loader/espeak-ng-data/lang/zle/ru': 'name Russian',
    });
    final files = <String, List<int>>{};

    setUp(() async {
      HttpOverrides.global = null;
      tmp = Directory.systemTemp.createTempSync('kitten_dl_');
      hits.clear();
      files
        ..clear()
        ..addAll({
          '/config.json': utf8.encode('{"sample_rate": 24000}'),
          '/vocab.json': utf8.encode('{"a": 1}'),
          '/kitten_tts_2_nano_fr.onnx': List.filled(5000, 1),
          '/voices_fr.npz': List.filled(3000, 2),
          '/kitten_tts_2_nano_de.onnx': List.filled(4000, 3),
          '/voices_de.npz': List.filled(2000, 4),
          '/kitten_tts_2_nano_ru.onnx': List.filled(4000, 5),
          '/voices_ru.npz': List.filled(2000, 6),
          '/x.whl': wheel,
        });
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final path = req.uri.path;
        hits[path] = (hits[path] ?? 0) + 1;
        final body = files[path];
        if (body == null) {
          req.response.statusCode = 404;
          await req.response.close();
          return;
        }
        // slow enough for concurrent callers to overlap
        await Future<void>.delayed(const Duration(milliseconds: 80));
        req.response.add(body);
        await req.response.close();
      });
      downloader.debugCacheDirOverride = tmp;
      downloader.modelBaseUrl = 'http://127.0.0.1:${server.port}';
      downloader.espeakWheelUrl = 'http://127.0.0.1:${server.port}/x.whl';
      downloader.espeakWheelSha256 = shaOf(wheel);
    });

    tearDown(() async {
      downloader.debugCacheDirOverride = null;
      downloader.modelBaseUrl = ModelDownloader.huggingFaceBase;
      downloader.espeakWheelUrl = ModelDownloader.defaultEspeakWheelUrl;
      downloader.espeakWheelSha256 = ModelDownloader.defaultEspeakWheelSha256;
      await server.close(force: true);
      tmp.deleteSync(recursive: true);
    });

    List<String> leftovers() => [
          for (final e in tmp.listSync(recursive: true))
            if (e.path.endsWith('.tmp') || e.path.endsWith('.wheel')) e.path,
        ];

    test('concurrent downloads of two languages share config and vocab',
        () async {
      await Future.wait([
        downloader.downloadLanguage(TTSLanguage.french),
        downloader.downloadLanguage(TTSLanguage.german),
        downloader.downloadLanguage(TTSLanguage.french),
      ]);
      expect(hits['/config.json'], 1);
      expect(hits['/vocab.json'], 1);
      expect(hits['/kitten_tts_2_nano_fr.onnx'], 1);
      expect(File('${tmp.path}/config.json').readAsStringSync(),
          '{"sample_rate": 24000}');
      expect(File('${tmp.path}/kitten_tts_2_nano_fr.onnx').lengthSync(), 5000);
      expect(File('${tmp.path}/voices_de.npz').lengthSync(), 2000);
      expect(leftovers(), isEmpty);
    });

    test('concurrent Russian extras download the wheel once', () async {
      Directory('${tmp.path}/espeak-ng-data').createSync();
      File('${tmp.path}/espeak-ng-data/phontab').writeAsStringSync('x');
      await Future.wait([
        downloader.downloadEspeakExtras(TTSLanguage.russian),
        downloader.downloadEspeakExtras(TTSLanguage.russian),
      ]);
      expect(hits['/x.whl'], 1);
      expect(
          File('${tmp.path}/espeak-ng-data/ru_dict').readAsStringSync(), 'RU');
      expect(leftovers(), isEmpty);
    });

    test('concurrent ensureEspeakData calls copy once and both succeed',
        () async {
      final results = await Future.wait(
          [downloader.ensureEspeakData(), downloader.ensureEspeakData()]);
      expect(results, [true, true]);
      expect(File('${tmp.path}/espeak-ng-data/phontab').existsSync(), isTrue);
      expect(Directory('${tmp.path}/espeak-ng-data.partial').existsSync(),
          isFalse);
    });

    test(
        'a progress callback capturing a ReceivePort does not break the '
        'isolate extraction', () async {
      Directory('${tmp.path}/espeak-ng-data').createSync();
      File('${tmp.path}/espeak-ng-data/phontab').writeAsStringSync('x');
      final port = ReceivePort();
      final seen = <Object?>[];
      final sub = port.listen(seen.add);
      try {
        // The closures capture `port`, which cannot be sent to an isolate.
        await downloader.downloadLanguage(
          TTSLanguage.russian,
          onProgress: (done, total, file, p) =>
              port.sendPort.send('$file:$done/$total'),
        );
        expect(File('${tmp.path}/espeak-ng-data/ru_dict').existsSync(), isTrue);
        File('${tmp.path}/espeak-ng-data/ru_dict').deleteSync();
        await downloader.downloadEspeakExtras(
          TTSLanguage.russian,
          onFileProgress: (p) => port.sendPort.send(p),
        );
      } finally {
        await sub.cancel();
        port.close();
      }
      expect(seen, isNotEmpty);
      expect(File('${tmp.path}/espeak-ng-data/ru_dict').existsSync(), isTrue);
    });

    test('a truncated download is rejected and leaves nothing behind',
        () async {
      await server.close(force: true);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      downloader.modelBaseUrl = 'http://127.0.0.1:${server.port}';
      server.listen((req) async {
        req.response.contentLength = 1000;
        final socket = await req.response.detachSocket();
        socket.add(List.filled(400, 9));
        await socket.flush();
        socket.destroy();
      });
      await expectLater(
        downloader.downloadLanguage(TTSLanguage.french),
        throwsA(anything),
      );
      expect(File('${tmp.path}/config.json').existsSync(), isFalse);
      expect(leftovers(), isEmpty);
    });

    test('a complete download matching its length header is accepted',
        () async {
      await downloader.downloadLanguage(TTSLanguage.french);
      expect(File('${tmp.path}/voices_fr.npz').lengthSync(), 3000);
    });
  });
}
