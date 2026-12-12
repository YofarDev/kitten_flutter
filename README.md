# KittenTTS Flutter

Multilingual text-to-speech (TTS) for Flutter. Powered by ONNX Runtime for fast local inference.

> **Note:** This is an unofficial Flutter port of [KittenTTS](https://github.com/KittenML/KittenTTS) (KittenTTS 2 pico, nano and mini models).

## Features

- 🌍 **Multilingual Support** - 16 languages with mini (English, German, Spanish, Italian, Portuguese, Russian, Hindi, French, Danish, Finnish, Japanese, Korean, Dutch, Swedish, Swahili, Turkish), 8 with pico and nano
- 📦 **Three Model Sizes** - pico, nano and mini, each in int8 or int4 (from 6 MB per language)
- 🎭 **Many Voices** - 2 to 13 voices per language, plus voice mixing
- ⚡ **Local Processing** - Runs fully on-device, 24 kHz output
- 🎛️ **Customizable** - Speed, pauses, fades, chunk size, ONNX Runtime threads and providers
- 🌊 **Streaming** - Get audio chunk by chunk as it is synthesized
- 📱 **Cross-Platform** - Supports Android, iOS and macOS

## Platform Support

| Platform | Status          | Minimum Version         |
| -------- | --------------- | ----------------------- |
| Android  | ✅ Supported    | API 24+ (Android 7.0)   |
| iOS      | ✅ Supported    | iOS 16.0+               |
| macOS    | ✅ Supported    | macOS 14.0+             |
| Linux    | ⚠️ Experimental | espeak-ng not built yet |

## Installation

Add this to `pubspec.yaml`:

```yaml
dependencies:
  kitten_flutter: ^0.3.0
```

Requires Flutter 3.41+. On iOS and macOS the plugin supports both Swift Package Manager and CocoaPods.

## Quick Start

```dart
import 'package:kitten_flutter/kitten_flutter.dart';

final tts = KittenTTS(); // nano, int8
await tts.initialize(language: 'en');

final result = await tts.synthesize(
  'Hello, world!',
  voice: 'eleanor',
);
```

`initialize()` uses this order:
- cached models
- bundled assets
- download from Hugging Face if needed

### Choosing a Model

| Model | Languages | int8 | int4 |
| ----- | --------- | ---- | ---- |
| `pico` | 8 | ~10 MB per language | ~6 MB per language |
| `nano` (default) | 8 | ~19 MB per language | ~10 MB per language |
| `mini` | 16 | ~83 MB once + 1-7 MB per language | ~48 MB once + 1-7 MB per language |

pico is the smallest, nano the best balance, and mini has the most languages, voices and the best quality (but is slower).

```dart
final tts = KittenTTS(
  model: const TTSModel(TTSModelSize.pico, TTSPrecision.int4),
);

// Voices differ per model and language
for (final voice in TTSModel.mini.voices('fr')) {
  print('${voice.name}: ${voice.description}');
}
```

### Voice Mix

Blend several voices of a language:

```dart
final result = await tts.synthesize(
  'Bonjour !',
  language: 'fr',
  voiceMix: {'juliette': 0.7, 'gabriel': 0.3},
);
```

A negative weight extrapolates, pushing the style away from a voice. For example `{'gabriel': 1.6, 'juliette': -0.6}` exaggerates what sets Gabriel apart from Juliette. The weights must sum to more than zero; strong extrapolation can add artifacts.

### Streaming

```dart
await for (final chunk in tts.synthesizeStream(longText, voice: 'eleanor')) {
  await player.play(chunk);
}
```

### Custom Phonemizer

Text is converted to phonemes with espeak-ng. You can plug your own converter for a language (needed for Japanese text), or pass phonemes directly:

```dart
final tts = KittenTTS(
  model: TTSModel.mini,
  phonemizers: {'ja': MyJapanesePhonemizer()}, // implements TTSPhonemizer
);

final result = await tts.synthesizeFromPhonemes('bɔ̃ʒˈuʁ.', language: 'fr');
```

## Model Setup

### Option A: Auto-Download (Recommended)

No manual setup required. Models are downloaded from [Hugging Face](https://huggingface.co/KittenML) on first use, per language, and verified against their SHA-256.

```dart
// Just initialize — models download automatically if not found
final tts = KittenTTS();
await tts.initialize(language: 'fr');
```

To pre-download at a convenient time:

```dart
if (!await KittenTTS.modelsReady(languages: ['fr', 'de'])) {
  await KittenTTS.preDownloadModels(
    languages: ['fr', 'de'],
    onProgress: (done, total, file, progress) {
      print('[$done/$total] $file: ${(progress * 100).toInt()}%');
    },
  );
}
```

To free the space later: `await KittenTTS.deleteModel(TTSModel.nano);`

### Option B: Bundle Assets Manually

Download the files of your model and languages from Hugging Face (`KittenML/kitten-tts-2-<size>`) and add them to your app's assets. `model.filesFor('fr')` lists the exact file names.

```
assets/
└── kitten_tts/
    ├── config.json
    ├── vocab.json
    ├── kitten_tts_2_nano_fr.onnx
    └── voices_fr.npz
```

Update `pubspec.yaml`:

```yaml
flutter:
  assets:
    - assets/kitten_tts/
```

### Platform Configuration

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

Set `minSdk` to 24 and add the INTERNET permission to `android/app/src/main/AndroidManifest.xml` to download the models:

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

To download models, add the network client entitlement to `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`:

```xml
<key>com.apple.security.network.client</key>
<true/>
```

## Demo

<p>
  <img src="https://github.com/YofarDev/kitten_flutter/blob/master/example/screen.png?raw=true" alt="KittenTTS Flutter Demo" width="300"/>
  <img src="https://github.com/YofarDev/kitten_flutter/blob/master/example/screen_options.png?raw=true" alt="KittenTTS Flutter Demo, options" width="300"/>
</p>

> See `example/` for a demo app with model, language and voice selection, voice mixing, every synthesis option and streaming playback.

## More Examples

### Basic Example

```dart
import 'package:kitten_flutter/kitten_flutter.dart';

// Initialize
final tts = KittenTTS();
await tts.initialize(language: 'en');

// Synthesize speech
final result = await tts.synthesize(
  'Hello, world!',
  voice: 'eleanor',
);

// Convert to WAV and save
final wavBytes = result.toWavBytes();
final file = File('output.wav');
await file.writeAsBytes(wavBytes);
```

### With Audio Player

```dart
import 'package:kitten_flutter/kitten_flutter.dart';

final tts = KittenTTS(model: TTSModel.mini);
final player = TTSAudioPlayer();

// Initialize
await tts.initialize(language: 'fr');

// Synthesize and play
final result = await tts.synthesize(
  'Bonjour, ceci est un test.',
  voice: 'camille',
  config: const TTSConfig(
    speed: 1.05,
    gapDuration: 0.2,
  ),
);

await player.play(result);
```

## Known Limitations

- **English** goes through espeak-ng, while the Python `kittenml` package uses its own English pipeline, so pronunciation can differ.
- **Japanese text** needs a custom `TTSPhonemizer` (or `synthesizeFromPhonemes`).
- Use `KittenTTS` from **one isolate at a time** (espeak-ng has global state).

## License

The plugin code is released under the [Apache License 2.0](LICENSE).

> ⚠️ **espeak-ng (GPL-3.0):** the plugin links against and ships [espeak-ng](https://github.com/espeak-ng/espeak-ng) (GPL-3.0-or-later) for text-to-phoneme conversion. Any app that distributes this plugin is therefore a **combined work subject to the GPLv3**, including its source-availability obligations, which is generally considered incompatible with the Apple App Store terms. The phonemizer is isolated in `lib/src/phonemizer/`, so it can be replaced by a permissively licensed one later. See [`NOTICE`](NOTICE).

The KittenTTS models are downloaded separately; see the model cards on [Hugging Face](https://huggingface.co/KittenML) for their license.
