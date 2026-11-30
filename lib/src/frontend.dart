/// Pure text-to-token front end of the KittenTTS 2 models (phonemizer v1 for
/// pico and nano, v2 for mini).
///
/// Everything here is a faithful port of kittenml's
/// `kittentts2_tiny/frontend` (`phonemize_v1.py`, `phonemize_v2.py`,
/// `__init__.py`) and of `KittenTTS2Tiny._tokens`. The grapheme-to-phoneme
/// step itself is injected as a function (the raw output of kittenml's
/// `EspeakG2P`, or a custom [TTSPhonemizer]), so the whole chain is testable
/// without espeak-ng.
///
/// Pipeline for one text:
/// 1. `g2p(text)` -> strip -> [foldPhonemes] (v1 FOLD table, plus FOLD_EXTRA
///    and the Hindi rules for v2) -> [filterToVocab]
/// 2. at most [maxPhonemesPerChunk] code points: one chunk; otherwise split at
///    sentence ends, phonemize each sentence, wrap at spaces and pack greedily
/// 3. [assembleTokens]: `[0] + ids + [10, 0]`; style row [styleRowIndex]
library;

import 'dart:async';

/// kittenml `MAX_PHON`: longest phoneme string synthesized in one chunk.
const int maxPhonemesPerChunk = 350;

/// kittenml `END_TOKEN` (vocab id of `…`).
const int endToken = 10;

/// kittenml phonemizer v1 `FOLD` table, **in application order**
/// (`str.replace` over the dict in insertion order).
const List<(String, String)> v1Fold = [
  ('̪', ''), // dental mark (ar)
  ('̩', ''), // syllabic mark: deleted in v1 (not converted to ᵊ)
  ('̍', ''), // vertical line above
  ('̯', ''), // non-syllabic (da)
  ('ɭ', 'l'), // retroflex l (ru)
  ('ɫ', 'l'), // velarized l (tr)
  ('ɵ', 'ø'), // barred o -> o-slash (sv)
  ('ε', 'ɛ'), // Greek epsilon -> open-mid e (da)
  ('\u0005', ''),
  ('\u0006', ''),
  ('\u0007', ''),
  ('\u0008', ''),
  ('{', ''),
  ('}', ''),
  ('[', ''),
  (']', ''),
  ('¿', ''), // inverted ?
  ('¡', ''), // inverted !
  (' ', ' '), // French narrow no-break space -> space
];

/// kittenml phonemizer v2 `FOLD_EXTRA`, **in application order**: applied after
/// the v1 table (v2's `FOLD` is `{**v1.FOLD, **FOLD_EXTRA}`).
const List<(String, String)> v2FoldExtra = [
  ('\u2009', ' '), // thin space (fr)
  ('\t', ' '),
  ('«', ''),
  ('»', ''),
  ('\u2018', ''), // left single quote
  ('\u2019', ''), // right single quote
  ("'", ''),
  ('~', ''),
  ('·', ''),
  ('#', ''),
  ('g', 'ɡ'), // ASCII g -> IPA ɡ (U+0261)
];

/// Python `str.isspace` for one code point (what `str.strip()` and `\s` use).
bool isPySpace(int c) =>
    (c >= 0x09 && c <= 0x0d) ||
    (c >= 0x1c && c <= 0x20) ||
    c == 0x85 ||
    c == 0xa0 ||
    c == 0x1680 ||
    (c >= 0x2000 && c <= 0x200a) ||
    c == 0x2028 ||
    c == 0x2029 ||
    c == 0x202f ||
    c == 0x205f ||
    c == 0x3000;

/// Python `str.strip()` (Unicode whitespace as defined by [isPySpace]).
String pyStrip(String s) {
  final cps = s.runes.toList();
  var start = 0;
  var end = cps.length;
  while (start < end && isPySpace(cps[start])) {
    start++;
  }
  while (end > start && isPySpace(cps[end - 1])) {
    end--;
  }
  if (start == 0 && end == cps.length) return s;
  return String.fromCharCodes(cps.sublist(start, end));
}

/// Parses `vocab.json` content (symbol -> id).
Map<String, int> parseVocab(Map<String, dynamic> json) =>
    {for (final e in json.entries) e.key: (e.value as num).toInt()};

/// Applies [v1Fold] to [phonemes]; with [version] `v2` also [v2FoldExtra]
/// (kittenml's v2 `FOLD`).
String foldPhonemes(String phonemes, {String version = 'v1'}) {
  var ps = phonemes;
  for (final (src, dst) in v1Fold) {
    if (ps.contains(src)) ps = ps.replaceAll(src, dst);
  }
  if (version == 'v2') ps = foldExtra(ps);
  return ps;
}

/// kittenml `phonemize_v2.fold_extra`: only the v2 additions to the v1 table.
String foldExtra(String phonemes) {
  var ps = phonemes;
  for (final (src, dst) in v2FoldExtra) {
    if (ps.contains(src)) ps = ps.replaceAll(src, dst);
  }
  return ps;
}

/// kittenml v2 text map for Hindi: the danda `।` and double danda `॥` become
/// `.` **before** espeak-ng, so the sentence end is kept.
String hindiTextMap(String text) =>
    text.replaceAll('\u0964', '.').replaceAll('\u0965', '.');

/// `_HI_FLAP`: a flap letter in the source text (precomposed ड़ ढ़, or ड ढ
/// followed by a nukta).
final RegExp _hindiFlap = RegExp('[\u095c\u095d]|[\u0921\u0922]\u093c');

/// kittenml v2 Hindi post-rules on the folded phonemes of [text]: espeak-ng
/// writes the flaps ड़ / ढ़ as ASCII `r.` / `r.h`, which become `ɽ` / `ɽʰ`.
/// An `r.` inside a word is always the flap; a word-final one only when the
/// text holds a flap letter (there it could also be `r` plus a full stop).
String hindiFlapRules(String phonemes, String text) {
  var ps = phonemes.replaceAll('r.h', 'ɽʰ');
  // re.sub(r"r\.(?=[^\s.,?!;:…])", "ɽ", ps)
  const stops = {0x2e, 0x2c, 0x3f, 0x21, 0x3b, 0x3a, 0x2026};
  final out = StringBuffer();
  var i = 0;
  while (i < ps.length) {
    if (ps.codeUnitAt(i) == 0x72 &&
        i + 2 < ps.length &&
        ps.codeUnitAt(i + 1) == 0x2e) {
      final next = ps.codeUnitAt(i + 2);
      if (!isPySpace(next) && !stops.contains(next)) {
        out.write('ɽ');
        i += 2;
        continue;
      }
    }
    out.writeCharCode(ps.codeUnitAt(i));
    i++;
  }
  ps = out.toString();
  if (_hindiFlap.hasMatch(text)) ps = ps.replaceAll('r.', 'ɽ');
  return ps;
}

/// Drops every code point that is not a key of [vocab].
String filterToVocab(String phonemes, Map<String, int> vocab) {
  final out = StringBuffer();
  for (final rune in phonemes.runes) {
    final ch = String.fromCharCode(rune);
    if (vocab.containsKey(ch)) out.write(ch);
  }
  return out.toString();
}

/// The vocabulary a language filters with: English on the v2 models filters
/// with the v1 symbol set (the vocabulary without `ʉ`, U+0289), as kittenml
/// does; every other case uses [vocab] itself.
Map<String, int> filterVocabFor(
  Map<String, int> vocab, {
  required String version,
  required String language,
}) {
  if (version == 'v2' && language == 'en') {
    return {
      for (final e in vocab.entries)
        if (e.key != '\u0289') e.key: e.value,
    };
  }
  return vocab;
}

/// kittenml `LangG2P.__call__`: raw g2p output -> stripped, folded and
/// vocabulary-filtered phoneme string.
///
/// [version] is the model's phonemizer version (`v1` or `v2`) and [language]
/// the language code (the v2 rules differ for `hi` and `en`). [g2p] may be
/// synchronous or asynchronous.
Future<String> phonemizeText(
  String text, {
  required FutureOr<String> Function(String) g2p,
  required Map<String, int> vocab,
  String version = 'v1',
  String language = '',
}) =>
    _phonemize(
      text,
      g2p,
      filterVocabFor(vocab, version: version, language: language),
      version,
      language,
    );

Future<String> _phonemize(
  String text,
  FutureOr<String> Function(String) g2p,
  Map<String, int> filterVocab,
  String version,
  String language,
) async {
  final v2 = version == 'v2';
  // English on v2 folds with v1 first; FOLD_EXTRA is applied to each chunk.
  final englishV2 = v2 && language == 'en';
  final hindi = v2 && language == 'hi';
  final input = hindi ? hindiTextMap(text) : text;
  final raw = pyStrip(await g2p(input));
  var ps = foldPhonemes(raw, version: englishV2 ? 'v1' : version);
  if (hindi) ps = hindiFlapRules(ps, input);
  // phonemize_v2.phonemize_lang: ASCII leftovers of the CJK G2Ps (Latin
  // capitals, digits, "-") are stripped for ja and zh.
  if (v2 && (language == 'ja' || language == 'zh')) {
    ps = ps.replaceAll(RegExp(r'[-0-9A-Z]'), '');
  }
  return filterToVocab(ps, filterVocab);
}

/// Python `re.split(r"(?<=[.!?…।])\s+|(?<=[。！？])", text)`.
List<String> splitSentences(String text) {
  const afterSpace = {0x2e, 0x21, 0x3f, 0x2026, 0x964}; // . ! ? … ।
  const zeroWidth = {0x3002, 0xff01, 0xff1f}; // 。 ！ ？
  final cps = text.runes.toList();
  final n = cps.length;
  final pieces = <String>[];
  var start = 0;
  var i = 1;
  while (i <= n) {
    final prev = cps[i - 1];
    if (afterSpace.contains(prev) && i < n && isPySpace(cps[i])) {
      var j = i;
      while (j < n && isPySpace(cps[j])) {
        j++;
      }
      pieces.add(String.fromCharCodes(cps.sublist(start, i)));
      start = j;
      i = j + 1;
      continue;
    }
    if (zeroWidth.contains(prev)) {
      pieces.add(String.fromCharCodes(cps.sublist(start, i)));
      start = i;
    }
    i++;
  }
  pieces.add(String.fromCharCodes(cps.sublist(start)));
  return pieces;
}

/// kittenml `_wrap`: cuts one over-long phoneme string at spaces.
Iterable<String> _wrap(String ps, int maxPhon) sync* {
  var cps = ps.runes.toList();
  while (cps.length > maxPhon) {
    var cut = cps.lastIndexOf(0x20, maxPhon - 1);
    if (cut <= 0) cut = maxPhon;
    yield String.fromCharCodes(cps.sublist(0, cut));
    cps = pyStrip(String.fromCharCodes(cps.sublist(cut))).runes.toList();
  }
  if (cps.isNotEmpty) yield String.fromCharCodes(cps);
}

/// kittenml `front_end`: text -> phoneme chunks (each at most [maxPhon] code
/// points). An empty text, or one that yields no phonemes, gives `[]`.
///
/// [g2p] is the raw `EspeakG2P` output function (before FOLD / vocab filter),
/// or a custom phonemizer. [version] (`v1` / `v2`) and [language] select the
/// model's phonemizer rules.
///
/// Example:
/// ```dart
/// final chunks = await frontEnd('Bonjour.', g2p: espeak.call, vocab: vocab);
/// final tokens = assembleTokens(chunks.first, vocab);
/// ```
Future<List<String>> frontEnd(
  String text, {
  required FutureOr<String> Function(String) g2p,
  required Map<String, int> vocab,
  int maxPhon = maxPhonemesPerChunk,
  String version = 'v1',
  String language = '',
}) async {
  final filterVocab =
      filterVocabFor(vocab, version: version, language: language);
  Future<String> run(String t) =>
      _phonemize(t, g2p, filterVocab, version, language);

  final chunks = <String>[];
  final whole = await run(text);
  if (whole.runes.length <= maxPhon) {
    if (whole.isNotEmpty) chunks.add(whole);
  } else {
    var cur = '';
    for (final sentence in splitSentences(text)) {
      if (pyStrip(sentence).isEmpty) continue;
      for (final ps in _wrap(await run(sentence), maxPhon)) {
        if (cur.isNotEmpty &&
            cur.runes.length + 1 + ps.runes.length > maxPhon) {
          chunks.add(cur);
          cur = ps;
        } else {
          cur = pyStrip('$cur $ps');
        }
      }
    }
    if (cur.isNotEmpty) chunks.add(cur);
  }
  if (version == 'v2' && language == 'en') {
    return [for (final c in chunks) foldExtra(c)];
  }
  return chunks;
}

/// kittenml `KittenTTS2Tiny._tokens`: `[0] + ids + [10, 0]`.
///
/// Characters absent from [vocab] are skipped; `(` and `)` fall back to the
/// id of `,` when the vocabulary lacks them.
List<int> assembleTokens(String phonemes, Map<String, int> vocab) {
  final ids = <int>[0];
  for (final rune in phonemes.runes) {
    final ch = String.fromCharCode(rune);
    final id = vocab[ch];
    if (id != null) {
      ids.add(id);
    } else if ((ch == '(' || ch == ')') && vocab.containsKey(',')) {
      ids.add(vocab[',']!);
    }
  }
  ids
    ..add(endToken)
    ..add(0);
  return ids;
}

/// Voice-pack row used for a chunk: `min(tokenCount - 1, rows - 1)`.
int styleRowIndex(int tokenCount, int rows) {
  final index = tokenCount - 1;
  final last = rows - 1;
  return index < last ? index : last;
}
