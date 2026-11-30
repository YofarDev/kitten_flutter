import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;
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
///   espeak-ng-data/                    (phoneme data, copied from the plugin
///                                       assets, ~1.3 MB; Russian adds ~8.5 MB)
/// ```
///
/// The espeak-ng 1.52.0 data of the seven non-Russian languages ships with the
/// plugin as Flutter assets and is copied once to the cache (see
/// [ensureEspeakData]). Russian's 8.5 MB dictionary is downloaded on demand
/// from a pinned, checksum-verified wheel (see [downloadEspeakExtras]).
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

  /// Commit of `KittenML/kitten-tts-2-nano` the plugin is built against.
  ///
  /// Files are fetched from this exact revision (never `main`), so a model
  /// update upstream cannot change what an installed app downloads. The cache
  /// folder name contains its short form ([modelDirName]): bumping the
  /// revision starts a fresh cache.
  static const String modelRevision =
      '0843ae614780b04e4260c91b601e374c4b81250d';

  /// Hugging Face base URL of the KittenTTS 2 nano repository, pinned to
  /// [modelRevision].
  static const String huggingFaceBase =
      'https://huggingface.co/KittenML/kitten-tts-2-nano/resolve/$modelRevision';

  /// Pinned wheel of the Python `espeakng-loader` 0.2.4 package (a zip). Every
  /// platform wheel holds the same espeak-ng 1.52.0 data; Russian's dictionary
  /// is extracted from it. Override per instance with [espeakWheelUrl].
  static const String defaultEspeakWheelUrl =
      'https://files.pythonhosted.org/packages/a8/26/'
      '258c0cd43b9bc1043301c5f61767d6a6c3b679df82790c9cb43a3277b865/'
      'espeakng_loader-0.2.4-py3-none-macosx_11_0_arm64.whl';

  /// SHA-256 of the file at [defaultEspeakWheelUrl] (from PyPI's JSON API).
  static const String defaultEspeakWheelSha256 =
      'd27cdca31112226e7299d8562e889d3e38a1e48055c9ee381b45d669072ee59f';

  /// Folder of the espeak-ng data inside the wheel.
  static const String wheelDataPrefix = 'espeakng_loader/espeak-ng-data/';

  /// Version of the data copied from the plugin assets. Bump it whenever the
  /// bundled folder changes, so caches are refreshed.
  static const String bundledEspeakDataVersion = '1.52.0-1';

  /// Marker file (inside the cached data folder) holding the version of the
  /// copied bundled data.
  static const String espeakDataMarker = '.bundled_version';

  /// Asset folder of the plugin's bundled espeak-ng data.
  static const String bundledEspeakAssetDir = 'assets/espeak-ng-data';

  /// Package name used in asset keys when the plugin is used from an app.
  static const String _packagePrefix = 'packages/kitten_flutter/';

  /// Files (relative to the espeak-ng data folder) a language needs that are
  /// not bundled; they come from the wheel.
  static List<String> espeakExtraFiles(TTSLanguage language) =>
      switch (language.code) {
        'ru' => const ['ru_dict', 'lang/zle/ru'],
        _ => const [],
      };

  /// Name of the cache folder. It embeds the short [modelRevision], so a model
  /// bump never reuses stale files.
  static const String modelDirName = 'kitten_models_v1_0843ae61';

  /// Name of the extracted espeak-ng data folder inside the cache.
  static const String espeakDataDirName = 'espeak-ng-data';

  /// Default Flutter asset folder checked for bundled models.
  static const String defaultAssetDir = 'assets/kitten_tts';

  static const Duration _connectTimeout = Duration(seconds: 15);
  static const Duration _sendTimeout = Duration(seconds: 15);
  static const Duration _receiveTimeout = Duration(minutes: 5);

  /// Base URL the model files are downloaded from (see [huggingFaceBase]).
  String modelBaseUrl = huggingFaceBase;

  /// URL of the wheel the extra espeak-ng data (Russian) is downloaded from.
  String espeakWheelUrl = defaultEspeakWheelUrl;

  /// Expected SHA-256 (lowercase hex) of the wheel at [espeakWheelUrl].
  String espeakWheelSha256 = defaultEspeakWheelSha256;

  /// When set, this already-extracted, complete espeak-ng data folder is used
  /// and nothing is copied or downloaded for it. It must contain `phontab`.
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

  /// Returns `true` when the espeak-ng data needed by [language] is ready: the
  /// core data plus, for Russian, its downloaded dictionary.
  Future<bool> espeakDataReady(TTSLanguage language) async {
    if (!await espeakDataExists()) return false;
    if (espeakDataPathOverride != null) return true;
    final path = await espeakDataPath;
    return espeakExtraFiles(language)
        .every((f) => File('$path/$f').existsSync());
  }

  /// Returns `true` when everything needed for [language] is cached. The
  /// bundled espeak-ng data counts once [ensureEspeakData] has copied it.
  Future<bool> allFilesExist(TTSLanguage language) async =>
      await languageFilesExist(language) && await espeakDataReady(language);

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

  /// Copies the bundled model assets of [language] into the cache. Existing
  /// files are kept.
  Future<void> copyBundledAssets(
    TTSLanguage language, {
    String assetDir = defaultAssetDir,
  }) async {
    final dir = await _modelDir;
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final available = manifest.listAssets();
    final wanted = <String, String>{
      for (final f in languageFiles(language)) '$assetDir/$f': f,
    };
    for (final entry in wanted.entries) {
      final dest = File('${dir.path}/${entry.value}');
      if (dest.existsSync()) continue;
      if (!available.contains(entry.key)) continue;
      await _once(dest.path, () async {
        if (dest.existsSync()) return;
        dest.parent.createSync(recursive: true);
        final data = await rootBundle.load(entry.key);
        final tmp = File(_tmpPath(dest.path));
        try {
          await tmp.writeAsBytes(
              data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
          await tmp.rename(dest.path);
        } finally {
          if (tmp.existsSync()) tmp.deleteSync();
        }
      });
    }
  }

  // In-flight work per destination: concurrent callers share one future
  // instead of writing the same file twice.
  final Map<String, Future<void>> _inflight = {};
  int _tmpSeq = 0;

  /// A temporary name next to [dest], unique per call, so two writers (even in
  /// two processes) never share a partial file.
  String _tmpPath(String dest) =>
      '$dest.${pid}_${_tmpSeq++}_${DateTime.now().microsecondsSinceEpoch}.tmp';

  /// Runs [task] once per [key] at a time: a caller arriving while it is in
  /// flight awaits the running one. When that run was cancelled by another
  /// caller's token and [cancelToken] is still live, the caller runs [task]
  /// itself.
  Future<void> _once(
    String key,
    Future<void> Function() task, {
    CancelToken? cancelToken,
  }) async {
    while (true) {
      final running = _inflight[key];
      if (running == null) {
        final future = task();
        _inflight[key] = future;
        try {
          await future;
        } finally {
          if (identical(_inflight[key], future)) _inflight.remove(key);
        }
        return;
      }
      try {
        await running;
        return;
      } on DioException catch (e) {
        final cancelledByOther = e.type == DioExceptionType.cancel &&
            !(cancelToken?.isCancelled ?? false);
        if (!cancelledByOther) rethrow;
      }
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
  ) =>
      _once(
        dest.path,
        () => _downloadFileOnce(dio, url, dest, cancelToken, onFileProgress),
        cancelToken: cancelToken,
      );

  Future<void> _downloadFileOnce(
    Dio dio,
    String url,
    File dest,
    CancelToken? cancelToken,
    void Function(double progress) onFileProgress,
  ) async {
    dest.parent.createSync(recursive: true);
    final tmp = File(_tmpPath(dest.path));
    try {
      final response = await dio.download(
        url,
        tmp.path,
        cancelToken: cancelToken,
        onReceiveProgress: (received, total) =>
            onFileProgress(total > 0 ? received / total : 0.0),
      );
      if (!tmp.existsSync() || tmp.lengthSync() == 0) {
        throw FileSystemException('Downloaded file is empty', dest.path);
      }
      // A connection cut short can still look like a finished download:
      // compare with the announced size (not for compressed transfers, where
      // the header counts the compressed bytes).
      final announced = int.tryParse(
          response.headers.value(Headers.contentLengthHeader) ?? '');
      final encoded = response.headers.value('content-encoding');
      if (announced != null &&
          announced > 0 &&
          (encoded == null || encoded == 'identity') &&
          tmp.lengthSync() != announced) {
        throw FileSystemException(
          'Download truncated: got ${tmp.lengthSync()} of $announced bytes',
          dest.path,
        );
      }
      await tmp.rename(dest.path);
    } finally {
      if (tmp.existsSync()) tmp.deleteSync();
    }
  }

  /// Downloads every missing file needed by [language]: `config.json`,
  /// `vocab.json`, the ONNX model, the voice pack and, for Russian and unless
  /// present or overridden, the extra espeak-ng data (see
  /// [downloadEspeakExtras]).
  ///
  /// The bundled espeak-ng data is not handled here: call [ensureEspeakData]
  /// first. Files already in the cache are skipped. [onProgress] reports
  /// per-file and overall progress; [cancelToken] cancels the download.
  Future<void> downloadLanguage(
    TTSLanguage language, {
    DownloadProgressCallback? onProgress,
    CancelToken? cancelToken,
  }) async {
    final dir = await _modelDir;
    final dio = _newDio();
    final files = languageFiles(language);
    final needsExtras = espeakExtraFiles(language).isNotEmpty &&
        !await espeakDataReady(language);
    final total = files.length + (needsExtras ? 1 : 0);
    var completed = 0;

    for (final relative in files) {
      final file = File('${dir.path}/$relative');
      if (file.existsSync()) {
        completed++;
        continue;
      }
      await _downloadFile(
        dio,
        '$modelBaseUrl/$relative',
        file,
        cancelToken,
        (p) => onProgress?.call(completed, total, relative, p),
      );
      completed++;
      onProgress?.call(completed, total, relative, 1.0);
    }

    if (needsExtras) {
      await downloadEspeakExtras(
        language,
        dio: dio,
        cancelToken: cancelToken,
        onFileProgress: (p) =>
            onProgress?.call(completed, total, espeakDataDirName, p),
      );
      completed++;
      onProgress?.call(completed, total, espeakDataDirName, 1.0);
    }
  }

  /// Makes the espeak-ng data usable: copies the data bundled with the plugin
  /// (Flutter assets) into the cache folder, once per
  /// [bundledEspeakDataVersion]. Does nothing when [espeakDataPathOverride] is
  /// set, when the cached copy is up to date, or when the plugin assets are
  /// not available.
  ///
  /// Returns `true` when a usable data folder exists afterwards.
  Future<bool> ensureEspeakData() async {
    if (espeakDataPathOverride != null) return espeakDataExists();
    final dir = await _modelDir;
    var result = false;
    await _once('espeak-data:${dir.path}', () async {
      result = await _ensureEspeakDataOnce(dir);
    });
    // A caller that joined a run still needs the answer for its own cache.
    return result || await espeakDataExists();
  }

  Future<bool> _ensureEspeakDataOnce(Directory dir) async {
    final target = Directory('${dir.path}/$espeakDataDirName');
    final marker = File('${target.path}/$espeakDataMarker');
    if (marker.existsSync() &&
        marker.readAsStringSync().trim() == bundledEspeakDataVersion &&
        File('${target.path}/phontab').existsSync()) {
      return true;
    }
    final AssetManifest manifest;
    try {
      manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    } catch (_) {
      return espeakDataExists();
    }
    final available = manifest.listAssets();
    String? prefix;
    for (final p in ['', _packagePrefix]) {
      if (available.contains('$p$bundledEspeakAssetDir/phontab')) {
        prefix = '$p$bundledEspeakAssetDir/';
        break;
      }
    }
    if (prefix == null) return espeakDataExists();

    final partial = Directory('${dir.path}/$espeakDataDirName.partial');
    try {
      if (partial.existsSync()) partial.deleteSync(recursive: true);
      partial.createSync(recursive: true);
      for (final asset in available.where((a) => a.startsWith(prefix!))) {
        final dest = File('${partial.path}/${asset.substring(prefix.length)}');
        dest.parent.createSync(recursive: true);
        final data = await rootBundle.load(asset);
        await dest.writeAsBytes(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      }
      File('${partial.path}/$espeakDataMarker')
          .writeAsStringSync(bundledEspeakDataVersion);
      if (target.existsSync()) target.deleteSync(recursive: true);
      await partial.rename(target.path);
    } finally {
      if (partial.existsSync()) partial.deleteSync(recursive: true);
    }
    return true;
  }

  /// Downloads the wheel at [espeakWheelUrl], verifies it against
  /// [espeakWheelSha256] and extracts the data files [language] needs but the
  /// plugin does not bundle (see [espeakExtraFiles]) into the cached
  /// espeak-ng data folder.
  ///
  /// Throws a [FormatException] when the checksum does not match or when the
  /// wheel lacks an expected file. A no-op for languages without extras.
  Future<void> downloadEspeakExtras(
    TTSLanguage language, {
    Dio? dio,
    CancelToken? cancelToken,
    void Function(double progress)? onFileProgress,
  }) async {
    final wanted = espeakExtraFiles(language);
    if (wanted.isEmpty) return;
    final dir = await _modelDir;
    final client = dio ?? _newDio();
    final wheel = File('${dir.path}/espeak-ng-data.wheel');
    final destDir = '${dir.path}/$espeakDataDirName';
    final url = espeakWheelUrl;
    final expected = espeakWheelSha256;
    await _once('extras:$destDir:${wanted.join(',')}', () async {
      try {
        await _downloadFile(
          client,
          url,
          wheel,
          cancelToken,
          (p) => onFileProgress?.call(p),
        );
        await _extractInIsolate(wheel.path, destDir, wanted, expected);
      } finally {
        if (wheel.existsSync()) wheel.deleteSync();
      }
    }, cancelToken: cancelToken);
  }

  /// Verifies [wheelBytes] against [expectedSha256] and writes the [wanted]
  /// files (paths relative to the espeak-ng data folder) found under
  /// `espeakng_loader/espeak-ng-data/` of the zip into [destDir]. Files are
  /// written to a temporary name first, so a failure leaves no partial file.
  ///
  /// Throws a [FormatException] on a checksum mismatch or a missing file.
  static void extractEspeakExtrasFromWheel(
    Uint8List wheelBytes,
    String destDir,
    List<String> wanted, {
    required String expectedSha256,
  }) {
    for (final rel in wanted) {
      final parts = rel.split('/');
      if (rel.isEmpty ||
          rel.startsWith('/') ||
          rel.contains('\\') ||
          parts.any((p) => p.isEmpty || p == '.' || p == '..')) {
        throw ArgumentError.value(rel, 'wanted', 'unsafe relative path');
      }
    }
    final actual = sha256.convert(wheelBytes).toString();
    if (actual != expectedSha256.toLowerCase()) {
      throw FormatException(
        'espeak-ng data wheel checksum mismatch '
        '(expected $expectedSha256, got $actual)',
      );
    }
    final archive = ZipDecoder().decodeBytes(wheelBytes);
    final found = <String, List<int>>{};
    for (final f in archive) {
      if (!f.name.startsWith(wheelDataPrefix)) continue;
      final rel = f.name.substring(wheelDataPrefix.length);
      if (!wanted.contains(rel)) continue;
      // Only regular files are ever written: links are refused.
      if (f.isSymbolicLink || (f.mode & 0xf000) == 0xa000) {
        throw FormatException('wheel entry $wheelDataPrefix$rel is a link');
      }
      if (!f.isFile) continue;
      found[rel] = f.content;
    }
    for (final rel in wanted) {
      if (!found.containsKey(rel)) {
        throw FormatException('wheel has no $wheelDataPrefix$rel');
      }
    }
    for (final entry in found.entries) {
      final out = File('$destDir/${entry.key}');
      out.parent.createSync(recursive: true);
      final tmp =
          File('${out.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp');
      try {
        tmp.writeAsBytesSync(entry.value);
        tmp.renameSync(out.path);
      } finally {
        if (tmp.existsSync()) tmp.deleteSync();
      }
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

  /// Deletes the cached files named by [relativePaths] (relative to the cache;
  /// missing ones are ignored). Used to drop exactly the files found corrupt.
  Future<void> deleteCached(Iterable<String> relativePaths) async {
    final dir = await _modelDir;
    for (final relative in relativePaths) {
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

/// Verifies and extracts the wheel in a separate isolate. A top-level function
/// taking plain values only: a closure created inside [ModelDownloader] would
/// share its context with the progress callbacks (which may capture UI
/// objects) and could not be sent to the isolate.
Future<void> _extractInIsolate(
  String wheelPath,
  String destDir,
  List<String> wanted,
  String expectedSha256,
) =>
    Isolate.run(() {
      ModelDownloader.extractEspeakExtrasFromWheel(
        File(wheelPath).readAsBytesSync(),
        destDir,
        wanted,
        expectedSha256: expectedSha256,
      );
    });
