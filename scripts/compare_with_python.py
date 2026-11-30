"""Compares the plugin's WAVs (samples/) with kittenml's tiny-model output.

Run with the venv that has kittenml (isolated mode):

    /Users/yofardev/development/Projects/Agents/tts/.venv/bin/python -I scripts/compare_with_python.py [SAMPLES_DIR]

For each sample it synthesizes the same text/voice with kittenml (speed 1.0),
then reports both durations, the duration ratio and the Pearson correlation of
the waveforms (padded/trimmed to the same length). It also prints the phonemes
and token count kittenml used, to diagnose a mismatch.
"""
from __future__ import annotations

import pathlib
import sys
import wave

import numpy as np

import json

from huggingface_hub import hf_hub_download
from kittenml.kittentts2_tiny import KittenTTS2Tiny
from kittenml.kittentts2_tiny.frontend import LangG2P, front_end, espeak, phonemize_v1

ROOT = pathlib.Path(__file__).resolve().parent.parent
# (file stem, language, voice, text); must match example/integration_test/synthesis_test.dart
CASES = [
    ("fr_juliette", "fr", "juliette", "Bonjour, comment allez-vous aujourd'hui ?"),
    ("fr_gabriel", "fr", "gabriel", "Il y a 18,5 degrés dehors, et le soleil se couche sur la ville."),
    ("fr_nicolas", "fr", "nicolas", "Les petits chats dorment tranquillement près de la fenêtre."),
    # the plugin phonemizes English with espeak en-us (kittenml uses misaki)
    ("en_eleanor", "en", "eleanor", "Hello, this is a test of the KittenTTS text-to-speech system."),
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


def use_espeak_for_english(model: KittenTTS2Tiny) -> None:
    """Routes English through espeak-ng en-us (what the plugin does) instead of misaki."""
    vocab = json.load(open(hf_hub_download("KittenML/kitten-tts-2-nano", "vocab.json"), encoding="utf-8"))
    lg = LangG2P.__new__(LangG2P)
    lg.lang, lg.mod, lg.vocab = "en", phonemize_v1, vocab
    lg.g2p = espeak.EspeakG2P(language="en-us")
    original = model.frontend

    class Frontend:
        def __call__(self, text, lang):
            return front_end(lg, text or "") if lang == "en" else original(text, lang)

    model._frontend = Frontend()


def main() -> int:
    samples = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "samples"
    model = KittenTTS2Tiny("KittenML/kitten-tts-2-nano")
    use_espeak_for_english(model)
    print(f"{'sample':<12} {'dart s':>8} {'python s':>9} {'ratio':>7} {'corr':>7}  note")
    for stem, lang, voice, text in CASES:
        path = samples / f"{stem}.wav"
        if not path.exists():
            print(f"{stem:<12} missing {path}")
            continue
        dart, sr = read_wav(path)
        py = np.asarray(model.generate(text, voice=voice, language=lang, speed=1.0), dtype=np.float32)
        n = max(len(dart), len(py))
        a = np.pad(dart, (0, n - len(dart)))
        b = np.pad(py, (0, n - len(py)))
        corr = float(np.corrcoef(a, b)[0, 1])
        d_dart, d_py = len(dart) / sr, len(py) / model.sample_rate
        note = "" if lang == "fr" else "en via espeak en-us on both sides"
        print(f"{stem:<12} {d_dart:8.3f} {d_py:9.3f} {d_dart / d_py:7.4f} {corr:7.4f}  {note}")
        chunks, _ = model.frontend(text, lang)
        print(f"    python phonemes: {chunks}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
