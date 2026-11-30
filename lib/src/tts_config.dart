/// Configuration for text-to-speech synthesis.
///
/// KittenTTS is a single-pass (non-autoregressive) model, so there is no
/// quality/steps knob. The tunables are the speaking [speed], the pause
/// between chunks ([gapDuration]) and the audio post-processing kittenml
/// applies to every chunk ([fadeDuration], [trimSilence]), plus how long a
/// chunk may be ([maxPhonemesPerChunk]). The defaults reproduce kittenml
/// exactly.
///
/// Example:
/// ```dart
/// final config = TTSConfig(speed: 1.1, gapDuration: 0.25);
/// final result = await tts.synthesize('Bonjour !', config: config);
///
/// // Raw model output: no silence cut, no fades, no pause between chunks.
/// const raw = TTSConfig(trimSilence: false, fadeDuration: 0, gapDuration: 0);
/// ```
///
/// See also:
/// - [speed] for adjusting the speaking rate
/// - [gapDuration] for controlling pauses between chunks
class TTSConfig {
  /// Speaking speed multiplier (values above `1.0` speak faster).
  ///
  /// It is fed straight to the model's `speed` input, as kittenml does.
  ///
  /// Default: `1.0`
  ///
  /// Example:
  /// ```dart
  /// TTSConfig(speed: 0.8) // slower
  /// TTSConfig(speed: 1.2) // faster
  /// ```
  final double speed;

  /// Silence in seconds inserted between two text chunks.
  ///
  /// Text longer than [maxPhonemesPerChunk] phonemes is cut at sentence ends
  /// and each chunk is synthesized separately.
  ///
  /// Default: `0.15` (kittenml's `GAP_S`)
  ///
  /// Example:
  /// ```dart
  /// TTSConfig(gapDuration: 0.0) // no pause
  /// TTSConfig(gapDuration: 0.4) // pronounced pause
  /// ```
  final double gapDuration;

  /// Length in seconds of the linear fade-in and fade-out applied to every
  /// chunk. `0` disables the fades.
  ///
  /// kittenml fades `min(120, length / 8)` samples at 24 kHz, which is 5 ms.
  /// A chunk never fades over more than an eighth of its length.
  ///
  /// Default: `0.005`
  final double fadeDuration;

  /// Whether to cut the model's silence the way kittenml does: the leading
  /// pause of every chunk but the first, and the frames of the end token at
  /// the end of every chunk. With `false` the raw model output is kept.
  ///
  /// Default: `true`
  final bool trimSilence;

  /// Longest phoneme string (in code points) synthesized in one pass. Longer
  /// text is cut at sentence ends, then at spaces (kittenml's `MAX_PHON`).
  ///
  /// Default: `350`
  final int maxPhonemesPerChunk;

  /// Creates a new TTS configuration. All parameters are optional.
  ///
  /// Example:
  /// ```dart
  /// const config = TTSConfig();
  /// const custom = TTSConfig(speed: 1.1, gapDuration: 0.2);
  /// ```
  const TTSConfig({
    this.speed = 1.0,
    this.gapDuration = 0.15,
    this.fadeDuration = 0.005,
    this.trimSilence = true,
    this.maxPhonemesPerChunk = 350,
  })  : assert(speed > 0, 'speed must be positive'),
        assert(gapDuration >= 0, 'gapDuration must not be negative'),
        assert(fadeDuration >= 0, 'fadeDuration must not be negative'),
        assert(maxPhonemesPerChunk > 0, 'maxPhonemesPerChunk must be positive');

  /// Returns a copy with the given fields replaced.
  TTSConfig copyWith({
    double? speed,
    double? gapDuration,
    double? fadeDuration,
    bool? trimSilence,
    int? maxPhonemesPerChunk,
  }) {
    return TTSConfig(
      speed: speed ?? this.speed,
      gapDuration: gapDuration ?? this.gapDuration,
      fadeDuration: fadeDuration ?? this.fadeDuration,
      trimSilence: trimSilence ?? this.trimSilence,
      maxPhonemesPerChunk: maxPhonemesPerChunk ?? this.maxPhonemesPerChunk,
    );
  }

  @override
  String toString() => 'TTSConfig(speed: $speed, gapDuration: $gapDuration, '
      'fadeDuration: $fadeDuration, trimSilence: $trimSilence, '
      'maxPhonemesPerChunk: $maxPhonemesPerChunk)';
}
