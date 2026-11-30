import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_tts_flutter/src/phonemizer/espeak_g2p.dart';

import 'espeak_test_env.dart';

class _Fixture {
  _Fixture(this.voice, this.text, this.expected);
  final String voice;
  final String text;
  final String expected;
}

List<_Fixture> _loadFixtures() {
  final raw =
      File('test/fixtures/phonemizer/espeak_g2p.json').readAsStringSync();
  return [
    for (final e in (jsonDecode(raw) as List).cast<Map<String, dynamic>>())
      _Fixture(
        e['voice'] as String,
        e['text'] as String,
        e['expected'] as String,
      ),
  ];
}

void main() {
  final env = EspeakTestEnv.resolve();
  final skip = env == null ? EspeakTestEnv.skipMessage : null;
  final fixtures = _loadFixtures();

  group('EspeakG2P matches kittenml (${fixtures.length} fixtures)', () {
    test('fixtures cover the required voices', () {
      final voices = fixtures.map((f) => f.voice).toSet();
      expect(
        voices,
        containsAll(['fr-fr', 'en-us', 'de', 'es', 'it', 'pt-br', 'ru', 'hi']),
      );
    });

    test('one G2P per voice, fixtures in generation order', () async {
      final g2ps = <String, EspeakG2P>{};
      try {
        for (final f in fixtures) {
          final g2p = g2ps[f.voice] ??= await EspeakG2P.create(
            dataPath: env!.dataPath,
            voice: f.voice,
            libraryPath: env.libraryPath,
          );
          expect(g2p(f.text), f.expected, reason: '${f.voice}: ${f.text}');
        }
      } finally {
        for (final g in g2ps.values) {
          g.dispose();
        }
      }
    }, skip: skip);

    test('voices interleaved (shared global espeak state)', () async {
      final g2ps = <String, EspeakG2P>{};
      try {
        for (final voice in fixtures.map((f) => f.voice).toSet()) {
          g2ps[voice] = await EspeakG2P.create(
            dataPath: env!.dataPath,
            voice: voice,
            libraryPath: env.libraryPath,
          );
        }
        // reverse order, so voices alternate
        for (final f in fixtures.reversed) {
          expect(
            g2ps[f.voice]!(f.text),
            f.expected,
            reason: '${f.voice}: ${f.text}',
          );
        }
      } finally {
        for (final g in g2ps.values) {
          g.dispose();
        }
      }
    }, skip: skip);

    test('fresh G2P for every fixture (no state leaks)', () async {
      for (final f in fixtures) {
        final g2p = await EspeakG2P.create(
          dataPath: env!.dataPath,
          voice: f.voice,
          libraryPath: env.libraryPath,
        );
        try {
          expect(g2p(f.text), f.expected, reason: '${f.voice}: ${f.text}');
        } finally {
          g2p.dispose();
        }
      }
    }, skip: skip);
  });

  group('EspeakG2P lifecycle', () {
    test('dispose is idempotent and calls after dispose throw', () async {
      final g2p = await EspeakG2P.create(
        dataPath: env!.dataPath,
        voice: 'fr-fr',
        libraryPath: env.libraryPath,
      );
      g2p.dispose();
      g2p.dispose();
      expect(() => g2p('bonjour'), throwsStateError);
    }, skip: skip);

    test('unknown voice throws and does not leak the runtime', () async {
      await expectLater(
        EspeakG2P.create(
          dataPath: env!.dataPath,
          voice: 'xx-nope',
          libraryPath: env.libraryPath,
        ),
        throwsArgumentError,
      );
      // runtime was released: a re-create works
      final g2p = await EspeakG2P.create(
        dataPath: env.dataPath,
        voice: 'fr-fr',
        libraryPath: env.libraryPath,
      );
      expect(g2p('Bonjour'), isNotEmpty);
      g2p.dispose();
    }, skip: skip);

    test('missing data folder throws ArgumentError', () async {
      await expectLater(
        EspeakG2P.create(
          dataPath: '/nonexistent/espeak-ng-data',
          voice: 'fr-fr',
          libraryPath: env?.libraryPath,
        ),
        throwsArgumentError,
      );
    }, skip: skip);

    test('data folder given as its parent works', () async {
      final parent = Directory.systemTemp.createTempSync('kitten_espeak_');
      try {
        Link('${parent.path}/espeak-ng-data').createSync(env!.dataPath);
        final g2p = await EspeakG2P.create(
          dataPath: parent.path,
          voice: 'fr-fr',
          libraryPath: env.libraryPath,
        );
        expect(g2p('Bonjour tout le monde.'), 'bɔ̃ʒˈuʁ tulmˈɔ̃d.');
        g2p.dispose();
      } finally {
        parent.deleteSync(recursive: true);
      }
    }, skip: skip);

    test('data path longer than espeak-ng\'s 160-byte buffer works', () async {
      final base = Directory.systemTemp.createTempSync('kitten_espeak_long_');
      try {
        final long =
            Directory('${base.path}/${'d' * 60}/${'e' * 60}/${'f' * 60}')
              ..createSync(recursive: true);
        final data = '${long.path}/espeak-ng-data';
        Link(data).createSync(env!.dataPath);
        expect(data.length, greaterThan(160));
        final g2p = await EspeakG2P.create(
          dataPath: data,
          voice: 'fr-fr',
          libraryPath: env.libraryPath,
        );
        expect(g2p('Bonjour tout le monde.'), 'bɔ̃ʒˈuʁ tulmˈɔ̃d.');
        g2p.dispose();
      } finally {
        base.deleteSync(recursive: true);
      }
    }, skip: skip);
  });
}
