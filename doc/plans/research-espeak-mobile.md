71@@<task-notification>
<task-id>agent_4936aa37-4267-4677-92d4-a4f9b8b8438d</task-id>
<tool-use-id>call_4c547e14451d4e318f4005ed</tool-use-id>
<output-file>/Users/yofardev/.zcode/cli/agents/sess_4ed5a2ac-4cd0-4a75-877b-e7a05884104a/agent_4936aa37-4267-4677-92d4-a4f9b8b8438d/output.txt</output-file>
<status>failed</status>
<summary>Agent "Research espeak-ng on mobile" failed: [1308][Usage limit reached for 5 hour. Your limit will reset at 2026-11-30 15:52:29][202611301540306300a4b461c74fc3]</summary>
<note>A task-notification fires each time this agent stops with no live background children of its own. The user can send it another message and resume it, so the same task-id may notify more than once.</note>
<result>I have nearly everything. One final verification on misaki (the GPL-free alternative) before writing the report.</result>
</task-notification>
79@@<task-notification>
<task-id>agent_4936aa37-4267-4677-92d4-a4f9b8b8438d</task-id>
<tool-use-id>call_9c1935eb8f0e4d8d9a9bcda4</tool-use-id>
<output-file>/Users/yofardev/.zcode/cli/agents/sess_4ed5a2ac-4cd0-4a75-877b-e7a05884104a/agent_4936aa37-4267-4677-92d4-a4f9b8b8438d/output.txt</output-file>
<status>completed</status>
<summary>Agent "Research espeak-ng on mobile" finished</summary>
<note>A task-notification fires each time this agent stops with no live background children of its own. The user can send it another message and resume it, so the same task-id may notify more than once.</note>
<result># Engineering Report: Bundling espeak-ng in a Flutter Plugin for On-Device Phonemization

## Executive summary

The lowest-effort reliable path today is the **`piper_phonemize` Dart/Flutter package** (v1.6.1), which wraps espeak-ng via piper-phonemize and ships **prebuilt per-ABI Android `.so`, an iOS `PiperPhonemizeC.xcframework`, macOS support, and a WASM bundle with espeak-ng-data embedded** for web — all callable as `PiperPhonemize.phonemize(text, voice: 'fr')` returning IPA code points. The catch is the license: espeak-ng is **GPLv3-or-later**, which propagates to every wrapper (piper_phonemize correctly declares GPL-3.0). That is the single most important design constraint: the entire ecosystem (sherpa-onnx, flutter_piper_tts) has been moving *away* from espeak-ng for exactly this reason. If your app is closed-source — especially on the iOS App Store — bundling espeak-ng is legally fraught; see section 6.

## 1. How sherpa-onnx vendors espeak-ng (historical 1.x approach)

Important: **master/sherpa-onnx 2.0.0 (released 2026-10-23) has removed espeak-ng and piper-phonemize entirely** (PR #4055, closed via issue #3731, Oct 20 2026) — explicitly to make the Apache-2.0 project "GPL-free." In 2.0, Kokoro/piper models use built-in lexicon files or external pre-phonemized `tokens` passed into `GenerationConfig` (`data_dir` is deprecated and ignored). So sherpa-onnx is a template for *how it was done*, and a data point that it was *abandoned* for licensing.

The 1.x mechanism (still visible at tag `v1.13.8`) is the canonical vendoring recipe:

- **`cmake/espeak-ng-for-piper.cmake`**: CMake `FetchContent` of a pinned zip of the **csukuangfj/espeak-ng fork** at commit `ed530aa113046142eb5115cf2fc9157854d0ffe1` (SHA256-pinned), then `add_subdirectory()` in-tree. Forced **static** (`BUILD_SHARED_LIBS` temporarily OFF) with `POSITION_INDEPENDENT_CODE ON` and hidden visibility so it links into sherpa-onnx's shared lib. Cache options: `USE_ASYNC=OFF, USE_MBROLA=OFF, USE_LIBSONIC=OFF, USE_LIBPCAUDIO=OFF, USE_KLATT=OFF, USE_SPEECHPLAYER=OFF, BUILD_ESPEAK_NG_TESTS=OFF, BUILD_ESPEAK_NG_EXE=OFF`, plus `EXTRA_cmn=ON, EXTRA_ru=ON`. **No source patches** — only cache options and warning suppressions. Produces static targets `espeak-ng` and `ucd` (ucd-tools).
- **`cmake/piper-phonemize.cmake`**: FetchContent of **csukuangfj/piper-phonemize fork** at commit `f3ff95afc03640bc1399e113e83361192a2fafb4`, `EXCLUDE_FROM_ALL`, also forced static+PIC. piper-phonemize itself is the layer that calls `espeak_TextToPhonemesWithTerminator` to produce IPA phonemes.
- **Prebuilt binaries**: sherpa-onnx distributes per-platform binaries via its **federated pub packages** (`sherpa_onnx_android_arm64`, `_armeabi`, `_x86`, `_x86_64`, `sherpa_onnx_ios`, `sherpa_onnx_macos`, …), i.e. per-ABI Android artifacts and iOS/macOS frameworks. In 1.x those binaries had espeak-ng statically linked inside `libsherpa-onnx-c-api.so` / the iOS framework. (Exact .so sizes: not gathered.)
- **Data files**: the **library does not bundle espeak-ng-data**. Users download `espeak-ng-data.tar.bz2` from the `tts-models` GitHub release and pass the path in the Kokoro/piper model config. Size: **7,252,012 bytes ≈ 6.9 MB compressed, all languages** (the same tarball the csukuangfj WASM build script downloads).

The original **rhasspy/piper-phonemize** used `ExternalProject_Add` with the rhasspy/espeak-ng fork at commit `0f65aa301e0d…`, `BUILD_SHARED_LIBS=ON`, same OFF flags + `EXTRA_cmn/EXTRA_ru`. That repo is **archived (July 2025)**; development moved to **OHF-Voice/piper1-gpl** (GPL-3.0), which embeds espeak-ng directly in the Python wheel (no mobile artifacts documented in its BUILDING.md — no NDK/xcframework instructions).

## 2. espeak-ng's own Android/iOS cross-compile story

- **Android: yes, first-class.** The repo has an `android/` directory — a full Android *app* ("eSpeak NG for Android") with Gradle + `android/jni/CMakeLists.txt`. That CMake file is the best reference for NDK builds: it `add_subdirectory(../../ espeakng)` builds the whole library with the NDK, compiles `jni/eSpeakService.c` into a `ttsespeak` shared lib linked against `liblog`, fetches `sonic` from waywardgeek/sonic as a PIC object lib, and drives a second CMake configure for the `data` target, copying the built `espeak-ng-data` into `build/generated/espeak-ng-data` for packaging. So the standard Android route is: **CMake + NDK, build espeak-ng static, plus a data-compile step done on the host** (data compilation runs the native espeak-ng binary — it cannot be cross-compiled under emscripten/NDK; you build data once on desktop and ship the files).
- **iOS: no build files in the repo.** No Xcode project, no toolchain file. The standard route is the CMake build with the iOS toolchain (third parties do exactly this — see below). No official xcframework.
- espeak-ng supports both **autotools and CMake**; CMake is what all mobile vendoring uses.

## 3. Existing Flutter/Dart packages (pub.dev)

- **`piper_phonemize` v1.6.1 (csukuangfj)** — the standout. GPL-3.0-or-later, 150 pub points, ~4.7k weekly downloads, actively published. Flutter FFI plugin supporting **Android, iOS, macOS, Linux, Windows** (pub platform list) **plus web** via bundled WASM assets (`assets/web/piper-phonemize-wasm-main.{js,wasm,data}` + `piper-phonemize.js`; the `.data` embeds espeak-ng-data so web needs no data path). Native espeak-ng-data is bundled as Flutter assets and extracted on first run via `extractEspeakNgData()`. API is exactly what you want:
  ```dart
  await piper.initBindingsAsync();          // loads WASM on web, native lib elsewhere
  piper.PiperPhonemize.initialize('');
  final cps = piper.PiperPhonemize.phonemize('Hello world', voice: 'en-us'); // -&gt; [[104, 601, 108, 712, ...]] IPA code points
  ```
  The `voice:` parameter selects any espeak-ng language (`fr`, `en-gb`, …). Packaging: iOS podspec links a **prebuilt `PiperPhonemizeC.xcframework`** (iOS min 12.0, Swift 5, no source compile); Android uses `src/main/jniLibs` with prebuilt `.so` (in the *published* package — the git repo's jniLibs only has `.gitkeep`, binaries are added at publish time; I did not verify which ABIs are in the published artifact — treat as "verify on first integration"). Its GitHub repo has per-ABI Android build scripts, `build-ios-shared-flutter.sh`, `build-macos-shared-flutter.sh`, `build-wasm-simd-browser.sh`, and an `android-aar` directory if you'd rather build yourself.
- **`espeak` v0.1.3 (gau.moe)** — direct espeak-ng FFI, **MIT-claimed**, but compiles espeak-ng **from source via Dart Native Assets** at build time (needs a C compiler). Android/iOS/Linux/macOS/Windows, **no web**. Clean IPA API: `Espeak.init('./espeak-data'); espeak.phonemize('Hello world')` → `həlˈoʊ wˈɜːld`. Ships a `compile_data` tool (`dart run espeak:compile_data --all --exclude=fo --output ./espeak-data`) — useful for **per-language data subsetting**. Caveats: (a) Dart Native Assets/"hooks" is still experimental on mobile (Android historically gated behind non-stable channels), (b) the MIT label on a package that compiles GPLv3 code into your binary is legally dubious — the resulting binary is still GPLv3.
- **`flutter_kitten_tts` 0.0.4 (MIT)** — bundles `third_party/espeak-ng` (1.52.0) source, builds it **from source via CMake in build.gradle on Android and via CocoaPods on iOS/macOS**; espeak-ng-data (`~7 MB` tarball) is downloaded from Hugging Face at first run. Phonemization is internal only (text → espeak IPA → tokens → ONNX); no public phonemize API. Same MIT+GPL mix concern.
- **`flutter_piper_tts` 0.5.2 (MIT)** — deliberately **avoids espeak** because of GPL3: uses a neural g2p IPA ONNX model + cmudict-fast + epitran.rs instead; exposes `speakFromPhonemes`. Relevant as the "GPL-free" pattern, not an espeak source.
- **`sherpa_onnx`** (Apache-2.0) — 1.x shipped Kokoro TTS with espeak-ng baked in (changelog: "Support specifying voice in espeak-ng for kokoro tts models #1836", then "Remove espeak-ng and piper-phonemize #4055"). Not a phonemization API.

**Bottom line: yes — `piper_phonemize` exposes phonemization (text → IPA) on Android+iOS+macOS+web with prebuilt binaries.**

## 4. WASM story for Flutter web

- **Upstream espeak-ng `emscripten/`**: maintained build (Makefile, `espeakng_glue.cpp/.idl`, pre/post.js, demo.html). Two-stage build: compile **data natively first** ("cannot be done with the emscripten toolchain"), then `emcmake` with async/mbrola/sonic off, `emmake make` for the JS worker. Prebuilt `espeakng.min.js`/`espeakng.worker.js`/`espeakng.worker.data` are on jsDelivr; worker.data ≈ **3.2 MB with all voices**, and you can point `EM_DATA_DIR` at a trimmed copy (missing dict ⇒ runtime error).
- **ianmarmour/espeak-ng.js** (npm `espeak-ng` 1.0.2, GPL-3.0): Emscripten port with `--embed-file espeak-ng-data@/usr/local/share/espeak-ng-data`, ES6-modularized; API mimics the espeak CLI (`--ipa=3 -v en-us`, read phoneme output from the virtual FS). Lightly maintained (9 commits, Node-oriented examples).
- **meSpeak.js 2.0** (masswerk, 2019 WASM rewrite): works but is based on the **old eSpeak**, ~2.5 MB core + per-voice data; older tech, not espeak-ng.
- **Practical answer for Flutter web: the csukuangfj piper-phonemize WASM.** Built by `build-wasm-simd-browser.sh` → `wasm/browser/CMakeLists.txt` with `-sFORCE_FILESYSTEM=1 -sINITIAL_MEMORY=256MB -sALLOW_MEMORY_GROWTH=1 -sSTACK_SIZE=10485760 -fexceptions` and **`--preload-file assets/espeak-ng-data@/usr/share/espeak-ng-data`** (that's the `.data` file), deliberately **no pthread** (avoids SharedArrayBuffer/cross-origin-isolation requirements). Exported C API: `PiperPhonemizeInitialize`, `PiperPhonemizeText`, `PiperPhonemizeResultGetNumSentences/NumPhonemes/GetPhonemes`, `PiperPhonemizeDestroyResult`, with `ccall`/`stringToUTF8` runtime methods. This is already wired into the `piper_phonemize` pub package via `initBindingsAsync()`. From Dart you'd either depend on that package or replicate its glue (JS interop to the exported C functions).

## 5. Data size and per-language subsetting

- **Full data (all ~100+ languages), espeak-ng 1.52**: **6.9 MB compressed** (`espeak-ng-data.tar.bz2` = 7,252,012 bytes from sherpa-onnx `tts-models` release), **~24 MB installed** (Debian sid); 1.51 was ~11.8 MB installed, Arch 1.52 ~18.1 MB installed. Structure: 380 files / 50 dirs — top-level `phondata`, `phonindex`, `phontab`, `intonations`, `phondata-manifest`, per-language `&lt;lang&gt;_dict` files (en_dict, fr_dict, de_dict…), `lang/&lt;family&gt;/&lt;lang&gt;/` voice definitions (e.g. `lang/roa/fr`, `lang/gmw/en` + variants), `voices/` and `voices/!v/` variants. Upstream emscripten's all-voice worker.data is ~3.2 MB.
- **Subsetting: yes, supported.** espeak-ng resolves a voice via `espeak-ng-data/lang/...` and needs the shared core files (`phondata`, `phontab`, `phonindex`, `intonations`) plus the target language's `lang/&lt;x&gt;/&lt;lang&gt;` files and its `&lt;lang&gt;_dict`. Drop the rest. Two concrete mechanisms: (a) the pub `espeak` package's `compile_data` tool with `--all --exclude=…` (or per-language selection) emits exactly the data you want; (b) sherpa's 6.9 MB tarball can be trimmed manually — a French+English subset is realistically ~2–4 MB (core `phondata` dominates; per-language dicts are typically tens-of-KB to ~1 MB, e.g. `ps_dict` is 1.15 MiB). **Exact per-file byte sizes were not retrievable in this research (Arch/Alpine file listings didn't expose sizes)** — measure the tarball once during integration; the 6.9 MB→~24 MB numbers give the reliable envelope.

## 6. License analysis (the decisive constraint)

- **espeak-ng is GPLv3-or-later** (repo COPYING; README: "released under the GPL version 3 or later"). Bundled components are Apache-2.0/BSD-2/UCD, but the library as a whole is GPLv3+.
- **Implication of linking it into your app**: the app is a combined work → your app must be distributable under GPLv3-compatible terms and you must offer corresponding source (including build scripts) to recipients. A closed-source app cannot satisfy this.
- **Apple App Store**: GPLv3 is effectively incompatible with Apple's Terms (FSF enforcement history: GNU Go pulled in 2010, VLC pulled; GPLv3's anti-DRM/anti-tivoization clauses clash with Apple's code signing and usage restrictions). Practical risk: Apple has historically removed GPL apps on rights-holder complaint. Play Store is more workable in practice (many GPL apps ship; you must publish source), but still a compliance burden.
- **Ecosystem evidence** — this is not theoretical: **sherpa-onnx removed espeak-ng/piper-phonemize solely to escape GPL** (issue #3731: "license constraints incompatible with the Apache-2.0 license"), becoming "GPL-free" in 2.0.0. `flutter_piper_tts` avoids espeak for the same reason. Conversely, packages claiming **MIT while compiling/linking espeak-ng (`espeak`, `flutter_kitten_tts`) are mislabeled in practice** — the distributed binary containing GPLv3 code cannot be MIT. `piper_phonemize` and `EspeakNG-Swift` both correctly declare GPL-3.0.
- **If GPL is unacceptable**: permissive alternatives exist but with weaker French coverage — misaki (MIT/Apache) with `trf=True` transformer G2P is espeak-free for English, but Kokoro's French/German/Spanish/Italian/Portuguese/Hindi support routes through the espeak backend (kokoro issue #247 flags exactly this); willwade's **voicegarden-lexicons** (permissive, 14 languages derived from gruut) and **floravox-capi** are the emerging replacements; sherpa-onnx 2.0's lexicon.txt approach is another template.

## Recommended path

1. **GPL acceptable (app is open-source GPLv3 / you accept source disclosure)**: depend on **`piper_phonemize: ^1.6.1`** — zero native build plumbing, prebuilt Android/iOS/macOS binaries + WASM for web, `phonemize(text, voice: 'fr')` → IPA code points, espeak-ng-data bundled (or replace its assets with a trimmed French+English subset). Verify the published package's ABI coverage and web build on a spike before committing. Fallback: vendor as sherpa-onnx v1.13.8 did (FetchContent csukuangfj/espeak-ng@`ed530aa`, static+PIC, async/mbrola/sonic/klatt/speechplayer OFF) and use espeak-ng's own `android/jni/CMakeLists.txt` as the NDK reference.
2. **GPL not acceptable**: do not bundle espeak-ng at all. Use a permissive G2P (misaki `trf` for English; voicegarden-lexicons/lexicon-based approach for other languages, accepting weaker French coverage), or pre-compute phonemes server-side.

## Gaps in gathered data (not verified)

- Exact per-file byte sizes inside espeak-ng-data (only package-level totals available).
- Which Android ABIs / file sizes the *published* `piper_phonemize` package actually contains (repo jniLibs holds only `.gitkeep`; binaries are added at publish time).
- Sizes of sherpa-onnx 1.x prebuilt `.so`/frameworks with espeak statically linked.
- meSpeak.js license (not confirmed; it derives from GPL eSpeak).

Sources: [espeak-ng repo](https://github.com/espeak-ng/espeak-ng), [espeak-ng android/jni](https://github.com/espeak-ng/espeak-ng/tree/master/android/jni), [espeak-ng emscripten](https://github.com/espeak-ng/espeak-ng/tree/master/emscripten), [sherpa-onnx espeak-ng-for-piper.cmake @ v1.13.8](https://github.com/k2-fsa/sherpa-onnx/tree/v1.13.8/cmake), [sherpa-onnx #3731](https://github.com/k2-fsa/sherpa-onnx/issues/3731), [sherpa-onnx PR #4055](https://github.com/k2-fsa/sherpa-onnx/pull/4055), [espeak-ng-data tarball (6.9 MB)](https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/espeak-ng-data.tar.bz2), [csukuangfj/piper-phonemize](https://github.com/csukuangfj/piper-phonemize), [piper_phonemize pub.dev](https://pub.dev/packages/piper_phonemize), [espeak pub.dev](https://pub.dev/packages/espeak), [flutter_kitten_tts](https://pub.dev/packages/flutter_kitten_tts), [flutter_piper_tts](https://pub.dev/packages/flutter_piper_tts), [rhasspy/piper-phonemize](https://github.com/rhasspy/piper-phonemize), [piper1-gpl](https://github.com/OHF-voice/piper1-gpl), [EspeakNG-Swift](https://github.com/Blaizzy/EspeakNG-Swift), [ianmarmour/espeak-ng.js](https://github.com/ianmarmour/espeak-ng.js), [meSpeak.js](https://www.masswerk.at/mespeak), [Debian espeak-ng-data sizes](https://packages.debian.org/sid/espeak-ng-data), [FSF GPL vs App Store](https://www.fsf.org/news/2010-05-app-store-compliance), [kokoro issue #247 (GPL/espeak)](https://github.com/hexgrad/kokoro/issues/247), [misaki](https://github.com/hexgrad/misaki), [flutter/flutter#138727 (native assets status)](https://github.com/flutter/flutter/issues/138727).</result>
<usage><subagent_tokens>41092</subagent_tokens><tool_uses>0</tool_uses><duration_ms>90511</duration_ms></usage>
</task-notification>
