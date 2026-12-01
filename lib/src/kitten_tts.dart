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
import 'tts_model.dart';
import 'tts_phonemizer.dart';
import 'tts_result.dart';
import 'tts_runtime_options.dart';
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
  _Opened(this.runtime, this.vocab, this.config);
  final _LanguageRuntime runtime;
  final Map<String, int> vocab;
  final Map<String, dynamic> config;
}

/// Everything loaded for one language. The ONNX session is owned by the
/// engine (it is shared between the languages of a multilingual model).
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

  /// espeak-ng converter, or `null` for a language handled by a custom
  /// phonemizer (or Japanese without one).
  final EspeakG2P? g2p;
}

/// Source of the style vector of a chunk: one voice, or a weighted mix.
class _Style {
  _Style(this.packs, this.weights);
  final List<NpyArray> packs;
  final List<double> weights;

  Float32List rowFor(int tokenCount) {
    if (packs.length == 1) {
      final pack = packs.first;
      return pack.row(styleRowIndex(tokenCount, pack.shape.first));
    }
    Float32List? out;
    for (var i = 0; i < packs.length; i++) {
      final pack = packs[i];
      final row = pack.row(styleRowIndex(tokenCount, pack.shape.first));
      out ??= Float32List(row.length);
      for (var j = 0; j < row.length; j++) {
        out[j] += row[j] * weights[i];
      }
    }
    return out!;
  }
}

/// On-device text-to-speech engine for the KittenTTS 2 models.
///
/// One engine runs one [model] (a size, pico, nano or mini, at int8 or int4;
/// default nano int8). pico and nano have one ONNX model per language (8
/// languages), mini has a single multilingual model for all 16 languages that
/// the engine loads once and shares between languages. Text is converted to
/// IPA with espeak-ng (or a custom [TTSPhonemizer]), folded and filtered
/// exactly like kittenml, cut into chunks of at most 350 phonemes, and each
/// chunk goes through the model in a single pass (24 kHz).
///
/// Several engines with different models may live in one isolate at the same
/// time; they share the espeak-ng runtime.
///
/// Models are downloaded from Hugging Face on first use (about 19 MB for nano
/// int8 French; see [TTSModel.downloadBytes]; the espeak-ng data ships with the
/// plugin), unless they are already cached or bundled as assets. Languages are
/// loaded lazily: [initialize] can be called again to add another language.
///
/// Example:
/// ```dart
/// final tts = KittenTTS(model: TTSModel.nano);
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
/// - [TTSModel] for the six model variants
/// - [TTSConfig] for speed, gaps, fades and chunk size
/// - [TTSRuntimeOptions] for ONNX Runtime threads and providers
/// - [TTSVoice] for the voice catalog
/// - [TTSLanguage] for supported languages
/// - [TTSAudioPlayer] for playback
class KittenTTS {
  /// Creates an engine for [model].
  ///
  /// [runtime] sets the ONNX Runtime threads and execution providers of every
  /// session. [phonemizers] maps a language code to a custom [TTSPhonemizer]
  /// that replaces espeak-ng for that language.
  ///
  /// Example:
  /// ```dart
  /// final tts = KittenTTS(
  ///   model: const TTSModel(TTSModelSize.mini, TTSPrecision.int4),
  ///   runtime: const TTSRuntimeOptions(intraOpNumThreads: 2),
  /// );
  /// ```
  KittenTTS({
    this.model = TTSModel.nano,
    this.runtime = const TTSRuntimeOptions(),
    Map<String, TTSPhonemizer> phonemizers = const {},
  }) : _phonemizers = Map.unmodifiable(phonemizers);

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

  /// The model variant this engine runs.
  final TTSModel model;

  /// The ONNX Runtime settings used for every session.
  final TTSRuntimeOptions runtime;

  final Map<String, TTSPhonemizer> _phonemizers;

  /// Overrides the espeak-ng shared library (for tests).
  @visibleForTesting
  String? debugEspeakLibraryPath;

  final Map<String, _LanguageRuntime> _runtimes = {};
  final Map<String, Future<void>> _pending = {};

  /// One ONNX session per model file name (shared by every language of mini).
  final Map<String, Future<OrtSession>> _sessionFutures = {};
  final Map<String, OrtSession> _sessions = {};

  /// Bumped by [dispose]; a load that started in an older generation must not
  /// publish anything.
  int _generation = 0;

  /// Model runs in flight; [dispose] waits for them before closing sessions.
  final Set<Future<void>> _runs = {};
  Map<String, int>? _vocab;
  Map<String, dynamic>? _config;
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
  /// The espeak-ng data (about 1.9 MB) is bundled with the plugin and copied
  /// to the cache on first use; only Russian downloads extra data (8.5 MB,
  /// checksum-verified).
  ///
  /// Three strategies are tried in order: files already cached on the device,
  /// models bundled as Flutter assets under [assetDir], then a download from
  /// Hugging Face (reported through [onProgress]; [cancelToken] cancels it;
  /// every file is verified against its SHA-256). A corrupt cache is deleted
  /// and downloaded once more.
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
  /// Throws an [ArgumentError] for an unsupported [language] or one the model
  /// does not speak.
  Future<void> initialize({
    String language = 'en',
    DownloadProgressCallback? onProgress,
    CancelToken? cancelToken,
    String? espeakDataPath,
    String assetDir = ModelDownloader.defaultAssetDir,
  }) async {
    final lang = TTSLanguage.fromCode(language);
    _requireSupported(lang.code);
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

  void _requireSupported(String code) {
    if (!model.supportsLanguage(code)) {
      throw ArgumentError.value(
        code,
        'language',
        '${model.size.name} does not speak "$code". Languages: '
            '${model.languages.map((l) => l.code).join(', ')}',
      );
    }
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
    if (!await downloader.allFilesExist(model, lang.code)) {
      if (await ModelDownloader.assetsExist(model, lang.code,
          assetDir: assetDir)) {
        await downloader.copyBundledAssets(model, lang.code,
            assetDir: assetDir);
      }
      if (!await downloader.allFilesExist(model, lang.code)) {
        await downloader.downloadLanguage(
          model,
          lang.code,
          onProgress: onProgress,
          cancelToken: cancelToken,
        );
      }
    }
    _checkAlive(generation);
    _Opened opened;
    try {
      opened = await _open(lang, generation);
    } on _CorruptCacheException catch (e) {
      _checkAlive(generation);
      // A file that still matches its checksum is not corrupt: the failure
      // is environmental (out of memory, execution provider...). Report it
      // instead of deleting and re-downloading a good file.
      var intact = true;
      for (final file in e.files) {
        if (!await downloader.cachedFileIsIntact(model, file)) intact = false;
      }
      if (intact) Error.throwWithStackTrace(e.cause, e.stackTrace);
      _log.w('Cached files ${e.files} of ${lang.code} are unusable '
          '(${e.cause}); re-downloading them');
      await downloader.deleteCached(model, e.files);
      await downloader.downloadLanguage(
        model,
        lang.code,
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
      _checkAlive(generation);
      try {
        opened = await _open(lang, generation);
      } on _CorruptCacheException catch (second) {
        // Still bad after a fresh download: report the real problem.
        Error.throwWithStackTrace(second.cause, second.stackTrace);
      }
    }
    if (generation != _generation) {
      // dispose() ran while the files were loading: release what was just
      // built instead of publishing it (sessions belong to the engine and
      // were closed by dispose or by _session).
      opened.runtime.g2p?.dispose();
      _checkAlive(generation);
    }
    _vocab ??= opened.vocab;
    _config ??= opened.config;
    _sampleRate = (opened.config['sample_rate'] as num?)?.toInt() ?? 24000;
    _runtimes[lang.code] = opened.runtime;
    _log.i('KittenTTS ${model.size.name}/${model.precision.name} language '
        '${lang.code} ready');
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

  /// The ONNX session of [file], created once per engine (the single model of
  /// a multilingual model is shared by all its languages).
  Future<OrtSession> _session(String file, int generation) {
    final existing = _sessionFutures[file];
    if (existing != null) return existing;
    final future = () async {
      final path = await ModelDownloader.instance.filePath(model, file);
      final session = await OnnxRuntime()
          .createSession(path, options: runtime.toSessionOptions());
      if (generation != _generation) {
        // dispose() ran while the session was being created.
        await session.close();
        throw StateError('KittenTTS was disposed while a language was loading');
      }
      _sessions[file] = session;
      return session;
    }();
    _sessionFutures[file] = future;
    // A failed creation must not be cached: the next attempt starts over.
    future.then<void>((_) {}, onError: (Object _) {
      if (identical(_sessionFutures[file], future)) {
        _sessionFutures.remove(file);
      }
    });
    return future;
  }

  Future<_Opened> _open(TTSLanguage lang, int generation) async {
    final downloader = ModelDownloader.instance;
    final Map<String, dynamic> config = _config ??
        await _readCached<Map<String, dynamic>>(
          'config.json',
          () async => jsonDecode(
            await File(await downloader.filePath(model, 'config.json'))
                .readAsString(),
          ) as Map<String, dynamic>,
        );
    final Map<String, int> vocab = _vocab ??
        await _readCached(
          'vocab.json',
          () async => parseVocab(
            jsonDecode(
              await File(await downloader.filePath(model, 'vocab.json'))
                  .readAsString(),
            ) as Map<String, dynamic>,
          ),
        );

    final voicesFile = model.voicesFile(lang.code);
    final voices = await _readCached(voicesFile, () async {
      final parsed = parseNpz(
        await File(await downloader.filePath(model, voicesFile)).readAsBytes(),
      );
      if (parsed.isEmpty) {
        throw StateError('Voice pack $voicesFile contains no voices');
      }
      return parsed;
    });
    final modelFile = model.modelFile(lang.code);
    final session =
        await _readCached(modelFile, () => _session(modelFile, generation));
    final espeakVoice = lang.espeakVoice;
    final EspeakG2P? g2p;
    if (espeakVoice != null && !_phonemizers.containsKey(lang.code)) {
      g2p = await EspeakG2P.create(
        dataPath: await downloader.espeakDataPath,
        voice: espeakVoice,
        libraryPath: debugEspeakLibraryPath,
      );
    } else {
      g2p = null;
    }
    return _Opened(
      _LanguageRuntime(
        language: lang,
        session: session,
        voices: voices,
        g2p: g2p,
      ),
      vocab,
      config,
    );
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

  /// The voices of [language] for this engine's model, from the loaded
  /// `config.json` (before any language is loaded, from the built-in catalog,
  /// which holds the same data). The first one is the default.
  ///
  /// Example:
  /// ```dart
  /// for (final v in tts.voices('fr')) {
  ///   print('${v.key}: ${v.description}');
  /// }
  /// ```
  ///
  /// Throws an [ArgumentError] when the model does not speak [language].
  List<TTSVoice> voices(String language) {
    _requireSupported(language);
    final fromConfig = (_config?['voices'] as Map?)?[language] as List?;
    if (fromConfig == null) return model.voices(language);
    return [
      for (final v in fromConfig.cast<Map<String, dynamic>>())
        TTSVoice(
          key: v['key'] as String,
          name: v['name'] as String,
          description: (v['description'] as String?) ?? '',
          language: language,
          gender: TTSVoiceGender.fromDescription(
              (v['description'] as String?) ?? ''),
          size: model.size,
        ),
    ];
  }

  /// Phonemizer of [runtime]'s language for text input.
  FutureOr<String> Function(String) _textG2p(_LanguageRuntime runtime) {
    final code = runtime.language.code;
    final custom = _phonemizers[code];
    if (custom != null) return (text) => custom.phonemize(text, code);
    final g2p = runtime.g2p;
    if (g2p != null) return g2p.call;
    throw UnsupportedError(
      '${runtime.language.name} text cannot be phonemized by the plugin '
      '(there is no espeak-ng voice for it). Either pass a custom '
      'phonemizer: KittenTTS(phonemizers: {"$code": MyPhonemizer()}), or '
      'speak IPA you already have with synthesizeFromPhonemes().',
    );
  }

  Future<List<String>> _chunksOfText(
    _LanguageRuntime runtime,
    String text,
    TTSConfig config,
  ) =>
      frontEnd(
        text,
        g2p: _textG2p(runtime),
        vocab: _vocab!,
        maxPhon: config.maxPhonemesPerChunk,
        version: model.phonemizerVersion,
        language: runtime.language.code,
      );

  Future<List<String>> _chunksOfPhonemes(
    _LanguageRuntime runtime,
    String phonemes,
    TTSConfig config,
  ) =>
      frontEnd(
        phonemes,
        g2p: (s) => s,
        vocab: _vocab!,
        maxPhon: config.maxPhonemesPerChunk,
        version: model.phonemizerVersion,
        language: runtime.language.code,
      );

  /// Converts [text] to the phoneme chunks the model will speak.
  ///
  /// Useful to debug pronunciation. The language must be loaded. The result
  /// is a future because a custom [TTSPhonemizer] may be asynchronous.
  ///
  /// Example:
  /// ```dart
  /// print(await tts.phonemize('Bonjour.', language: 'fr')); // [bɔ̃ʒˈuʁ.]
  /// ```
  ///
  /// Throws an [UnsupportedError] for a language without espeak-ng voice and
  /// without custom phonemizer (Japanese).
  Future<List<String>> phonemize(
    String text, {
    String? language,
    TTSConfig config = const TTSConfig(),
  }) async {
    final runtime = _runtimeFor(language);
    return _chunksOfText(runtime, text, config);
  }

  /// Synthesizes speech from [text].
  ///
  /// Long text is cut into chunks (of at most
  /// [TTSConfig.maxPhonemesPerChunk] phonemes, at sentence ends) that are
  /// synthesized separately and joined with [TTSConfig.gapDuration] of
  /// silence.
  ///
  /// [voice] is a voice key, name or description of the language
  /// (`'juliette'`, `'Gabriel'`; see [voices]); by default the language's
  /// first voice. [voiceMix] blends several voices instead: a map from voice
  /// to weight, normalized to sum 1 (`{'juliette': 0.7, 'gabriel': 0.3}`
  /// averages their style vectors). A negative weight extrapolates: it pushes
  /// the style away from that voice (`{'gabriel': 1.6, 'juliette': -0.6}`
  /// exaggerates what sets Gabriel apart). Strong extrapolation can add
  /// artifacts. [voice] and [voiceMix] are mutually
  /// exclusive. [language] defaults to the one given to the last
  /// [initialize].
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
  /// - [ArgumentError] if [voice] or a [voiceMix] key does not exist for the
  ///   language, if the mix is empty, has a non-finite weight or weights
  ///   summing to zero or less, or if both
  ///   [voice] and [voiceMix] are given
  /// - [UnsupportedError] for Japanese text without a custom phonemizer
  Future<TTSResult> synthesize(
    String text, {
    String? voice,
    Map<String, double>? voiceMix,
    String? language,
    TTSConfig config = const TTSConfig(),
  }) async {
    final runtime = _runtimeFor(language);
    final style = _styleFor(runtime, voice, voiceMix);
    final chunks = await _chunksOfText(runtime, text, config);
    return _synthesizeChunks(runtime, chunks, style, config);
  }

  /// Synthesizes speech from a ready-made IPA phoneme string.
  ///
  /// The string goes through the same FOLD table, vocabulary filter and
  /// chunking as espeak output, but no grapheme-to-phoneme conversion. This is
  /// the way to speak Japanese without a custom phonemizer.
  ///
  /// Example:
  /// ```dart
  /// final result = await tts.synthesizeFromPhonemes('bɔ̃ʒˈuʁ.', language: 'fr');
  /// ```
  Future<TTSResult> synthesizeFromPhonemes(
    String phonemes, {
    String? voice,
    Map<String, double>? voiceMix,
    String? language,
    TTSConfig config = const TTSConfig(),
  }) async {
    final runtime = _runtimeFor(language);
    final style = _styleFor(runtime, voice, voiceMix);
    final chunks = await _chunksOfPhonemes(runtime, phonemes, config);
    return _synthesizeChunks(runtime, chunks, style, config);
  }

  /// Synthesizes [text] chunk by chunk and yields each chunk's audio as soon
  /// as it is ready (kittenml's `generate_stream`).
  ///
  /// Each [TTSResult] is one chunk with fades and silence trimmed as in
  /// [synthesize]; no gap is inserted, so the caller decides the pause (see
  /// [TTSConfig.gapDuration]). Arguments and errors are those of
  /// [synthesize].
  ///
  /// Example:
  /// ```dart
  /// await for (final chunk in tts.synthesizeStream(longText)) {
  ///   await player.play(chunk);
  /// }
  /// ```
  Stream<TTSResult> synthesizeStream(
    String text, {
    String? voice,
    Map<String, double>? voiceMix,
    String? language,
    TTSConfig config = const TTSConfig(),
  }) async* {
    final runtime = _runtimeFor(language);
    final style = _styleFor(runtime, voice, voiceMix);
    final chunks = await _chunksOfText(runtime, text, config);
    for (var i = 0; i < chunks.length; i++) {
      final audio =
          await _synthesizeChunk(runtime, chunks[i], i, style, config);
      yield _resultOf(audio);
    }
  }

  TTSResult _resultOf(Float32List audio) => TTSResult(
        audioData: Float64List.fromList(audio),
        sampleRate: _sampleRate,
        duration: audio.length / _sampleRate,
      );

  /// Resolves a voice query (key, name or description, case-insensitive) to a
  /// key of [runtime]'s voice pack.
  String _voiceKey(_LanguageRuntime runtime, String query) {
    final lang = runtime.language.code;
    final want = query.toLowerCase();
    String? key;
    for (final v in voices(lang)) {
      if (v.key.toLowerCase() == want ||
          v.name.toLowerCase() == want ||
          v.description.toLowerCase() == want) {
        key = v.key;
        break;
      }
    }
    key ??= want;
    if (!runtime.voices.containsKey(key)) {
      throw ArgumentError.value(
        query,
        'voice',
        'Unknown voice for "$lang". Available: ${runtime.voices.keys.join(', ')}',
      );
    }
    return key;
  }

  _Style _styleFor(
    _LanguageRuntime runtime,
    String? voice,
    Map<String, double>? voiceMix,
  ) {
    if (voice != null && voiceMix != null) {
      throw ArgumentError(
          'Pass either voice or voiceMix, not both (voice: "$voice").');
    }
    if (voiceMix != null) {
      if (voiceMix.isEmpty) {
        throw ArgumentError.value(voiceMix, 'voiceMix', 'must not be empty');
      }
      final keys = <String>[];
      final weights = <double>[];
      var sum = 0.0;
      for (final e in voiceMix.entries) {
        if (e.value.isNaN || e.value.isInfinite) {
          throw ArgumentError.value(
              e.value, 'voiceMix', 'weight of "${e.key}" must be finite');
        }
        final key = _voiceKey(runtime, e.key);
        final at = keys.indexOf(key);
        if (at >= 0) {
          weights[at] += e.value;
        } else {
          keys.add(key);
          weights.add(e.value);
        }
        sum += e.value;
      }
      if (sum <= 0) {
        throw ArgumentError.value(
            voiceMix, 'voiceMix', 'weights must sum to more than zero');
      }
      return _Style(
        [for (final k in keys) runtime.voices[k]!],
        [for (final w in weights) w / sum],
      );
    }
    final String key;
    if (voice == null) {
      final preferred = voices(runtime.language.code).first.key;
      key = runtime.voices.containsKey(preferred)
          ? preferred
          : runtime.voices.keys.first;
    } else {
      key = _voiceKey(runtime, voice);
    }
    return _Style([runtime.voices[key]!], const [1.0]);
  }

  Future<Float32List> _synthesizeChunk(
    _LanguageRuntime runtime,
    String chunk,
    int index,
    _Style style,
    TTSConfig config,
  ) async {
    final vocab = _vocab;
    // dispose() (and a later initialize()) replace the runtimes: a synthesis
    // started before must stop instead of using released sessions.
    if (vocab == null || !_runtimes.values.any((r) => identical(r, runtime))) {
      throw StateError('KittenTTS was disposed during synthesis');
    }
    final tokens = assembleTokens(chunk, vocab);
    final (wav, durations) = await _runModel(
      runtime.session,
      tokens,
      style.rowFor(tokens.length),
      config.speed,
    );
    return postprocessChunk(
      wav,
      durations,
      keepStart: index == 0,
      trim: config.trimSilence,
      maxFadeSamples: (config.fadeDuration * _sampleRate).round(),
    );
  }

  Future<TTSResult> _synthesizeChunks(
    _LanguageRuntime runtime,
    List<String> chunks,
    _Style style,
    TTSConfig config,
  ) async {
    final parts = <Float32List>[];
    for (var i = 0; i < chunks.length; i++) {
      parts.add(await _synthesizeChunk(runtime, chunks[i], i, style, config));
    }
    final audio =
        joinChunks(parts, gapSampleCount(config.gapDuration, _sampleRate));
    return _resultOf(audio);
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
    final done = Completer<void>();
    _runs.add(done.future);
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
      _runs.remove(done.future);
      done.complete();
    }
  }

  /// Pre-downloads the files of [model] for [languages] (and the espeak-ng
  /// data), each file verified against its SHA-256.
  ///
  /// Call this before [initialize] to show progress UI when the app did not
  /// bundle the models. [onProgress] counts the files of all the languages
  /// together (shared files once).
  ///
  /// Example:
  /// ```dart
  /// await KittenTTS.preDownloadModels(
  ///   model: TTSModel.mini,
  ///   languages: ['fr', 'ko'],
  ///   onProgress: (done, total, file, p) => print('$file: $p'),
  /// );
  /// ```
  static Future<void> preDownloadModels({
    TTSModel model = TTSModel.nano,
    List<String> languages = const ['en'],
    DownloadProgressCallback? onProgress,
    CancelToken? cancelToken,
  }) async {
    for (final code in languages) {
      TTSLanguage.fromCode(code);
      if (!model.supportsLanguage(code)) {
        throw ArgumentError.value(
            code, 'languages', '${model.size.name} does not speak "$code"');
      }
    }
    await ModelDownloader.instance.ensureEspeakData();
    await ModelDownloader.instance.downloadModel(
      model,
      languages,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
  }

  /// Returns `true` when every language of [languages] can be initialized
  /// without a download: its files and the espeak-ng data are cached, or the
  /// models are bundled.
  static Future<bool> modelsReady({
    TTSModel model = TTSModel.nano,
    List<String> languages = const ['en'],
    String assetDir = ModelDownloader.defaultAssetDir,
  }) async {
    await ModelDownloader.instance.ensureEspeakData();
    for (final code in languages) {
      if (!model.supportsLanguage(code)) return false;
      final ready =
          (await ModelDownloader.instance.allFilesExist(model, code) ||
                  await ModelDownloader.assetsExist(model, code,
                      assetDir: assetDir)) &&
              await ModelDownloader.instance
                  .espeakDataReady(TTSLanguage.fromCode(code));
      if (!ready) return false;
    }
    return true;
  }

  /// Deletes the cached files of [model] for [languages] (all its languages
  /// when `null`) and returns the number of bytes freed.
  ///
  /// A voice pack is kept while the same size's other precision still needs
  /// it; the espeak-ng data is shared by every model and is never deleted.
  /// Dispose the engines using the model first.
  ///
  /// Example:
  /// ```dart
  /// final freed = await KittenTTS.deleteModel(TTSModel.mini);
  /// print('${(freed / 1e6).round()} MB freed');
  /// ```
  static Future<int> deleteModel(
    TTSModel model, {
    List<String>? languages,
  }) =>
      ModelDownloader.instance.deleteModel(model, languages: languages);

  /// Size in bytes of the cache of [model] (what [deleteModel] would free), or
  /// of the whole plugin cache when [model] is `null`.
  static Future<int> cachedBytes({TTSModel? model}) =>
      ModelDownloader.instance.cachedBytes(model: model);

  /// Releases all loaded models and resets the engine.
  ///
  /// After calling this, [initialize] must be called again. Safe to call
  /// multiple times.
  void dispose() {
    _generation++;
    for (final runtime in _runtimes.values) {
      runtime.g2p?.dispose();
    }
    // Sessions still running a chunk are closed once that run finishes, never
    // under it.
    final sessions = [..._sessions.values];
    if (_runs.isEmpty) {
      for (final session in sessions) {
        unawaited(session.close());
      }
    } else {
      unawaited(Future.wait([..._runs]).whenComplete(() {
        for (final session in sessions) {
          unawaited(session.close());
        }
      }));
    }
    _runtimes.clear();
    _pending.clear();
    _sessions.clear();
    _sessionFutures.clear();
    _vocab = null;
    _config = null;
    _currentLanguage = null;
  }
}
