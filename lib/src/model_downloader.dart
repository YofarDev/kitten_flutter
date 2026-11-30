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
import 'tts_model.dart';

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

/// Singleton that manages downloading and caching of KittenTTS 2 model files
/// and of the espeak-ng data folder.
///
/// Models are fetched from Hugging Face at a pinned revision and stored in the
/// application support directory, one folder per model size (int8 and int4
/// files of one size share it), next to a single espeak-ng data folder shared
/// by every model:
///
/// ```text
/// kitten_tts/
///   espeak-ng-data/                  phoneme data, copied from the plugin
///                                    assets (~1.9 MB); Russian adds ~8.5 MB
///   kitten-tts-2-nano_0843ae61/      config.json, vocab.json,
///                                    kitten_tts_2_nano_<lang>[_int4].onnx,
///                                    voices_<lang>.npz
///   kitten-tts-2-mini_8e89ae2a/      the same, one ONNX for all languages
/// ```
///
/// Every model file is verified against the SHA-256 recorded in the generated
/// catalog (`scripts/gen_model_catalog.py`); a mismatch deletes the file and
/// throws a [FormatException]. On first use the legacy `kitten_models_v1_*`
/// folders of plugin 0.1.0 are deleted.
///
/// The espeak-ng 1.52.0 data of the languages other than Russian ships with
/// the plugin as Flutter assets and is copied once to the cache (see
/// [ensureEspeakData]). Russian's 8.5 MB dictionary is downloaded on demand
/// from a pinned, checksum-verified wheel (see [downloadEspeakExtras]).
///
/// Example:
/// ```dart
/// await ModelDownloader.instance.downloadLanguage(
///   TTSModel.nano,
///   'fr',
///   onProgress: (done, total, file, p) => print('$file ${(p * 100).round()}%'),
/// );
/// ```
class ModelDownloader {
  ModelDownloader._();

  /// The shared instance.
  static final ModelDownloader instance = ModelDownloader._();

  /// Hugging Face base URL of [model], pinned to its revision. Files are
  /// fetched from this exact revision (never `main`), so a model update
  /// upstream cannot change what an installed app downloads.
  static String defaultBaseUrl(TTSModel model) =>
      'https://huggingface.co/${model.repoId}/resolve/${model.revision}';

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
  static const String bundledEspeakDataVersion = '1.52.0-2';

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

  /// Name of the cache folder inside the application support directory.
  static const String cacheRootDirName = 'kitten_tts';

  /// Prefix of the cache folders of plugin 0.1.0 (`kitten_models_v1_<sha8>`),
  /// deleted on first use.
  static const String legacyDirPrefix = 'kitten_models_v1_';

  /// Name of the extracted espeak-ng data folder inside the cache.
  static const String espeakDataDirName = 'espeak-ng-data';

  /// Default Flutter asset folder checked for bundled models.
  static const String defaultAssetDir = 'assets/kitten_tts';

  static const Duration _connectTimeout = Duration(seconds: 15);
  static const Duration _sendTimeout = Duration(seconds: 15);
  static const Duration _receiveTimeout = Duration(minutes: 5);

  /// Per-size overrides of the base URL the model files are downloaded from
  /// (for apps that mirror the files). A mirror must serve byte-identical
  /// files: they are verified against the catalog's SHA-256.
  final Map<TTSModelSize, String> modelBaseUrls = {};

  /// The base URL files of [model] are downloaded from: the entry of
  /// [modelBaseUrls] for its size, else [defaultBaseUrl].
  String baseUrlFor(TTSModel model) =>
      modelBaseUrls[model.size] ?? defaultBaseUrl(model);

  /// Whether downloaded model files are checked against the catalog SHA-256
  /// (always on in production; tests that serve fake bytes turn it off).
  @visibleForTesting
  bool verifyChecksums = true;

  /// URL of the wheel the extra espeak-ng data (Russian) is downloaded from.
  String espeakWheelUrl = defaultEspeakWheelUrl;

  /// Expected SHA-256 (lowercase hex) of the wheel at [espeakWheelUrl].
  String espeakWheelSha256 = defaultEspeakWheelSha256;

  /// When set, this already-extracted, complete espeak-ng data folder is used
  /// and nothing is copied or downloaded for it. It must contain `phontab`.
  String? espeakDataPathOverride;

  /// Overrides the cache root, the folder that holds `espeak-ng-data` and the
  /// model folders (for tests).
  @visibleForTesting
  Directory? debugCacheDirOverride;

  Directory? _cachedRoot;
  bool _legacyCleaned = false;

  /// The cache root: `<application support>/kitten_tts`. The first call also
  /// deletes the legacy `kitten_models_v1_*` folders.
  Future<Directory> get cacheRoot async {
    if (debugCacheDirOverride != null) {
      final dir = debugCacheDirOverride!;
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return dir;
    }
    if (_cachedRoot != null) return _cachedRoot!;
    final appDir = await getApplicationSupportDirectory();
    if (!_legacyCleaned) {
      _legacyCleaned = true;
      try {
        await deleteLegacyCache(appDir);
      } catch (_) {
        // Best effort: an orphan folder must never block the engine.
      }
    }
    final dir = Directory('${appDir.path}/$cacheRootDirName');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    _cachedRoot = dir;
    return dir;
  }

  /// Deletes the cache folders of plugin 0.1.0 (`kitten_models_v1_*`) found in
  /// [parent] (the application support directory) and returns how many were
  /// removed.
  Future<int> deleteLegacyCache(Directory parent) async {
    var removed = 0;
    if (!parent.existsSync()) return 0;
    for (final e in parent.listSync(followLinks: false)) {
      final name = e.uri.pathSegments.where((p) => p.isNotEmpty).last;
      if (e is Directory && name.startsWith(legacyDirPrefix)) {
        e.deleteSync(recursive: true);
        removed++;
      }
    }
    return removed;
  }

  /// The cache folder of [model]'s size (shared by int8 and int4), created on
  /// demand unless [create] is `false`.
  Future<Directory> modelDir(TTSModel model, {bool create = true}) async {
    final root = await cacheRoot;
    final dir = Directory('${root.path}/${model.cacheDirName}');
    if (create && !dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// Returns `true` when the model files of [language] are in the cache.
  Future<bool> languageFilesExist(TTSModel model, String language) async {
    final dir = await modelDir(model);
    for (final relative in model.filesFor(language)) {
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

  /// Returns `true` when the cached [relativePath] of [model] still matches the
  /// catalog's SHA-256, i.e. a load failure is not caused by a corrupt file.
  /// Always `false` when checksums are disabled or the file is missing.
  Future<bool> cachedFileIsIntact(TTSModel model, String relativePath) async {
    final expected = model.fileSha256(relativePath);
    if (!verifyChecksums || expected == null) return false;
    final file = File(await filePath(model, relativePath));
    if (!file.existsSync()) return false;
    final actual = (await sha256.bind(file.openRead()).first).toString();
    return actual == expected;
  }

  /// Returns `true` when everything needed to run [language] with [model] is
  /// cached. The
  /// bundled espeak-ng data counts once [ensureEspeakData] has copied it.
  Future<bool> allFilesExist(TTSModel model, String language) async =>
      await languageFilesExist(model, language) &&
      await espeakDataReady(TTSLanguage.fromCode(language));

  /// Returns `true` when the bundled Flutter assets contain the files of
  /// [model] for [language] under [assetDir] (checked through the asset
  /// manifest), named like in the repository.
  static Future<bool> assetsExist(
    TTSModel model,
    String language, {
    String assetDir = defaultAssetDir,
  }) async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final assets = manifest.listAssets().toSet();
      return model
          .filesFor(language)
          .every((f) => assets.contains('$assetDir/$f'));
    } catch (_) {
      return false;
    }
  }

  /// Copies the bundled model assets of [language] into the cache. Existing
  /// files are kept.
  Future<void> copyBundledAssets(
    TTSModel model,
    String language, {
    String assetDir = defaultAssetDir,
  }) async {
    final dir = await modelDir(model);
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final available = manifest.listAssets();
    final wanted = <String, String>{
      for (final f in model.filesFor(language)) '$assetDir/$f': f,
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
    void Function(double progress) onFileProgress, {
    String? expectedSha256,
  }) =>
      _once(
        dest.path,
        () => _downloadFileOnce(
          dio,
          url,
          dest,
          cancelToken,
          onFileProgress,
          expectedSha256,
        ),
        cancelToken: cancelToken,
      );

  Future<void> _downloadFileOnce(
    Dio dio,
    String url,
    File dest,
    CancelToken? cancelToken,
    void Function(double progress) onFileProgress,
    String? expectedSha256,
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
      if (expectedSha256 != null) {
        final actual = (await sha256.bind(tmp.openRead()).first).toString();
        if (actual != expectedSha256.toLowerCase()) {
          // The temporary file is deleted in the finally below.
          throw FormatException(
            'checksum mismatch for ${dest.uri.pathSegments.last} '
            '(expected $expectedSha256, got $actual)',
          );
        }
      }
      await tmp.rename(dest.path);
    } finally {
      if (tmp.existsSync()) tmp.deleteSync();
    }
  }

  /// Downloads every missing file needed to run [language] with [model]:
  /// `config.json`, `vocab.json`, the ONNX model, the voice pack and, for
  /// Russian and unless present or overridden, the extra espeak-ng data (see
  /// [downloadEspeakExtras]). Shorthand for [downloadModel] with one language.
  Future<void> downloadLanguage(
    TTSModel model,
    String language, {
    DownloadProgressCallback? onProgress,
    CancelToken? cancelToken,
  }) =>
      downloadModel(
        model,
        [language],
        onProgress: onProgress,
        cancelToken: cancelToken,
      );

  /// Downloads every missing file needed to run [languages] with [model],
  /// each shared file (`config.json`, `vocab.json`, mini's single ONNX model)
  /// once. Every file is verified against the catalog SHA-256 and a mismatch
  /// throws a [FormatException] after deleting the file.
  ///
  /// The bundled espeak-ng data is not handled here: call [ensureEspeakData]
  /// first. Files already in the cache are skipped. [onProgress] reports
  /// per-file and overall progress; [cancelToken] cancels the download.
  Future<void> downloadModel(
    TTSModel model,
    List<String> languages, {
    DownloadProgressCallback? onProgress,
    CancelToken? cancelToken,
  }) async {
    final dir = await modelDir(model);
    final dio = _newDio();
    final files =
        <String>{for (final l in languages) ...model.filesFor(l)}.toList();
    final extras = [
      for (final l in languages)
        if (espeakExtraFiles(TTSLanguage.fromCode(l)).isNotEmpty) l,
    ];
    final needsExtras = extras.isNotEmpty &&
        !await espeakDataReady(TTSLanguage.fromCode(extras.first));
    final total = files.length + (needsExtras ? 1 : 0);
    var completed = 0;
    final base = baseUrlFor(model);

    for (final relative in files) {
      final file = File('${dir.path}/$relative');
      if (file.existsSync()) {
        completed++;
        continue;
      }
      await _downloadFile(
        dio,
        '$base/$relative',
        file,
        cancelToken,
        (p) => onProgress?.call(completed, total, relative, p),
        expectedSha256: verifyChecksums ? model.fileSha256(relative) : null,
      );
      completed++;
      onProgress?.call(completed, total, relative, 1.0);
    }

    if (needsExtras) {
      await downloadEspeakExtras(
        TTSLanguage.fromCode(extras.first),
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
    final dir = await cacheRoot;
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
      if (target.existsSync()) {
        // Keep the data downloaded on top of the bundled set (Russian), so a
        // data-version bump does not force the wheel download again.
        for (final language in TTSLanguage.all) {
          for (final extra in espeakExtraFiles(language)) {
            final src = File('${target.path}/$extra');
            if (!src.existsSync()) continue;
            final dest = File('${partial.path}/$extra');
            dest.parent.createSync(recursive: true);
            src.copySync(dest.path);
          }
        }
        target.deleteSync(recursive: true);
      }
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
    final dir = await cacheRoot;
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

  /// The cached files [deleteModel] would remove for [model] and [languages]
  /// (all of the model's languages when `null`).
  ///
  /// A voice pack is shared by the int8 and int4 files of one size, so it is
  /// kept while the other precision's model file of that language is cached;
  /// `config.json` and `vocab.json` go only with the last model file of the
  /// size.
  Future<List<File>> _deletionPlan(
    TTSModel model,
    List<String>? languages,
  ) async {
    final dir = await modelDir(model, create: false);
    if (!dir.existsSync()) return [];
    final codes = languages ?? [for (final l in model.languages) l.code];
    final other = TTSModel(
      model.size,
      model.precision == TTSPrecision.int8
          ? TTSPrecision.int4
          : TTSPrecision.int8,
    );
    File f(String name) => File('${dir.path}/$name');
    final doomed = <String, File>{};
    void add(File file) {
      if (file.existsSync()) doomed[file.path] = file;
    }

    for (final code in codes) {
      if (!model.supportsLanguage(code)) continue;
      if (!model.isMultilingual) add(f(model.modelFile(code)));
      if (!f(other.modelFile(code)).existsSync()) {
        add(f(model.voicesFile(code)));
      }
    }
    if (model.isMultilingual) {
      final remaining = [
        for (final l in model.languages)
          if (!codes.contains(l.code) &&
              f(model.voicesFile(l.code)).existsSync())
            l.code,
      ];
      if (remaining.isEmpty) {
        add(f(model.modelFile(model.languages.first.code)));
      }
    }
    // Nothing left that needs config.json / vocab.json?
    final stays = dir
        .listSync()
        .whereType<File>()
        .where((e) =>
            !doomed.containsKey(e.path) &&
            (e.path.endsWith('.onnx') || e.path.endsWith('.npz')))
        .isNotEmpty;
    if (!stays) {
      add(f('config.json'));
      add(f('vocab.json'));
    }
    return doomed.values.toList();
  }

  /// Total size in bytes of the cached files [deleteModel] would free for
  /// [model] (all its languages when [languages] is `null`). Without [model],
  /// the size of the whole cache, espeak-ng data included.
  Future<int> cachedBytes({TTSModel? model, List<String>? languages}) async {
    if (model == null) {
      final root = await cacheRoot;
      return root
          .listSync(recursive: true)
          .whereType<File>()
          .fold<int>(0, (sum, f) => sum + f.lengthSync());
    }
    final plan = await _deletionPlan(model, languages);
    return plan.fold<int>(0, (sum, f) => sum + f.lengthSync());
  }

  /// Deletes the cached files of [model] for [languages] (all its languages
  /// when `null`) and returns the number of bytes freed. See [cachedBytes].
  /// The espeak-ng data is shared by every model and is kept.
  Future<int> deleteModel(TTSModel model, {List<String>? languages}) async {
    final plan = await _deletionPlan(model, languages);
    var freed = 0;
    for (final file in plan) {
      freed += file.lengthSync();
      file.deleteSync();
    }
    final dir = await modelDir(model, create: false);
    if (dir.existsSync() && dir.listSync().isEmpty) dir.deleteSync();
    return freed;
  }

  /// Deletes the cached files named by [relativePaths] (relative to the
  /// folder of [model]; missing ones are ignored). Used to drop exactly the
  /// files found corrupt.
  Future<void> deleteCached(
    TTSModel model,
    Iterable<String> relativePaths,
  ) async {
    final dir = await modelDir(model);
    for (final relative in relativePaths) {
      final file = File('${dir.path}/$relative');
      if (file.existsSync()) file.deleteSync();
    }
  }

  /// Deletes the entire model cache (every model folder and the espeak-ng
  /// data) so files will be re-downloaded.
  Future<void> deleteAll() async {
    final dir = await cacheRoot;
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
      dir.createSync(recursive: true);
    }
  }

  /// Returns the absolute path for [relativePath] inside the folder of
  /// [model].
  Future<String> filePath(TTSModel model, String relativePath) async {
    final dir = await modelDir(model);
    return '${dir.path}/$relativePath';
  }

  /// Absolute path of the espeak-ng data folder ([espeakDataPathOverride] or
  /// the cached one).
  Future<String> get espeakDataPath async =>
      espeakDataPathOverride ?? '${(await cacheRoot).path}/$espeakDataDirName';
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
