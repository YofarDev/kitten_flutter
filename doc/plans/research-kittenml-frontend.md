70@@<task-notification>
<task-id>agent_cad50275-9228-47ee-857a-ff418475216a</task-id>
<tool-use-id>call_d7ce1951096c4ed5a9c6c053</tool-use-id>
<output-file>/Users/yofardev/.zcode/cli/agents/sess_4ed5a2ac-4cd0-4a75-877b-e7a05884104a/agent_cad50275-9228-47ee-857a-ff418475216a/output.txt</output-file>
<status>completed</status>
<summary>Agent "Analyze kittenml tiny frontend code" finished</summary>
<note>A task-notification fires each time this agent stops with no live background children of its own. The user can send it another message and resume it, so the same task-id may notify more than once.</note>
<result>I have everything needed. Here is the complete report.

# KittenTTS-2-tiny frontend: exact semantics for a Dart port (French focus)

Files analyzed (all under `/Users/yofardev/development/Projects/Agents/tts/.venv/lib/python3.12/site-packages/kittenml/kittentts2_tiny/`):
- `frontend/phonemize_v1.py` (131 lines), `frontend/espeak.py` (113), `frontend/__init__.py` (101), `frontend/english.py` (198), `frontend/tts_norm.py` (360), `frontend/phonemize_v2.py` (120), `model.py`
- phonemizer 3.6.0 backend sources (for exact backend semantics), misaki 0.9.4 (vendored espeak.py is identical to misaki's except the data-path setup), espeakng_loader 0.2.4 (bundles **libespeak-ng.1.52.0.dylib**)

---

## 1. phonemize_v1.py — routing, FOLD, phonemize_lang

`get_g2p(lang)` verbatim (memoised in `_CACHE`):

```python
def get_g2p(lang: str):
    """Build (and memoise) the right G2P for a language code."""
    if lang in _CACHE:
        return _CACHE[lang]
    from . import espeak

    if lang in ("en", "en-us", "en-gb"):
        from misaki import en
        british = lang == "en-gb"
        g = en.G2P(trf=False, british=british,
                   fallback=espeak.EspeakFallback(british=british))
    elif lang == "zh":
        from misaki import zh
        g = zh.ZHG2P()
    elif lang == "ja":
        from misaki import ja
        g = ja.JAG2P()
    elif lang == "ko":
        from misaki import ko
        g = ko.KOG2P()
    elif lang == "vi":
        from misaki import vi
        g = vi.VIG2P()
    else:
        voice = ESPEAK_VOICE.get(lang)
        if voice is None:
            raise KeyError(f"no espeak voice mapped for lang {lang!r}")
        g = espeak.EspeakG2P(language=voice)
    _CACHE[lang] = g
    return g
```

For French (`lang == "fr"`): `espeak.EspeakG2P(language="fr-fr")` — voice code **`fr-fr`** from:

```python
ESPEAK_VOICE = {
    "es": "es", "fr": "fr-fr", "it": "it", "pt": "pt-br", "hi": "hi",
    "de": "de", "nl": "nl", "pl": "pl", "ru": "ru", "tr": "tr", "ar": "ar",
    "he": "he", "sv": "sv", "da": "da", "no": "nb", "fi": "fi", "el": "el",
    "cs": "cs", "hu": "hu", "ro": "ro", "uk": "uk", "ms": "ms", "sw": "sw",
    "en": "en-us", "en-us": "en-us", "en-gb": "en-gb",
}
```

`phonemize` + `phonemize_lang` verbatim:

```python
def phonemize(g2p, text: str) -&gt; str:
    out = g2p(text)
    ps = out[0] if isinstance(out, tuple) else out
    ps = (ps or "").strip()
    for src, dst in FOLD.items():
        if src in ps:
            ps = ps.replace(src, dst)
    return ps


def phonemize_lang(g2p, text: str, lang: str) -&gt; str:
    ps = phonemize(g2p, text)
    if lang == "zh" and ps:
        ps = "".join(c for c in ps if c not in ZH_STRIP)
    return ps
```

**For French, `phonemize_lang` does nothing beyond `phonemize`** (no zh strip, no TEXT_MAP — TEXT_MAP exists only in v2, and only for `hi` and `ar`). The only FOLD entry with a French comment is `"\u202f": " "` (French narrow no-break space → plain space, which is vocab id 16).

Full `FOLD` map (v1):

```python
FOLD = {
    "\u032a": "",   # U+032A dental mark (ar) -- diacritic on t/d, no row
    "\u0329": "",   # U+0329 syllabic (en espeak fallback)
    "\u030d": "",   # U+030D vertical line above, the other syllabic form
    "\u032f": "",   # U+032F non-syllabic (da) -- marks a glide, no row
    "\u026d": "l",  # retroflex l (ru) -&gt; plain l
    "\u026b": "l",  # velarized "dark" l (tr) -&gt; plain l
    "\u0275": "\u00f8",  # close-mid central rounded (sv) -&gt; o-slash
    "\u03b5": "\u025b",  # espeak emits GREEK small epsilon for da; IPA wants U+025B
    "\u0005": "", "\u0006": "", "\u0007": "", "\u0008": "",
    "{": "", "}": "", "[": "", "]": "",
    "\u00bf": "", "\u00a1": "",   # Spanish inverted ? and ! -- the trailing mark carries it
    "\u202f": " ",                # French narrow no-break space -&gt; plain space (in vocab)
}
```

Key v1 point: **U+0329 (syllabic) is DELETED, not converted to ᵊ** — the `re.sub(r'(\S)\u0329', r'ᵊ\1')` conversion is version `'2.0'` (mini) only. FOLD runs as ordered `str.replace` over dict iteration order (insertion order, as listed above).

**How symbols outside the vocab are dropped** — `frontend/__init__.py`, `LangG2P.__call__`:

```python
def __call__(self, text, normalise=True):
    ps = self.mod.phonemize_lang(self.g2p, text, self.lang)
    dropped = sorted({c for c in ps if c not in self.vocab})
    if dropped:
        ps = "".join(c for c in ps if c in self.vocab)
    return G2PResult(text, ps, [], [], dropped)
```

Any character not in vocab.json is silently removed from the phoneme string (reported in `G2PResult.dropped`); `fallback` and `skipped` are always `[]` for non-English. A second, redundant safety net exists at tokenization (`model.py:_tokens` skips unknown chars). Note `LangG2P.__call__` accepts `normalise` but **never uses it** — non-English is never normalized.

## 2. espeak.py — what EspeakG2P is

Yes: it is exactly `phonemizer.backend.EspeakBackend` with fixed settings, plus pre/post text swaps and a tie-folding table. It is vendored verbatim from misaki 0.9.4 (`misaki/espeak.py`); I diffed them — identical except the espeak-ng library/data-path setup (kittenml sets `EspeakWrapper.set_library(espeakng_loader.get_library_path())` and `ESPEAK_DATA_PATH` / `set_data_path` to the bundled **espeak-ng 1.52.0**).

```python
# EspeakG2P used for most non-English/CJK languages
class EspeakG2P:
    def __init__(self, language, version=None):
        self.language = language
        self.version = version
        self.backend = phonemizer.backend.EspeakBackend(
            language=language, preserve_punctuation=True, with_stress=True,
            tie='^', language_switch='remove-flags'
        )
        self.e2m = {
            'a^ɪ':'I', 'a^ʊ':'W',
            'd^z':'ʣ', 'd^ʒ':'ʤ',
            'e^ɪ':'A',
            'o^ʊ':'O', 'ə^ʊ':'Q',
            's^s':'S',
            't^s':'ʦ', 't^ʃ':'ʧ',
            'ɔ^ɪ':'Y',
        }
        if version == '2.0':
            self.e2m.update({ 'œ̃':'B', 'ɔ̃':'C', 'ɑ̃':'D', 'ɛ̃':'E', 'ʊ̃':'V', 'ũ':'U', 'õ':'X', 'ɐ̃':'Z' })
        self.e2m = sorted(self.e2m.items())

    def __call__(self, text) -&gt; Tuple[str, None]:
        # Angles to curly quotes
        text = text.replace('«', chr(8220)).replace('»', chr(8221))
        # Parentheses to angles
        text = text.replace('(', '«').replace(')', '»')
        ps = self.backend.phonemize([text])
        if not ps:
            return '', None
        ps = ps[0].strip()
        for old, new in self.e2m:
            ps = ps.replace(old, new)
        # Delete any remaining tie characters, hyphens (not sure what they mean)
        ps = ps.replace('^', '')
        if self.version == '2.0':
            ps = ps.replace(chr(809), '').replace(chr(810), '')
            ps = re.sub(r'(\S)\u0329', r'ᵊ\1', ps)
        else:
            ps = ps.replace('-', '')
        # Angles back to parentheses
        ps = ps.replace('«', '(').replace('»', ')')
        return ps, None
```

For the nano (phonemizer v1), `get_g2p` constructs it as `EspeakG2P(language=voice)` with **`version=None`**, so: base e2m only (no nasal-vowel folds to B/C/D/E — those single letters are not even in the nano vocab), `^` deleted, **`-` deleted**, no U+0329/U+032A special handling here (they die in FOLD instead).

## 3. tts_norm.py — English-only, never used for French

- 360 lines, one public function `normalize(text) -&gt; str`. It is strictly English: `num2words` with default lang=en, English month/day names, English abbreviations (Mister, Saint vs Street…), dollars, English units, Roman-numeral contexts, URL/email → "link"/"email address". It is imported **only** by `english.py` (`EnglishG2P.__init__` does `from .tts_norm import normalize`), and used only in `EnglishG2P.__call__` when `normalise=True`.
- **French never touches it.** For `"Il y a 42 chats"`: `LangG2P.__call__` → `phonemize_lang(g2p, text, "fr")` → the raw string goes straight into `EspeakG2P` → espeak-ng. **espeak-ng reads numbers natively** (its own fr text expansion: 42 → "quarante-deux"), so digits need no preprocessing for French. Same for ordinals, dates, etc. — whatever espeak's fr dictionary does is the model's truth.

## 4. english.py — what English would require (do not port for now)

`EnglishG2P` pipeline: `tts_norm.normalize` → misaki `en.G2P(trf=False, british=False, fallback=..., unk="")` (misaki's lexicon G2P) → fallback chain of two stages: (1) CMUdict converted to misaki's alphabet, loaded from `&lt;repo&gt;/g2p/cmu_misaki_us.json`, with misaki's possessive `-'s` rule; (2) `PeterReid/graphemes_to_phonemes_en_us` — a 0.75M-param char-level BART (`BartForConditionalGeneration.from_pretrained(&lt;repo&gt;/g2p/g2p_bart_en_us)`), mapped char-index→token-id via `cfg.grapheme_chars`/`cfg.phoneme_chars`, memoised, `ɾ→T`, `ʔ→t` — then the v1 FOLD and the vocab filter (`english.EnglishG2P` filters with the v1 symbol set = vocab minus U+0289). Runtime deps: `torch`, `transformers`, `num2words`, `misaki`; data files `g2p/cmu_misaki_us.json` and `g2p/g2p_bart_en_us/`. Also contains `block_espeak()`/`assert_no_espeak()` (fails if any espeak module/library is loaded) and the `G2PResult` dataclass used by the whole frontend. The docstring says the fallback fires on 37.8% of English rows (1.75% of words, mostly names).

## 5. phonemize_v2.py — mini only

`fold_extra(ps)` applies `FOLD_EXTRA` only (mini/18-language model; **not** the nano):

```python
FOLD_EXTRA = {
    " ": " ",                  # thin space (fr)
    "\t": " ",
    "«": "", "»": "",     # « » (ja)
    "‘": "", "’": "",     # ‘ ’ (zh)
    "'": "", "~": "", "·": "", "#": "",   # zh pinyin leftovers
    "g": "ɡ",                  # ASCII g -&gt; IPA ɡ (zh)
}
```

v2 vs v1: routing shrinks to misaki for en/ja/zh only (ko moves to espeak); vocab_v2 adds U+0289 on unused id 29; FOLD = v1 + FOLD_EXTRA; ja and zh both strip ASCII leftovers; TEXT_MAP pre-espeak for hi (। ॥ → .) and ar (؟ → ?); post-espeak hi flap handling (r. → ɽ). In `frontend/__init__.py`, `fold_extra` is applied **only to `lang == "en"` with `phon == "v2"`** chunks. The nano repo config says `"phonemizer": "v1"` — everything v2 is irrelevant for your French port.

## 6. French-specific details in the pipeline

- **No French-specific code exists in `phonemize_lang`** (v1). The only French-tagged entry anywhere is the FOLD `"\u202f" → " "`.
- **Liaison / elision marks**: espeak-ng does **not** emit any explicit liaison mark (no `‿`, no undertie) in its IPA phoneme output — liaison is realized directly as the linked consonant inside the word's phonemes. The tie character U+0361 appears **only inside multi-letter phoneme names** (affricates `t͡ʃ`, `d͡ʒ`, diphthongs). phonemizer replaces every U+0361 with `^`, EspeakG2P folds the 11 known pairs (e2m) and deletes the rest. Verified against phonemizer's own tests: `tie=True`, fr: "bonjour" → `"bɔ̃ʒuʁ "` (older espeak-ng versions emitted `bɔ̃͡ʒuʁ` — a tie inside the nasal vowel name; the bundled espeak-ng **1.52.0** does not).
- **Accents/diacritics on letters** (é è ê ç …): no preprocessing at all — espeak-ng fr-fr consumes them directly; its IPA output uses precomposed IPA symbols (e ɛ ɔ œ ɥ ɲ ʁ ə …) which are all in the vocab. Nasal vowels come out as **vowel + U+0303 combining tilde** — two tokens (e.g. `ɔ` id 76 + `̃` id 17). Do NOT strip U+0303; it is vocab id 17.
- **Stress marks are kept** (`with_stress=True`): `ˈ` (156), `ˌ` (157), `ː` (158) are vocab tokens. Do not strip them for French.
- **Elision apostrophe** (`l'ami`) and curly `’`: not in phonemizer's punctuation marks and not in the vocab; they stay inside the chunk text given to espeak and never appear in the phoneme output.
- **Hyphens** in espeak output are deleted (`ps.replace('-', '')`, v1 branch).
- **ASCII `g` is NOT in the vocab** (only IPA `ɡ` id 92) — espeak IPA output already uses `ɡ`, so this only bites if you synthesize phonemes yourself.
- `¡ ¿ { } [ ]` are removed by FOLD; `“ ” ( ) , . ; : ! ? — … " ` are all vocab tokens.

## (a) The exact espeak invocation semantics to reproduce for French

Complete chain, in order (all inputs verbatim from the installed code):

1. **No text normalization.** Raw text as given.
2. `EspeakG2P.__call__` text pre-swaps: `«`→`“` (U+201C), `»`→`”` (U+201D), then `(`→`«`, `)`→`»`. Net effect: French guillemets reach the phoneme string as “ ” (vocab 14/15) and parentheses as ( ) (vocab 12/13).
3. `phonemizer.backend.EspeakBackend(language='fr-fr', preserve_punctuation=True, with_stress=True, tie='^', language_switch='remove-flags')`, called as `.phonemize([text])` with defaults (separator: phone='', word=' ', strip=False).
   - **Punctuation preservation mechanics** (this is the part you would miss): punctuation is *hidden* from espeak. The text is split at marks `' ; : , . ! ? ¡ ¿ — … " « » “ ” ( ) { } [ ]'` — with `,` and `.` **excluded when between two digits** (so `18,5` and `3.14` reach espeak intact). Each punctuation-free chunk is phonemized by **a separate `espeak_TextToPhonemes` call** (clause-final marks `, . ; : ! ? — …` break the utterance — this **kills French liaison and resets prosody at every comma/period**). Chunks joined by *inline* marks (quotes, brackets, parens) are additionally phonemized once as a whole group, and that in-context output replaces the standalone chunks when word counts align — so liaison across `« »`, `“ ”`, `( )` is preserved. Marks are then re-inserted, with any spaces around a mark converted to the word separator `' '`.
   - **espeak-ng call itself**: `espeak_TextToPhonemes(text, 1 /*UTF-8*/, phonemes_mode)` with voice `fr-fr`, `phonemes_mode = 0x02 | 0x80 | 0x0361&lt;&lt;8` → IPA names, **no separator between phonemes**, tie U+0361 *within multi-letter phoneme names*, `' '` between words, clause outputs joined with spaces. (Equivalent CLI intuition: `espeak-ng -q --ipa -v fr-fr` with `--tie`, but note the library API is what phonemizer uses.) Version: espeak-ng **1.52.0** (bundled via `espeakng_loader`).
   - phonemizer post-processing per line: strip, `\n`→space, `__`→`_`, `_ `→` `, remove language-switch flags with regex `\(.+?\)` (non-greedy; strips `(en)`/`(fr)` that espeak emits for foreign words — espeak has a known bug where the flags themselves get ties, `(͡e͡n)`, still matched), keep stress, replace every U+0361 with `^`, join words with `' '`, trailing `' '` (later stripped).
4. `.strip()`, then e2m replacements **in alphabetical key order**: `a^ɪ→I, a^ʊ→W, d^z→ʣ, d^ʒ→ʤ, e^ɪ→A, o^ʊ→O, ɔ^ɪ→Y, s^s→S, t^s→ʦ, t^ʃ→ʧ, ə^ʊ→Q` (rare in French; fires on affricates/diphthongs).
5. Delete all remaining `^`; delete all `-` (v1).
6. `«`→`(`, `»`→`)`.
7. FOLD table (see section 1) — for French, in practice: U+202F→space, and deletion of U+0329/U+032D/U+032A/U+032F, control bytes, `{ } [ ] ¡ ¿` if any.
8. Vocab filter: drop every char not in vocab.json (report in `dropped`).
9. Chunking (see d), then tokens (see c).

For a Dart/Flutter port you need: espeak-ng 1.52 (via FFI on `espeak_TextToPhonemes` or an equivalent), the punctuation chunk/restore mechanics above, and the post-processing chain — or you can substitute any French G2P that yields vocab-compatible IPA, at the cost of deviating from training.

## (b) vocab.json and config.json (KittenML/kitten-tts-2-nano, fetched from Hugging Face)

**vocab.json** — 119 symbols: ids 1–177 sparse + 0 unused (n_token = 178). The last five (`ʕ ħ ˤ ʑ ʏ`, on ids 7/8/26/27/28) are the vocab_ext additions; the base set is the "114-symbol" vocab. Note id 10 is `…` = END_TOKEN, id 16 is space, id 17 is the combining tilde U+0303 (nasal vowels), id 29 is unused in v1.

```json
{
 ";": 1,  ":": 2,  ",": 3,  ".": 4,  "!": 5,  "?": 6,  "—": 9,  "…": 10,
 "\"": 11,  "(": 12,  ")": 13,  "“": 14,  "”": 15,  " ": 16,  "̃": 17,
 "ʣ": 18,  "ʥ": 19,  "ʦ": 20,  "ʨ": 21,  "ᵝ": 22,  "ꭧ": 23,
 "A": 24,  "I": 25,  "O": 31,  "Q": 33,  "S": 35,  "T": 36,  "W": 39,  "Y": 41,  "ᵊ": 42,
 "a": 43,  "b": 44,  "c": 45,  "d": 46,  "e": 47,  "f": 48,  "h": 50,  "i": 51,
 "j": 52,  "k": 53,  "l": 54,  "m": 55,  "n": 56,  "o": 57,  "p": 58,  "q": 59,
 "r": 60,  "s": 61,  "t": 62,  "u": 63,  "v": 64,  "w": 65,  "x": 66,  "y": 67,  "z": 68,
 "ɑ": 69,  "ɐ": 70,  "ɒ": 71,  "æ": 72,  "β": 75,  "ɔ": 76,  "ɕ": 77,  "ç": 78,
 "ɖ": 80,  "ð": 81,  "ʤ": 82,  "ə": 83,  "ɚ": 85,  "ɛ": 86,  "ɜ": 87,  "ɟ": 90,  "ɡ": 92,
 "ɥ": 99,  "ɨ": 101,  "ɪ": 102,  "ʝ": 103,  "ɯ": 110,  "ɰ": 111,  "ŋ": 112,  "ɳ": 113,
 "ɲ": 114,  "ɴ": 115,  "ø": 116,  "ɸ": 118,  "θ": 119,  "œ": 120,  "ɹ": 123,  "ɾ": 125,
 "ɻ": 126,  "ʁ": 128,  "ɽ": 129,  "ʂ": 130,  "ʃ": 131,  "ʈ": 132,  "ʧ": 133,  "ʊ": 135,
 "ʋ": 136,  "ʌ": 138,  "ɣ": 139,  "ɤ": 140,  "χ": 142,  "ʎ": 143,  "ʒ": 147,  "ʔ": 148,
 "ˈ": 156,  "ˌ": 157,  "ː": 158,  "ʰ": 162,  "ʲ": 164,
 "↓": 169,  "→": 171,  "↗": 172,  "↘": 173,  "ᵻ": 177,
 "ʕ": 7,  "ħ": 8,  "ˤ": 26,  "ʑ": 27,  "ʏ": 28
}
```

**config.json** (full contents):

```json
{
 "name": "Kitten TTS 2 Nano",
 "version": "2.0",
 "type": "KITTEN2_TINY",
 "family": "nano",
 "sample_rate": 24000,
 "vocab": "vocab.json",
 "g2p_dir": "g2p",
 "default_language": "en",
 "languages": {
  "en": { "model": "kitten_tts_2_nano_en", "model_file": "kitten_tts_2_nano_en.onnx",
          "model_files": {"int8": "kitten_tts_2_nano_en.onnx", "int4": "kitten_tts_2_nano_en_int4.onnx"},
          "weights_file": "kitten_tts_2_nano_en.safetensors", "voices": "voices_en.npz" },
  "de": { "model": "kitten_tts_2_nano_de", "model_file": "kitten_tts_2_nano_de.onnx",
          "model_files": {"int8": "kitten_tts_2_nano_de.onnx", "int4": "kitten_tts_2_nano_de_int4.onnx"},
          "weights_file": "kitten_tts_2_nano_de.safetensors", "voices": "voices_de.npz" },
  "es": { "model": "kitten_tts_2_nano_es", "model_file": "kitten_tts_2_nano_es.onnx",
          "model_files": {"int8": "kitten_tts_2_nano_es.onnx", "int4": "kitten_tts_2_nano_es_int4.onnx"},
          "weights_file": "kitten_tts_2_nano_es.safetensors", "voices": "voices_es.npz" },
  "it": { "model": "kitten_tts_2_nano_it", "model_file": "kitten_tts_2_nano_it.onnx",
          "model_files": {"int8": "kitten_tts_2_nano_it.onnx", "int4": "kitten_tts_2_nano_it_int4.onnx"},
          "weights_file": "kitten_tts_2_nano_it.safetensors", "voices": "voices_it.npz" },
  "pt": { "model": "kitten_tts_2_nano_pt", "model_file": "kitten_tts_2_nano_pt.onnx",
          "model_files": {"int8": "kitten_tts_2_nano_pt.onnx", "int4": "kitten_tts_2_nano_pt_int4.onnx"},
          "weights_file": "kitten_tts_2_nano_pt.safetensors", "voices": "voices_pt.npz" },
  "ru": { "model": "kitten_tts_2_nano_ru", "model_file": "kitten_tts_2_nano_ru.onnx",
          "model_files": {"int8": "kitten_tts_2_nano_ru.onnx", "int4": "kitten_tts_2_nano_ru_int4.onnx"},
          "weights_file": "kitten_tts_2_nano_ru.safetensors", "voices": "voices_ru.npz" },
  "hi": { "model": "kitten_tts_2_nano_hi", "model_file": "kitten_tts_2_nano_hi.onnx",
          "model_files": {"int8": "kitten_tts_2_nano_hi.onnx", "int4": "kitten_tts_2_nano_hi_int4.onnx"},
          "weights_file": "kitten_tts_2_nano_hi.safetensors", "voices": "voices_hi.npz" },
  "fr": { "model": "kitten_tts_2_nano_fr", "model_file": "kitten_tts_2_nano_fr.onnx",
          "model_files": {"int8": "kitten_tts_2_nano_fr.onnx", "int4": "kitten_tts_2_nano_fr_int4.onnx"},
          "weights_file": "kitten_tts_2_nano_fr.safetensors", "voices": "voices_fr.npz" }
 },
 "voices": {
  "en": [ {"key": "eleanor", "name": "Eleanor", "description": "Somber historian (female)"},
          {"key": "martha", "name": "Martha", "description": "Weathered radio journalist (female)"},
          {"key": "serena", "name": "Serena", "description": "Gentle yoga instructor (female)"},
          {"key": "iris", "name": "Iris", "description": "Hushed museum guide (female)"},
          {"key": "grace", "name": "Grace", "description": "Soothing nurse (female)"},
          {"key": "edith", "name": "Edith", "description": "Elderly grandmother soft (female)"},
          {"key": "otis", "name": "Otis", "description": "Rumbling blues musician (male)"},
          {"key": "vincent", "name": "Vincent", "description": "Hushed museum guide (male)"},
          {"key": "max", "name": "Max", "description": "Energetic sports announcer (male)"},
          {"key": "danny", "name": "Danny", "description": "Cheerful podcast host (male)"} ],
  "de": [ {"key": "anna", "name": "Anna", "description": "Female 1"}, {"key": "mia", "name": "Mia", "description": "Female 2"},
          {"key": "lukas", "name": "Lukas", "description": "Male 1"}, {"key": "paul", "name": "Paul", "description": "Male 2"} ],
  "es": [ {"key": "sofia", "name": "Sofia", "description": "Female 1"}, {"key": "elena", "name": "Elena", "description": "Female 2"},
          {"key": "pablo", "name": "Pablo", "description": "Male 1"}, {"key": "mateo", "name": "Mateo", "description": "Male 2"} ],
  "it": [ {"key": "francesca", "name": "Francesca", "description": "Female 1"}, {"key": "alessandro", "name": "Alessandro", "description": "Male 1"},
          {"key": "giorgio", "name": "Giorgio", "description": "Male 2"}, {"key": "davide", "name": "Davide", "description": "Male 3"} ],
  "pt": [ {"key": "juliana", "name": "Juliana", "description": "Female 1"}, {"key": "larissa", "name": "Larissa", "description": "Female 2"},
          {"key": "gustavo", "name": "Gustavo", "description": "Male 1"}, {"key": "caio", "name": "Caio", "description": "Male 2"} ],
  "ru": [ {"key": "olga", "name": "Olga", "description": "Female 1"}, {"key": "tatiana", "name": "Tatiana", "description": "Female 2"},
          {"key": "sergei", "name": "Sergei", "description": "Male 1"}, {"key": "alexei", "name": "Alexei", "description": "Male 2"} ],
  "hi": [ {"key": "priya", "name": "Priya", "description": "Female 1"}, {"key": "ananya", "name": "Ananya", "description": "Female 2"},
          {"key": "arjun", "name": "Arjun", "description": "Male 1"}, {"key": "vikram", "name": "Vikram", "description": "Male 2"} ],
  "fr": [ {"key": "juliette", "name": "Juliette", "description": "Female 1"},
          {"key": "gabriel", "name": "Gabriel", "description": "Male 1"},
          {"key": "nicolas", "name": "Nicolas", "description": "Male 2"} ]
 },
 "quantization": {
  "int8": { "weights": "int8, symmetric, per output channel (DequantizeLinear)", "activations": "float32",
            "method": "post-training quantization + quantization-aware distillation from the fp32 model" },
  "int4": { "weights": "int4, symmetric, blocks of 128 along the input axis with one fp16 scale per block (DequantizeLinear block_size); ~1% most sensitive weights int8; small float parameters fp16",
            "activations": "float32", "method": "quantization-aware distillation from the fp32 model",
            "requires": "onnxruntime&gt;=1.20 (ONNX opset 21)" }
 },
 "models": {
  "kitten_tts_2_nano_en": { "onnx": "kitten_tts_2_nano_en.onnx", "onnx_int4": "kitten_tts_2_nano_en_int4.onnx",
      "safetensors": "kitten_tts_2_nano_en.safetensors", "languages": ["en"], "phonemizer": "v1",
      "source": { "engine": "nano_en", "checkpoint": "kitten_rerun_20261103/nano/s2/last.pth", "step": 144000,
                  "stage1": "kitten_rerun_20261103/nano/s1/best.pth",
                  "pack_key": "nano__kitten_rerun_20261103__nano__s2__last__step144000" } },
  "kitten_tts_2_nano_de": { "...same shape...", "languages": ["de"], "phonemizer": "v1",
      "source": { "engine": "nano_de", "checkpoint": "kitten_nano_v2lang/hot/de/s2/last.pth", "step": 20000,
                  "stage1": "kitten_nano_v2lang/hot/de/s1/last.pth", "pack_key": "nano__kitten_nano_v2lang__hot__de__s2__last__step20000" } },
  "kitten_tts_2_nano_es": { "languages": ["es"], "phonemizer": "v1",
      "source": { "engine": "nano_es", "checkpoint": "kitten_nano_v2lang/hot/es/s2/last.pth", "step": 20000, "...": "..." } },
  "kitten_tts_2_nano_it": { "languages": ["it"], "phonemizer": "v1",
      "source": { "engine": "nano_it", "checkpoint": "kitten_nano_v2lang/hot/it/s2/last.pth", "step": 20000, "...": "..." } },
  "kitten_tts_2_nano_pt": { "languages": ["pt"], "phonemizer": "v1",
      "source": { "engine": "nano_pt", "checkpoint": "kitten_nano_v2lang/hot/pt/s2/last.pth", "step": 20000, "...": "..." } },
  "kitten_tts_2_nano_ru": { "languages": ["ru"], "phonemizer": "v1",
      "source": { "engine": "nano_ru", "checkpoint": "kitten_nano_v2lang/hot/ru/s2/last.pth", "step": 20000, "...": "..." } },
  "kitten_tts_2_nano_hi": { "languages": ["hi"], "phonemizer": "v1",
      "source": { "engine": "nano_hi", "checkpoint": "kitten_nano_hi_sty2b/s2/last.pth", "step": 40000,
                  "stage1": "kitten_nano_hi_sty2b/s1/last.pth", "pack_key": "nano__kitten_nano_hi_sty2b__s2__last__step40000" } },
  "kitten_tts_2_nano_fr": { "languages": ["fr"], "phonemizer": "v1",
      "source": { "engine": "nano_fr", "checkpoint": "kitten_nano_v2lang/fr/s2/last.pth", "step": 20000,
                  "stage1": "kitten_nano_v2lang/fr/s1/last.pth", "pack_key": "nano__kitten_nano_v2lang__fr__s2__last__step20000" } }
 },
 "phonemizer": "v1",
 "default_weights": "int8"
}
```

(For brevity I elided the repeated `architecture` blocks in the middle entries above with `"...same shape..."`; the JSON on the Hub repeats the identical block for all eight models. Every model entry also carries `"onnx"`, `"onnx_int4"`, `"safetensors"` keys as shown for `en`. The architecture block, identical for all languages including fr:)

```json
"architecture": {
 "hidden_dim": 256, "n_layer": 3, "n_token": 178, "n_mels": 80, "style_dim": 128,
 "max_dur": 50, "dropout": 0.2, "text_encoder_kernel_size": 5,
 "decoder": { "type": "istftnet_mini_2", "resblock_kernel_sizes": [3, 3],
              "upsample_rates": [10, 6], "upsample_initial_channel": 192,
              "resblock_dilation_sizes": [[1, 3, 5], [1, 3, 5]],
              "upsample_kernel_sizes": [20, 12], "gen_istft_n_fft": 20, "gen_istft_hop_size": 5 },
 "albert": { "bos_token_id": 2, "pad_token_id": 0, "eos_token_id": 3, "dropout": 0.1,
             "vocab_size": 178, "embedding_size": 128, "hidden_size": 768,
             "num_hidden_layers": 12, "num_hidden_groups": 1, "num_attention_heads": 12,
             "inner_group_num": 1, "hidden_act": "gelu_new", "intermediate_size": 2048,
             "hidden_dropout_prob": 0, "attention_probs_dropout_prob": 0,
             "max_position_embeddings": 512, "type_vocab_size": 2, "initializer_range": 0.02,
             "layer_norm_eps": 1e-12, "classifier_dropout_prob": 0.1,
             "position_embedding_type": "absolute", "model_type": "albert" }
}
```

Note the apparent mismatch: config `style_dim: 128`, but the ONNX `style` input and the voice-pack rows are 256-dim (packs are `[510, 256]` float32 per the model.py docstring and `resolve`/`_pack` code). Trust the runtime: `style` is `[1, 256]` float32.

## (c) Token assembly rules (model.py, verbatim)

```python
END_TOKEN = 10

def _tokens(self, phonemes):
    ids = []
    for ch in phonemes:
        if ch in self.vocab:
            ids.append(self.vocab[ch])
        elif ch in "()":
            ids.append(self.vocab[","])
    return [0] + ids + [END_TOKEN, 0]
```

- Exactly `[0] + ids + [10, 0]` as you described. The `elif ch in "()"` branch is dead for this repo because `(` and `)` are in vocab.json (12, 13) — it only exists as a guard for vocabs lacking parens.
- Character-level lookup (no longest-match): each Unicode codepoint of the chunk string is one token, so `ɔ̃` = tokens `76, 17`, `ʃ` = `131`, space = `16`.
- Runtime call: `input_ids` int64 `[1, T]`, `style` float32 `[1, 256]`, `speed` float32 `[1]` → `(waveform, durations)`.
- Style row: `style = pack[min(len(tok) - 1, pack.shape[0] - 1)][None]` — row index = token count − 1 (i.e. `len(ids) + 2`), clamped to 509; packs have 510 rows.
- Audio post-processing per chunk: `spf = max(1, round(len(w)/sum(dur)))`; first chunk keeps the leading pause, later chunks cut `max(0, int(dur[0]) - 1) * spf` lead samples; always cut `max(0, int(dur[-1]) - 1) * spf` trail samples (the END token's frames); clip to [-1, 1]; fade `f = min(120, len(w)//8)` samples (~5 ms) in/out; `GAP_S = 0.15` s silence between chunks; sample rate 24000.

## (d) MAX_PHON chunking — your reading is confirmed, with exact details

`MAX_PHON = 350`, `SENT_MULTI = re.compile(r"(?&lt;=[.!?…।])\s+|(?&lt;=[。！？])")`. `front_end(g2p, text)`:

1. `whole = g2p(text)` — one G2P call over the whole text (for English this normalizes; for French `normalise` is ignored).
2. If `len(whole.phonemes) &lt;= 350` → single chunk `[whole.phonemes]` (empty → `[]`). **The length is measured on the final folded, vocab-filtered phoneme string, in Unicode codepoints (spaces, stress marks and combining tilde all count).**
3. Otherwise split `whole.text` (the raw text for French) on SENT_MULTI (after `.!?…।` + whitespace, or zero-width after `。！？`), skip blank pieces, phonemize each sentence independently with `normalise=False`, and:
   - `_wrap(ps)`: while a sentence's phoneme string exceeds 350, cut at the last space at index &lt; 350 (`ps.rfind(" ", 0, 350)`, falling back to a hard cut at 350 if none), strip the remainder; the piece `ps[:cut]` excludes the space at the cut.
   - Greedy packing: `if cur and len(cur) + 1 + len(ps) &gt; MAX_PHON: chunks.append(cur); cur = ps else: cur = f"{cur} {ps}".strip()` — the joining space counts against the 350 budget.
4. `whole.phonemes` becomes `" | ".join(chunks)` (report only); the returned chunks are what get tokenized (one `[0] … [10, 0]` wrap per chunk).

## (e) French-specific things you would otherwise miss

1. **espeak voice is `fr-fr`, not `fr`** (ESPEAK_VOICE map); espeak-ng version 1.52.0 via espeakng_loader.
2. **No number/text normalization for French.** espeak-ng expands numbers, ordinals, dates, currency natively; `tts_norm.py` is English-only and never invoked on the French path. `LangG2P.__call__` accepts and ignores `normalise`.
3. **Punctuation chunking resets the utterance at every clause mark.** preserve_punctuation hides punctuation from espeak and re-inserts it after; each `, . ; : ! ? — …`-delimited chunk is a separate espeak call — so French liaison across a comma/period is lost and prosody restarts (this is stated outright in phonemizer's punctuation module: the marks ";:,.!?¡¿—… end a clause, phonemized apart"). Chunks around inline marks (guillemets, quotes, brackets, parens) are additionally phonemized in context and substituted back, so liaison across `« »` and `( )` survives.
4. **Decimal comma/point protection**: `,` and `.` between two digits are not treated as punctuation — `18,5` or `3,14` reach espeak intact and are read correctly ("dix-huit virgule cinq").
5. **U+202F (narrow no-break space, French typography before `; : ! ?` and inside guillemets) is folded to plain space** (the one explicitly French entry in FOLD); it is not a punctuation mark, so it can also ride along inside restored marks — fold happens after G2P, before the vocab filter.
6. **Nasal vowels are two tokens** (vowel + U+0303 combining tilde, id 17). Keep U+0303; in v1 the syllabic mark U+0329 is deleted (FOLD), NOT converted to `ᵊ` (that conversion is mini/v2-only).
7. **Stress marks stay**: `ˈ ˌ ː` are vocab tokens (156/157/158); with_stress=True.
8. **Guillemet/paren swaps** (`«»`→`“”`, `()`→`«»`→back): net effect — French quotes become “ ” (14/15), parentheses stay ( ) (12/13). Also note the language-switch flags `(en)`/`(fr)` that espeak emits for foreign words (brand names, English loans) are stripped by the `remove-flags` regex `\(.+?\)` — French text with English words keeps the English pronunciation but loses the flags.
9. **Hyphens and ties in the espeak output are deleted** (`-`, and all residual `^` after the e2m diphthong/affricate folds `a^ɪ→I …` which fire rarely in French).
10. ASCII `g` is not in the vocab (only IPA `ɡ`); any stray ASCII is dropped by the vocab filter, which also silently removes anything else unknown (e.g. `¡ ¿ { } [ ]` are FOLD-deleted first).
11. English-only extras you can skip entirely for French: `tts_norm`, CMUdict, the BART G2P, `block_espeak`, `phonemize_v2.fold_extra` (mini-only, and in `Frontend.__call__` applied to `en` chunks only anyway).</result>
<usage><subagent_tokens>1301820</subagent_tokens><tool_uses>45</tool_uses><duration_ms>1043307</duration_ms></usage>
</task-notification>
