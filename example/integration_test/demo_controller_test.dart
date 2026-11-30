// Drives the demo app's controller end to end (real models, real playback):
// every action the UI exposes must finish without an error.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kitten_flutter/kitten_flutter.dart';
import 'package:kitten_flutter_example/demo_controller.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('every demo action works', (tester) async {
    final c = DemoController();
    addTearDown(c.dispose);

    void ok(String step) {
      expect(c.error, isNull, reason: '$step: ${c.error}');
    }

    c.selectModel(const TTSModel(TTSModelSize.pico, TTSPrecision.int4));
    c.selectLanguage('fr');
    c.textController.text = 'Bonjour à tous.';

    await c.speak();
    ok('speak');
    expect(c.stats, isNotNull);

    c.setStreaming(true);
    c.textController.text = 'Première phrase. Deuxième phrase.';
    c.setMaxPhonemes(20);
    await c.speak();
    ok('stream');
    c.setStreaming(false);
    c.setMaxPhonemes(350);

    c.setMix(true);
    c.selectVoice2(c.voices.last.key);
    c.setMixRatio(0.3);
    c.setGap(0);
    c.setFadeMs(0);
    c.setTrim(false);
    c.setThreads(2);
    c.textController.text = 'Un mélange de voix.';
    await c.speak();
    ok('mix + knobs');
    c.setMix(false);

    await c.showPhonemes();
    ok('phonemize');
    expect(c.phonemesController.text, isNotEmpty);
    await c.speakPhonemes();
    ok('speak phonemes');

    c.selectModel(TTSModel.mini);
    c.selectLanguage('ja');
    expect(c.textSupported, isFalse);
    await c.speakPhonemes();
    ok('ja phonemes');

    c.selectModel(const TTSModel(TTSModelSize.pico, TTSPrecision.int4));
    await c.downloadAll();
    ok('download all');
    await c.refreshDownloaded();
    expect(c.downloaded, containsAll(['fr', 'de', 'ru']));

    await c.deleteCache();
    ok('delete cache');
    await c.refreshDownloaded();
    expect(c.downloaded, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 10)));
}
