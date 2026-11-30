"""Builds the trimmed espeak-ng-data folder bundled as plugin assets.

Source: the espeak-ng 1.52.0 data shipped by Python's `espeakng_loader` (the
exact data kittenml uses). Run with:

    uv run scripts/make_espeak_data_subset.py [SOURCE_DIR] [DEST_DIR]

Defaults: SOURCE_DIR is the espeakng_loader folder of the tts venv, DEST_DIR is
assets/espeak-ng-data. Prints the `flutter: assets:` lines to put in
pubspec.yaml (the assets list, not a dependency). Russian (`ru_dict`, 8.5 MB) is intentionally not bundled: it is
downloaded on demand (see ModelDownloader).
"""
import shutil
import sys
from pathlib import Path

DEFAULT_SRC = Path(
    "/Users/yofardev/development/Projects/Agents/tts/.venv/lib/python3.12/"
    "site-packages/espeakng_loader/espeak-ng-data"
)
ROOT = Path(__file__).resolve().parent.parent

# phoneme tables shared by every language
CORE = ["phontab", "phondata", "phonindex", "intonations"]
# dictionaries of en-us, de, es, it, pt-br, hi, fr-fr and (mini) da, fi, ko,
# nl, sv, sw, tr
DICTS = [
    "en_dict", "de_dict", "es_dict", "it_dict", "pt_dict", "hi_dict", "fr_dict",
    "da_dict", "fi_dict", "ko_dict", "nl_dict", "sv_dict", "sw_dict", "tr_dict",
]
# voice definition files (lang/<family>/<name>) the 14 voices resolve to
LANG = [
    "gmw/en-US", "gmw/de", "roa/es", "roa/it", "roa/pt-BR", "inc/hi", "roa/fr",
    "gmq/da", "urj/fi", "ko", "gmw/nl", "gmq/sv", "bnt/sw", "trk/tr",
]
# variant voices referenced by name (none needed so far)
VOICES: list[str] = []


def main() -> None:
    src = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_SRC
    dest = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "assets" / "espeak-ng-data"
    if dest.exists():
        shutil.rmtree(dest)
    dest.mkdir(parents=True)
    rels = CORE + DICTS + [f"lang/{x}" for x in LANG] + [f"voices/{x}" for x in VOICES]
    for rel in rels:
        out = dest / rel
        out.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src / rel, out)
    total = sum(p.stat().st_size for p in dest.rglob("*") if p.is_file())
    print(f"{len(rels)} files, {total / 1024:.0f} KiB -> {dest}", file=sys.stderr)
    dirs = sorted({str(p.parent.relative_to(ROOT)) for p in dest.rglob("*") if p.is_file()})
    print("    assets:")
    for d in dirs:
        print(f"      - {d}/")


if __name__ == "__main__":
    main()
