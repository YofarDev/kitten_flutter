# KittenTTS Flutter

Multilingual on-device text-to-speech (TTS) for Flutter. Powered by [KittenTTS 2 nano](https://huggingface.co/KittenML/kitten-tts-2-nano) and ONNX Runtime for fast local inference.

> **Note:** This is an unofficial Flutter port of [KittenTTS](https://github.com/KittenML/KittenTTS). It reproduces the Python `kittenml` frontend (text to phonemes, chunking, model inputs) and is checked against it.

## ⚠️ License warning: GPL-3.0 (espeak-ng)

The plugin's **own code is Apache-2.0**, but it **links against and ships [espeak-ng](https://github.com/espeak-ng/espeak-ng) (GPL-3.0-or-later)** for text-to-phoneme conversion, together with espeak-ng's data. Any app that distributes this plugin is therefore a **combined work subject to the GPLv3** (including its source-availability obligations). GPLv3 is also widely considered incompatible with the Apple App Store terms.

- This plugin is intended for **evaluation and for GPL-compatible apps**.
- The phonemizer is isolated in `lib/src/phonemizer/`, so it can be replaced by a permissively licensed grapheme-to-phoneme implementation later.
- The KittenTTS models are downloaded at runtime and are not distributed with the plugin. See the [model card](https://huggingface.co/KittenML/kitten-tts-2-nano) for their license.
- See [`NOTICE`](NOTICE) for third-party details.

## Features

- 🌍 **Multilingual Support** - 8 languages: English, German, Spanish, Italian, Portuguese (Brazilian), Russian, Hindi, French
- 🎭 **Multiple Voices** - 3 to 10 voices per language (e.g. French: Juliette, Gabriel, Nicolas)
- ⚡ **Local Processing** - Runs fully on-device, tiny model (17M parameters, int8 ONNX, about 17.4 MB per language)
- 🎛️ **Customizable** - Adjustable speech speed and pause between chunks
- 🔊 **Neural TTS** - Single-pass model, 24 kHz mono output
- 📱 **Cross-Platform** - Supports Android, iOS and macOS (Linux experimental)

Measured on an Apple Silicon Mac: about 200-265 ms to synthesize a 3-5 s sentence. Compared with Python `kittenml`, the synthesized audio has identical durations and a waveform correlation of 0.994-0.9998. Text-to-phoneme output was verified on 275 phonemizer fixtures.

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
  kitten_flutter: ^0.1.0
```

## Quick Start

```dart
import 'package:kitten_flutter/kitten_flutter.dart';

final tts = KittenTTS();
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

### Languages and Voices

| Code | Language              | Voices                                                                |
| ---- | --------------------- | --------------------------------------------------------------------- |
| `en` | English               | eleanor, martha, serena, iris, grace, edith, otis, vincent, max, danny |
| `de` | German                | anna, mia, lukas, paul                                                |
| `es` | Spanish               | sofia, elena, pablo, mateo                                            |
| `it` | Italian               | francesca, alessandro, giorgio, davide                                |
| `pt` | Portuguese (pt-br)    | juliana, larissa, gustavo, caio                                       |
| `ru` | Russian               | olga, tatiana, sergei, alexei                                         |
| `hi` | Hindi                 | priya, ananya, arjun, vikram                                          |
| `fr` | French                | juliette, gabriel, nicolas                                            |

The `voice` argument accepts a voice key or name (case-insensitive); it defaults to the first voice of the language. Use `TTSVoice` to browse them:

```dart
final voices = TTSVoice.forLanguage('fr');       // List<TTSVoice>
final defaultVoice = TTSVoice.defaultFor('fr');   // TTSVoice? (first voice)
final gabriel = TTSVoice.find('fr', 'Gabriel');   // by key, name or description
print(gabriel?.description);

for (final lang in TTSLanguage.all) {
  print('${lang.code}: ${lang.nativeName}');
}
```

### Speed and Pauses

```dart
final result = await tts.synthesize(
  'Il y a 18,5 degrés dehors.',
  voice: 'gabriel',
  config: const TTSConfig(speed: 1.1, gapDuration: 0.2),
);
```

`speed` defaults to `1.0` (above 1.0 is faster). `gapDuration` (default `0.15` s) is the silence inserted between chunks: long text is cut at sentence ends into chunks of at most 350 phonemes.

### Phonemes

Inspect or bypass the text-to-phoneme step (the language must be loaded):

```dart
print(tts.phonemize('Bonjour.', language: 'fr')); // list of phoneme chunks

final result = await tts.synthesizeFromPhonemes('bɔ̃ʒˈuʁ.', language: 'fr');
```

## Model Setup

### Option A: Auto-Download (Recommended)

No manual setup required. Models are downloaded from [Hugging Face](https://huggingface.co/KittenML/kitten-tts-2-nano) (pinned to revision `0843ae614780b04e4260c91b601e374c4b81250d`) on first `initialize`, **per language**. About 19 MB for French (the model is about 17.4 MB per language, plus voices and config). Files are cached in the app support directory under `kitten_models_v1_0843ae61`.

```dart
// Just initialize — models download automatically if not found
final tts = KittenTTS();
await tts.initialize(language: 'fr');
```

To pre-download at a convenient time:

```dart
if (!await KittenTTS.modelsReady(language: 'fr')) {
  await KittenTTS.preDownloadModels(
    language: 'fr',
    onProgress: (done, total, file, progress) {
      print('[$done/$total] $file: ${(progress * 100).toInt()}%');
    },
  );
}
```

`initialize` also accepts `onProgress` and a Dio `cancelToken`. A corrupt cache is deleted and downloaded once more.

### Option B: Bundle Assets Manually

Download the files of the languages you need from [Hugging Face](https://huggingface.co/KittenML/kitten-tts-2-nano) and add them to your app's assets. This avoids runtime downloads of the models but increases the app size (about 17.4 MB per language).

```
assets/
└── kitten_tts/
    ├── config.json
    ├── vocab.json
    ├── kitten_tts_2_nano_fr.onnx
    └── voices_fr.npz
```

For each language, add `kitten_tts_2_nano_<code>.onnx` and `voices_<code>.npz`. Update `pubspec.yaml`:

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

The espeak-ng data for 7 languages (1.3 MB) is bundled in the plugin and copied to the cache on first use. **Russian** needs an 8.5 MB dictionary, which is downloaded on first use from the pinned `espeakng_loader` 0.2.4 PyPI wheel (SHA-256 verified).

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

> See `example/` for a demo app with language selection, voice switching, adjustable speed and synthesis timing.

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

- **English pronunciation:** English goes through espeak-ng `en-us`, whereas Python `kittenml` uses misaki/CMUdict for English. English pronunciation can differ from upstream.
- **One isolate at a time:** espeak-ng has process-global state, so use `KittenTTS` from one isolate at a time (a second isolate gets a `StateError`).
- Only the **nano** variant is supported.

## Rebuilding Native Libraries and Fixtures

- espeak-ng 1.52.0 is vendored in `third_party/espeak-ng`.
- macOS: `scripts/build_espeakng_macos.sh`
- iOS: `scripts/build_espeakng_ios.sh`
- Android: built from source by the Gradle CMake build (nothing to run by hand)
- Data subset: `scripts/make_espeak_data_subset.py`
- Test fixtures: `scripts/make_fixtures.py` and `scripts/make_phoneme_fixtures.py` (need a Python environment with `kittenml`)
- Comparison with Python: `scripts/compare_with_python.py`

## Roadmap / Out of Scope

Not supported yet: Web (espeak WASM), Windows, a Linux native build, the mini/pico variants, the 1.7B model, misaki English G2P, voice cloning.

## License

The plugin code is released under the [Apache License 2.0](LICENSE), **but** it includes espeak-ng (GPL-3.0-or-later): see the warning at the top of this file and [`NOTICE`](NOTICE). The KittenTTS models are downloaded separately; see the [model card](https://huggingface.co/KittenML/kitten-tts-2-nano) for their license.
