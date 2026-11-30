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
