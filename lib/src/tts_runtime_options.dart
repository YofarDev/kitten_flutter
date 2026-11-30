import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

/// ONNX Runtime settings of a [KittenTTS] engine.
///
/// They are applied to every session the engine creates. The defaults let
/// ONNX Runtime choose the thread counts and run on the CPU.
///
/// Example:
/// ```dart
/// final tts = KittenTTS(
///   model: TTSModel.mini,
///   runtime: const TTSRuntimeOptions(
///     intraOpNumThreads: 2,
///     providers: [OrtProvider.XNNPACK, OrtProvider.CPU],
///   ),
/// );
/// ```
///
/// See also:
/// - [KittenTTS] which takes the options
class TTSRuntimeOptions {
  /// Creates runtime options. All parameters are optional.
  const TTSRuntimeOptions({
    this.intraOpNumThreads,
    this.interOpNumThreads,
    this.providers = const [],
  });

  /// Threads used inside one operator, or `null` for ONNX Runtime's choice.
  final int? intraOpNumThreads;

  /// Threads used to run operators in parallel, or `null` for ONNX Runtime's
  /// choice.
  final int? interOpNumThreads;

  /// Execution providers in order of preference (for example
  /// [OrtProvider.XNNPACK], [OrtProvider.CORE_ML], [OrtProvider.NNAPI]); a
  /// provider that is not available falls back to the next one. Empty means
  /// the default CPU provider.
  final List<OrtProvider> providers;

  /// The equivalent [OrtSessionOptions], or `null` when nothing is set.
  OrtSessionOptions? toSessionOptions() {
    if (intraOpNumThreads == null &&
        interOpNumThreads == null &&
        providers.isEmpty) {
      return null;
    }
    return OrtSessionOptions(
      intraOpNumThreads: intraOpNumThreads,
      interOpNumThreads: interOpNumThreads,
      providers: providers.isEmpty ? null : List.of(providers),
    );
  }

  @override
  String toString() =>
      'TTSRuntimeOptions(intraOpNumThreads: $intraOpNumThreads, '
      'interOpNumThreads: $interOpNumThreads, providers: $providers)';
}
