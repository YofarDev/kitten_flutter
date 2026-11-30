# kitten_flutter 0.2.0: every KittenTTS 2 model, every option

Goal: give developers the full choice KittenML publishes (model size, precision,
16 languages, every voice) plus the synthesis/runtime knobs the engine has, and
make the example app expose all of it.

## Facts this plan relies on (checked 2026-11-30)

| Repo | Pinned revision | Layout | Files per language | Phonemizer |
|---|---|---|---|---|
| `KittenML/kitten-tts-2-pico` | `a5632deac7d92f6178db814d933eba746a97f2dc` | one ONNX per language | int8 8.0 MB, int4 4.0 MB, voices 1–2 MB | v1 |
| `KittenML/kitten-tts-2-nano` | `0843ae614780b04e4260c91b601e374c4b81250d` (current) | one ONNX per language | int8 17.4 MB, int4 8.8 MB, voices 1.6–5.2 MB | v1 |
| `KittenML/kitten-tts-2-mini` | `8e89ae2a718ee4bb893c67d67657e520e6112faf` | **one multilingual ONNX** | int8 82.7 MB / int4 47.5 MB once, voices 1–7 MB per language | **v2** |

- pico/nano languages: en de es it pt ru hi fr. mini adds da fi ja ko nl sv sw tr (16).
- Every ONNX file (int8 and int4, all three sizes) has the same I/O:
  `input_ids int64 [1,T]`, `style f32 [1,256]`, `speed f32 [1]` → `waveform f32 [S]`,
  `durations int64 [T]`. int4 files are opset 21 (needs ORT ≥ 1.20; flutter_onnxruntime
  1.10 ships ORT 1.28 on Android, check iOS/macOS pods too).
- Voice packs are `.npz` of `[510,256]` f32 per voice, but **the voice lists differ per
  model** (pico fr = amelie/lea/theo/baptiste, nano fr = juliette/gabriel/nicolas, mini
  fr = camille/chloe/manon/louis/antoine/julien/mathis/etienne). mini also offers the 11
  English voices in de/es/it/pt/ru (cross-lingual). Each repo's `config.json` has
  `voices: {lang: [{key,name,description}]}`, `languages: {lang: {model_file,
  model_files:{int8,int4}, voices}}`, `phonemizer: v1|v2`, `sample_rate: 24000`.
- Reference Python: kittenml 0.9.8, `kittentts2_tiny/` (`model.py`, `frontend/__init__.py`,
  `frontend/phonemize_v1.py`, `frontend/phonemize_v2.py`, `frontend/espeak.py`) in
  `~/.cache/uv/archive-v0/5P1UHVuJHpqOMOWx/kittenml/`. kittenml itself only runs int8;
  int4 is fed the same tokens/style directly through onnxruntime for reference audio.
- **Phonemizer v2** (mini) = v1 plus:
  - `FOLD_EXTRA` applied after v1's FOLD: thin space U+2009 → space, tab → space,
    `« » ‘ ’ ' ~ · #` → removed, ASCII `g` → IPA `ɡ`.
  - Hindi: `।` and `॥` → `.` **before** espeak; after espeak `r.h` → `ɽʰ`, then
    `r\.(?=[^\s.,?!;:…])` → `ɽ`, and if the text contains ड़/ढ़ (regex
    `[ड़ढ़]|[डढ]़`) every remaining `r.` → `ɽ`.
  - Korean goes through espeak voice `ko`. Espeak voices for the new languages:
    da→`da`, fi→`fi`, nl→`nl`, sv→`sv`, sw→`sw`, tr→`tr`, ko→`ko`.
  - Japanese uses misaki's JAG2P (not espeak) — **not ported** (see Out of scope).
  - English on v2: filter with the v1 vocab (vocab minus `ʉ` U+0289), then apply
    `FOLD_EXTRA` to each chunk.
  - Sentence split regex for chunking: `(?<=[.!?…।])\s+|(?<=[。！？])` (check that the
    existing Dart splitter matches this incl. `।` and the CJK marks).
- espeak-ng data for the 7 new espeak languages is small (dicts: da 245 KB, nl 65 KB,
  others ~45 KB each + `lang/...` files): bundle them with the existing 7 (assets grow
  from ~1.3 MB to ~1.9 MB). Russian stays a download.
- `g2p/` in every repo holds `cmu_misaki_us.json` (3.4 MB) + a BART G2P: kittenml's real
  English front end (tts_norm → misaki lexicon → CMUdict → BART). Not ported (see Out of
  scope); English keeps going through espeak-ng like today.

## Public API (0.2.0, breaking changes allowed: nothing is published yet)

```dart
enum TTSModelSize { pico, nano, mini }
enum TTSPrecision { int8, int4 }

/// One downloadable model variant. Const, comparable, usable as a map key.
class TTSModel {
  const TTSModel(this.size, [this.precision = TTSPrecision.int8]);
  final TTSModelSize size;
  final TTSPrecision precision;
  static const pico = TTSModel(TTSModelSize.pico);
  static const nano = TTSModel(TTSModelSize.nano);      // default
  static const mini = TTSModel(TTSModelSize.mini);
  static const all = [/* the 6 combinations */];
  String get repoId;            // KittenML/kitten-tts-2-<size>
  String get revision;          // pinned sha
  String get phonemizerVersion; // v1 | v2
  bool get isMultilingual;      // mini: one ONNX for every language
  List<TTSLanguage> get languages;
  String modelFile(String language);
  String voicesFile(String language);
  int downloadBytes(String language, {bool includeShared = true}); // from generated catalog
  List<TTSVoice> voices(String language);
  TTSVoice defaultVoice(String language);   // first voice, as kittenml
  bool supportsText(String language);       // false for ja unless a custom phonemizer is set
}
```

- `TTSLanguage`: add da fi ja ko nl sv sw tr (`espeakVoice` null for ja). `TTSLanguage.all`
  = all 16; `TTSModel.languages` filters. Remove `modelFile`/`voicesFile` getters from
  `TTSLanguage` (they move to `TTSModel`).
- `TTSVoice`: `key, name, description, language, gender (female/male/unknown, parsed
  from the description), model size`. The per-voice static constants go away; the
  catalog is **generated** (see below). `TTSVoice.find(model, query, {language})` keeps
  kittenml's resolve rules (key/name/description, case-insensitive; ambiguity error).
- `KittenTTS({TTSModel model = TTSModel.nano, TTSRuntimeOptions runtime = const
  TTSRuntimeOptions(), Map<String, TTSPhonemizer> phonemizers = const {}})` — one model
  per engine; several engines (different models) may coexist in one isolate (espeak
  refcount already handles this; add a test).
  - `initialize({language, onProgress, cancelToken, espeakDataPath, assetDir})` as today.
  - `Future<List<String>> phonemize(text, {language})` (now async because custom
    phonemizers may be async).
  - `synthesize(text, {voice, voiceMix, language, config})`;
    `synthesizeFromPhonemes(phonemes, {voice, voiceMix, language, config})`;
    `Stream<TTSResult> synthesizeStream(text, {...})` yields one result per chunk
    (kittenml `generate_stream`; no gap inserted).
  - `voiceMix: Map<String, double>`: weighted average of the voices' style rows
    (weights normalised to sum 1; ArgumentError if empty/negative/unknown voice).
    Mutually exclusive with `voice`.
  - `List<TTSVoice> voices(String language)` from the loaded `config.json`.
  - `TTSModel get model`.
  - static `preDownloadModels({model, languages, onProgress})`, `modelsReady({model,
    languages})`, `deleteModel(model, {languages})`, `cachedBytes({model})`.
- `TTSConfig`: `speed` (1.0), `gapDuration` (0.15 s), `fadeDuration` (0.005 s; kittenml's
  `min(120, len/8)` samples at 24 kHz), `trimSilence` (true: kittenml's lead/trail cut),
  `maxPhonemesPerChunk` (350). Defaults must reproduce kittenml bit-for-bit.
- `TTSRuntimeOptions`: `intraOpNumThreads`, `interOpNumThreads`, `providers`
  (`List<OrtProvider>`, e.g. XNNPACK/CORE_ML/NNAPI; default CPU) → `OrtSessionOptions`.
  Re-export `OrtProvider`.
- `TTSPhonemizer`: `abstract interface class TTSPhonemizer { Future<String>
  phonemize(String text, String language); }`. When set for a language it replaces
  espeak; its output still goes through the model's FOLD (v1/v2), vocab filter and
  MAX_PHON chunking. This is how developers get Japanese text (or a better English G2P).
  Without one, `synthesize` on ja throws `UnsupportedError` explaining both routes
  (custom phonemizer, `synthesizeFromPhonemes`).

## Model files, cache, integrity

- `scripts/gen_model_catalog.py` (uv): reads the three pinned `config.json` and the HF
  tree API at the pinned revisions; writes `lib/src/tts_model_catalog.g.dart` with, per
  model size: revision, phonemizer version, languages, file names (int8/int4), voices
  (key/name/description/gender), and every file's size and LFS sha256. Checked in;
  re-run only when bumping revisions.
- Downloads are verified against that sha256 (replaces the size-only truncation check
  for model files; keep the existing temp-file + rename logic).
- Cache layout under app support:
  ```
  kitten_tts/
    espeak-ng-data/                     shared by every model (bundled + ru download)
    kitten-tts-2-<size>_<sha8>/         config.json, vocab.json, *.onnx, voices_*.npz
  ```
  int8 and int4 files of one size share the folder. On first use delete legacy
  `kitten_models_v1_*` folders (the 0.1.0 layout) so devices don't keep an orphan copy.
- mini: one ONNX session per file (keyed by file name, like kittenml), reused across
  languages; per-language runtimes only own their voice pack.
- `assetDir` bundled-model lookup keeps working, now with the model's file names.
- `modelBaseUrl` override becomes per model (`ModelDownloader.baseUrlFor(model)`
  overridable map) so apps can mirror the files.

## Front end

- Generalise `frontend.dart` to take the phonemizer version: v1 folds as today; v2 =
  v1 + `FOLD_EXTRA` + Hindi text map / flap rules; English-on-v2 rule above.
- Vocab comes from the model's own `vocab.json` (mini adds `ʉ` at id 29).
- Style row: `min(tokens - 1, rows - 1)` from the pack's actual row count.
- Bundle espeak data for da fi ko nl sv sw tr: extend `scripts/make_espeak_data_subset.py`,
  regenerate `assets/espeak-ng-data`, bump `bundledEspeakDataVersion`.

## Tests and fixtures

- `scripts/make_phoneme_fixtures.py`: add v2 fixtures (mini) for da fi ko nl sv sw tr hi
  plus fr/de/ru (v1 vs v2 differences), ~20 sentences per language incl. punctuation,
  numbers, quotes, Hindi danda and ड़/ढ़. Dart output must equal kittenml exactly.
- Generated-catalog tests: every model × language has files, sizes, sha256, ≥1 voice,
  default voice = first.
- Unit tests: voiceMix maths, TTSConfig knobs (defaults == current fixtures; trim off,
  fade 0, gap 0), runtime options mapping, custom phonemizer path (fold/filter/chunk
  applied; ja without phonemizer throws), two engines coexisting, legacy cache cleanup,
  sha256 mismatch → file deleted + error.
- `scripts/compare_with_python.py`: extend to any model/precision/language; reference
  audio for int4 by running onnxruntime directly on kittenml's tokens and style.

## Example app

All in `example/lib/` (split `main.dart` into a few widget files; `package:material_ui`):
- Model: SegmentedButton pico/nano/mini + int8/int4, with the size of the selected
  language's download; switching disposes the old engine and creates a new one.
- Languages: chips for the model's languages, a check badge when downloaded; ja chip
  marked "phoneme input".
- Voices: chips for the model+language (gender icon, description tooltip); "Mix" switch
  → second voice + ratio slider.
- Sliders: speed, gap; "Advanced" expansion: fade (ms), trim silence switch, max
  phonemes per chunk, ONNX threads, provider dropdown (CPU / XNNPACK / platform
  accelerator), streaming playback switch (plays chunks as they arrive).
- Phonemes panel: "Show phonemes" fills an editable IPA field; "Speak phonemes" uses
  `synthesizeFromPhonemes`.
- Actions: Speak, Download all languages of this model (progress), Delete this model's
  cache (shows freed MB).
- Stats line: synthesis ms, audio s, real-time factor, chunk count, model + precision.
- Sample texts for all 16 languages (`TTSTestStrings`), ja sample given as both text and
  a phoneme string so it is speakable.

## Verification

1. `./scripts/fverify.sh --fix` if present, else `flutter analyze` + `flutter test` (all green).
2. macOS integration test matrix: {pico, nano, mini} × {int8, int4} speaking French, plus
   mini speaking each of da fi ko nl sv sw tr hi; ja via `synthesizeFromPhonemes`.
   Assert non-silent, sane duration, no NaN.
3. Python parity (correlation > 0.99, equal durations): pico fr int8, nano fr int4,
   mini fr int8, mini ko int8, mini hi int8.
4. iOS simulator + Android emulator: integration subset (pico int4 fr, mini int8 ko,
   nano int8 fr) to prove int4/opset 21 and the shared mini session on mobile.
5. Docs: README (model table with sizes, choosing a model, every option, custom
   phonemizer example, ja note), CHANGELOG 0.2.0 (breaking changes listed), version bump.

## Out of scope (documented in README as future work)

- kittenml's real English front end (tts_norm + misaki lexicon + CMUdict + BART G2P)
  — English keeps using espeak-ng; the `TTSPhonemizer` hook lets apps plug one in.
- Japanese text-to-phoneme (misaki JAG2P) — same hook / `synthesizeFromPhonemes`.
- The 1.7B `kitten-tts-2` model (desktop-class), older `kitten-tts-*-0.x` models (other
  architecture/vocab), PyTorch weights.
