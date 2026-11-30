import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_tts_flutter/src/model_downloader.dart';
import 'package:kitten_tts_flutter/src/tts_languages.dart';

Uint8List tarOf(Map<String, String> files) {
  final archive = Archive();
  files.forEach((name, content) {
    archive.addFile(ArchiveFile.bytes(name, content.codeUnits));
  });
  return Uint8List.fromList(TarEncoder().encode(archive));
}

void main() {
  group('ModelDownloader constants', () {
    test('cache folder is versioned', () {
      expect(ModelDownloader.modelDirName, 'kitten_models_v1');
    });

    test('URLs point to the expected sources', () {
      expect(ModelDownloader.huggingFaceBase,
          'https://huggingface.co/KittenML/kitten-tts-2-nano/resolve/main');
      expect(ModelDownloader.defaultEspeakDataUrl,
          endsWith('/tts-models/espeak-ng-data.tar.bz2'));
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

  group('extractEspeakDataTar', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('kitten_espeak_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('strips the espeak-ng-data/ prefix', () {
      ModelDownloader.extractEspeakDataTar(
        tarOf({
          'espeak-ng-data/phontab': 'a',
          'espeak-ng-data/lang/roa/fr': 'fr',
          'espeak-ng-data/fr_dict': 'dict',
        }),
        '${tmp.path}/out',
      );
      expect(File('${tmp.path}/out/phontab').readAsStringSync(), 'a');
      expect(File('${tmp.path}/out/lang/roa/fr').readAsStringSync(), 'fr');
      expect(File('${tmp.path}/out/fr_dict').existsSync(), isTrue);
    });

    test('handles ./ prefixes and flat archives', () {
      ModelDownloader.extractEspeakDataTar(
        tarOf({'./data/phontab': 'x', './data/en_dict': 'y', 'other.txt': 'z'}),
        '${tmp.path}/a',
      );
      expect(File('${tmp.path}/a/phontab').existsSync(), isTrue);
      expect(File('${tmp.path}/a/en_dict').existsSync(), isTrue);
      expect(File('${tmp.path}/a/other.txt').existsSync(), isFalse);

      ModelDownloader.extractEspeakDataTar(
        tarOf({'phontab': 'x', 'phondata': 'y'}),
        '${tmp.path}/b',
      );
      expect(File('${tmp.path}/b/phondata').existsSync(), isTrue);
    });

    test('throws when there is no phontab', () {
      expect(
        () => ModelDownloader.extractEspeakDataTar(
          tarOf({'espeak-ng-data/en_dict': 'y'}),
          '${tmp.path}/c',
        ),
        throwsFormatException,
      );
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
}
