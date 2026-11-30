import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_flutter/src/tts_config.dart';

void main() {
  group('TTSConfig', () {
    test('has kittenml defaults', () {
      const config = TTSConfig();
      expect(config.speed, 1.0);
      expect(config.gapDuration, 0.15);
      expect(config.fadeDuration, 0.005); // 120 samples at 24 kHz
      expect(config.trimSilence, isTrue);
      expect(config.maxPhonemesPerChunk, 350);
    });

    test('stores custom values', () {
      const config = TTSConfig(
        speed: 1.3,
        gapDuration: 0.4,
        fadeDuration: 0.01,
        trimSilence: false,
        maxPhonemesPerChunk: 100,
      );
      expect(config.speed, 1.3);
      expect(config.gapDuration, 0.4);
      expect(config.fadeDuration, 0.01);
      expect(config.trimSilence, isFalse);
      expect(config.maxPhonemesPerChunk, 100);
    });

    test('copyWith replaces only the given fields', () {
      const config = TTSConfig(speed: 1.3, gapDuration: 0.4);
      final copy = config.copyWith(speed: 0.9, trimSilence: false);
      expect(copy.speed, 0.9);
      expect(copy.gapDuration, 0.4);
      expect(copy.trimSilence, isFalse);
      expect(copy.fadeDuration, 0.005);
      expect(copy.maxPhonemesPerChunk, 350);
      expect(config.copyWith().speed, 1.3);
    });

    test('toString lists the fields', () {
      expect(const TTSConfig().toString(), contains('speed: 1.0'));
      expect(const TTSConfig().toString(), contains('gapDuration: 0.15'));
      expect(const TTSConfig().toString(), contains('trimSilence: true'));
    });
  });
}
