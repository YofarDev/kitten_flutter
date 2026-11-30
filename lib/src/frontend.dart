/// Pure text-to-token front end of KittenTTS 2 nano (phonemizer v1).
///
/// Everything here is a faithful port of kittenml's
/// `kittentts2_tiny/frontend` (`phonemize_v1.py`, `__init__.py`) and of
/// `KittenTTS2Tiny._tokens`. The grapheme-to-phoneme step itself is injected
/// as a `String Function(String)` (the raw output of kittenml's
/// `EspeakG2P`), so the whole chain is testable without espeak-ng.
///
/// Pipeline for one text:
/// 1. `g2p(text)` -> strip -> [foldPhonemes] (v1 FOLD table) -> [filterToVocab]
/// 2. at most [maxPhonemesPerChunk] code points: one chunk; otherwise split at
///    sentence ends, phonemize each sentence, wrap at spaces and pack greedily
/// 3. [assembleTokens]: `[0] + ids + [10, 0]`; style row [styleRowIndex]
library;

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

/// Applies the v1 [v1Fold] table to [phonemes].
String foldPhonemes(String phonemes) {
  var ps = phonemes;
  for (final (src, dst) in v1Fold) {
    if (ps.contains(src)) ps = ps.replaceAll(src, dst);
  }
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

/// kittenml `LangG2P.__call__`: raw g2p output -> stripped, folded and
/// vocabulary-filtered phoneme string.
String phonemizeText(
  String text, {
  required String Function(String) g2p,
  required Map<String, int> vocab,
}) {
  final raw = pyStrip(g2p(text));
  return filterToVocab(foldPhonemes(raw), vocab);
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
/// [g2p] is the raw `EspeakG2P` output function (before FOLD / vocab filter).
///
/// Example:
/// ```dart
/// final chunks = frontEnd('Bonjour.', g2p: espeak.call, vocab: vocab);
/// final tokens = assembleTokens(chunks.first, vocab);
/// ```
List<String> frontEnd(
  String text, {
  required String Function(String) g2p,
  required Map<String, int> vocab,
  int maxPhon = maxPhonemesPerChunk,
}) {
  String run(String t) => phonemizeText(t, g2p: g2p, vocab: vocab);

  final whole = run(text);
  if (whole.runes.length <= maxPhon) {
    return whole.isNotEmpty ? [whole] : [];
  }
  final chunks = <String>[];
  var cur = '';
  for (final sentence in splitSentences(text)) {
    if (pyStrip(sentence).isEmpty) continue;
    for (final ps in _wrap(run(sentence), maxPhon)) {
      if (cur.isNotEmpty && cur.runes.length + 1 + ps.runes.length > maxPhon) {
        chunks.add(cur);
        cur = ps;
      } else {
        cur = pyStrip('$cur $ps');
      }
    }
  }
  if (cur.isNotEmpty) chunks.add(cur);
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
