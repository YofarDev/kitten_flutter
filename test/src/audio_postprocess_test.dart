import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_flutter/src/audio_postprocess.dart';
import 'package:kitten_flutter/src/frontend.dart';

import 'fixture_loader.dart';

double maxAbsDiff(Float32List a, Float32List b) {
  var m = 0.0;
  for (var i = 0; i < a.length; i++) {
    m = math.max(m, (a[i] - b[i]).abs());
  }
  return m;
}

void main() {
  final vocab = parseVocab(loadFixture('vocab.json'));
  final frontendCases = {
    for (final c in (loadFixture('frontend_cases.json')['cases'] as List))
      (c as Map)['id']: c,
  };

  for (final name in [
    'fr_short',
    'fr_numbers',
    'fr_two_sentences_small_max',
    'en_short',
  ]) {
    test('golden $name: post-processing matches kittenml (< 1e-5)', () {
      final fx = loadFixture('audio_$name.json');
      final chunksFx = (fx['chunks'] as List).cast<Map<String, dynamic>>();
      final parts = <Float32List>[];
      for (var i = 0; i < chunksFx.length; i++) {
        final c = chunksFx[i];
        final wav = decodeFloat32(c['wav_b64'] as String);
        expect(wav.length, c['wav_len']);
        parts.add(postprocessChunk(
          wav,
          (c['durations'] as List).cast<int>(),
          keepStart: i == 0,
        ));
      }
      final out = joinChunks(parts, fx['gap_samples'] as int);
      final expected = decodeFloat32(fx['final_b64'] as String);
      expect(out.length, expected.length);
      expect(maxAbsDiff(out, expected), lessThan(1e-5));
    });

    test('golden $name: frontend tokens and style row match the audio run', () {
      final fx = loadFixture('audio_$name.json');
      final fc = frontendCases[fx['case']] as Map<String, dynamic>;
      expect(
        [for (final c in fx['chunks'] as List) (c as Map)['tokens']],
        fc['tokens'],
      );
      expect(
        [for (final c in fx['chunks'] as List) (c as Map)['style_index']],
        fc['style_index'],
      );
      expect(vocab.isNotEmpty, isTrue);
    });
  }

  group('postprocessChunk', () {
    Float32List ones(int n) => Float32List.fromList(List.filled(n, 1.0));

    test('clips to [-1, 1]', () {
      final w = Float32List.fromList(List.filled(8, 3.0)..[3] = -5.0);
      final out = postprocessChunk(w, [1], keepStart: true);
      expect(out.reduce(math.max), lessThanOrEqualTo(1.0));
      expect(out.reduce(math.min), greaterThanOrEqualTo(-1.0));
    });

    test('cuts the end-token frames and the lead of non-first chunks', () {
      // 8 frames, 100 samples each (spf = 100)
      final w = ones(800);
      final first = postprocessChunk(w, [3, 2, 3], keepStart: true);
      expect(first.length, 800 - 200); // trail: (3-1)*100
      final later = postprocessChunk(w, [3, 2, 3], keepStart: false);
      expect(later.length, 800 - 200 - 200); // lead: (3-1)*100 as well
    });

    test('keeps everything when the cut would swallow the audio', () {
      final w = ones(100);
      final out = postprocessChunk(w, [60, 60], keepStart: false);
      expect(out.length, 100);
    });

    test('applies 5 ms fades (min(120, n/8) samples)', () {
      final out = postprocessChunk(ones(4000), [1, 1, 1, 1], keepStart: true);
      expect(out.first, 0.0);
      expect(out.last, 0.0);
      expect(out[60], closeTo(60 / 119, 1e-6));
      expect(out[2000], 1.0);
    });

    test('spf uses round-half-even like Python', () {
      // 250 samples / 100 frames = 2.5 -> Python round() = 2 (not 3)
      final out = postprocessChunk(
        ones(250),
        [...List.filled(98, 1), 2],
        keepStart: true,
      );
      expect(out.length, 250 - 2); // trail = (2 - 1) * spf(2)
    });

    test('trim: false keeps the leading and trailing frames', () {
      final w = ones(800);
      final out = postprocessChunk(w, [3, 2, 3], keepStart: false, trim: false);
      expect(out.length, 800);
    });

    test('maxFadeSamples 0 disables the fades, other values cap them', () {
      final none = postprocessChunk(ones(4000), [1, 1, 1, 1],
          keepStart: true, maxFadeSamples: 0);
      expect(none.every((v) => v == 1.0), isTrue);
      final short = postprocessChunk(ones(4000), [1, 1, 1, 1],
          keepStart: true, maxFadeSamples: 10);
      expect(short.first, 0.0);
      expect(short[9], 1.0);
      expect(short[10], 1.0);
      // a fade never covers more than an eighth of the chunk
      final tiny = postprocessChunk(ones(16), [1, 1, 1, 1],
          keepStart: true, maxFadeSamples: 1000);
      expect(tiny.first, 0.0);
      expect(tiny[7], 1.0);
    });

    test('raw model output: trim off, fade off', () {
      final w = Float32List.fromList([0.1, -0.2, 0.3, 0.4]);
      final out = postprocessChunk(w, [2, 2],
          keepStart: false, trim: false, maxFadeSamples: 0);
      expect(out, [
        closeTo(0.1, 1e-7),
        closeTo(-0.2, 1e-7),
        closeTo(0.3, 1e-7),
        closeTo(0.4, 1e-7),
      ]);
    });

    test('empty wave stays empty', () {
      expect(
          postprocessChunk(Float32List(0), [1, 1], keepStart: true), isEmpty);
    });
  });

  group('gap and join', () {
    test('default gap is 3600 samples at 24 kHz (int truncation)', () {
      expect(gapSampleCount(0.15, 24000), 3600);
    });

    test('negative gap is clamped to zero', () {
      expect(gapSampleCount(-1, 24000), 0);
    });

    test('joinChunks puts the gap between chunks only', () {
      final out = joinChunks([
        Float32List.fromList([1, 1]),
        Float32List.fromList([2]),
        Float32List.fromList([3, 3]),
      ], 2);
      expect(out, [1, 1, 0, 0, 2, 0, 0, 3, 3]);
    });

    test('joinChunks of nothing is empty', () {
      expect(joinChunks([], 3600), isEmpty);
    });
  });

  group('non-finite samples', () {
    test('postprocessChunk maps NaN and infinity to silence', () {
      final wav = Float32List.fromList(
          [0.5, double.nan, double.infinity, double.negativeInfinity, 0.25]);
      final out = postprocessChunk(wav, const [], keepStart: true);
      expect(out.every((v) => v.isFinite), isTrue);
      expect(out.toList(), [0.5, 0, 0, 0, 0.25]);
      final faded = postprocessChunk(
          Float32List.fromList(List.filled(40, double.nan)), const [1, 2, 1],
          keepStart: true);
      expect(faded.every((v) => v == 0), isTrue);
    });
  });
}
