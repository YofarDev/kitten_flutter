/// Port of phonemizer 3.6.0's `EspeakBackend` as kittenml configures it:
/// `preserve_punctuation=True, with_stress=True, tie='^',
/// language_switch='remove-flags'`, default separators, `strip=False`.
library;

import 'espeak_ffi.dart';
import 'punctuation.dart';

/// Punctuation-preserving espeak-ng phonemizer backend.
class EspeakBackend {
  /// Creates a backend for [voice] on the shared [runtime].
  EspeakBackend(this._runtime, this.voice);

  final EspeakRuntime _runtime;

  /// espeak-ng language code, e.g. `fr-fr`.
  final String voice;

  final Punctuation _punctuator = Punctuation();

  /// phonemizer's `_ESPEAK_UNDERSCORES_RE`.
  static final RegExp _underscores = RegExp('_+');

  /// phonemizer's `_ESPEAK_FLAGS_RE`, `\(.+?\)` (Python's `.` excludes only
  /// `\n`).
  static final RegExp _languageFlags = RegExp(r'\([^\n]+?\)');

  /// Equivalent of `EspeakBackend.phonemize([text])[0]`.
  String phonemize(String text) {
    final preserved = _punctuator.preserve([text]);
    final chunks = preserved.chunks;

    // Groups of chunks separated by inline marks are also phonemized as a
    // whole, so their words are pronounced in context.
    final groups = _punctuator.inlineGroups(preserved.lines);
    final inputs = <String>[
      ...chunks,
      for (final group in groups) [for (final c in group) chunks[c]].join(' '),
    ];

    _runtime.selectVoice(voice);
    final phonemized = <String>[
      for (final line in inputs)
        _postprocessLine(_runtime.textToPhonemes(line)),
    ];

    final alone = phonemized.sublist(0, chunks.length);
    final context = <ContextGroup>[
      for (var i = 0; i < groups.length; i++)
        ContextGroup(groups[i], phonemized[chunks.length + i]),
    ];
    return _punctuator.restore(alone, preserved.lines, context).first;
  }

  /// Equivalent of `EspeakBackend._postprocess_line` with stress kept, tie
  /// `^`, `remove-flags`, default separators and `strip=False`.
  static String _postprocessLine(String raw) {
    // espeak can split an utterance into several lines because of
    // punctuation: merge them into a single one
    var line = pyStrip(raw).replaceAll('\n', ' ').replaceAll('  ', ' ');

    // espeak-ng bug: extra separators can be added at the end of a word
    // (https://github.com/espeak-ng/espeak-ng/issues/694)
    if (line.contains('__')) {
      line = line.replaceAll(_underscores, '_');
    }
    line = line.replaceAll('_ ', ' ');

    // language switch flags, e.g. "(en)fʊtbɔːl(fr)", are removed
    line = line.replaceAll(_languageFlags, '');
    if (line.isEmpty) {
      return '';
    }

    // the tie U+0361 becomes '^'; words are re-joined with a space and the
    // last word is followed by a space as well
    final words = [
      for (final word in line.split(' ')) pyStrip(word).replaceAll('͡', '^'),
    ];
    return '${words.join(' ')} ';
  }
}
