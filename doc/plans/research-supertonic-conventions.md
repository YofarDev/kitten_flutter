68@@<task-notification>
<task-id>agent_5e1c01c3-22d6-4995-bc9c-eb96b3611a5e</task-id>
<tool-use-id>call_9dc5bb54980546a2a2db3136</tool-use-id>
<output-file>/Users/yofardev/.zcode/cli/agents/sess_4ed5a2ac-4cd0-4a75-877b-e7a05884104a/agent_5e1c01c3-22d6-4995-bc9c-eb96b3611a5e/output.txt</output-file>
<status>completed</status>
<summary>Agent "Explore supertonic_flutter scaffolding" finished</summary>
<note>A task-notification fires each time this agent stops with no live background children of its own. The user can send it another message and resume it, so the same task-id may notify more than once.</note>
<result>All research is complete. Here is the structured report.

# Project Conventions Report: `supertonic_flutter`

Root: `/Users/yofardev/development/Projects/Flutter/_utils/supertonic_flutter` (v2.1.0, plugin template, Apache-2.0, repo `YofarDev/supertonic_flutter`)

**Headline finding:** This plugin keeps the entire `flutter create --template=plugin` scaffolding untouched (including boilerplate `getPlatformVersion` method channels on all platforms), and implements 100% of real functionality in pure Dart under `lib/src/` using `flutter_onnxruntime`, `audioplayers`, `dio`, `path_provider`. If you replicate this structure, native folders are ceremony, not substance.

---

## 1. Scaffold files — untouched template, but kept

All three are **verbatim, untouched** `flutter create --template=plugin` output:

- `/lib/supertonic_flutter_platform_interface.dart` — boilerplate `SupertonicFlutterPlatform extends PlatformInterface` with token-verify pattern and `getPlatformVersion()` throwing `UnimplementedError`.
- `/lib/supertonic_flutter_method_channel.dart` — `MethodChannelSupertonicFlutter` with `@visibleForTesting final methodChannel = const MethodChannel('supertonic_flutter')` and `getPlatformVersion` only.
- `/lib/supertonic_flutter_web.dart` — `SupertonicFlutterWebPlugin` with `registerWith` + `getPlatformVersion() =&gt; 'Web'`.

Notable: the method channel / platform interface are **dead code** — nothing in `lib/src/` imports them (verified by grep). The web file IS functional only because `pubspec.yaml` registers it (`web: pluginClass: SupertonicFlutterWebPlugin, fileName: supertonic_flutter_web.dart`); actual web inference support comes from `flutter_onnxruntime` + a conditional-import helper (see below), not from this class. Convention: the author leaves template ceremony files alone rather than deleting them.

## 2. Native platform folders — untouched template scaffolding

- `/ios/Classes/SupertonicFlutterPlugin.swift` (20 lines) — template: registers channel `"supertonic_flutter"`, handles `getPlatformVersion` → `"iOS " + UIDevice.current.systemVersion`, else `FlutterMethodNotImplemented`.
- `/macos/Classes/SupertonicFlutterPlugin.swift` — same, returns `"macOS " + ProcessInfo...`.
- `/android/build.gradle` — template structure (buildscript + `com.android.library` + kotlin-android) but with **modernized toolchain values**: Kotlin `2.2.20`, AGP `8.11.1`, `compileSdk 36`, Java/JVM 17, `minSdk 24`, namespace/group `fr.yofardev.supertonic_flutter`. Test deps: `kotlin-test` + `mockito-core:5.0.0`, JUnit Platform config.
- `/android/src/main/` — contains only `AndroidManifest.xml` (bare, just the package) and `kotlin/fr/yofardev/supertonic_flutter/SupertonicFlutterPlugin.kt` — template `FlutterPlugin + MethodCallHandler` with `getPlatformVersion`. Also `/android/src/test/.../SupertonicFlutterPluginTest.kt` — untouched template Mockito test.
- `/linux/supertonic_flutter_plugin.cc` + `CMakeLists.txt` + `include/supertonic_flutter/supertonic_flutter_plugin.h` — untouched GObject template returning `"Linux"` for `getPlatformVersion`.
- Podspecs (`/ios/supertonic_flutter.podspec`, `/macos/supertonic_flutter.podspec`) — **still template content**: `version 0.0.1`, summary "A new Flutter plugin project.", `homepage 'http://example.com'`, author "Your Company". iOS platform 13.0, macOS 10.11 (the README tells *app* developers to raise these to 16/14 themselves). The privacy-manifest `resource_bundles` line remains commented out.
- No `windows/` folder at all. Platform set: android, ios, macos, linux, web.

## 3. `example/lib/main.dart` — single-file demo (531 lines)

One `MyApp` StatefulWidget; everything in `main.dart`, no extra widgets files. Flow:

- **State**: `SupertonicTTS _tts`, `TTSAudioPlayer _player`, text controller; booleans `_isInitialized/_isInitializing/_isSpeaking`, status string, error string; sliders state (`_speechSpeed=1.05`, `_denoisingSteps=5`, `_silenceDuration=0.3`), selected voice/lang.
- **Init** (`initState` → `addPostFrameCallback` → `_initializeTTS()`): checks `SupertonicTTS.modelsReady()`; if false, calls `SupertonicTTS.preDownloadModels(onProgress: (completed, total, file, fileProgress) =&gt; ...)` rendering `"Downloading model files (n/16)
file • NN%"`; then `_tts.initialize()`. On error shows red `SelectableText` + a `Retry` button.
- **Speak**: builds `TTSConfig` from sliders → `_tts.synthesize(text, language:, voiceStyle:, config:)` → `_player.play(result)`. Uses `debugPrint` heavily (author's debugging style — ~10 debugPrint calls in `_speak`).
- **UI**: AppBar "Supertonic TTS Demo"; play/stop FAB; three body branches (initializing spinner+status / failure+retry / ready form). Ready form: language `ChoiceChip` `Wrap` with emoji flags from a `const flags = {...}` map + `TTSLanguage.all`; voice ChoiceChips `M1–M5/F1–F5`; a voice-description `Card` driven by `TTSVoiceStyle.fromCode(...).description/.useCases`; three labeled `Slider`s; multiline `TextField` with a refresh suffix-icon resetting to `TTSTestStrings.shortForLanguage(lang)`; dismissible red error card.
- `dispose()` disposes controller, player, and tts (explicit engine disposal is a convention here).
- Listens to `_player.playerStateStream` to track playing state.

## 4. `example/pubspec.yaml`

- References plugin via **path dependency** with the template's explanatory comment block intact:
  ```yaml
  supertonic_flutter:
    path: ../
  ```
- `publish_to: "none"`, sdk `^3.10.7`. Deps mirror the plugin's runtime deps (`logger`, `audioplayers`, `path_provider`) — presumably used by earlier iterations; `cupertino_icons: ^1.0.8`. dev: `integration_test`, `flutter_test`, `flutter_lints ^6.0.0`.
- **Assets**: declares `assets/onnx/` and `assets/voice_styles/` — but `example/assets/` **does not exist in the repo**. Root `.gitignore` ignores `example/assets/onnx`. So models are **not** bundled by default — the example runs on the auto-download path; the asset entries exist so a developer can manually drop HF model files in (README "Option B" workflow). Flag: a fresh clone must create those two directories or the build fails on the asset declarations.
- `example/screen.png` is the README demo screenshot (linked via GitHub raw URL). `example/README.md` and `example/analysis_options.yaml` are untouched template files.

## 5. `test/` — plain Dart unit tests, no mocks

- Layout mirrors `lib/src/`: `test/src/{supertonic_tts,tts_config,tts_languages,tts_result,tts_voices}_test.dart`. **No** platform-interface/method-channel tests (template ones were removed/replaced). Tests import src files directly (`package:supertonic_flutter/src/tts_config.dart`), not the barrel.
- Style: `flutter_test` only; nested `group`/`test`; `setUp`/`tearDown` constructing and `dispose()`ing the engine; plain `expect`. Kotlin template test uses Mockito; Dart tests do not.
- Coverage emphasis: config defaults/copyWith/constness, voice catalog invariants (10 voices, 5M/5F, `fromCode` fallback to M1), `chunkText` Unicode edge cases (Hindi danda, CJK fullwidth, maxLen fallbacks — mirrors the 2.1.0 fixes), byte-level WAV header assertions in `tts_result_test.dart`.
- Representative example (`test/src/tts_config_test.dart`):
  ```dart
  test('defaults', () {
    const config = TTSConfig();
    expect(config.denoisingSteps, 5);
    expect(config.speechSpeed, 1.05);
    expect(config.silenceDuration, 0.3);
  });
  ```
- Flag: `example/test/widget_test.dart` is the untouched counter smoke test and is stale/broken against the TTS demo (expects `'0'`/`'1'` texts that don't exist).

## 6. Metadata files

- **`CHANGELOG.md`** (73 lines): versions 0.1.0 → 2.1.0, kept current and detailed. Style conventions: bold topic labels ("**Fix: non-Latin sentence chunking**"), GitHub issue + contributor credits ("(#5, thanks @4-alok)"), "**Breaking**" callouts, migration notes (2.0.0: Supertonic 3, 31 languages, ~400 MB, versioned cache `supertonic_models_v3` so stale caches re-download). 1.0.0 documents the auto-download feature set. The author clearly maintains the changelog carefully.
- **`LICENSE`**: full Apache License 2.0.
- **`analysis_options.yaml`**: minimal — `include: package:flutter_lints/flutter.yaml` + analyzer excludes for `build/**`, `android/**`, `ios/**`, `macos/**`, `linux/**`. No custom lint rules.
- **`.gitignore`**: template plugin gitignore with one custom addition — `example/assets/onnx` — plus `/pubspec.lock` (per Dart library guidance).
- **`.metadata`**: `project_type: plugin`, stable channel, tracks android/ios/macos platforms; `unmanaged_files: lib/main.dart`, `ios/Runner.xcodeproj/project.pbxproj`.

## 7. `ios/Assets/.gitkeep` and `macos/Resources/PrivacyInfo.xcprivacy`

- `/ios/Assets/.gitkeep` — zero-byte placeholder preserving an (otherwise empty) `ios/Assets/` directory in git; reserved space for iOS bundle assets that are never used (models come via network/Flutter assets, not pod resources).
- `/ios/Resources/PrivacyInfo.xcprivacy` and `/macos/Resources/PrivacyInfo.xcprivacy` — Apple privacy manifests declaring no tracking, no collected data, no required-reason APIs (all empty arrays, `NSPrivacyTracking false`). Template-shipped by newer Flutter; **inert** because the podspecs' `s.resource_bundles` privacy line is still commented out.

## 8. `doc/plans/2026-05-10-auto-download-design.md` — design decisions

A dated implementation plan written for an AI coding agent to execute task-by-task ("**For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans"). Key decisions:

- **Three-strategy model loading**: local cache → bundled Flutter assets → network download from HuggingFace (goal: skip manual asset bundling).
- `ModelDownloader` singleton owning the HF base URL, the 16-file manifest (6 onnx files + 10 voice-style JSONs), existence checks, and downloads with progress; stored under app-support dir in a subdirectory.
- `dio` for HTTP with progress callbacks; `path_provider` for the cache dir; bundled assets are **copied to the cache first** so there's a single file-based load path.
- New public API: `SupertonicTTS.preDownloadModels()` (explicit download + progress) and `SupertonicTTS.modelsReady()` (offline readiness check); `DownloadProgressCallback` typedef exported from the barrel with `show`.
- Process discipline: each task has files-to-modify, verification steps (`flutter analyze`), and a **conventional commit** (`feat:`, `chore:`, `docs:`); CHANGELOG/README/version-bump are explicit tasks.
- Note: the plan predates the 2.0.0 upgrade (it targets `supertonic-2` / `supertonic_models`; shipped code uses `supertonic-3` / `supertonic_models_v3`, plus connect/send/receive timeouts and a cached dir handle that the plan didn't have). The shipped `lib/src/model_downloader.dart` closely follows this plan, but `ModelDownloader` ended up public, not private.

## 9. `README.md` lines 120–286 (rest of docs)

Full section map: Features / Platform Support / Web Setup / Installation / Quick Start / Expression Tags / Language-Agnostic Mode / Model Setup (Option A auto-download, **line 116+ Option B**) / Platform Configuration / Demo / More Examples. From 120 on:

- **Option B: Bundle Assets Manually** — asset tree diagram (`assets/onnx/` with 4 `.onnx` + `tts.json` + `unicode_indexer.json`; `assets/voice_styles/` M1–M5, F1–F5 JSONs), the pubspec `flutter: assets:` snippet, and the trade-off note (~400 MB app-size increase).
- **Platform Configuration** — required setup for `flutter_onnxruntime`, one `#### ➡️ &lt;Platform&gt;` emoji-headed subsection each: Android = ProGuard `-keep class ai.onnxruntime.** { *; }` (with a copy-paste `echo` command); iOS = Podfile `platform :ios, '16.0'`, `use_frameworks! :linkage =&gt; :static`, and a `post_install` block pinning `IPHONEOS_DEPLOYMENT_TARGET`; macOS = `platform :osx, '14.0'`, Xcode Minimum Deployments steps, and post_install with `MACOSX_DEPLOYMENT_TARGET` + `ALLOW_STATIC_FRAMEWORK_TRANSITIVE_DEPENDENCIES`.
- **Demo** — GitHub-hosted screenshot (`example/screen.png?raw=true`).
- **More Examples** — two copy-paste snippets: "Basic Example" (init → `synthesize('Hello, world!', language: 'en', voiceStyle: 'M1')` → `result.toWavBytes()` → write file) and "With Audio Player" (init → `TTSConfig` → `TTSAudioPlayer().play(result)`). There is no separate API-reference section — API documentation lives in dartdoc comments; the README ends with examples.

## Conventions the author cares about (summary)

1. **Doc comments are the API reference.** Thorough `///` dartdoc on every public member: one-line summary, blank `///`, prose, bulleted value tables, explicit `Default: \`X\`` lines, an `Example:` section with fenced ```dart code, and `See also:` cross-refs (`lib/src/tts_config.dart` is the gold standard; CHANGELOG 0.1.2 records this as deliberate).
2. **Naming**: `TTS`-prefixed public types (`TTSConfig`, `TTSResult`, `TTSAudioPlayer`, `TTSLanguage`, `TTSVoiceStyle`, `TTSTestStrings`), engine class `SupertonicTTS`; one feature per file in `lib/src/` with snake_case names; barrel `lib/supertonic_flutter.dart` with selective `export ... show`.
3. **Web via conditional imports**: `int64_tensor_helper_stub.dart` if `dart.library.js_interop` → `int64_tensor_helper_web.dart` pattern (includes a `// ignore: implementation_imports` precedent).
4. **Tests mirror src** under `test/src/`, plain `flutter_test`, engine disposed in `tearDown`, edge-case/Unicode-focused, no Dart mocks.
5. **Template ceremony is left stock** — podspecs still say 0.0.1/example.com; only `android/build.gradle` got toolchain bumps. Value concentrates in `lib/src/`, `example/lib/main.dart`, README, and CHANGELOG.
6. **CHANGELOG discipline**: per-version entries with bold topics, contributor credits, breaking-change callouts, migration/cache-versioning notes.
7. **Planning docs** under `doc/plans/YYYY-MM-DD-&lt;topic&gt;.md` in an agent-executable task format with conventional commits.
8. **Runtime model strategy**: auto-download from HuggingFace by default with a versioned cache dir (`supertonic_models_v3`) so model upgrades never reuse stale caches; bundled-asset path supported as opt-in.
9. Quirks to be aware of when replicating: `example/test/widget_test.dart` is a stale template counter test; `example/assets/*` declarations point at directories that aren't committed; heavy `debugPrint` usage in the example.</result>
<usage><subagent_tokens>403479</subagent_tokens><tool_uses>45</tool_uses><duration_ms>437387</duration_ms></usage>
</task-notification>
