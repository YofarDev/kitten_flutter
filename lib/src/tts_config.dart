/// Configuration for text-to-speech synthesis.
///
/// KittenTTS is a single-pass (non-autoregressive) model, so there is no
/// quality/steps knob: the only tunables are the speaking [speed] and the
/// [gapDuration] inserted between text chunks.
///
/// Example:
/// ```dart
/// final config = TTSConfig(speed: 1.1, gapDuration: 0.25);
/// final result = await tts.synthesize('Bonjour !', config: config);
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
  /// Text longer than 350 phonemes is cut at sentence ends (see
  /// `maxPhonemesPerChunk`) and each chunk is synthesized separately.
  ///
  /// Default: `0.15` (kittenml's `GAP_S`)
  ///
  /// Example:
  /// ```dart
  /// TTSConfig(gapDuration: 0.0) // no pause
  /// TTSConfig(gapDuration: 0.4) // pronounced pause
  /// ```
  final double gapDuration;

  /// Creates a new TTS configuration. All parameters are optional.
  ///
  /// Example:
  /// ```dart
  /// const config = TTSConfig();
  /// const custom = TTSConfig(speed: 1.1, gapDuration: 0.2);
  /// ```
  const TTSConfig({this.speed = 1.0, this.gapDuration = 0.15});

  /// Returns a copy with the given fields replaced.
  TTSConfig copyWith({double? speed, double? gapDuration}) {
    return TTSConfig(
      speed: speed ?? this.speed,
      gapDuration: gapDuration ?? this.gapDuration,
    );
  }

  @override
  String toString() => 'TTSConfig(speed: $speed, gapDuration: $gapDuration)';
}
