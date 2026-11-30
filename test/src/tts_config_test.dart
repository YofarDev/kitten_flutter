import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_tts_flutter/src/tts_config.dart';

void main() {
  group('TTSConfig', () {
    test('has kittenml defaults', () {
      const config = TTSConfig();
      expect(config.speed, 1.0);
      expect(config.gapDuration, 0.15);
    });

    test('stores custom values', () {
      const config = TTSConfig(speed: 1.3, gapDuration: 0.4);
      expect(config.speed, 1.3);
      expect(config.gapDuration, 0.4);
    });

    test('copyWith replaces only the given fields', () {
      const config = TTSConfig(speed: 1.3, gapDuration: 0.4);
      final copy = config.copyWith(speed: 0.9);
      expect(copy.speed, 0.9);
      expect(copy.gapDuration, 0.4);
      expect(config.copyWith().speed, 1.3);
    });

    test('toString lists the fields', () {
      expect(const TTSConfig().toString(), contains('speed: 1.0'));
      expect(const TTSConfig().toString(), contains('gapDuration: 0.15'));
    });
  });
}
