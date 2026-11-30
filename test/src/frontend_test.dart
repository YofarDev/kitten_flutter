import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_flutter/src/frontend.dart';

import 'fixture_loader.dart';

void main() {
  final vocab = parseVocab(loadFixture('vocab.json'));
  final cases = (loadFixture('frontend_cases.json')['cases'] as List)
      .cast<Map<String, dynamic>>();

  group('golden fixtures (kittenml)', () {
    for (final c in cases) {
      test('${c['id']}: phonemes, chunks, tokens and style row match',
          () async {
        final raw = <String, String>{
          for (final call in (c['g2p_calls'] as List))
            (call as Map)['text'] as String: call['raw'] as String,
        };
        final calls = <String>[];
        String fakeG2p(String text) {
          calls.add(text);
          final out = raw[text];
          if (out == null) fail('unexpected g2p call for: "$text"');
          return out;
        }

        final chunks = await frontEnd(
          c['text'] as String,
          g2p: fakeG2p,
          vocab: vocab,
          maxPhon: c['max_phon'] as int,
        );

        // Same sequence of g2p calls as kittenml.
        expect(
          calls,
          [for (final call in c['g2p_calls'] as List) (call as Map)['text']],
        );
        expect(chunks, (c['chunks'] as List).cast<String>());

        final expectedTokens =
            (c['tokens'] as List).map((t) => (t as List).cast<int>()).toList();
        final tokens = [for (final ch in chunks) assembleTokens(ch, vocab)];
        expect(tokens, expectedTokens);
        expect(
          [for (final t in tokens) styleRowIndex(t.length, 510)],
          (c['style_index'] as List).cast<int>(),
        );
      });

      test('${c['id']}: per-call folded phonemes match', () async {
        for (final call in c['g2p_calls'] as List) {
          final m = call as Map<String, dynamic>;
          expect(
            await phonemizeText(
              m['text'] as String,
              g2p: (_) => m['raw'] as String,
              vocab: vocab,
            ),
            m['phonemes'],
          );
        }
      });
    }

    test('fixtures cover chunking (>1 chunk) and empty output', () {
      expect(cases.any((c) => (c['chunks'] as List).length > 1), isTrue);
      expect(cases.any((c) => (c['chunks'] as List).isEmpty), isTrue);
    });

    test('long single sentence is wrapped at a space below 350', () {
      final c = cases.firstWhere((c) => c['id'] == 'fr_long_sentence');
      final chunks = (c['chunks'] as List).cast<String>();
      expect(chunks.length, 2);
      expect(chunks.first.runes.length, lessThanOrEqualTo(350));
    });
  });

  group('foldPhonemes', () {
    test('narrow no-break space becomes a plain space', () {
      expect(foldPhonemes('a b'), 'a b');
    });

    test('syllabic and dental marks are deleted, not converted', () {
      expect(foldPhonemes('n̩̪̯̍'), 'n');
    });

    test('letters are folded', () {
      expect(foldPhonemes('ɭɫɵε'), 'lløɛ');
    });

    test('brackets, control bytes and inverted marks are removed', () {
      expect(foldPhonemes('{a}[b]¿¡\u0005\u0008c'), 'abc');
    });
  });

  group('filterToVocab', () {
    test('drops symbols missing from the vocabulary', () {
      expect(filterToVocab('a-b^c€', vocab), 'abc');
    });

    test('keeps the combining tilde (nasal vowels) and stress marks', () {
      expect(filterToVocab('ɔ̃ˈˌː', vocab), 'ɔ̃ˈˌː');
    });

    test('ASCII g is not in the vocabulary, IPA ɡ is', () {
      expect(filterToVocab('gɡ', vocab), 'ɡ');
    });
  });

  group('pyStrip', () {
    test('strips Unicode whitespace like Python', () {
      expect(pyStrip('   abc \n'), 'abc');
      expect(pyStrip('   '), '');
    });
  });

  group('splitSentences', () {
    test('splits after .!?… followed by whitespace', () {
      expect(splitSentences('A. B! C? D… E'), ['A.', 'B!', 'C?', 'D…', 'E']);
    });

    test('does not split on a dot without trailing whitespace', () {
      expect(splitSentences('18.5 degrés'), ['18.5 degrés']);
    });

    test('splits after CJK stops with zero width', () {
      expect(splitSentences('你好。再见！'), ['你好。', '再见！', '']);
    });

    test('consumes the whole whitespace run (including U+202F)', () {
      expect(splitSentences('A.  \nB'), ['A.', 'B']);
    });
  });

  group('frontEnd', () {
    String identity(String s) => s;

    test('empty text gives no chunks', () async {
      expect(await frontEnd('', g2p: identity, vocab: vocab), isEmpty);
    });

    test('short text is a single chunk', () async {
      expect(await frontEnd('abc.', g2p: identity, vocab: vocab), ['abc.']);
    });

    test('long text is packed greedily at sentence ends', () async {
      final chunks = await frontEnd(
        'aaaa. bbbb. cccc.',
        g2p: identity,
        vocab: vocab,
        maxPhon: 11,
      );
      expect(chunks, ['aaaa. bbbb.', 'cccc.']);
    });

    test('a sentence longer than the limit is cut at the last space', () async {
      final chunks = await frontEnd(
        'aaa bbb ccc ddd',
        g2p: identity,
        vocab: vocab,
        maxPhon: 8,
      );
      expect(chunks, ['aaa bbb', 'ccc ddd']);
    });

    test('hard cut when there is no space', () async {
      final chunks =
          await frontEnd('abcdefhijk', g2p: identity, vocab: vocab, maxPhon: 4);
      expect(chunks, ['abcd', 'efhi', 'jk']);
    });

    test('an asynchronous g2p works like a synchronous one', () async {
      final chunks = await frontEnd(
        'aaaa. bbbb. cccc.',
        g2p: (s) async => s,
        vocab: vocab,
        maxPhon: 11,
      );
      expect(chunks, ['aaaa. bbbb.', 'cccc.']);
    });

    test('maxPhonemesPerChunk is 350', () {
      expect(maxPhonemesPerChunk, 350);
    });
  });

  group('phonemizer v2', () {
    final v2Vocab = parseVocab(loadFixture('vocab_v2.json'));

    test('mini adds only U+0289 (id 29) to the nano vocabulary', () {
      expect(v2Vocab.keys.toSet().difference(vocab.keys.toSet()), {'\u0289'});
      expect(v2Vocab['\u0289'], 29);
      for (final e in vocab.entries) {
        expect(v2Vocab[e.key], e.value, reason: e.key);
      }
    });

    test('foldExtra: thin space and tab become spaces, quotes and marks go',
        () {
      expect(foldExtra('a\u2009b\tc'), 'a b c');
      expect(foldExtra('«a» \u2018b\u2019 \'c\' ~ · #'), 'a b c   ');
      expect(foldExtra('g'), '\u0261');
    });

    test('foldPhonemes v2 is v1 plus foldExtra, v1 stays unchanged', () {
      expect(foldPhonemes('{g}\u202f\u2009', version: 'v2'), '\u0261  ');
      expect(foldPhonemes('{g}', version: 'v1'), 'g');
    });

    test('Hindi: danda and double danda become a full stop before g2p',
        () async {
      final seen = <String>[];
      final out = await phonemizeText(
        'a\u0964 b\u0965',
        g2p: (t) {
          seen.add(t);
          return t;
        },
        vocab: v2Vocab,
        version: 'v2',
        language: 'hi',
      );
      expect(seen, ['a. b.']);
      expect(out, 'a. b.');
    });

    test('Hindi: r.h and r. inside a word become the flap', () {
      expect(hindiFlapRules('sˈʌr.səʈʰ', 'x'), 'sˈʌɽsəʈʰ');
      expect(hindiFlapRules('pˈər.hə', 'x'), 'pˈəɽʰə');
      // word-final "r." stays a real "r" + full stop without a flap letter
      expect(hindiFlapRules('bʰˈir.', 'भीड'), 'bʰˈir.');
      expect(hindiFlapRules('bʰˈir. x', 'भीड़'), 'bʰˈiɽ x');
      expect(hindiFlapRules('bʰˈir.', 'भीड\u093c'), 'bʰˈiɽ');
      // sentence punctuation after r. is not a flap
      expect(hindiFlapRules('ar., b', 'x'), 'ar., b');
    });

    test('English on v2 filters with the v1 vocabulary, then folds', () async {
      final chunks = await frontEnd(
        'a\u0289g',
        g2p: (s) => s,
        vocab: v2Vocab,
        version: 'v2',
        language: 'en',
      );
      // ʉ is dropped, ASCII g survives the filter only if the vocab has it:
      // it does not, so nothing is left to fold.
      expect(chunks, ['a']);
      final other = await frontEnd(
        'a\u0289',
        g2p: (s) => s,
        vocab: v2Vocab,
        version: 'v2',
        language: 'fr',
      );
      expect(other, ['a\u0289']);
    });

    test('v1 ignores v2 folds', () async {
      final chunks = await frontEnd('a\u2009b', g2p: (s) => s, vocab: vocab);
      expect(chunks.single, anyOf('ab', 'a b'));
      expect(chunks.single.contains('\u2009'), isFalse);
    });
  });

  group('assembleTokens', () {
    test('wraps ids with 0 ... 10 0', () {
      expect(assembleTokens('a b', vocab), [0, 43, 16, 44, 10, 0]);
    });

    test('empty phonemes give [0, 10, 0]', () {
      expect(assembleTokens('', vocab), [0, 10, 0]);
    });

    test('unknown characters are skipped', () {
      expect(assembleTokens('a€b', vocab), [0, 43, 44, 10, 0]);
    });

    test('parentheses fall back to the comma id when not in the vocab', () {
      final small = {',': 3, 'a': 43};
      expect(assembleTokens('(a)', small), [0, 3, 43, 3, 10, 0]);
      expect(assembleTokens('(a)', vocab), [0, 12, 43, 13, 10, 0]);
    });

    test('nasal vowels are two tokens', () {
      expect(assembleTokens('ɔ̃', vocab), [0, 76, 17, 10, 0]);
    });
  });

  group('styleRowIndex', () {
    test('is tokenCount - 1', () {
      expect(styleRowIndex(30, 510), 29);
    });

    test('is clamped to the last row', () {
      expect(styleRowIndex(1000, 510), 509);
    });
  });
}
