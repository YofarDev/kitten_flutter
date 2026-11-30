import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:logger/logger.dart';

import 'audio_postprocess.dart';
import 'frontend.dart';
import 'model_downloader.dart';
import 'npy_reader.dart';
import 'phonemizer/espeak_g2p.dart';
import 'tts_config.dart';
import 'tts_languages.dart';
import 'tts_result.dart';
import 'tts_voices.dart';

/// Cached files could not be loaded (corrupt or truncated). Internal: the
/// engine deletes [files], downloads them again once, and on a second failure
/// rethrows [cause] itself.
class _CorruptCacheException implements Exception {
  _CorruptCacheException(this.cause, this.stackTrace, this.files);
  final Object cause;
  final StackTrace stackTrace;

  /// Cache-relative names of the files found unusable.
  final List<String> files;
}

/// What [KittenTTS._open] produced, applied to the engine only if it is still
/// alive.
class _Opened {
  _Opened(this.runtime, this.vocab, this.sampleRate);
  final _LanguageRuntime runtime;
  final Map<String, int> vocab;
  final int sampleRate;
}

/// Everything loaded for one language.
class _LanguageRuntime {
  _LanguageRuntime({
    required this.language,
    required this.session,
    required this.voices,
    required this.g2p,
  });

  final TTSLanguage language;
  final OrtSession session;
  final Map<String, NpyArray> voices;
  final EspeakG2P g2p;
}

/// On-device text-to-speech engine powered by KittenTTS 2 nano.
///
/// The nano family has one 17M-parameter int8 ONNX model per language
/// (8 languages, 24 kHz). Text is converted to IPA with espeak-ng, folded and
/// filtered exactly like kittenml, cut into chunks of at most 350 phonemes,
/// and each chunk goes through the model in a single pass.
///
/// Models are downloaded from Hugging Face on first use (about 19 MB for
/// French; the espeak-ng data ships with the plugin), unless they are already
/// cached or bundled as assets. Languages are loaded lazily: [initialize] can be called
/// again to add another language.
///
/// Example:
/// ```dart
/// final tts = KittenTTS();
/// await tts.initialize(language: 'fr');
///
/// final result = await tts.synthesize(
///   'Bonjour, comment allez-vous ?',
///   voice: 'juliette',
///   config: const TTSConfig(speed: 1.0),
/// );
///
/// await TTSAudioPlayer().play(result);
/// tts.dispose();
/// ```
///
/// See also:
/// - [TTSConfig] for speed and chunk gap
/// - [TTSVoice] for the voice catalog
/// - [TTSLanguage] for supported languages
/// - [TTSAudioPlayer] for playback
class KittenTTS {
  static final Logger _log = Logger(printer: SimplePrinter());

  /// ONNX input names of the model (`input_ids` int64 `[1, T]`, `style`
  /// float32 `[1, 256]`, `speed` float32 `[1]`).
  static const String inputIds = 'input_ids';

  /// See [inputIds].
  static const String inputStyle = 'style';

  /// See [inputIds].
  static const String inputSpeed = 'speed';

  /// ONNX output names (`waveform` float32 `[samples]`, `durations` int64 `[T]`).
  static const String outputWaveform = 'waveform';

  /// See [outputWaveform].
  static const String outputDurations = 'durations';

  /// Overrides the espeak-ng shared library (for tests).
  @visibleForTesting
  String? debugEspeakLibraryPath;

  final Map<String, _LanguageRuntime> _runtimes = {};
  final Map<String, Future<void>> _pending = {};

  /// Bumped by [dispose]; a load that started in an older generation must not
  /// publish anything.
  int _generation = 0;
  Map<String, int>? _vocab;
  int _sampleRate = 24000;
  String? _currentLanguage;

  /// The audio sample rate in Hz (24000 for KittenTTS 2).
  int get sampleRate => _sampleRate;

  /// Whether at least one language is loaded.
  bool get isInitialized => _runtimes.isNotEmpty;

  /// Codes of the languages currently loaded.
  List<String> get loadedLanguages => List.unmodifiable(_runtimes.keys);

  /// The language used by [synthesize] when none is given (the most recently
  /// initialized one), or `null` before [initialize].
  String? get currentLanguage => _currentLanguage;

  /// Loads the model, voices and espeak-ng data of [language].
  ///
  /// The espeak-ng data (about 1.3 MB) is bundled with the plugin and copied
  /// to the cache on first use; only Russian downloads extra data (8.5 MB,
  /// checksum-verified).
  ///
  /// Three strategies are tried in order: files already cached on the device,
  /// models bundled as Flutter assets under [assetDir], then a download from
  /// Hugging Face (reported through [onProgress]; [cancelToken] cancels it).
  /// A corrupt cache is deleted and downloaded once more.
  ///
  /// [espeakDataPath] points to a complete, already-extracted espeak-ng data
  /// folder and skips the copy and download of the espeak-ng data. Calling
  /// this again with another language adds it; the last one becomes the
  /// default for [synthesize].
  ///
  /// Example:
  /// ```dart
  /// await tts.initialize(
  ///   language: 'fr',
  ///   onProgress: (done, total, file, p) => print('$file: $p'),
  /// );
  /// ```
  ///
  /// Throws an [ArgumentError] for an unsupported [language].
  Future<void> initialize({
    String language = 'en',
    DownloadProgressCallback? onProgress,
    CancelToken? cancelToken,
    String? espeakDataPath,
    String assetDir = ModelDownloader.defaultAssetDir,
  }) async {
    final lang = TTSLanguage.fromCode(language);
    if (espeakDataPath != null) {
      ModelDownloader.instance.espeakDataPathOverride = espeakDataPath;
    }
    if (!_runtimes.containsKey(lang.code)) {
      var future = _pending[lang.code];
      if (future == null) {
        final started = _load(
          lang,
          generation: _generation,
          onProgress: onProgress,
          cancelToken: cancelToken,
          assetDir: assetDir,
        );
        future = started.whenComplete(() {
          // A block body: returning `remove`'s future would make the future
          // returned by whenComplete wait on itself and never complete. Only
          // remove our own entry: dispose() and a new initialize() may have
          // replaced it.
          if (identical(_pending[lang.code], future)) {
            _pending.remove(lang.code);
          }
        });
        _pending[lang.code] = future;
      }
      await future;
    }
    _currentLanguage = lang.code;
  }

  void _checkAlive(int generation) {
    if (generation != _generation) {
      throw StateError('KittenTTS was disposed while a language was loading');
    }
  }

  Future<void> _load(
    TTSLanguage lang, {
    required int generation,
    DownloadProgressCallback? onProgress,
    CancelToken? cancelToken,
    required String assetDir,
  }) async {
    final downloader = ModelDownloader.instance;
    // The espeak-ng data bundled with the plugin is copied to the cache once.
    await downloader.ensureEspeakData();
    _checkAlive(generation);
    if (!await downloader.allFilesExist(lang)) {
      if (await ModelDownloader.assetsExist(lang, assetDir: assetDir)) {
        await downloader.copyBundledAssets(lang, assetDir: assetDir);
      }
      if (!await downloader.allFilesExist(lang)) {
        await downloader.downloadLanguage(
          lang,
          onProgress: onProgress,
          cancelToken: cancelToken,
        );
      }
    }
    _checkAlive(generation);
    _Opened opened;
    try {
      opened = await _open(lang);
    } on _CorruptCacheException catch (e) {
      _checkAlive(generation);
      _log.w('Cached files ${e.files} of ${lang.code} are unusable '
          '(${e.cause}); re-downloading them');
      await downloader.deleteCached(e.files);
      await downloader.downloadLanguage(
        lang,
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
      _checkAlive(generation);
      try {
        opened = await _open(lang);
      } on _CorruptCacheException catch (second) {
        // Still bad after a fresh download: report the real problem.
        Error.throwWithStackTrace(second.cause, second.stackTrace);
      }
    }
    if (generation != _generation) {
      // dispose() ran while the files were loading: release what was just
      // built instead of publishing it.
      opened.runtime.g2p.dispose();
      await opened.runtime.session.close();
      _checkAlive(generation);
    }
    _vocab ??= opened.vocab;
    _sampleRate = opened.sampleRate;
    _runtimes[lang.code] = opened.runtime;
    _log.i('KittenTTS language ${lang.code} ready');
  }

  /// Runs [action] reading [file]; any load or parse error becomes a
  /// [_CorruptCacheException] naming that file (other errors propagate).
  Future<T> _readCached<T>(String file, Future<T> Function() action) async {
    try {
      return await action();
    } on Exception catch (e, st) {
      throw _CorruptCacheException(e, st, [file]);
    } on TypeError catch (e, st) {
      throw _CorruptCacheException(e, st, [file]);
    } on RangeError catch (e, st) {
      throw _CorruptCacheException(e, st, [file]);
    }
  }

  Future<_Opened> _open(TTSLanguage lang) async {
    final downloader = ModelDownloader.instance;
    final config = await _readCached(
      'config.json',
      () async => jsonDecode(
          await File(await downloader.filePath('config.json'))
              .readAsString()) as Map<String, dynamic>,
    );
    final sampleRate = (config['sample_rate'] as num?)?.toInt() ?? 24000;
    final Map<String, int> vocab = _vocab ??
        await _readCached(
          'vocab.json',
          () async => parseVocab(
            jsonDecode(await File(await downloader.filePath('vocab.json'))
                .readAsString()) as Map<String, dynamic>,
          ),
        );

    final voices = await _readCached(lang.voicesFile, () async {
      final parsed = parseNpz(
        await File(await downloader.filePath(lang.voicesFile)).readAsBytes(),
      );
      if (parsed.isEmpty) {
        throw StateError('Voice pack ${lang.voicesFile} contains no voices');
      }
      return parsed;
    });
    final session = await _readCached(
      lang.modelFile,
      () async => OnnxRuntime()
          .createSession(await downloader.filePath(lang.modelFile)),
    );
    try {
      final g2p = await EspeakG2P.create(
        dataPath: await downloader.espeakDataPath,
        voice: lang.espeakVoice,
        libraryPath: debugEspeakLibraryPath,
      );
      return _Opened(
        _LanguageRuntime(
          language: lang,
          session: session,
          voices: voices,
          g2p: g2p,
        ),
        vocab,
        sampleRate,
      );
    } catch (_) {
      await session.close();
      rethrow;
    }
  }

  _LanguageRuntime _runtimeFor(String? language) {
    final code = language ?? _currentLanguage;
    if (code == null) {
      throw StateError(
          'KittenTTS is not initialized. Call initialize() first.');
    }
    final runtime = _runtimes[code];
    if (runtime == null) {
      throw StateError(
        'Language "$code" is not loaded. Call initialize(language: "$code") first.',
      );
    }
    return runtime;
  }

  /// Converts [text] to the phoneme chunks the model will speak.
  ///
  /// Useful to debug pronunciation. The language must be loaded.
  ///
  /// Example:
  /// ```dart
  /// print(tts.phonemize('Bonjour.', language: 'fr')); // [bɔ̃ʒˈuʁ.]
  /// ```
  List<String> phonemize(String text, {String? language}) {
    final runtime = _runtimeFor(language);
    return frontEnd(text, g2p: runtime.g2p.call, vocab: _vocab!);
  }

  /// Synthesizes speech from [text].
  ///
  /// Long text is cut into chunks (of at most 350 phonemes, at sentence ends)
  /// that are synthesized separately and joined with [TTSConfig.gapDuration]
  /// of silence.
  ///
  /// [voice] is a voice key or name of the language (`'juliette'`,
  /// `'Gabriel'`; see [TTSVoice.forLanguage]); by default the language's first
  /// voice. [language] defaults to the one given to the last [initialize].
  ///
  /// Example:
  /// ```dart
  /// final result = await tts.synthesize(
  ///   'Il y a 18,5 degrés dehors.',
  ///   voice: 'gabriel',
  ///   config: const TTSConfig(speed: 1.1),
  /// );
  /// File('out.wav').writeAsBytesSync(result.toWavBytes());
  /// ```
  ///
  /// Throws:
  /// - [StateError] if the language is not loaded (call [initialize] first)
  /// - [ArgumentError] if [voice] does not exist for the language
  Future<TTSResult> synthesize(
    String text, {
    String? voice,
    String? language,
    TTSConfig config = const TTSConfig(),
  }) {
    final runtime = _runtimeFor(language);
    final chunks = frontEnd(text, g2p: runtime.g2p.call, vocab: _vocab!);
    return _synthesizeChunks(runtime, chunks, voice, config);
  }

  /// Synthesizes speech from a ready-made IPA phoneme string.
  ///
  /// The string goes through the same FOLD table, vocabulary filter and
  /// chunking as espeak output, but no grapheme-to-phoneme conversion.
  ///
  /// Example:
  /// ```dart
  /// final result = await tts.synthesizeFromPhonemes('bɔ̃ʒˈuʁ.', language: 'fr');
  /// ```
  Future<TTSResult> synthesizeFromPhonemes(
    String phonemes, {
    String? voice,
    String? language,
    TTSConfig config = const TTSConfig(),
  }) {
    final runtime = _runtimeFor(language);
    final chunks = frontEnd(phonemes, g2p: (s) => s, vocab: _vocab!);
    return _synthesizeChunks(runtime, chunks, voice, config);
  }

  NpyArray _voicePack(_LanguageRuntime runtime, String? voice) {
    final lang = runtime.language.code;
    if (voice == null) {
      final preferred = TTSVoice.defaultFor(lang)?.key;
      return runtime.voices[preferred] ?? runtime.voices.values.first;
    }
    final key = TTSVoice.find(lang, voice)?.key ?? voice.toLowerCase();
    final pack = runtime.voices[key];
    if (pack == null) {
      throw ArgumentError.value(
        voice,
        'voice',
        'Unknown voice for "$lang". Available: ${runtime.voices.keys.join(', ')}',
      );
    }
    return pack;
  }

  Future<TTSResult> _synthesizeChunks(
    _LanguageRuntime runtime,
    List<String> chunks,
    String? voice,
    TTSConfig config,
  ) async {
    final pack = _voicePack(runtime, voice);
    final parts = <Float32List>[];
    for (var i = 0; i < chunks.length; i++) {
      final tokens = assembleTokens(chunks[i], _vocab!);
      final row = pack.row(styleRowIndex(tokens.length, pack.shape.first));
      final (wav, durations) = await _runModel(
        runtime.session,
        tokens,
        row,
        config.speed,
      );
      parts.add(postprocessChunk(wav, durations, keepStart: i == 0));
    }
    final audio =
        joinChunks(parts, gapSampleCount(config.gapDuration, _sampleRate));
    return TTSResult(
      audioData: Float64List.fromList(audio),
      sampleRate: _sampleRate,
      duration: audio.length / _sampleRate,
    );
  }

  Future<(Float32List, List<int>)> _runModel(
    OrtSession session,
    List<int> tokens,
    Float32List style,
    double speed,
  ) async {
    // Created one by one inside the try: if the second or third fails, the
    // finally still disposes the first.
    final inputs = <String, OrtValue>{};
    Map<String, OrtValue>? outputs;
    try {
      inputs[inputIds] = await OrtValue.fromList(
        Int64List.fromList(tokens),
        [1, tokens.length],
      );
      inputs[inputStyle] = await OrtValue.fromList(style, [1, style.length]);
      inputs[inputSpeed] =
          await OrtValue.fromList(Float32List.fromList([speed]), [1]);
      outputs = await session.run(inputs);
      final wavList = await outputs[outputWaveform]!.asFlattenedList();
      final durList = await outputs[outputDurations]!.asFlattenedList();
      final wav = Float32List(wavList.length);
      for (var i = 0; i < wavList.length; i++) {
        wav[i] = (wavList[i] as num).toDouble();
      }
      final durations = [for (final d in durList) (d as num).toInt()];
      return (wav, durations);
    } finally {
      for (final v in [...inputs.values, ...?outputs?.values]) {
        await v.dispose();
      }
    }
  }

  /// Pre-downloads the model files of [language] (and the espeak-ng data).
  ///
  /// Call this before [initialize] to show progress UI when the app did not
  /// bundle the models.
  ///
  /// Example:
  /// ```dart
  /// await KittenTTS.preDownloadModels(
  ///   language: 'fr',
  ///   onProgress: (done, total, file, p) => print('$file: $p'),
  /// );
  /// ```
  static Future<void> preDownloadModels({
    String language = 'en',
    DownloadProgressCallback? onProgress,
    CancelToken? cancelToken,
  }) async {
    await ModelDownloader.instance.ensureEspeakData();
    await ModelDownloader.instance.downloadLanguage(
      TTSLanguage.fromCode(language),
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
  }

  /// Returns `true` when [language] can be initialized without a download:
  /// its files and the espeak-ng data are cached, or the models are bundled.
  static Future<bool> modelsReady({
    String language = 'en',
    String assetDir = ModelDownloader.defaultAssetDir,
  }) async {
    final lang = TTSLanguage.fromCode(language);
    await ModelDownloader.instance.ensureEspeakData();
    return await ModelDownloader.instance.allFilesExist(lang) ||
        await ModelDownloader.assetsExist(lang, assetDir: assetDir);
  }

  /// Releases all loaded models and resets the engine.
  ///
  /// After calling this, [initialize] must be called again. Safe to call
  /// multiple times.
  void dispose() {
    _generation++;
    for (final runtime in _runtimes.values) {
      runtime.g2p.dispose();
      unawaited(runtime.session.close());
    }
    _runtimes.clear();
    _pending.clear();
    _vocab = null;
    _currentLanguage = null;
  }
}
