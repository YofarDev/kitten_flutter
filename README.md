# KittenTTS Flutter

Multilingual on-device text-to-speech (TTS) for Flutter. Powered by [KittenTTS 2](https://huggingface.co/KittenML) (pico, nano and mini models, int8 or int4) and ONNX Runtime for fast local inference.

> **Note:** This is an unofficial Flutter port of [KittenTTS](https://github.com/KittenML/KittenTTS). It reproduces the Python `kittenml` frontend (text to phonemes, chunking, model inputs) and is checked against it.

## ⚠️ License warning: GPL-3.0 (espeak-ng)

The plugin's **own code is Apache-2.0**, but it **links against and ships [espeak-ng](https://github.com/espeak-ng/espeak-ng) (GPL-3.0-or-later)** for text-to-phoneme conversion, together with espeak-ng's data. Any app that distributes this plugin is therefore a **combined work subject to the GPLv3** (including its source-availability obligations). GPLv3 is also widely considered incompatible with the Apple App Store terms.

- This plugin is intended for **evaluation and for GPL-compatible apps**.
- The phonemizer is isolated in `lib/src/phonemizer/`, so it can be replaced by a permissively licensed grapheme-to-phoneme implementation later.
- The KittenTTS models are downloaded at runtime and are not distributed with the plugin. See the model cards on [Hugging Face](https://huggingface.co/KittenML) for their license.
- See [`NOTICE`](NOTICE) for third-party details.

## Features

- Three model sizes (**pico**, **nano**, **mini**) at two precisions (**int8**, **int4**): six variants, chosen at runtime with `TTSModel`
- 16 languages with mini (English, German, Spanish, Italian, Portuguese, Russian, Hindi, French, Danish, Finnish, Japanese, Korean, Dutch, Swedish, Swahili, Turkish), 8 with pico and nano
- Per-model voice lists (2 to 13 voices per language), voice mixing, speed, pauses, fades, silence trimming, chunk size
- Streaming synthesis chunk by chunk (`synthesizeStream`)
- ONNX Runtime options: thread counts and execution providers (XNNPACK, Core ML, NNAPI)
- Custom text-to-phoneme hook (`TTSPhonemizer`) and `synthesizeFromPhonemes`
- Runs fully on-device, 24 kHz mono output, models downloaded once and cached
- Android, iOS and macOS (Linux experimental)

Measured on an Apple Silicon Mac: about 150-250 ms (pico, nano) or 600-800 ms (mini) to synthesize a 2-3 s sentence. Compared with Python `kittenml`, the synthesized audio has identical durations and a waveform correlation above 0.99. Text-to-phoneme output was verified on phonemizer fixtures.

## Platform Support

| Platform | Status          | Minimum Version                          |
| -------- | --------------- | ---------------------------------------- |
| Android  | ✅ Supported    | minSdk 24 (Android 7.0)                  |
| iOS      | ✅ Supported    | iOS 16.0+                                |
| macOS    | ✅ Supported    | macOS 14.0+                              |
| Linux    | ⚠️ Experimental | Untested scaffold, see below             |
| Web      | ❌ Unsupported  | -                                        |
| Windows  | ❌ Unsupported  | -                                        |

The integration test passes on macOS, the iOS simulator (iPhone 17 Pro, iOS 26.5) and an Android emulator (arm64), with identical output durations.

**Linux:** the plugin scaffold exists, but espeak-ng is **not built for Linux yet** (it would need a system `libespeak-ng` 1.52). Treat Linux as untested.

**Android:** espeak-ng is built from source by the Gradle CMake build (NDK 28.2), for `arm64-v8a`, `armeabi-v7a` and `x86_64`, with 16 KB page-aligned `.so` files.

## Installation

Add this to `pubspec.yaml`:

```yaml
dependencies:
  kitten_flutter: ^0.2.0
```

## Quick Start

```dart
import 'package:kitten_flutter/kitten_flutter.dart';

final tts = KittenTTS(); // nano, int8
await tts.initialize(language: 'fr');

final result = await tts.synthesize(
  'Bonjour, comment allez-vous ?',
  voice: 'juliette',
);

final player = TTSAudioPlayer();
await player.play(result);
```

`initialize()` loads one language at a time and uses this order:
- cached models
- bundled assets
- download from Hugging Face if needed

`language` defaults to `'en'`. Calling `initialize()` again with another language adds it; the last one initialized becomes the default of `synthesize`. When done, call `tts.dispose()` and `player.dispose()`.

## Choosing a model

One `KittenTTS` engine runs one `TTSModel` (a size and a precision). Several engines with different models can live at the same time.

```dart
final tts = KittenTTS(model: TTSModel.mini);                                  // mini, int8
final small = KittenTTS(model: const TTSModel(TTSModelSize.pico, TTSPrecision.int4));
print(TTSModel.all);                      // the six combinations
```

| Model | Languages | Layout | int8 | int4 | Phonemizer |
| ----- | --------- | ------ | ---- | ---- | ---------- |
| `pico` | 8 (en de es it pt ru hi fr) | one ONNX per language | 8.0 MB per language | 4.0 MB per language | v1 |
| `nano` (default) | 8 (same) | one ONNX per language | 17.4 MB per language | 8.8 MB per language | v1 |
| `mini` | 16 (the 8 above + da fi ja ko nl sv sw tr) | one multilingual ONNX, shared | 82.7 MB once | 47.5 MB once | v2 |

On top of the ONNX file, each language needs its voice pack (1 to 7 MB) and two small shared files (`config.json`, `vocab.json`). Download sizes for a first use, in MB (`TTSModel.downloadBytes(language)`, from the pinned catalog):

| Language | pico int8 / int4 | nano int8 / int4 | mini int8 / int4 | mini, each extra language |
| -------- | ---------------- | ---------------- | ---------------- | ------------------------- |
| `fr` | 10.1 / 6.1 | 19.0 / 10.4 | 86.9 / 51.7 | 4.2 |
| `en` | 10.1 / 6.1 | 22.6 / 14.1 | 88.5 / 53.2 | 5.7 |
| `de`, `es`, `it`, `pt`, `ru` | 10.1 / 6.1 | 19.5 / 10.9 | 89.5 / 54.3 | 6.8 |
| `hi` | 9.0 / 5.0 | 19.5 / 10.9 | 84.8 / 49.6 | 2.1 |
| `da`, `ko`, `sv` | - | - | 84.3 / 49.1 | 1.6 |
| `fi`, `nl`, `ja` | - | - | 85.3 / 50.1 | 2.6 |
| `sw` | - | - | 84.8 / 49.6 | 2.1 |
| `tr` | - | - | 83.8 / 48.5 | 1.0 |

How to choose:
- **Smallest download, simple needs, 8 languages:** `pico` at `int4` (about 6 MB per language).
- **Good default quality/size:** `nano` at `int8`.
- **More languages, more voices (up to 13 per language) or the best quality:** `mini`. Its single ONNX is downloaded once and shared by every language, so it wins as soon as you ship more than a few languages, but it is 5 to 10 times slower per sentence than pico and nano.
- **int4 vs int8:** int4 halves the download. int4 files are ONNX opset 21 and need ONNX Runtime 1.20 or newer (the plugin's `flutter_onnxruntime` provides it; verified on macOS, the iOS simulator and an Android emulator).
- Voice lists differ per model: ask the model, not a fixed table.

```dart
final model = TTSModel.mini;
print(model.languages.map((l) => l.code));          // 16 codes
print(model.downloadBytes('ko') / 1e6);             // MB for a first Korean run
print(model.downloadBytes('ko', includeShared: false) / 1e6); // MB once mini is installed
for (final v in model.voices('fr')) {
  print('${v.key}: ${v.name}, ${v.gender.name}, ${v.description}');
}
print(model.defaultVoice('fr').name);               // Camille
```

### Languages and voices

`TTSLanguage.all` lists the 16 languages; `TTSModel.languages` filters them for a model. `TTSModel.voices(language)` and `KittenTTS.voices(language)` give the voices of a model and language in `config.json` order (the first one is the default). A voice query accepts its key, name or description, case-insensitive. Examples of voice lists: pico fr = amelie, lea, theo, baptiste; nano fr = juliette, gabriel, nicolas; mini fr = camille, chloe, manon, louis, antoine, julien, mathis, etienne. mini also offers the 11 English voices in de, es, it, pt and ru.

```dart
final gabriel = TTSVoice.find(TTSModel.nano, 'Gabriel', language: 'fr');
print(gabriel?.description);
```

## Options

### Speed, pauses and audio post-processing

```dart
final result = await tts.synthesize(
  'Il y a 18,5 degrés dehors.',
  voice: 'gabriel',
  config: const TTSConfig(
    speed: 1.1,                // above 1.0 is faster (default 1.0)
    gapDuration: 0.2,          // seconds of silence between chunks (default 0.15)
    fadeDuration: 0.005,       // seconds of fade in/out on each chunk, 0 = none (default 0.005)
    trimSilence: true,         // cut the model's leading/trailing silence (default true)
    maxPhonemesPerChunk: 350,  // longest chunk, cut at sentence ends (default 350)
  ),
);

// Raw model output: no trimming, no fades, no pauses.
const raw = TTSConfig(trimSilence: false, fadeDuration: 0, gapDuration: 0);
```

The defaults reproduce Python `kittenml` exactly.

### Voice mix

Blend several voices of the language: weights are normalized to sum 1 and the style vectors are averaged. `voice` and `voiceMix` are mutually exclusive.

```dart
final result = await tts.synthesize(
  'Bonjour !',
  voiceMix: {'juliette': 0.7, 'gabriel': 0.3},
);
```

### Streaming

`synthesizeStream` yields one `TTSResult` per chunk as soon as it is ready, so playback can start before long text is fully synthesized. No gap is inserted: the caller decides the pause (`config.gapDuration`).

```dart
await for (final chunk in tts.synthesizeStream(longText, voice: 'camille')) {
  await player.play(chunk); // wait for the end of each chunk before the next one
}
```

The example app plays chunks in order while the next one is being synthesized.

### Runtime options

`TTSRuntimeOptions` configures the ONNX Runtime sessions of an engine.

```dart
final tts = KittenTTS(
  model: TTSModel.mini,
  runtime: const TTSRuntimeOptions(
    intraOpNumThreads: 2,
    interOpNumThreads: 1,
    // In order of preference; an unavailable provider falls back to the next.
    providers: [OrtProvider.XNNPACK, OrtProvider.CPU],
    // Apple: OrtProvider.CORE_ML, Android: OrtProvider.NNAPI
  ),
);
```

Empty `providers` means the default CPU provider; `null` thread counts leave the choice to ONNX Runtime. Changing options means creating a new engine.

### Phonemes

Inspect or bypass the text-to-phoneme step (the language must be loaded). `phonemize` is async because a custom phonemizer may be:

```dart
print(await tts.phonemize('Bonjour.', language: 'fr')); // [bɔ̃ʒˈuʁ.]

final result = await tts.synthesizeFromPhonemes('bɔ̃ʒˈuʁ.', language: 'fr');
```

### Custom phonemizer

Replace espeak-ng for a language with your own text-to-IPA step (for example a better English G2P or Japanese). Its output still goes through the model's FOLD table, the vocabulary filter and the chunking; symbols outside `vocab.json` are dropped.

```dart
class MyJapanesePhonemizer implements TTSPhonemizer {
  @override
  Future<String> phonemize(String text, String language) async {
    return await myJapaneseG2P(text); // e.g. 'konnitɕiwa.'
  }
}

final tts = KittenTTS(
  model: TTSModel.mini,
  phonemizers: {'ja': MyJapanesePhonemizer()},
);
await tts.initialize(language: 'ja');
await tts.synthesize('こんにちは。', language: 'ja');
```

### Japanese

mini speaks Japanese, but kittenml converts Japanese text with misaki's JAG2P, which this plugin does not port. Without a custom `TTSPhonemizer`, `synthesize` throws an `UnsupportedError` for `ja` (`TTSModel.supportsText('ja')` is `false`): either plug a phonemizer as above or call `synthesizeFromPhonemes` with IPA (see `TTSTestStrings.japanesePhonemes`).

### Sample texts

`TTSTestStrings.forLanguage('fr')` and `shortForLanguage` give sample sentences for the 16 languages.

## Model Setup

### Option A: Auto-Download (Recommended)

No manual setup required. Files are downloaded from Hugging Face (`KittenML/kitten-tts-2-<size>`, pinned to a commit, SHA-256 verified) on first `initialize`, **per language** (for mini, the shared ONNX is fetched once).

```dart
final tts = KittenTTS(model: TTSModel.mini);
await tts.initialize(
  language: 'ko',
  onProgress: (done, total, file, progress) => print('$file ${(progress * 100).round()}%'),
); // a Dio CancelToken can be passed as cancelToken
```

To pre-download at a convenient time:

```dart
const model = TTSModel(TTSModelSize.nano, TTSPrecision.int4);
if (!await KittenTTS.modelsReady(model: model, languages: ['fr', 'de'])) {
  await KittenTTS.preDownloadModels(
    model: model,
    languages: ['fr', 'de'],
    onProgress: (done, total, file, progress) {
      print('[$done/$total] $file: ${(progress * 100).toInt()}%');
    },
  );
}
```

A corrupt cache is deleted and downloaded once more.

### Cache layout and deleting a model

Files live in the app support directory under `kitten_tts/`:

```
kitten_tts/
  espeak-ng-data/                  shared by every model
  kitten-tts-2-pico_a5632dea/      one folder per size (int8 and int4 share it)
  kitten-tts-2-nano_0843ae61/
  kitten-tts-2-mini_8e89ae2a/
```

Folders of plugin 0.1.0 (`kitten_models_v1_*`) are deleted on first use. Free the space of a model (and read the cache size):

```dart
tts.dispose();                                         // release the engine first
final freed = await KittenTTS.deleteModel(TTSModel.mini);                 // bytes
await KittenTTS.deleteModel(TTSModel.nano, languages: ['de', 'es']);      // some languages only
print(await KittenTTS.cachedBytes(model: TTSModel.mini));                 // or no argument for everything
```

A voice pack is kept while the same size's other precision still needs it; the espeak-ng data is never deleted.

### Mirror / base URL

Files are fetched from `https://huggingface.co/KittenML/kitten-tts-2-<size>/resolve/<pinned commit>`. An app that mirrors the files can override the base URL per size on `ModelDownloader.instance.modelBaseUrls` (exported by `package:kitten_flutter/kitten_flutter.dart`). The mirror must serve byte-identical files at the same relative paths: every file is verified against the catalog's SHA-256.

### Option B: Bundle Assets Manually

Download the files of the languages you need from the model's Hugging Face repository and add them to your app's assets. This avoids runtime downloads of the models but increases the app size.

```
assets/
└── kitten_tts/
    ├── config.json
    ├── vocab.json
    ├── kitten_tts_2_nano_fr.onnx       # file names: TTSModel.modelFile('fr')
    └── voices_fr.npz                   # TTSModel.voicesFile('fr')
```

The int4 files have an `_int4` suffix (`kitten_tts_2_nano_fr_int4.onnx`); mini has a single `kitten_tts_2_mini.onnx` (`kitten_tts_2_mini_int4.onnx`). Check the exact names with `model.filesFor('fr')`. Update `pubspec.yaml`:

```yaml
flutter:
  assets:
    - assets/kitten_tts/
```

To use another folder, pass `assetDir` to `initialize` and `modelsReady`:

```dart
await tts.initialize(language: 'fr', assetDir: 'assets/my_models');
```

### espeak-ng data

The espeak-ng data for 14 languages (about 1.9 MB) is bundled in the plugin and copied to the cache on first use. **Russian** needs an 8.5 MB dictionary, which is downloaded on first use from the pinned `espeakng_loader` 0.2.4 PyPI wheel (SHA-256 verified).

## Platform Configuration

This package uses `flutter_onnxruntime`, which needs a few platform-specific settings:

#### ➡️ Android

Add a ProGuard rule so ONNX Runtime classes are not obfuscated.

Create or edit `android/app/proguard-rules.pro`:

```proguard
-keep class ai.onnxruntime.** { *; }
```

Or run this command from your terminal:

```bash
echo "-keep class ai.onnxruntime.** { *; }" > android/app/proguard-rules.pro
```

See the [flutter_onnxruntime troubleshooting guide](https://github.com/innovation-engineering/flutter_onnxruntime/blob/main/README.md#troubleshooting) for more details.

The plugin requires `minSdk 24`. Models are downloaded at runtime, so add the INTERNET permission to `android/app/src/main/AndroidManifest.xml` (not needed if you bundle the models and never download the Russian espeak-ng data):

```xml
<uses-permission android:name="android.permission.INTERNET"/>
```

#### ➡️ iOS

ONNX Runtime requires iOS 16+ and static linkage.

In `ios/Podfile`, update the following lines:

```ruby
platform :ios, '16.0'

# ... existing code ...

target 'Runner' do
  use_frameworks! :linkage => :static

  # ... existing code ...
end
```

And add to the `post_install` hook:

```ruby
post_install do |installer|
  installer.pods_project.targets.each do |target|
    flutter_additional_ios_build_settings(target)
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '16.0'
    end
  end
end
```

#### ➡️ macOS

macOS builds require macOS 14+.

In `macos/Podfile`, change:

```ruby
platform :osx, '14.0'
```

Update the "Minimum Deployments" to 14.0 in Xcode:

```bash
open macos/Runner.xcworkspace
```

Then in Xcode:

1. Select **Runner** project in the navigator
2. Select **Runner** target
3. Go to **General** tab
4. Change **Minimum Deployments** to **14.0**

Also add to the `post_install` hook in your Podfile:

```ruby
post_install do |installer|
  installer.pods_project.targets.each do |target|
    flutter_additional_macos_build_settings(target)
    target.build_configurations.each do |config|
      config.build_settings['MACOSX_DEPLOYMENT_TARGET'] = '14.0'
      config.build_settings['ALLOW_STATIC_FRAMEWORK_TRANSITIVE_DEPENDENCIES'] = 'YES'
    end
  end
end
```

Sandboxed macOS apps need the network client entitlement to download models. Add it to both `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`:

```xml
<key>com.apple.security.network.client</key>
<true/>
```

## Demo

> See `example/` for a demo app that exposes everything: model size and precision, languages, voices and voice mix, every `TTSConfig` option, ONNX Runtime options, streaming playback, an editable phoneme panel, download-all and delete-cache actions, and synthesis stats (time, real-time factor, chunks).

**Debug builds on iOS:** a debug `.app` launched outside `flutter run` shows a blank screen (normal Flutter debug-mode behaviour). Use `flutter run`, or a profile/release build.

## More Examples

### Basic Example

```dart
import 'dart:io';
import 'package:kitten_flutter/kitten_flutter.dart';

// Initialize
final tts = KittenTTS();
await tts.initialize(language: 'fr');

// Synthesize speech
final result = await tts.synthesize(
  'Bonjour tout le monde !',
  voice: 'juliette',
);
print('${result.duration}s at ${result.sampleRate} Hz'); // 24000 Hz

// Convert to WAV and save
final wavBytes = result.toWavBytes();
await File('output.wav').writeAsBytes(wavBytes);

tts.dispose();
```

### With Audio Player

```dart
import 'package:kitten_flutter/kitten_flutter.dart';

final tts = KittenTTS();
final player = TTSAudioPlayer();

// Initialize
await tts.initialize(language: 'en');

// Synthesize and play
final result = await tts.synthesize(
  'Hello, this is a test.',
  voice: 'eleanor',
  config: const TTSConfig(speed: 1.05),
);

await player.play(result);
```

### Several Languages

```dart
final tts = KittenTTS();
await tts.initialize(language: 'en');
await tts.initialize(language: 'de'); // adds German, now the default

final de = await tts.synthesize('Hallo Welt!');
final en = await tts.synthesize('Hello world!', language: 'en', voice: 'max');
print(tts.loadedLanguages); // [en, de]
```

## Known Limitations

- **English pronunciation:** English goes through espeak-ng `en-us`, whereas Python `kittenml` uses misaki/CMUdict/BART for English. English pronunciation can differ from upstream.
- **Japanese text** needs a custom `TTSPhonemizer` or ready-made phonemes (see above).
- **One isolate at a time:** espeak-ng has process-global state, so use `KittenTTS` from one isolate at a time (a second isolate gets a `StateError`).

## Rebuilding Native Libraries and Fixtures

- espeak-ng 1.52.0 is vendored in `third_party/espeak-ng`.
- macOS: `scripts/build_espeakng_macos.sh`
- iOS: `scripts/build_espeakng_ios.sh`
- Android: built from source by the Gradle CMake build (nothing to run by hand)
- Data subset: `scripts/make_espeak_data_subset.py`
- Test fixtures: `scripts/make_fixtures.py` and `scripts/make_phoneme_fixtures.py` (need a Python environment with `kittenml`)
- Comparison with Python: `scripts/compare_with_python.py`

## Roadmap / Out of Scope

Future work, not supported yet:
- kittenml's real English front end (tts_norm, misaki lexicon, CMUdict, BART G2P): English keeps using espeak-ng; the `TTSPhonemizer` hook lets apps plug one in.
- Japanese text-to-phoneme (misaki JAG2P): same hook, or `synthesizeFromPhonemes`.
- The 1.7B `kitten-tts-2` model (desktop-class), the older `kitten-tts-*-0.x` models (other architecture and vocabulary) and PyTorch weights.
- Web (espeak WASM), Windows, a Linux native build, voice cloning.

## License

The plugin code is released under the [Apache License 2.0](LICENSE), **but** it includes espeak-ng (GPL-3.0-or-later): see the warning at the top of this file and [`NOTICE`](NOTICE). The KittenTTS models are downloaded separately; see the model cards on [Hugging Face](https://huggingface.co/KittenML) for their license.
