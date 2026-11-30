/// Port of `phonemizer.punctuation.Punctuation` (phonemizer 3.6.0).
///
/// espeak-ng silently drops punctuation, so phonemizer "hides" it from the
/// engine: the text is cut at each punctuation mark, the punctuation-free
/// chunks are phonemized apart, and the marks are put back afterwards. This
/// file reproduces that bookkeeping exactly (including the digit-protected
/// `,` / `.` decimal separators and the in-context phonemization of chunks
/// separated by inline marks such as quotes and brackets).
///
/// The word separator is fixed to a single space and the phone / syllable
/// separators to the empty string (phonemizer's `default_separator`), which
/// is what kittenml uses.
library;

/// Characters Python's `str.isspace()` (and `\s` in `re`) treat as space.
bool _isPySpace(int c) {
  return (c >= 0x09 && c <= 0x0d) ||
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
}

/// Python's `str.strip()` with no argument.
String pyStrip(String s) {
  var start = 0;
  var end = s.length;
  while (start < end && _isPySpace(s.codeUnitAt(start))) {
    start++;
  }
  while (end > start && _isPySpace(s.codeUnitAt(end - 1))) {
    end--;
  }
  return s.substring(start, end);
}

/// One part of a split line: either the index of a chunk or a mark.
///
/// Mirrors the `Union[int, str]` list entries of phonemizer's `preserve()`.
class LinePart {
  /// Creates a chunk part referring to chunk [chunkIndex].
  const LinePart.chunk(this.chunkIndex) : mark = null;

  /// Creates a punctuation-mark part.
  const LinePart.mark(this.mark) : chunkIndex = null;

  /// Index into the chunk list, or `null` for a mark.
  final int? chunkIndex;

  /// The punctuation mark text (with its surrounding spaces), or `null`.
  final String? mark;

  /// Whether this part is a chunk index.
  bool get isChunk => chunkIndex != null;
}

/// Result of [Punctuation.preserve].
class PreservedText {
  /// Creates a preserved-text result.
  const PreservedText(this.chunks, this.lines);

  /// The punctuation-free chunks to phonemize.
  final List<String> chunks;

  /// For each input line, its ordered parts (chunk indices and marks).
  final List<List<LinePart>> lines;
}

/// A group of consecutive chunks (separated by inline marks) phonemized as a
/// whole, with the resulting phonemes.
class ContextGroup {
  /// Creates a context group.
  const ContextGroup(this.chunks, this.phonemized);

  /// Indices of the chunks of the group.
  final List<int> chunks;

  /// The group phonemized as a whole.
  final String phonemized;
}

/// Hides punctuation from the phonemizer backend and restores it afterwards.
class Punctuation {
  /// Creates a punctuation processor for [marks] (default: phonemizer's).
  Punctuation([String marks = defaultMarks]) {
    _marksRe = _buildRegex(marks);
  }

  /// phonemizer's `_DEFAULT_MARKS`.
  static const String defaultMarks = ';:,.!?¡¿—…"«»“”(){}[]';

  static const String _decimalSeparators = ',.';

  /// phonemizer's `_INLINE_MARKS`: marks that do not break the utterance.
  static const String _inlineMarks = '"«»“”‘’„‹›()[]{}';

  /// Word separator (phonemizer `default_separator.word`).
  static const String _sepWord = ' ';

  // Python's `\s`, spelled out because Dart's `\s` differs (it includes
  // U+FEFF and lacks U+001C-U+001F and U+0085).
  static const String _space = r'[\t\n\x0b\x0c\r\x1c-\x20\x85\xa0  -     　]';

  late final RegExp _marksRe;

  static String _escapeClassChar(String ch) {
    return r'\]^-['.contains(ch) || ch == r'\' ? '\\$ch' : ch;
  }

  static RegExp _buildRegex(String marks) {
    final unique = <String>{...marks.split('')};
    final decimals =
        unique.where(_decimalSeparators.contains).toList(growable: false);
    final others = unique
        .where((m) => !_decimalSeparators.contains(m))
        .toList(growable: false);

    final alternatives = <String>[];
    if (others.isNotEmpty) {
      alternatives.add('[${others.map(_escapeClassChar).join()}]');
    }
    if (decimals.isNotEmpty) {
      final escaped = decimals.map(_escapeClassChar).join();
      alternatives.add('(?<![0-9])[$escaped]');
      alternatives.add('[$escaped](?![0-9])');
    }
    if (alternatives.isEmpty) {
      return RegExp('(?!)');
    }
    return RegExp(
      '($_space*(?:${alternatives.join('|')})+$_space*)+',
    );
  }

  /// Whether [mark] does not break the utterance (quotes and brackets).
  static bool isInline(String mark) {
    final m = mark.split('').where((c) => !_isPySpace(c.codeUnitAt(0)));
    final chars = m.toList();
    return chars.isNotEmpty && chars.every(_inlineMarks.contains);
  }

  /// Splits [lines] into chunks and marks, see phonemizer's `preserve()`.
  PreservedText preserve(List<String> lines) {
    final chunks = <String>[];
    final result = <List<LinePart>>[];
    for (final line in lines) {
      final parts = <LinePart>[];
      var cursor = 0;
      for (final match in _marksRe.allMatches(line)) {
        if (match.start > cursor) {
          parts.add(LinePart.chunk(chunks.length));
          chunks.add(line.substring(cursor, match.start));
        }
        parts.add(LinePart.mark(match.group(0)!));
        cursor = match.end;
      }
      if (cursor < line.length) {
        parts.add(LinePart.chunk(chunks.length));
        chunks.add(line.substring(cursor));
      }
      result.add(parts);
    }
    return PreservedText(chunks, result);
  }

  /// Groups of consecutive chunks separated by inline marks only.
  List<List<int>> inlineGroups(List<List<LinePart>> lines) {
    final groups = <List<int>>[];
    for (final parts in lines) {
      var group = <int>[];
      for (var num = 0; num < parts.length; num++) {
        final part = parts[num];
        if (!part.isChunk) {
          continue;
        }
        if (group.isNotEmpty &&
            num >= 2 &&
            parts[num - 2].chunkIndex == group.last &&
            isInline(parts[num - 1].mark ?? '')) {
          group.add(part.chunkIndex!);
        } else {
          if (group.length > 1) {
            groups.add(group);
          }
          group = [part.chunkIndex!];
        }
      }
      if (group.length > 1) {
        groups.add(group);
      }
    }
    return groups;
  }

  static List<String> _words(String text) =>
      text.split(_sepWord).where((w) => w.isNotEmpty).toList();

  /// Splits a group phonemized as a whole at its inline marks, one part per
  /// chunk, or `null` when the marks cannot be placed for sure.
  static List<String>? _context(
    List<String> text,
    List<int> group,
    String phonemized,
  ) {
    final counts = [for (final c in group) _words(text[c]).length];
    if (!counts.every((c) => c != 0) ||
        _words(phonemized).length != counts.fold<int>(0, (a, b) => a + b)) {
      return null;
    }

    // cut before the first word of each chunk but the first one
    final starts = <int>{};
    var acc = 0;
    for (final c in counts.sublist(0, counts.length - 1)) {
      acc += c;
      starts.add(acc);
    }
    final pieces = phonemized.split(_sepWord);
    final cuts = <int>[0];
    var nwords = 0;
    for (var num = 0; num < pieces.length; num++) {
      if (pieces[num].isNotEmpty) {
        if (starts.contains(nwords)) {
          cuts.add(num);
        }
        nwords++;
      }
    }
    cuts.add(pieces.length);
    return [
      for (var i = 0; i < cuts.length - 1; i++)
        pieces.sublist(cuts[i], cuts[i + 1]).join(_sepWord),
    ];
  }

  /// Restores the punctuation: reverse of [preserve], see phonemizer's
  /// `restore()` (with `strip=False`).
  List<String> restore(
    List<String> text,
    List<List<LinePart>> lines,
    List<ContextGroup> context,
  ) {
    // chunk index -> (line number, position in line)
    final position = <int, (int, int)>{};
    for (var num = 0; num < lines.length; num++) {
      for (var pos = 0; pos < lines[num].length; pos++) {
        final part = lines[num][pos];
        if (part.isChunk) {
          position[part.chunkIndex!] = (num, pos);
        }
      }
    }

    // the chunks of the groups phonemized in context, replacing the chunks
    // phonemized alone, when their marks can be placed
    final inContext = <int, String>{};
    for (final group in context) {
      final places = [for (final c in group.chunks) position[c]];
      if (places.contains(null)) {
        continue;
      }
      var consistent = true;
      for (var i = 0; i < places.length - 1; i++) {
        final first = places[i]!;
        final second = places[i + 1]!;
        if (second != (first.$1, first.$2 + 2) ||
            !isInline(lines[first.$1][first.$2 + 1].mark ?? '')) {
          consistent = false;
          break;
        }
      }
      if (!consistent) {
        continue;
      }
      final parts = _context(text, group.chunks, group.phonemized);
      if (parts != null) {
        for (var i = 0; i < group.chunks.length; i++) {
          inContext[group.chunks[i]] = parts[i];
        }
      }
    }

    final punctuatedText = <String>[];
    for (final line in lines) {
      var current = '';
      String? mark;
      for (final part in line) {
        if (!part.isChunk) {
          // remove the last word separator before the mark, and replace its
          // internal spaces with the word separator
          if (current.endsWith(_sepWord)) {
            current = current.substring(0, current.length - _sepWord.length);
          }
          mark = part.mark!.replaceAll(' ', _sepWord);
          current += mark;
        } else {
          final chunk = inContext[part.chunkIndex!] ?? text[part.chunkIndex!];
          // a chunk phonemized as nothing does not follow the mark
          if (chunk.isNotEmpty) {
            current += chunk;
            mark = null;
          }
        }
      }
      // a final mark is followed by a word separator (strip=False)
      if (mark != null && !mark.endsWith(_sepWord)) {
        current += _sepWord;
      }
      punctuatedText.add(current);
    }
    return punctuatedText;
  }
}
