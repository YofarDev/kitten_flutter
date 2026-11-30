/// Text to IPA conversion with espeak-ng, matching kittenml's `EspeakG2P`
/// (kittentts2_tiny/frontend/espeak.py, phonemizer v1 / version=None).
///
/// CONTRACT (shared between the engine and the phonemizer workstreams):
/// [EspeakG2P.call] returns exactly what kittenml's
/// `EspeakG2P.__call__(text)[0]` returns: guillemet/paren pre-swaps, the
/// punctuation-preserving espeak backend, e2m folds, `^` and `-` deletion,
/// and `«»` back to `()`. It does NOT apply the v1 FOLD table or the vocab
/// filter; the engine's frontend does those.
///
/// espeak-ng is GPLv3+ and keeps global state: all instances share one
/// process-wide runtime (see `EspeakRuntime`), so use it from one isolate at
/// a time.
library;

import 'espeak_backend.dart';
import 'espeak_ffi.dart';
import 'punctuation.dart';

/// espeak-ng based grapheme-to-phoneme converter.
///
/// Example:
/// ```dart
/// final g2p = await EspeakG2P.create(
///   dataPath: '/path/to/espeak-ng-data',
///   voice: 'fr-fr',
/// );
/// print(g2p('Bonjour tout le monde.')); // bɔ̃ʒˈuʁ tulmˈɔ̃d.
/// g2p.dispose();
/// ```
class EspeakG2P {
  EspeakG2P._(this.voice, this._runtime, this._backend);

  /// espeak-ng voice name, e.g. `fr-fr`, `en-us`, `de`.
  final String voice;

  final EspeakRuntime _runtime;
  final EspeakBackend _backend;
  bool _disposed = false;

  /// kittenml's `e2m` table (version None), sorted by key as kittenml does.
  static final List<MapEntry<String, String>> _e2m = (<String, String>{
    'a^ɪ': 'I',
    'a^ʊ': 'W',
    'd^z': 'ʣ',
    'd^ʒ': 'ʤ',
    'e^ɪ': 'A',
    'o^ʊ': 'O',
    'ə^ʊ': 'Q',
    's^s': 'S',
    't^s': 'ʦ',
    't^ʃ': 'ʧ',
    'ɔ^ɪ': 'Y',
  }.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key)));

  /// Loads espeak-ng with the data folder at [dataPath] (the directory that
  /// contains `phontab`, `phondata`, ... or its parent holding
  /// `espeak-ng-data`) and selects [voice].
  ///
  /// [libraryPath] overrides the platform default espeak-ng shared library
  /// (useful for tests).
  ///
  /// Throws [ArgumentError] for an unknown [voice] or missing data, and
  /// [StateError] if espeak-ng cannot be initialized.
  static Future<EspeakG2P> create({
    required String dataPath,
    required String voice,
    String? libraryPath,
  }) async {
    final runtime = EspeakRuntime.acquire(
      dataPath: dataPath,
      libraryPath: libraryPath,
    );
    try {
      runtime.selectVoice(voice);
    } on Object {
      runtime.release();
      rethrow;
    }
    return EspeakG2P._(voice, runtime, EspeakBackend(runtime, voice));
  }

  /// Phonemizes [text]. See the library-level contract.
  String call(String text) {
    if (_disposed) {
      throw StateError('EspeakG2P used after dispose()');
    }
    // Angles to curly quotes, then parentheses to angles.
    text = text
        .replaceAll('«', '“')
        .replaceAll('»', '”')
        .replaceAll('(', '«')
        .replaceAll(')', '»');
    var ps = pyStrip(_backend.phonemize(text));
    for (final e in _e2m) {
      ps = ps.replaceAll(e.key, e.value);
    }
    // Delete any remaining tie characters and hyphens, then angles back to
    // parentheses.
    return ps
        .replaceAll('^', '')
        .replaceAll('-', '')
        .replaceAll('«', '(')
        .replaceAll('»', ')');
  }

  /// Releases espeak-ng resources. Safe to call more than once.
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _runtime.release();
  }
}
