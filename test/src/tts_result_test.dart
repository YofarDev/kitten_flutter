import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_flutter/src/tts_result.dart';

void main() {
  group('TTSResult', () {
    TTSResult makeResult({
      List<double> samples = const [0.0, 0.5, -0.5, 1.0, -1.0],
      int sampleRate = 24000,
      double duration = 1.0,
    }) {
      return TTSResult(
        audioData: Float64List.fromList(samples),
        sampleRate: sampleRate,
        duration: duration,
      );
    }

    test('stores fields', () {
      final result = makeResult();
      expect(result.sampleRate, 24000);
      expect(result.duration, 1.0);
      expect(result.audioData.length, 5);
    });

    group('toWavBytes', () {
      test('produces a valid 44-byte RIFF/WAVE header', () {
        final bytes = makeResult().toWavBytes();
        final text = String.fromCharCodes;
        expect(text(bytes.sublist(0, 4)), 'RIFF');
        expect(text(bytes.sublist(8, 12)), 'WAVE');
        expect(text(bytes.sublist(12, 16)), 'fmt ');
        expect(text(bytes.sublist(36, 40)), 'data');
        final view = ByteData.sublistView(bytes);
        expect(view.getUint32(4, Endian.little), bytes.length - 8);
        expect(view.getUint32(16, Endian.little), 16);
        expect(view.getUint16(20, Endian.little), 1); // PCM
        expect(view.getUint16(22, Endian.little), 1); // mono
        expect(view.getUint32(24, Endian.little), 24000);
        expect(view.getUint32(28, Endian.little), 48000);
        expect(view.getUint16(32, Endian.little), 2);
        expect(view.getUint16(34, Endian.little), 16);
        expect(view.getUint32(40, Endian.little), 10);
      });

      test('total length is 44 + 2 bytes per sample', () {
        expect(makeResult().toWavBytes().length, 44 + 5 * 2);
      });

      test('encodes samples as 16-bit PCM, clamped', () {
        final bytes =
            makeResult(samples: [0.0, 0.5, -0.5, 1.0, -1.0, 2.0]).toWavBytes();
        final view = ByteData.sublistView(bytes);
        int s(int i) => view.getInt16(44 + i * 2, Endian.little);
        expect(s(0), 0);
        expect(s(1), 16384);
        expect(s(2), -16384);
        expect(s(3), 32767);
        expect(s(4), -32767);
        expect(s(5), 32767);
      });

      test('uses the result sample rate', () {
        final bytes = makeResult(sampleRate: 16000).toWavBytes();
        expect(ByteData.sublistView(bytes).getUint32(24, Endian.little), 16000);
      });

      test('empty audio gives a header-only file', () {
        final bytes = makeResult(samples: const []).toWavBytes();
        expect(bytes.length, 44);
      });
    });

    test('toString mentions duration and samples', () {
      expect(makeResult().toString(), contains('1.00s'));
      expect(makeResult().toString(), contains('samples: 5'));
    });
  });

  test('toWavBytes writes NaN and infinite samples as silence', () {
    final result = TTSResult(
      audioData: Float64List.fromList(
          [0.5, double.nan, double.infinity, double.negativeInfinity]),
      sampleRate: 24000,
      duration: 1.0,
    );
    final bytes = result.toWavBytes();
    final data = ByteData.sublistView(bytes);
    expect(data.getInt16(44, Endian.little), 16384);
    expect(data.getInt16(46, Endian.little), 0);
    expect(data.getInt16(48, Endian.little), 0);
    expect(data.getInt16(50, Endian.little), 0);
  });
}
