/// Text to IPA conversion with espeak-ng, matching kittenml's `EspeakG2P`
/// (kittentts2_tiny/frontend/espeak.py, phonemizer v1 / version=None).
///
/// CONTRACT (shared between the engine and the phonemizer workstreams):
/// [call] returns exactly what kittenml's `EspeakG2P.__call__(text)[0]`
/// returns: guillemet/paren pre-swaps, the punctuation-preserving espeak
/// backend, e2m folds, `^` and `-` deletion, and `«»` back to `()`.
/// It does NOT apply the v1 FOLD table or the vocab filter; the engine's
/// frontend does those.
library;

/// espeak-ng based grapheme-to-phoneme converter.
///
/// Stub: the FFI implementation replaces the bodies below without changing
/// these signatures.
class EspeakG2P {
  EspeakG2P._(this.voice);

  /// espeak-ng voice name, e.g. `fr-fr`, `en-us`, `de`.
  final String voice;

  /// Loads espeak-ng with the data folder at [dataPath] (the directory that
  /// contains `phontab`, `phondata`, ...) and selects [voice].
  static Future<EspeakG2P> create({
    required String dataPath,
    required String voice,
  }) async {
    throw UnimplementedError('EspeakG2P.create');
  }

  /// Phonemizes [text]. See the library-level contract.
  String call(String text) {
    throw UnimplementedError('EspeakG2P.call');
  }

  /// Releases espeak-ng resources.
  void dispose() {}
}
