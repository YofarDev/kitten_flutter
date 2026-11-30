import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_flutter/src/model_downloader.dart';
import 'package:kitten_flutter/src/tts_languages.dart';
import 'package:kitten_flutter/src/tts_model.dart';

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
    test('base URLs are pinned to the model revision', () {
      expect(
          ModelDownloader.defaultBaseUrl(TTSModel.nano),
          'https://huggingface.co/KittenML/kitten-tts-2-nano/resolve/'
          '0843ae614780b04e4260c91b601e374c4b81250d');
      expect(ModelDownloader.defaultBaseUrl(TTSModel.mini),
          endsWith('/kitten-tts-2-mini/resolve/${TTSModel.mini.revision}'));
      expect(ModelDownloader.instance.baseUrlFor(TTSModel.pico),
          ModelDownloader.defaultBaseUrl(TTSModel.pico));
    });

    test('the base URL can be overridden per model size', () {
      final d = ModelDownloader.instance;
      d.modelBaseUrls[TTSModelSize.mini] = 'https://mirror.example/mini';
      try {
        expect(d.baseUrlFor(TTSModel.mini), 'https://mirror.example/mini');
        expect(
            d.baseUrlFor(const TTSModel(TTSModelSize.mini, TTSPrecision.int4)),
            'https://mirror.example/mini');
        expect(d.baseUrlFor(TTSModel.nano),
            ModelDownloader.defaultBaseUrl(TTSModel.nano));
      } finally {
        d.modelBaseUrls.clear();
      }
    });

    test('espeak wheel URL points to the expected source', () {
      expect(
          ModelDownloader.defaultEspeakWheelUrl,
          startsWith('https://files.pythonhosted.org/packages/a8/26/'
              '258c0cd43b9bc1043301c5f61767d6a6c3b679df82790c9cb43a3277b865/'));
      expect(ModelDownloader.defaultEspeakWheelUrl,
          endsWith('espeakng_loader-0.2.4-py3-none-macosx_11_0_arm64.whl'));
      expect(ModelDownloader.defaultEspeakWheelSha256, hasLength(64));
    });

    test('cache folders are per size and tied to the revision', () {
      expect(TTSModel.pico.cacheDirName, 'kitten-tts-2-pico_a5632dea');
      expect(TTSModel.mini.cacheDirName, 'kitten-tts-2-mini_8e89ae2a');
      expect(ModelDownloader.cacheRootDirName, 'kitten_tts');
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
    const nano = TTSModel.nano;
    const nanoInt4 = TTSModel(TTSModelSize.nano, TTSPrecision.int4);
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('kitten_cache_');
      downloader.debugCacheDirOverride = tmp;
    });
    tearDown(() {
      downloader.debugCacheDirOverride = null;
      downloader.espeakDataPathOverride = null;
      tmp.deleteSync(recursive: true);
    });

    Future<void> write(TTSModel model, List<String> names,
        [int bytes = 10]) async {
      final dir = await downloader.modelDir(model);
      for (final n in names) {
        File('${dir.path}/$n').writeAsBytesSync(List.filled(bytes, 1));
      }
    }

    test('nothing is ready on an empty cache', () async {
      expect(await downloader.languageFilesExist(nano, 'fr'), isFalse);
      expect(await downloader.espeakDataExists(), isFalse);
      expect(await downloader.allFilesExist(nano, 'fr'), isFalse);
    });

    test('files live in one folder per size, espeak data beside them',
        () async {
      await write(nano, nano.filesFor('fr'));
      final dir = '${tmp.path}/kitten-tts-2-nano_0843ae61';
      for (final f in nano.filesFor('fr')) {
        expect(File('$dir/$f').existsSync(), isTrue, reason: f);
      }
      expect(
          await downloader.filePath(nano, 'config.json'), '$dir/config.json');
      expect(await downloader.espeakDataPath, '${tmp.path}/espeak-ng-data');
    });

    test('allFilesExist needs model files and espeak data', () async {
      await write(nano, nano.filesFor('fr'));
      expect(await downloader.languageFilesExist(nano, 'fr'), isTrue);
      expect(await downloader.languageFilesExist(nano, 'de'), isFalse);
      expect(await downloader.languageFilesExist(nanoInt4, 'fr'), isFalse);
      expect(await downloader.allFilesExist(nano, 'fr'), isFalse);

      Directory('${tmp.path}/espeak-ng-data').createSync();
      File('${tmp.path}/espeak-ng-data/phontab').writeAsStringSync('x');
      expect(await downloader.allFilesExist(nano, 'fr'), isTrue);
    });

    test('espeakDataPathOverride replaces the cached folder', () async {
      final custom = Directory('${tmp.path}/custom')..createSync();
      File('${custom.path}/phontab').writeAsStringSync('x');
      downloader.espeakDataPathOverride = custom.path;
      expect(await downloader.espeakDataPath, custom.path);
      expect(await downloader.espeakDataExists(), isTrue);
    });

    test('legacy kitten_models_v1_* folders are deleted, others kept',
        () async {
      Directory('${tmp.path}/kitten_models_v1_0843ae61').createSync();
      File('${tmp.path}/kitten_models_v1_0843ae61/x.onnx')
          .writeAsStringSync('x');
      Directory('${tmp.path}/kitten_models_v1_deadbeef').createSync();
      Directory('${tmp.path}/kitten_tts').createSync();
      File('${tmp.path}/kitten_models_v1.txt').writeAsStringSync('keep');
      expect(await downloader.deleteLegacyCache(tmp), 2);
      expect(Directory('${tmp.path}/kitten_models_v1_0843ae61').existsSync(),
          isFalse);
      expect(Directory('${tmp.path}/kitten_models_v1_deadbeef').existsSync(),
          isFalse);
      expect(Directory('${tmp.path}/kitten_tts').existsSync(), isTrue);
      expect(File('${tmp.path}/kitten_models_v1.txt').existsSync(), isTrue);
      expect(await downloader.deleteLegacyCache(tmp), 0);
      expect(
          await downloader.deleteLegacyCache(Directory('${tmp.path}/none')), 0);
    });

    test('deleteModel keeps shared files while the other precision needs them',
        () async {
      await write(nano, nano.filesFor('fr'), 100);
      await write(nanoInt4, [nanoInt4.modelFile('fr')], 40);
      final dir = '${tmp.path}/${nano.cacheDirName}';
      // only the int8 onnx goes: voices and config are needed by int4
      expect(await downloader.cachedBytes(model: nano), 100);
      expect(await downloader.deleteModel(nano), 100);
      expect(File('$dir/${nano.modelFile('fr')}').existsSync(), isFalse);
      expect(File('$dir/voices_fr.npz').existsSync(), isTrue);
      expect(File('$dir/config.json').existsSync(), isTrue);
      expect(File('$dir/${nanoInt4.modelFile('fr')}').existsSync(), isTrue);
      // deleting the last precision empties and removes the folder
      expect(await downloader.deleteModel(nanoInt4), 40 + 100 * 3);
      expect(Directory(dir).existsSync(), isFalse);
      expect(await downloader.deleteModel(nano), 0);
    });

    test('deleteModel with languages removes only those', () async {
      await write(nano, [
        ...nano.filesFor('fr'),
        nano.modelFile('de'),
        nano.voicesFile('de')
      ]);
      final dir = '${tmp.path}/${nano.cacheDirName}';
      await downloader.deleteModel(nano, languages: ['de']);
      expect(File('$dir/${nano.modelFile('de')}').existsSync(), isFalse);
      expect(File('$dir/${nano.voicesFile('de')}').existsSync(), isFalse);
      expect(File('$dir/${nano.modelFile('fr')}').existsSync(), isTrue);
      expect(File('$dir/config.json').existsSync(), isTrue);
    });

    test('mini: the shared onnx goes with its last language', () async {
      const mini = TTSModel.mini;
      await write(mini, [
        'config.json',
        'vocab.json',
        mini.modelFile('fr'),
        mini.voicesFile('fr'),
        mini.voicesFile('ko'),
      ]);
      final dir = '${tmp.path}/${mini.cacheDirName}';
      await downloader.deleteModel(mini, languages: ['fr']);
      expect(File('$dir/${mini.voicesFile('fr')}').existsSync(), isFalse);
      expect(File('$dir/${mini.modelFile('fr')}').existsSync(), isTrue);
      await downloader.deleteModel(mini, languages: ['ko']);
      expect(Directory(dir).existsSync(), isFalse);
    });

    test('mini: int8 and int4 share the voice packs', () async {
      const mini = TTSModel.mini;
      const miniInt4 = TTSModel(TTSModelSize.mini, TTSPrecision.int4);
      await write(mini, [
        'config.json',
        'vocab.json',
        mini.modelFile('fr'),
        miniInt4.modelFile('fr'),
        mini.voicesFile('fr'),
      ]);
      final dir = '${tmp.path}/${mini.cacheDirName}';
      await downloader.deleteModel(mini);
      expect(File('$dir/${mini.modelFile('fr')}').existsSync(), isFalse);
      expect(File('$dir/${mini.voicesFile('fr')}').existsSync(), isTrue);
      expect(File('$dir/${miniInt4.modelFile('fr')}').existsSync(), isTrue);
      await downloader.deleteModel(miniInt4);
      expect(Directory(dir).existsSync(), isFalse);
    });

    test('cachedBytes without a model is the whole cache', () async {
      await write(nano, ['config.json'], 7);
      File('${tmp.path}/espeak-ng-data').createSync();
      expect(await downloader.cachedBytes(), 7);
    });
  });

  group('downloads over loopback HTTP', () {
    late Directory tmp;
    late HttpServer server;
    final hits = <String, int>{};
    final downloader = ModelDownloader.instance;
    const nano = TTSModel.nano;
    const mini = TTSModel.mini;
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
          '/kitten_tts_2_mini.onnx': List.filled(6000, 7),
          '/voices_ko.npz': List.filled(1000, 8),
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
      downloader.verifyChecksums = false; // fake bytes
      final base = 'http://127.0.0.1:${server.port}';
      downloader.modelBaseUrls[TTSModelSize.nano] = base;
      downloader.modelBaseUrls[TTSModelSize.mini] = base;
      downloader.espeakWheelUrl = '$base/x.whl';
      downloader.espeakWheelSha256 = shaOf(wheel);
    });

    tearDown(() async {
      downloader.debugCacheDirOverride = null;
      downloader.verifyChecksums = true;
      downloader.modelBaseUrls.clear();
      downloader.espeakWheelUrl = ModelDownloader.defaultEspeakWheelUrl;
      downloader.espeakWheelSha256 = ModelDownloader.defaultEspeakWheelSha256;
      await server.close(force: true);
      tmp.deleteSync(recursive: true);
    });

    List<String> leftovers() => [
          for (final e in tmp.listSync(recursive: true))
            if (e.path.endsWith('.tmp') || e.path.endsWith('.wheel')) e.path,
        ];
    String nanoDir() => '${tmp.path}/${nano.cacheDirName}';

    test('concurrent downloads of two languages share config and vocab',
        () async {
      await Future.wait([
        downloader.downloadLanguage(nano, 'fr'),
        downloader.downloadLanguage(nano, 'de'),
        downloader.downloadLanguage(nano, 'fr'),
      ]);
      expect(hits['/config.json'], 1);
      expect(hits['/vocab.json'], 1);
      expect(hits['/kitten_tts_2_nano_fr.onnx'], 1);
      expect(File('${nanoDir()}/config.json').readAsStringSync(),
          '{"sample_rate": 24000}');
      expect(File('${nanoDir()}/kitten_tts_2_nano_fr.onnx').lengthSync(), 5000);
      expect(File('${nanoDir()}/voices_de.npz').lengthSync(), 2000);
      expect(leftovers(), isEmpty);
    });

    test('downloadModel: shared files once, per-language packs each', () async {
      files['/voices_fr.npz'] = List.filled(900, 9);
      final seen = <String>[];
      await downloader.downloadModel(
        mini,
        ['fr', 'ko'],
        onProgress: (done, total, file, p) {
          if (p == 1.0) seen.add('$done/$total');
        },
      );
      expect(hits['/kitten_tts_2_mini.onnx'], 1);
      expect(hits['/config.json'], 1);
      final dir = '${tmp.path}/${mini.cacheDirName}';
      expect(File('$dir/kitten_tts_2_mini.onnx').lengthSync(), 6000);
      expect(File('$dir/voices_fr.npz').lengthSync(), 900);
      expect(File('$dir/voices_ko.npz').lengthSync(), 1000);
      expect(seen.last, '5/5'); // config, vocab, onnx, 2 voice packs
      // a second call downloads nothing
      hits.clear();
      await downloader.downloadModel(mini, ['fr', 'ko']);
      expect(hits, isEmpty);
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
          nano,
          'ru',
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
      downloader.modelBaseUrls[TTSModelSize.nano] =
          'http://127.0.0.1:${server.port}';
      server.listen((req) async {
        req.response.contentLength = 1000;
        final socket = await req.response.detachSocket();
        socket.add(List.filled(400, 9));
        await socket.flush();
        socket.destroy();
      });
      await expectLater(
        downloader.downloadLanguage(nano, 'fr'),
        throwsA(anything),
      );
      expect(File('${nanoDir()}/config.json').existsSync(), isFalse);
      expect(leftovers(), isEmpty);
    });

    test('a complete download matching its length header is accepted',
        () async {
      await downloader.downloadLanguage(nano, 'fr');
      expect(File('${nanoDir()}/voices_fr.npz').lengthSync(), 3000);
    });

    group('sha256 verification', () {
      setUp(() => downloader.verifyChecksums = true);

      test('a mismatching file is deleted and reported', () async {
        // config.json is the real file of the pinned revision ...
        files['/config.json'] =
            File('test/fixtures/catalog/config_nano.json').readAsBytesSync();
        files['/vocab.json'] =
            File('test/fixtures/frontend/vocab.json').readAsBytesSync();
        // ... the ONNX model is not.
        await expectLater(
          downloader.downloadLanguage(nano, 'fr'),
          throwsA(isA<FormatException>()
              .having((e) => e.message, 'message', contains('checksum'))),
        );
        // verified files stay, the bad one is gone, no temporary leftovers
        expect(File('${nanoDir()}/config.json').existsSync(), isTrue);
        expect(File('${nanoDir()}/vocab.json').existsSync(), isTrue);
        expect(File('${nanoDir()}/kitten_tts_2_nano_fr.onnx').existsSync(),
            isFalse);
        expect(leftovers(), isEmpty);
      });

      test('a wrong config.json is rejected before anything is kept', () async {
        await expectLater(
          downloader.downloadLanguage(nano, 'fr'),
          throwsA(isA<FormatException>()),
        );
        expect(File('${nanoDir()}/config.json').existsSync(), isFalse);
        expect(leftovers(), isEmpty);
      });

      test('the catalog hashes of the small files equal the fixtures', () {
        expect(
            TTSModel.nano.fileSha256('config.json'),
            shaOf(File('test/fixtures/catalog/config_nano.json')
                .readAsBytesSync()));
        expect(TTSModel.nano.fileSha256('vocab.json'),
            shaOf(File('test/fixtures/frontend/vocab.json').readAsBytesSync()));
        expect(
            TTSModel.mini.fileSha256('vocab.json'),
            shaOf(File('test/fixtures/frontend/vocab_v2.json')
                .readAsBytesSync()));
      });
    });
  });
}
