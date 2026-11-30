"""Golden fixtures for the pure-Dart core, generated with the real kittenml tiny-model code path.

Run (the interpreter must be the venv that has kittenml, onnxruntime, espeakng_loader):

    /Users/yofardev/development/Projects/Agents/tts/.venv/bin/python -I scripts/make_fixtures.py

Writes into test/fixtures/frontend/:
  vocab.json, config.json         copies of the Hugging Face files (hermetic tests)
  frontend_cases.json             every raw g2p call, folded phonemes, chunks, token ids, style row index
  audio_<name>.json               raw ONNX outputs per chunk + final post-processed waveform (float32, base64)

For `en` the g2p is espeak-ng `en-us` (what the Dart plugin does), not kittenml's misaki path.
"""
from __future__ import annotations

import base64
import json
import pathlib
import sys

import numpy as np
from huggingface_hub import hf_hub_download

from kittenml.kittentts2_tiny import KittenTTS2Tiny, model as kmodel
from kittenml.kittentts2_tiny.frontend import LangG2P, front_end
import kittenml.kittentts2_tiny.frontend as fe
from kittenml.kittentts2_tiny.frontend import espeak, phonemize_v1

REPO = "KittenML/kitten-tts-2-nano"
OUT = pathlib.Path(__file__).resolve().parent.parent / "test" / "fixtures" / "frontend"

# (id, lang, text, max_phon or None)
LONG_FR_SENTENCE = (
    "Quand le soleil se couche derrière les collines, les habitants du village sortent sur le pas de leur porte, "
    "saluent leurs voisins, échangent quelques nouvelles de la journée, parlent du temps qu'il fait, "
    "des récoltes qui s'annoncent bonnes cette année, des enfants qui grandissent trop vite, "
    "des vieux chemins que plus personne n'emprunte, et de la fête qui aura lieu dimanche prochain "
    "sur la grande place devant l'église"
)
LONG_FR_TEXT = (
    "Il était une fois un petit village au bord de la mer. Chaque matin, les pêcheurs partaient tôt "
    "avec leurs filets et leurs barques colorées. Les enfants couraient sur la plage en riant, "
    "pendant que les mouettes tournoyaient au-dessus des vagues. Le boulanger sortait ses premières "
    "baguettes dorées, et l'odeur du pain chaud flottait dans toutes les ruelles. "
    "Au café du port, on discutait de la pluie et du beau temps. « Quelle belle journée », disait "
    "le vieux capitaine (celui qui avait navigué trente ans). Puis le soir tombait doucement, et "
    "tout le monde rentrait chez soi."
)
CASES = [
    ("fr_short", "fr", "Bonjour, je m'appelle Juliette.", None),
    ("fr_numbers", "fr", "Il y a 18,5 degrés.", None),
    ("fr_numbers_more", "fr", "Il y a 42 chats et 3,14 euros, le 1er mai.", None),
    ("fr_guillemets", "fr", "« Bonjour », a-t-il dit (avec un grand sourire).", None),
    ("fr_narrow_nbsp", "fr", "Vraiment ? Oui ! C'est « parfait ».", None),
    ("fr_symbols", "fr", "Ça coûte 3 € — très cher… 100 % ☕", None),
    ("fr_long_text", "fr", LONG_FR_TEXT, None),
    ("fr_long_sentence", "fr", LONG_FR_SENTENCE + ".", None),
    ("fr_empty", "fr", "", None),
    ("fr_blank", "fr", "   ", None),
    ("fr_two_sentences_small_max", "fr", "Bonjour à tous. Merci beaucoup.", 20),
    ("en_short", "en", "Hello, world!", None),
    ("en_numbers", "en", "It costs $5.50 (about five dollars).", None),
    ("en_long_text", "en", " ".join(["The quick brown fox jumps over the lazy dog."] * 8), None),
    ("de_short", "de", "Guten Morgen, wie geht es dir?", None),
    ("de_brackets", "de", "Das ist ein Test (mit Klammern) und \"Anführungszeichen\".", None),
    ("de_long_text", "de", " ".join(["Der schnelle braune Fuchs springt über den faulen Hund."] * 7), None),
]
# (name, case id) -> raw ONNX outputs + final waveform are stored
AUDIO = [
    ("fr_short", "fr_short", "juliette"),
    ("fr_numbers", "fr_numbers", "gabriel"),
    ("fr_two_sentences_small_max", "fr_two_sentences_small_max", "nicolas"),
    ("en_short", "en_short", None),
]
SPEED = 1.0


def b64(a: np.ndarray, dtype) -> str:
    return base64.b64encode(np.ascontiguousarray(a, dtype=dtype).tobytes()).decode("ascii")


class Recorder:
    """Wraps the LangG2P: records each call's raw espeak output and its folded+filtered phonemes."""

    def __init__(self, lang_g2p):
        self.lg = lang_g2p
        self.calls = []
        inner = lang_g2p.g2p
        rec = self

        class RawSpy:
            def __call__(self, text):
                out = inner(text)
                rec.raw = out[0] if isinstance(out, tuple) else out
                return out

        self.raw = None
        lang_g2p.g2p = RawSpy()

    def __call__(self, text, normalise=True):
        r = self.lg(text, normalise=normalise)
        self.calls.append({"text": text, "raw": self.raw, "phonemes": r.phonemes, "dropped": list(r.dropped)})
        return r


def build_lang_g2p(lang, vocab):
    if lang == "en":  # misaki is not used by the Dart plugin: espeak en-us, same as the other languages
        lg = LangG2P.__new__(LangG2P)
        lg.lang, lg.mod, lg.vocab = "en", phonemize_v1, vocab
        lg.g2p = espeak.EspeakG2P(language="en-us")
        return lg
    return LangG2P(lang, "v1", vocab)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    cfg_path = hf_hub_download(REPO, "config.json")
    vocab_path = hf_hub_download(REPO, "vocab.json")
    (OUT / "config.json").write_bytes(pathlib.Path(cfg_path).read_bytes())
    (OUT / "vocab.json").write_bytes(pathlib.Path(vocab_path).read_bytes())
    vocab = json.load(open(vocab_path, encoding="utf-8"))

    model = KittenTTS2Tiny(REPO)
    cases_out = []
    recorders = {}
    for cid, lang, text, max_phon in CASES:
        rec = Recorder(build_lang_g2p(lang, vocab))
        old = fe.MAX_PHON
        if max_phon is not None:
            fe.MAX_PHON = max_phon
        try:
            chunks, whole = front_end(rec, text)
        finally:
            fe.MAX_PHON = old
        recorders[cid] = (lang, text, max_phon, chunks)
        pack_rows = 510
        tokens = [model._tokens(c) for c in chunks]
        cases_out.append({
            "id": cid, "lang": lang, "text": text, "max_phon": max_phon or 350,
            "g2p_calls": rec.calls,
            "chunks": chunks,
            "tokens": tokens,
            "style_index": [min(len(t) - 1, pack_rows - 1) for t in tokens],
        })
        print(f"{cid}: {len(rec.calls)} g2p calls, chunks={[len(c) for c in chunks]}")
    json.dump({"vocab_size": len(vocab), "cases": cases_out}, open(OUT / "frontend_cases.json", "w", encoding="utf-8"),
              ensure_ascii=False, indent=1)

    gap_samples = int(kmodel.GAP_S * kmodel.SAMPLE_RATE)
    for name, cid, voice in AUDIO:
        lang, text, max_phon, _ = recorders[cid]
        rec = Recorder(build_lang_g2p(lang, vocab))

        model._frontend = type("F", (), {"__call__": lambda s, t, l: front_end(rec, t or "")})()
        raw = []
        orig_run = model._run

        def spy(lg, tokens, style, speed, _orig=orig_run, _raw=raw):
            wav, dur = _orig(lg, tokens, style, speed)
            _raw.append({"tokens": list(map(int, tokens)), "wav": wav, "dur": dur})
            return wav, dur

        model._run = spy
        old = fe.MAX_PHON
        if max_phon is not None:
            fe.MAX_PHON = max_phon
        try:
            final = model.generate(text, voice=voice, language=lang, speed=SPEED)
        finally:
            fe.MAX_PHON = old
            model._run = orig_run
        v_lang, v_key = model.resolve_voice(voice, lang)
        pack = model._pack(v_lang, v_key)
        out = {
            "name": name, "case": cid, "lang": lang, "voice": v_key, "speed": SPEED,
            "sample_rate": model.sample_rate, "gap_samples": gap_samples,
            "chunks": [{
                "tokens": r["tokens"],
                "style_index": min(len(r["tokens"]) - 1, pack.shape[0] - 1),
                "style_row_b64": b64(pack[min(len(r["tokens"]) - 1, pack.shape[0] - 1)], np.float32),
                "wav_b64": b64(r["wav"], np.float32), "wav_len": int(len(r["wav"])),
                "durations": [int(x) for x in r["dur"]],
            } for r in raw],
            "final_b64": b64(final, np.float32), "final_len": int(len(final)),
        }
        json.dump(out, open(OUT / f"audio_{name}.json", "w"))
        print(f"audio {name}: {len(raw)} chunks, final {len(final)} samples")

    sess = model._session("fr")
    print("ONNX inputs:", [(i.name, i.type, i.shape) for i in sess.get_inputs()])
    print("ONNX outputs:", [(o.name, o.type, o.shape) for o in sess.get_outputs()])
    print("gap_samples", gap_samples)


if __name__ == "__main__":
    sys.exit(main())
