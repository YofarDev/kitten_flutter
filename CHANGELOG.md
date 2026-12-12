## 0.3.0

- **BREAKING**: Minimum Flutter version is now 3.41.0 and minimum Dart SDK is 3.11.0 (required by Flutter's Swift Package Manager integration).
- Add Swift Package Manager support for iOS and macOS (`ios/kitten_flutter/Package.swift`, `macos/kitten_flutter/Package.swift`). CocoaPods podspecs are kept as the legacy path.
- iOS and macOS sources moved to `<platform>/kitten_flutter/Sources/`; the iOS keep-alive C code lives in its own SwiftPM target, `kitten_flutter_keepalive`.
- macOS: `libespeak-ng.dylib` is additionally wrapped as `libespeak-ng.xcframework` for SwiftPM (CocoaPods keeps using the dylib).

## 0.2.1

- `voiceMix` accepts negative weights: they extrapolate the style away from a voice. Weights must be finite and sum to more than zero.

## 0.2.0

All KittenTTS 2 models and every synthesis option. Breaking changes (nothing was published before 0.2.0):

### Breaking changes

- `KittenTTS` takes a `TTSModel` (size and precision): `KittenTTS({model, runtime, phonemizers})`; one model per engine
- `TTSLanguage.modelFile` / `voicesFile` moved to `TTSModel.modelFile(language)` / `voicesFile(language)`
- `TTSVoice`: the per-voice constants are gone; voices come from a catalog generated from the pinned repositories (`TTSModel.voices(language)`, `TTSVoice.find(model, query, {language})`); a voice now has a `gender` and a model `size`
- `KittenTTS.phonemize` is async (`Future<List<String>>`), because custom phonemizers can be asynchronous
- `preDownloadModels`, `modelsReady` take `model:` and `languages:` (a list) instead of a single `language:`
- `TTSConfig` gained fields; defaults are unchanged
- Cache layout: `kitten_tts/kitten-tts-2-<size>_<sha8>/` per size (int8 and int4 share a folder); the 0.1.0 folders `kitten_models_v1_*` are deleted on first use

### Added

- Model sizes **pico**, **nano**, **mini** at **int8** and **int4** (`TTSModel`, `TTSModelSize`, `TTSPrecision`); mini is one multilingual ONNX shared by all languages (phonemizer v2: extra FOLD, Hindi `ɽ` rules)
- 16 languages: da, fi, ja, ko, nl, sv, sw, tr added (espeak-ng data for 7 more languages bundled, about 1.9 MB in total; Japanese through custom phonemizer or phonemes)
- `TTSModel.downloadBytes`, `languages`, `voices`, `defaultVoice`, `supportsText`, `filesFor`
- `voiceMix` on `synthesize`, `synthesizeFromPhonemes`, `synthesizeStream`
- `synthesizeStream` (chunk by chunk)
- `TTSConfig`: `fadeDuration`, `trimSilence`, `maxPhonemesPerChunk`
- `TTSRuntimeOptions`: ONNX Runtime thread counts and execution providers (`OrtProvider` is re-exported)
- `TTSPhonemizer` hook per language
- `KittenTTS.deleteModel` and `cachedBytes`
- Example app rebuilt: model/precision pickers, voices and mix, all options, streaming, phoneme panel, download-all, delete cache, stats
- Integration tests: macOS matrix (every size and precision, mini in all languages) and a mobile subset (pico int4 fr, mini int8 ko, nano int8 fr) on iOS and Android

## 0.1.0

Initial release.

- On-device text-to-speech with [KittenTTS 2 nano](https://huggingface.co/KittenML/kitten-tts-2-nano) (17M parameters, int8 ONNX, 24 kHz mono), run through `flutter_onnxruntime`
- 8 languages, one model per language: English, German, Spanish, Italian, Portuguese (Brazilian), Russian, Hindi, French; 4 voices per language (10 for English, 3 for French)
- Lazy per-language loading: `KittenTTS.initialize(language:)` can be called again to add a language
- Three-strategy model loading: local cache, bundled Flutter assets (`assets/kitten_tts`), download from Hugging Face (pinned to revision `0843ae61`, cache folder `kitten_models_v1_0843ae61`)
- `KittenTTS.preDownloadModels()` with progress callback and `KittenTTS.modelsReady()`
- Text to phonemes with espeak-ng 1.52.0 through `dart:ffi`, reproducing the Python `kittenml` frontend (FOLD table, vocabulary filter, 350-phoneme chunking); verified on 275 phonemizer fixtures
- Synthesized audio compared with Python `kittenml`: identical durations, waveform correlation 0.994 to 0.9998
- `synthesizeFromPhonemes()` and `phonemize()` for debugging pronunciation
- `TTSConfig` (`speed`, `gapDuration`), `TTSResult` (`toWavBytes()`), `TTSAudioPlayer`, `TTSLanguage`, `TTSVoice`, `TTSTestStrings`
- espeak-ng data for 7 languages bundled in the plugin (1.3 MB); the Russian dictionary (8.5 MB) is downloaded on first use from the pinned `espeakng_loader` 0.2.4 wheel (SHA-256 verified)
- Platforms: Android (minSdk 24, 16 KB page-aligned `.so`), iOS 16.0+, macOS 14.0+. Linux is an untested scaffold (espeak-ng is not built for Linux yet). Web and Windows are unsupported
- Known deviation: English goes through espeak-ng `en-us`, whereas Python `kittenml` uses misaki/CMUdict, so English pronunciation can differ from upstream
- License: plugin code is Apache-2.0, but the bundled espeak-ng is GPL-3.0-or-later; see the README and `NOTICE`
