import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_tts_flutter/src/phonemizer/punctuation.dart';

String _show(PreservedText p) {
  final lines = [
    for (final line in p.lines)
      [
        for (final part in line)
          part.isChunk ? '${part.chunkIndex}' : '"${part.mark}"',
      ].join(' '),
  ];
  return '${p.chunks} | ${lines.join(' / ')}';
}

void main() {
  final punctuation = Punctuation();

  group('pyStrip', () {
    test('strips Python whitespace, including U+202F and U+001C', () {
      expect(pyStrip('  a b  \n'), 'a b');
      expect(pyStrip('\u001cx\u001f'), 'x');
    });

    test('does not strip U+FEFF (not whitespace in Python)', () {
      expect(pyStrip('﻿x'), '﻿x');
    });
  });

  group('preserve', () {
    test('docstring example', () {
      final p = punctuation.preserve(['hello, my world!', 'ok']);
      expect(_show(p), '[hello, my world, ok] | 0 ", " 1 "!" / 2');
    });

    test('keeps decimal separators between digits', () {
      expect(
        _show(punctuation.preserve(['18,5 et 3.14.'])),
        '[18,5 et 3.14] | 0 "."',
      );
    });

    test('splits a separator not between two digits', () {
      expect(
        _show(punctuation.preserve(['a,5 et 5, b'])),
        '[a, 5 et 5, b] | 0 "," 1 ", " 2',
      );
    });

    test('marks swallow surrounding spaces, including U+202F', () {
      expect(
        _show(punctuation.preserve(['Quoi ! Oui'])),
        '[Quoi, Oui] | 0 " ! " 1',
      );
    });

    test('empty and whitespace-only lines', () {
      expect(_show(punctuation.preserve([''])), '[] | ');
      expect(_show(punctuation.preserve(['   '])), '[   ] | 0');
    });
  });

  group('inline groups and restore', () {
    test('quotes form a group, commas do not', () {
      final p = punctuation.preserve(['a “b, c” d']);
      expect(_show(p), '[a, b, c, d] | 0 " “" 1 ", " 2 "” " 3');
      expect(punctuation.inlineGroups(p.lines), [
        [0, 1],
        [2, 3],
      ]);
    });

    test('restore puts marks back and drops the space before them', () {
      final p = punctuation.preserve(['hello, my world!']);
      expect(
        punctuation.restore(['hɛlˈo ', 'maɪ wˈɜːld '], p.lines, const []),
        ['hɛlˈo, maɪ wˈɜːld! '],
      );
    });

    test('context replaces the chunk phonemes when word counts match', () {
      final p = punctuation.preserve(['a (b c) d']);
      final groups = punctuation.inlineGroups(p.lines);
      expect(groups, [
        [0, 1, 2],
      ]);
      final out = punctuation.restore(
        ['A ', 'B C ', 'D '],
        p.lines,
        [
          const ContextGroup([0, 1, 2], 'A B C D ')
        ],
      );
      expect(out, ['A (B C) D ']);
    });

    test('context is ignored when word counts differ', () {
      final p = punctuation.preserve(['a (b c) d']);
      final out = punctuation.restore(
        ['A ', 'B C ', 'D '],
        p.lines,
        [
          const ContextGroup([0, 1, 2], 'A B C X D ')
        ],
      );
      expect(out, ['A (B C) D ']);
    });
  });
}
