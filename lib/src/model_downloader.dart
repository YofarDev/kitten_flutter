import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show AssetManifest, rootBundle;
import 'package:path_provider/path_provider.dart';

import 'tts_languages.dart';

/// Callback for reporting download progress.
///
/// [completed] is the number of files already downloaded,
/// [total] is the total number of files to download,
/// [file] is the filename currently being downloaded,
/// and [fileProgress] is the progress of the current file (0.0–1.0).
typedef DownloadProgressCallback = void Function(
  int completed,
  int total,
  String file,
  double fileProgress,
);

/// Singleton that manages downloading and caching of KittenTTS 2 nano model
/// files and of the espeak-ng data folder.
///
/// Models are fetched **per language** from Hugging Face and stored in the
/// application support directory under a versioned `kitten_models_v1` folder:
///
/// ```text
/// kitten_models_v1/
///   config.json, vocab.json            (shared)
///   kitten_tts_2_nano_<lang>.onnx      (int8, ~17 MB per language)
///   voices_<lang>.npz                  (voice pack)
///   espeak-ng-data/                    (phoneme data, shared, ~25 MB extracted)
/// ```
///
/// Example:
/// ```dart
/// await ModelDownloader.instance.downloadLanguage(
///   TTSLanguage.french,
///   onProgress: (done, total, file, p) => print('$file ${(p * 100).round()}%'),
/// );
/// ```
class ModelDownloader {
  ModelDownloader._();

  /// The shared instance.
  static final ModelDownloader instance = ModelDownloader._();

  /// Hugging Face base URL of the KittenTTS 2 nano repository.
  static const String huggingFaceBase =
      'https://huggingface.co/KittenML/kitten-tts-2-nano/resolve/main';

  /// Default location of the espeak-ng 1.52 data folder (tarball, bzip2).
  ///
  /// It is the archive published in the sherpa-onnx `tts-models` release
  /// (~6.9 MB). Override per instance with [espeakDataUrl], or skip the
  /// download altogether with [espeakDataPathOverride].
  static const String defaultEspeakDataUrl =
      'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/espeak-ng-data.tar.bz2';

  /// Name of the cache folder. Versioned so a model bump never reuses stale files.
  static const String modelDirName = 'kitten_models_v1';

  /// Name of the extracted espeak-ng data folder inside the cache.
  static const String espeakDataDirName = 'espeak-ng-data';

  /// Default Flutter asset folder checked for bundled models.
  static const String defaultAssetDir = 'assets/kitten_tts';

  static const Duration _connectTimeout = Duration(seconds: 15);
  static const Duration _sendTimeout = Duration(seconds: 15);
  static const Duration _receiveTimeout = Duration(minutes: 5);

  /// URL the espeak-ng data tarball is downloaded from.
  String espeakDataUrl = defaultEspeakDataUrl;

  /// When set, this already-extracted espeak-ng data folder is used and
  /// nothing is downloaded for it. It must contain `phontab`.
  String? espeakDataPathOverride;

  /// Overrides the cache location (for tests).
  @visibleForTesting
  Directory? debugCacheDirOverride;

  Directory? _cachedModelDir;

  Future<Directory> get _modelDir async {
    if (debugCacheDirOverride != null) {
      final dir = debugCacheDirOverride!;
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return dir;
    }
    if (_cachedModelDir != null) return _cachedModelDir!;
    final appDir = await getApplicationSupportDirectory();
    final dir = Directory('${appDir.path}/$modelDirName');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    _cachedModelDir = dir;
    return dir;
  }

  /// File names (relative to the cache) needed to run [language], without the
  /// espeak-ng data folder.
  static List<String> languageFiles(TTSLanguage language) => [
        'config.json',
        'vocab.json',
        language.modelFile,
        language.voicesFile,
      ];

  /// Returns `true` when the model files of [language] are in the cache.
  Future<bool> languageFilesExist(TTSLanguage language) async {
    final dir = await _modelDir;
    for (final relative in languageFiles(language)) {
      if (!File('${dir.path}/$relative').existsSync()) return false;
    }
    return true;
  }

  /// Returns `true` when an espeak-ng data folder (containing `phontab`) is
  /// available, either the [espeakDataPathOverride] or the cached one.
  Future<bool> espeakDataExists() async {
    final path = await espeakDataPath;
    return File('$path/phontab').existsSync();
  }

  /// Returns `true` when everything needed for [language] is cached.
  Future<bool> allFilesExist(TTSLanguage language) async =>
      await languageFilesExist(language) && await espeakDataExists();

  /// Returns `true` when the bundled Flutter assets contain the model of
  /// [language] under [assetDir] (checked through the asset manifest).
  static Future<bool> assetsExist(
    TTSLanguage language, {
    String assetDir = defaultAssetDir,
  }) async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final assets = manifest.listAssets().toSet();
      return languageFiles(language)
          .every((f) => assets.contains('$assetDir/$f'));
    } catch (_) {
      return false;
    }
  }

  /// Copies the bundled assets of [language] (and the espeak-ng data, when
  /// bundled under `<assetDir>/espeak-ng-data/`) into the cache. Existing
  /// files are kept.
  Future<void> copyBundledAssets(
    TTSLanguage language, {
    String assetDir = defaultAssetDir,
  }) async {
    final dir = await _modelDir;
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final available = manifest.listAssets();
    final dataPrefix = '$assetDir/$espeakDataDirName/';
    final wanted = <String, String>{
      for (final f in languageFiles(language)) '$assetDir/$f': f,
      for (final a in available.where((a) => a.startsWith(dataPrefix)))
        a: '$espeakDataDirName/${a.substring(dataPrefix.length)}',
    };
    for (final entry in wanted.entries) {
      final dest = File('${dir.path}/${entry.value}');
      if (dest.existsSync()) continue;
      if (!available.contains(entry.key)) continue;
      dest.parent.createSync(recursive: true);
      final data = await rootBundle.load(entry.key);
      final tmp = File('${dest.path}.tmp');
      await tmp.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      await tmp.rename(dest.path);
    }
  }

  Dio _newDio() => Dio(
        BaseOptions(
          connectTimeout: _connectTimeout,
          sendTimeout: _sendTimeout,
          receiveTimeout: _receiveTimeout,
        ),
      );

  Future<void> _downloadFile(
    Dio dio,
    String url,
    File dest,
    CancelToken? cancelToken,
    void Function(double progress) onFileProgress,
  ) async {
    dest.parent.createSync(recursive: true);
    final tmp = File('${dest.path}.tmp');
    try {
      await dio.download(
        url,
        tmp.path,
        cancelToken: cancelToken,
        onReceiveProgress: (received, total) =>
            onFileProgress(total > 0 ? received / total : 0.0),
      );
      if (!tmp.existsSync() || tmp.lengthSync() == 0) {
        throw FileSystemException('Downloaded file is empty', dest.path);
      }
      await tmp.rename(dest.path);
    } catch (_) {
      if (tmp.existsSync()) tmp.deleteSync();
      rethrow;
    }
  }

  /// Downloads every missing file needed by [language]: `config.json`,
  /// `vocab.json`, the ONNX model, the voice pack and (unless present or
  /// overridden) the espeak-ng data, which is extracted after download.
  ///
  /// Files already in the cache are skipped. [onProgress] reports per-file and
  /// overall progress; [cancelToken] cancels the download.
  Future<void> downloadLanguage(
    TTSLanguage language, {
    DownloadProgressCallback? onProgress,
    CancelToken? cancelToken,
  }) async {
    final dir = await _modelDir;
    final dio = _newDio();
    final files = languageFiles(language);
    final needsEspeak = !await espeakDataExists();
    final total = files.length + 1; // +1: the espeak-ng data
    var completed = 0;

    for (final relative in files) {
      final file = File('${dir.path}/$relative');
      if (file.existsSync()) {
        completed++;
        continue;
      }
      await _downloadFile(
        dio,
        '$huggingFaceBase/$relative',
        file,
        cancelToken,
        (p) => onProgress?.call(completed, total, relative, p),
      );
      completed++;
      onProgress?.call(completed, total, relative, 1.0);
    }

    if (needsEspeak) {
      await downloadEspeakData(
        dio: dio,
        cancelToken: cancelToken,
        onFileProgress: (p) =>
            onProgress?.call(completed, total, espeakDataDirName, p),
      );
    }
    completed++;
    onProgress?.call(completed, total, espeakDataDirName, 1.0);
  }

  /// Downloads [espeakDataUrl] and extracts it into the cache.
  Future<void> downloadEspeakData({
    Dio? dio,
    CancelToken? cancelToken,
    void Function(double progress)? onFileProgress,
  }) async {
    final dir = await _modelDir;
    final client = dio ?? _newDio();
    final tarball = File('${dir.path}/$espeakDataDirName.tar.bz2');
    await _downloadFile(
      client,
      espeakDataUrl,
      tarball,
      cancelToken,
      (p) => onFileProgress?.call(p),
    );
    final partial = '${dir.path}/$espeakDataDirName.partial';
    final target = '${dir.path}/$espeakDataDirName';
    try {
      if (Directory(partial).existsSync()) {
        Directory(partial).deleteSync(recursive: true);
      }
      final tarPath = tarball.path;
      await Isolate.run(() {
        final tar = BZip2Decoder().decodeBytes(File(tarPath).readAsBytesSync());
        extractEspeakDataTar(Uint8List.fromList(tar), partial);
      });
      if (Directory(target).existsSync()) {
        Directory(target).deleteSync(recursive: true);
      }
      await Directory(partial).rename(target);
    } finally {
      if (Directory(partial).existsSync()) {
        Directory(partial).deleteSync(recursive: true);
      }
      if (tarball.existsSync()) tarball.deleteSync();
    }
  }

  /// Extracts the espeak-ng data folder from an (already decompressed) tar.
  ///
  /// The folder is located by its `phontab` file, so it does not matter how
  /// the archive nests it (`espeak-ng-data/...`, `./espeak-ng-data/...` or
  /// flat). Its content is written directly into [destDir].
  ///
  /// Throws a [FormatException] when the tar has no `phontab`, and a
  /// [FormatException] for entries trying to escape [destDir].
  static void extractEspeakDataTar(Uint8List tarBytes, String destDir) {
    final archive = TarDecoder().decodeBytes(tarBytes);
    String norm(String n) => n.startsWith('./') ? n.substring(2) : n;

    String? prefix;
    for (final f in archive) {
      if (!f.isFile) continue;
      final name = norm(f.name);
      if (name == 'phontab' || name.endsWith('/phontab')) {
        final candidate = name.substring(0, name.length - 'phontab'.length);
        if (prefix == null || candidate.length < prefix.length) {
          prefix = candidate;
        }
      }
    }
    if (prefix == null) {
      throw const FormatException('espeak-ng data tar has no phontab file');
    }
    for (final f in archive) {
      if (!f.isFile) continue;
      final name = norm(f.name);
      if (!name.startsWith(prefix)) continue;
      final rel = name.substring(prefix.length);
      if (rel.isEmpty || rel.split('/').contains('..')) {
        throw FormatException('unsafe path in espeak-ng data tar: ${f.name}');
      }
      final out = File('$destDir/$rel');
      out.parent.createSync(recursive: true);
      out.writeAsBytesSync(f.content);
    }
  }

  /// Deletes the cached files of [language] (model and voice pack).
  Future<void> deleteLanguage(TTSLanguage language) async {
    final dir = await _modelDir;
    for (final relative in [language.modelFile, language.voicesFile]) {
      final file = File('${dir.path}/$relative');
      if (file.existsSync()) file.deleteSync();
    }
  }

  /// Deletes the entire model cache directory so files will be re-downloaded.
  Future<void> deleteAll() async {
    final dir = await _modelDir;
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
      dir.createSync(recursive: true);
    }
  }

  /// Returns the absolute path for [relativePath] inside the model cache.
  Future<String> filePath(String relativePath) async {
    final dir = await _modelDir;
    return '${dir.path}/$relativePath';
  }

  /// Absolute path of the espeak-ng data folder ([espeakDataPathOverride] or
  /// the cached one).
  Future<String> get espeakDataPath async =>
      espeakDataPathOverride ?? await filePath(espeakDataDirName);
}
