"""Compares the plugin's WAVs (samples/) with kittenml's output.

Run with the venv that has kittenml (isolated mode):

    /Users/yofardev/development/Projects/Agents/tts/.venv/bin/python -I scripts/compare_with_python.py [SAMPLES_DIR]

Works for every model size, precision and language. The reference repos are
downloaded at the revisions the plugin pins (scripts/gen_model_catalog.py) into
~/.cache/kitten_flutter/compare. int8 runs through kittenml as is; for int4
(which kittenml itself does not select) the same tokens, style and chunking go
through the int4 ONNX file with onnxruntime, by pointing kittenml's session
lookup at it.

For each sample it synthesizes the same text and first voice with kittenml
(speed 1.0), then reports both durations, whether the sample counts are equal,
the duration ratio and the Pearson correlation of the waveforms (padded to the
same length). It also prints the phonemes kittenml used.

Note: the mini model is not bit-stable between ONNX Runtime processes: two
separate kittenml runs of the same text correlate at about 0.985-0.995 (short
Hindi sentences are the worst), so the Dart/Python correlation cannot beat
that. Use sentences of a reasonable length; durations (sample counts) are
always equal.

Cases must match the `_parityCases` of example/integration_test/synthesis_test.dart;
WAVs are named `<size>_<precision>_<language>.wav`.
"""
from __future__ import annotations

import json
import pathlib
import sys
import wave

import numpy as np
from huggingface_hub import hf_hub_download, snapshot_download
from kittenml.kittentts2_tiny import KittenTTS2Tiny
from kittenml.kittentts2_tiny.frontend import LangG2P, front_end, espeak, phonemize_v1, phonemize_v2

ROOT = pathlib.Path(__file__).resolve().parent.parent
CACHE = pathlib.Path.home() / ".cache" / "kitten_flutter" / "compare"
REVISIONS = {
    "pico": "a5632deac7d92f6178db814d933eba746a97f2dc",
    "nano": "0843ae614780b04e4260c91b601e374c4b81250d",
    "mini": "8e89ae2a718ee4bb893c67d67657e520e6112faf",
}
FR = "Bonjour, comment allez-vous aujourd'hui ?"
# (size, precision, language, text)
CASES = [
    ("pico", "int8", "fr", FR),
    ("nano", "int4", "fr", FR),
    ("mini", "int8", "fr", FR),
    ("mini", "int8", "ko", "안녕하세요, 오늘 기분이 어떠세요?"),
    ("mini", "int8", "hi", "भारत एक बहुत बड़ा देश है, और यहाँ कई भाषाएँ बोली जाती हैं।"),
]


def read_wav(path: pathlib.Path) -> tuple[np.ndarray, int]:
    with wave.open(str(path), "rb") as w:
        sr, n, width = w.getframerate(), w.getnframes(), w.getsampwidth()
        raw = w.readframes(n)
    if width == 2:
        data = np.frombuffer(raw, dtype="<i2").astype(np.float32) / 32768.0
    elif width == 4:
        data = np.frombuffer(raw, dtype="<i4").astype(np.float32) / 2147483648.0
    else:
        raise ValueError(f"unsupported sample width {width}")
    return data, sr


def local_repo(size: str, precision: str, language: str) -> pathlib.Path:
    """The pinned repo with just the files this case needs."""
    repo = f"KittenML/kitten-tts-2-{size}"
    with open(hf_hub_download(repo, "config.json", revision=REVISIONS[size]), encoding="utf-8") as f:
        config = json.load(f)
    entry = config["languages"][language]
    files = ["config.json", "vocab.json", entry["voices"], entry["model_files"][precision]]
    return pathlib.Path(snapshot_download(
        repo, revision=REVISIONS[size], local_dir=CACHE / f"{size}_{REVISIONS[size][:8]}",
        allow_patterns=files))


def use_espeak_for_english(model: KittenTTS2Tiny) -> None:
    """Routes English through espeak-ng en-us (what the plugin does) instead of misaki."""
    v2 = model.config.get("phonemizer") == "v2"
    vocab = {k: v for k, v in model.vocab.items() if not (v2 and k == "ʉ")}
    lg = LangG2P.__new__(LangG2P)
    lg.lang, lg.mod, lg.vocab = "en", phonemize_v1, vocab
    lg.g2p = espeak.EspeakG2P(language="en-us")
    original = model.frontend

    class Frontend:
        def __call__(self, text, lang):
            if lang != "en":
                return original(text, lang)
            chunks, rep = front_end(lg, text or "")
            if v2:
                chunks = [phonemize_v2.fold_extra(c) for c in chunks]
            return chunks, rep

    model._frontend = Frontend()


def main() -> int:
    samples = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "samples"
    print(f"{'sample':<16} {'dart s':>8} {'python s':>9} {'samples':>8} {'ratio':>7} {'corr':>7}  voice")
    failures = 0
    for size, precision, lang, text in CASES:
        stem = f"{size}_{precision}_{lang}"
        path = samples / f"{stem}.wav"
        if not path.exists():
            print(f"{stem:<16} missing {path}")
            failures += 1
            continue
        model = KittenTTS2Tiny(str(local_repo(size, precision, lang)))
        entry = model.config["languages"][lang]
        entry["model_file"] = entry["model_files"][precision]  # int4: same tokens/style
        if lang == "en":
            use_espeak_for_english(model)
        voice = model.voices(lang)[0]["key"]
        dart, sr = read_wav(path)
        py = np.asarray(model.generate(text, voice=voice, language=lang, speed=1.0), dtype=np.float32)
        n = max(len(dart), len(py))
        a = np.pad(dart, (0, n - len(dart)))
        b = np.pad(py, (0, n - len(py)))
        corr = float(np.corrcoef(a, b)[0, 1])
        d_dart, d_py = len(dart) / sr, len(py) / model.sample_rate
        equal = "equal" if len(dart) == len(py) else f"{len(dart) - len(py):+d}"
        ok = corr > 0.99 and len(dart) == len(py)
        failures += 0 if ok else 1
        print(f"{stem:<16} {d_dart:8.3f} {d_py:9.3f} {equal:>8} {d_dart / d_py:7.4f} {corr:7.4f}  {voice} {'OK' if ok else 'FAIL'}")
        chunks, _ = model.frontend(text, lang)
        print(f"    python phonemes: {chunks}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
