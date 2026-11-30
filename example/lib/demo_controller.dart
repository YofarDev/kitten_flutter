import 'dart:async';
import 'dart:io' show Platform;

import 'package:audioplayers/audioplayers.dart' show PlayerState;
import 'package:material_ui/material_ui.dart';
import 'package:kitten_flutter/kitten_flutter.dart';
import 'package:logger/logger.dart';

final Logger _log = Logger(printer: SimplePrinter());

/// Result line of the last synthesis.
class SynthesisStats {
  const SynthesisStats({
    required this.synthMs,
    required this.audioSeconds,
    required this.chunks,
    required this.model,
  });

  final int synthMs;
  final double audioSeconds;

  /// Number of chunks, or `null` when unknown (synthesis from phonemes).
  final int? chunks;
  final TTSModel model;

  double get realTimeFactor =>
      audioSeconds == 0 ? 0 : (synthMs / 1000) / audioSeconds;

  @override
  String toString() =>
      'Synthesis $synthMs ms | audio ${audioSeconds.toStringAsFixed(2)} s | '
      'RTF ${realTimeFactor.toStringAsFixed(2)} | '
      'chunks ${chunks ?? '-'} | ${model.size.name} ${model.precision.name}';
}

/// State and actions of the demo. One engine per model; switching model (or
/// runtime options) disposes the old engine and creates a new one.
class DemoController extends ChangeNotifier {
  DemoController() {
    _engine = _createEngine();
    _playerSub = _player.playerStateStream.listen((state) {
      _playing = state == PlayerState.playing;
      notifyListeners();
    });
    _applyLanguageDefaults();
    refreshDownloaded();
  }

  // Selection.
  TTSModel _model = TTSModel.nano;
  String _language = 'fr';
  String _voice = '';
  bool _mix = false;
  String _voice2 = '';
  double _mixRatio = 0.5;

  // Config.
  double speed = 1.0;
  double gap = 0.15;
  double fadeMs = 5;
  bool trimSilence = true;
  double maxPhonemes = 350;
  bool streaming = false;

  // Runtime.
  int threads = 0; // 0 = ONNX Runtime's choice
  OrtProvider? _provider;

  final TextEditingController textController = TextEditingController();
  final TextEditingController phonemesController = TextEditingController();

  late KittenTTS _engine;
  final TTSAudioPlayer _player = TTSAudioPlayer();
  StreamSubscription<PlayerState>? _playerSub;
  bool _disposed = false;
  bool _cancelRequested = false;

  Set<String> _downloaded = {};
  bool _busy = false;
  bool _playing = false;
  String _status = 'Pick a language and press Speak.';
  double? _progress;
  String? _error;
  SynthesisStats? _stats;

  TTSModel get model => _model;
  String get language => _language;
  String get voice => _voice;
  bool get mix => _mix;
  String get voice2 => _voice2;
  double get mixRatio => _mixRatio;
  OrtProvider? get provider => _provider;
  Set<String> get downloaded => _downloaded;
  bool get busy => _busy;
  bool get playing => _playing;
  String get status => _status;
  double? get progress => _progress;
  String? get error => _error;
  SynthesisStats? get stats => _stats;

  List<TTSVoice> get voices => _model.voices(_language);
  bool get textSupported => _model.supportsText(_language);

  /// Providers offered by the dropdown on this platform.
  List<OrtProvider?> get providerChoices => [
        null,
        OrtProvider.XNNPACK,
        if (Platform.isIOS || Platform.isMacOS) OrtProvider.CORE_ML,
        if (Platform.isAndroid) OrtProvider.NNAPI,
      ];

  /// Megabytes to run the selected language from an empty cache.
  double get languageMb => _model.downloadBytes(_language) / 1e6;

  /// Megabytes to download every language of the model.
  double get allLanguagesMb {
    var total = 0;
    var first = true;
    for (final l in _model.languages) {
      total += _model.downloadBytes(l.code, includeShared: first);
      first = false;
    }
    return total / 1e6;
  }

  KittenTTS _createEngine() {
    final providers = _provider == null ? <OrtProvider>[] : [_provider!, OrtProvider.CPU];
    return KittenTTS(
      model: _model,
      runtime: TTSRuntimeOptions(
        intraOpNumThreads: threads == 0 ? null : threads,
        providers: providers,
      ),
    );
  }

  void _replaceEngine() {
    _engine.dispose();
    _engine = _createEngine();
  }

  void _applyLanguageDefaults() {
    final voices = _model.voices(_language);
    _voice = voices.first.key;
    _voice2 = (voices.length > 1 ? voices[1] : voices.first).key;
    textController.text = _sampleFor(_language);
    phonemesController.text =
        _language == 'ja' ? TTSTestStrings.japanesePhonemes : '';
  }

  static String _sampleFor(String language) => language == 'fr'
      ? 'Bonjour, comment allez-vous aujourd\'hui ?\n'
          'Il y a 18,5 degrés dehors, et le soleil se couche sur la ville.\n'
          'Les petits chats dorment tranquillement près de la fenêtre.'
      : TTSTestStrings.forLanguage(language);

  void _set(void Function() change) {
    if (_disposed) return;
    change();
    notifyListeners();
  }

  // Selection changes.

  void selectModel(TTSModel model) {
    if (_busy || model == _model) return;
    final sizeChanged = model.size != _model.size;
    _model = model;
    if (!model.supportsLanguage(_language)) _language = 'fr';
    _replaceEngine();
    if (sizeChanged) _applyLanguageDefaults();
    _stats = null;
    _error = null;
    _status = 'Model ${model.size.name} ${model.precision.name} selected.';
    notifyListeners();
    refreshDownloaded();
  }

  void selectLanguage(String code) {
    if (_busy) return;
    _language = code;
    _applyLanguageDefaults();
    _error = null;
    notifyListeners();
  }

  void selectVoice(String key) => _set(() => _voice = key);
  void selectVoice2(String key) => _set(() => _voice2 = key);
  void setMix(bool v) => _set(() => _mix = v);
  void setMixRatio(double v) => _set(() => _mixRatio = v);
  void setSpeed(double v) => _set(() => speed = v);
  void setGap(double v) => _set(() => gap = v);
  void setFadeMs(double v) => _set(() => fadeMs = v);
  void setTrim(bool v) => _set(() => trimSilence = v);
  void setMaxPhonemes(double v) => _set(() => maxPhonemes = v);
  void setStreaming(bool v) => _set(() => streaming = v);

  void setThreads(int v) {
    if (_busy) return;
    threads = v;
    _replaceEngine();
    notifyListeners();
  }

  void setProvider(OrtProvider? p) {
    if (_busy) return;
    _provider = p;
    _replaceEngine();
    notifyListeners();
  }

  void resetText() => _set(() {
        textController.text = _sampleFor(_language);
        if (_language == 'ja') {
          phonemesController.text = TTSTestStrings.japanesePhonemes;
        }
      });

  TTSConfig get config => TTSConfig(
        speed: speed,
        gapDuration: gap,
        fadeDuration: fadeMs / 1000,
        trimSilence: trimSilence,
        maxPhonemesPerChunk: maxPhonemes.round(),
      );

  // Voice arguments: either one voice, or a mix of two.
  ({String? voice, Map<String, double>? mix}) get _voiceArgs {
    if (!_mix || _voice == _voice2 || _mixRatio <= 0 || _mixRatio >= 1) {
      final single = !_mix || _voice == _voice2
          ? _voice
          : (_mixRatio >= 1 ? _voice2 : _voice);
      return (voice: single, mix: null);
    }
    return (voice: null, mix: {_voice: 1 - _mixRatio, _voice2: _mixRatio});
  }

  // Cache state.

  Future<void> refreshDownloaded() async {
    final model = _model;
    final ready = <String>{};
    try {
      for (final l in model.languages) {
        if (await KittenTTS.modelsReady(model: model, languages: [l.code])) {
          ready.add(l.code);
        }
      }
    } catch (e, st) {
      _log.w('Cache check failed', error: e, stackTrace: st);
    }
    if (model == _model) _set(() => _downloaded = ready);
  }

  // Actions.

  Future<void> _ensureLoaded() async {
    if (_engine.loadedLanguages.contains(_language)) return;
    _set(() {
      _status = 'Checking model files...';
      _progress = null;
    });
    await _engine.initialize(
      language: _language,
      onProgress: (completed, total, file, fileProgress) {
        _set(() {
          _progress = fileProgress;
          _status = 'Downloading (${completed.clamp(0, total)}/$total) $file '
              '${(fileProgress * 100).round()}%';
        });
      },
    );
  }

  /// Runs [action] with the busy flag, shows errors in the UI.
  Future<void> _run(String label, Future<void> Function() action) async {
    if (_busy) return;
    _set(() {
      _busy = true;
      _error = null;
      _progress = null;
    });
    try {
      await action();
    } catch (e, st) {
      _log.e('$label failed', error: e, stackTrace: st);
      _set(() {
        _error = '$label failed: $e';
        _status = 'Error.';
      });
    } finally {
      _set(() {
        _busy = false;
        _progress = null;
      });
      unawaited(refreshDownloaded());
    }
  }

  /// Speaks the text, or the phoneme field when the language has no text
  /// phonemizer (Japanese).
  Future<void> speak() {
    if (!textSupported) return speakPhonemes();
    return _run('Synthesis', () async {
      final text = textController.text.trim();
      if (text.isEmpty) return;
      await _ensureLoaded();
      _set(() => _status = 'Synthesizing...');
      final args = _voiceArgs;
      final cfg = config;
      final model = _model;
      if (streaming) {
        await _speakStreaming(text, args, cfg, model);
        return;
      }
      final chunks = (await _engine.phonemize(
        text,
        language: _language,
        config: cfg,
      ))
          .length;
      final watch = Stopwatch()..start();
      final result = await _engine.synthesize(
        text,
        voice: args.voice,
        voiceMix: args.mix,
        language: _language,
        config: cfg,
      );
      watch.stop();
      _finish(result.duration, watch.elapsedMilliseconds, chunks, model);
      await _player.play(result);
    });
  }

  Future<void> _speakStreaming(
    String text,
    ({String? voice, Map<String, double>? mix}) args,
    TTSConfig cfg,
    TTSModel model,
  ) async {
    _cancelRequested = false;
    final iterator = StreamIterator(_engine.synthesizeStream(
      text,
      voice: args.voice,
      voiceMix: args.mix,
      language: _language,
      config: cfg,
    ));
    var playback = Future<void>.value();
    var synthMs = 0;
    var audio = 0.0;
    var chunks = 0;
    try {
      while (true) {
        final watch = Stopwatch()..start();
        final has = await iterator.moveNext();
        watch.stop();
        if (!has || _cancelRequested) break;
        synthMs += watch.elapsedMilliseconds;
        final chunk = iterator.current;
        audio += chunk.duration;
        chunks++;
        _set(() => _status = 'Streaming chunk $chunks...');
        // Chunks play in order while the next one is being synthesized.
        playback = playback.then((_) async {
          if (_cancelRequested) return;
          await _playAndWait(chunk);
          if (!_cancelRequested && cfg.gapDuration > 0) {
            await Future<void>.delayed(
                Duration(milliseconds: (cfg.gapDuration * 1000).round()));
          }
        });
      }
    } finally {
      await iterator.cancel();
    }
    _finish(audio, synthMs, chunks, model);
    await playback;
  }

  Future<void> _playAndWait(TTSResult chunk) async {
    final done = Completer<void>();
    final sub = _player.playerStateStream.listen((s) {
      if ((s == PlayerState.completed || s == PlayerState.stopped) &&
          !done.isCompleted) {
        done.complete();
      }
    });
    try {
      await _player.play(chunk);
      await done.future.timeout(
        Duration(milliseconds: (chunk.duration * 1000).round() + 5000),
        onTimeout: () {},
      );
    } finally {
      await sub.cancel();
    }
  }

  void _finish(double audioSeconds, int synthMs, int? chunks, TTSModel model) {
    _log.i('Synthesized ${audioSeconds.toStringAsFixed(2)} s in $synthMs ms');
    _set(() {
      _stats = SynthesisStats(
        synthMs: synthMs,
        audioSeconds: audioSeconds,
        chunks: chunks,
        model: model,
      );
      _status = 'Playing...';
    });
  }

  /// Fills the phoneme field with the IPA of the text.
  Future<void> showPhonemes() => _run('Phonemize', () async {
        if (!textSupported) {
          phonemesController.text = TTSTestStrings.japanesePhonemes;
          _set(() => _status = 'Japanese has no text phonemizer: sample IPA.');
          return;
        }
        await _ensureLoaded();
        final chunks = await _engine.phonemize(
          textController.text.trim(),
          language: _language,
          config: config,
        );
        _set(() {
          phonemesController.text = chunks.join(' ');
          _status = 'Phonemes ready: edit them and press Speak phonemes.';
        });
      });

  Future<void> speakPhonemes() => _run('Synthesis from phonemes', () async {
        final ipa = phonemesController.text.trim();
        if (ipa.isEmpty) {
          _set(() => _status = 'The phoneme field is empty.');
          return;
        }
        await _ensureLoaded();
        _set(() => _status = 'Synthesizing...');
        final args = _voiceArgs;
        final watch = Stopwatch()..start();
        final result = await _engine.synthesizeFromPhonemes(
          ipa,
          voice: args.voice,
          voiceMix: args.mix,
          language: _language,
          config: config,
        );
        watch.stop();
        _finish(result.duration, watch.elapsedMilliseconds, null, _model);
        await _player.play(result);
      });

  Future<void> stop() async {
    _cancelRequested = true;
    await _player.stop();
  }

  Future<void> downloadAll() => _run('Download', () async {
        final codes = [for (final l in _model.languages) l.code];
        await KittenTTS.preDownloadModels(
          model: _model,
          languages: codes,
          onProgress: (completed, total, file, fileProgress) {
            _set(() {
              _progress = fileProgress;
              _status = 'Downloading (${completed.clamp(0, total)}/$total) '
                  '$file ${(fileProgress * 100).round()}%';
            });
          },
        );
        _set(() => _status = 'All ${codes.length} languages downloaded.');
      });

  Future<void> deleteCache() => _run('Delete cache', () async {
        final model = _model;
        _replaceEngine(); // release the sessions before deleting the files
        final freed = await KittenTTS.deleteModel(model);
        _set(() => _status =
            'Deleted the ${model.size.name} cache: ${(freed / 1e6).toStringAsFixed(1)} MB freed.');
      });

  @override
  void dispose() {
    _disposed = true;
    _playerSub?.cancel();
    textController.dispose();
    phonemesController.dispose();
    _player.dispose();
    _engine.dispose();
    super.dispose();
  }
}
