# KittenTTS Flutter Plugin (`kitten_flutter`)

## Context

You tested KittenTTS (KittenML) — the 1.7B `kitten-tts-2` model sounds good but is desktop-only. For mobile you picked the tiny model family; **kitten-tts-2-nano** (17M params, 17.4 MB int8 ONNX per language, 9 languages incl. French, 24 kHz) is the right target. You want a Flutter plugin prepared exactly like your `supertonic_flutter` (same structure, conventions, and API style), created in `/Users/yofardev/development/Projects/Flutter/_utils/`.

Everything runs **on-device**: a single non-autoregressive ONNX call per text chunk (`input_ids [1,T] int64, style [1,256] f32, speed [1] f32 → waveform + durations`) — the same architecture as supertonic's engine, so the plugin port is natural.

**Key technical facts established:**
- The ONNX engine + token assembly + audio post-processing are pure porting work (all semantics extracted from `kittenml` source: tokens `[0]+ids+[10,0]`, MAX_PHON=350 chunking, per-chunk lead/trail cutting + 5ms fades + 0.15s gap, style row `pack[min(len(tok)-1, 509)]`).
- Text→IPA needs **espeak-ng** (native C library, GPLv3). `kittenml` calls it via Python `phonemizer` with exact settings documented (`fr-fr` voice, `preserve_punctuation=True`, `with_stress=True`, `tie='^'`, `language_switch='remove-flags'`, IPA mode flags `0x02|0x80|0x0361<<8`).
- Voice packs are `.npz`/`.npy` files ([510, 256] float32 rows) — trivial to parse in Dart.
- An existing `flutter_kitten_tts` 0.0.4 plugin proves espeak-ng builds on Android/iOS (CMake in gradle + podspec) — useful as a build reference, but it doesn't follow your structure and mislabels GPL code as MIT.
- **License reality:** espeak-ng is GPLv3+; bundling it makes the app GPL. For your quality-testing purpose this is acceptable; the phonemizer will be an isolated module so a permissive G2P can replace it later. README/CHANGELOG/NOTICE will flag this prominently.

## Plugin design (mirroring supertonic_flutter conventions)

**Location:** `/Users/yofardev/development/Projects/Flutter/_utils/kitten_flutter` — created with `flutter create --template=plugin --platforms=android,ios,macos,linux --org fr.yofardev`.

**Conventions carried over:** untouched template scaffolding (method channel/platform interface/native classes), all functionality in pure Dart under `lib/src/`, thorough `///` dartdoc with Example/See-also sections, `TTS*`-prefixed shared types, tests in `test/src/` mirroring src, carefully maintained CHANGELOG, README with platform-configuration sections, Apache-2.0 LICENSE.

### File layout (new code only)

```
lib/kitten_flutter.dart                     # barrel with selective exports
lib/src/kitten_tts.dart                          # KittenTTS engine: initialize(), synthesize(),
                                                 #   synthesizeFromPhonemes(), dispose(),
                                                 #   static modelsReady(), preDownloadModels()
lib/src/tts_config.dart                          # speed, gapDuration (default 0.15s)
lib/src/tts_result.dart                          # same WAV writer as supertonic (24 kHz mono)
lib/src/tts_audio_player.dart                    # audioplayers wrapper (same pattern)
lib/src/tts_languages.dart                       # 8 languages, espeak voice codes, model filenames
lib/src/tts_voices.dart                          # voice catalog (Juliette/Gabriel/Nicolas fr; etc.)
lib/src/model_downloader.dart                   # HF auto-download, versioned cache kitten_models_v1_0843ae61
lib/src/npy_reader.dart                         # npz(zip)/npy float32 parser
lib/src/phonemizer/espeak_ffi.dart               # dart:ffi: espeak_Initialize, espeak_SetVoiceByName,
                                                 #   espeak_TextToPhonemes (IPA+tie mode flags)
lib/src/phonemizer/espeak_backend.dart          # port of phonemizer's punctuation-preserving
                                                 #   split/restore mechanics (digit protection,
                                                 #   inline-mark in-context groups, flag stripping)
lib/src/phonemizer/phonemize_v1.dart             # EspeakG2P chain: «»→“” / ()→«» pre-swaps, e2m folds,
                                                 #   tie/- deletion, FOLD table, vocab filter
lib/src/phonemizer/frontend.dart                 # MAX_PHON=350 sentence chunking + token assembly
third_party/espeak-ng/                          # vendored espeak-ng 1.52.0 source
scripts/build_espeakng_macos.sh                 # configure+make → libespeak-ng.dylib (vendored via podspec)
scripts/build_espeakng_ios.sh                   # cmake + iOS toolchain → libespeak-ng.a
scripts/make_fixtures.py                        # golden test fixtures from kittenml (uses existing .venv)
test/src/*.dart                                  # hermetic pure-Dart tests (folds, tokens, chunking,
                                                 #   npy parse, wav header, catalogs, punctuation splitter)
test/fixtures/*.json                             # golden phonemes/tokens per sentence (from kittenml)
example/                                         # demo app (French default, voice chips, speed slider)
```

### Model loading (supertonic pattern, adapted)

`ModelDownloader` singleton, cache `kitten_models_v1_0843ae61` under app-support:
- Per-language lazy download from `https://huggingface.co/KittenML/kitten-tts-2-nano/resolve/0843ae614780b04e4260c91b601e374c4b81250d (pinned)`: `config.json`, `vocab.json`, `kitten_tts_2_nano_<lang>.onnx` (17.4 MB int8), `voices_<lang>.npz` — French total ≈ 19 MB.
- espeak-ng-data tarball (6.9 MB, espeak-ng 1.52, from the sherpa-onnx tts-models release — verified URL) downloaded + extracted via `archive` package.
- Same three-strategy `initialize()`: cached → bundled assets → download, with `preDownloadModels(onProgress:)` and `modelsReady()`.

### Phonemizer fidelity — the core correctness guarantee

The Dart chain reproduces `kittenml`'s exactly (every step extracted and documented). **Golden fixtures**: `scripts/make_fixtures.py` runs the real `kittenml` in the existing `.venv` to dump phoneme strings + token ids for a fixed sentence set (French pangrams, liaison cases, numbers, punctuation, quotes). Dart tests assert exact string/ID equality, and the macOS e2e check compares the Dart-generated WAV numerically against kittenml's Python output (correlation > 0.99) — proving the port is faithful before any device is involved.

### Native espeak-ng integration

- **macOS**: build 1.52.0 from source via script → dylib vendored in `macos/` podspec (`s.vendored_libraries`); data from downloader.
- **iOS**: cross-compiled static lib (build script checked in) vendored in podspec; symbols via `DynamicLibrary.process()`.
- **Android**: `externalNativeBuild` in `android/build.gradle` compiles the vendored CMake source → `libespeak-ng.so` per ABI (recipe: espeak-ng's own `android/jni/CMakeLists.txt` + sherpa-onnx v1.13.8 cmake flags: async/mbrola/sonic/klatt/speechplayer OFF, static+PIC).
- **Linux**: CMake builds it; **web**: out of scope v0.1 (WASM espeak is a documented v0.2 path).
- English note: kittenml uses misaki/CMUdict for English; v0.1 routes English through espeak-ng (`en-us`) like the other 7 languages — documented as a known deviation.

## Implementation order

1. **Scaffold** — `flutter create`, pubspec (deps: `flutter_onnxruntime`, `audioplayers`, `dio`, `path_provider`, `logger`, `archive`, `ffi`), template files left stock, Apache-2.0 LICENSE.
2. **Pure-Dart core** — vocab/tokens, FOLD/e2m tables, MAX_PHON chunking, npz/npy reader, TTSConfig/TTSResult/TTSAudioPlayer/TTSLanguage/TTSVoice, ModelDownloader, engine with ONNX session + audio post-processing (lead/trail cut, fades, gap).
3. **Golden fixtures** from kittenml; hermetic `flutter test` + `flutter analyze` green.
4. **espeak-ng FFI + phonemizer** — port punctuation-preserving backend from the installed `phonemizer` 3.6.0 source; macOS dylib built and vendored; fixture equality tests pass; **example app runs on macOS and speaks French end-to-end**.
5. **Example app** — supertonic-style UI: language ChoiceChips (fr default), voice chips (Juliette/Gabriel/Nicolas), speed slider, multiline text field with French sample sentences, download progress, TTSAudioPlayer playback.
6. **iOS** — static lib build, podspec vendoring; run example on the iOS simulator (build, install, launch, screenshot; assert generated wav duration).
7. **Android** — gradle CMake build; run example on the Android emulator (same verification).
8. **Docs** — README (features, GPL ⚠️ section, platform configuration incl. flutter_onnxruntime setup copied from supertonic's README), CHANGELOG 0.1.0, NOTICE for espeak-ng. Init git repo with conventional commits.

## Verification

- `flutter analyze` + `flutter test` — hermetic unit tests green (folds, token assembly, chunking edge cases, npy parsing, WAV bytes, catalogs).
- **Golden equality** — Dart phonemizer output == kittenml output on fixture sentences (macOS integration script `scripts/e2e_check.dart`); WAV correlation vs Python > 0.99.
- **macOS desktop** — `flutter run -d macos`, synthesize French, write sample WAVs to `samples/` for you to listen.
- **iOS simulator** — flutter build + install + launch + screenshot via simulator tooling; log-verified synthesis.
- **Android emulator** — flutter build + install + launch + screenshot via emulator tooling.

## Out of scope (documented as future work)

Web platform (espeak WASM), Windows, the 1.7B model, voice cloning, mini/pico model variants (downloader is config-driven, so swapping is trivial), misaki English G2P port.
