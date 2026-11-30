"""Dump golden phoneme fixtures from kittenml's EspeakG2P.

Run (isolated mode, uses the existing kittenml venv):

    /Users/yofardev/development/Projects/Agents/tts/.venv/bin/python -I \
        scripts/make_phoneme_fixtures.py

Writes test/fixtures/phonemizer/espeak_g2p.json: a list of
{voice, text, expected} where `expected` is exactly
`kittenml.kittentts2_tiny.frontend.espeak.EspeakG2P(language=voice)(text)[0]`
(no v1 FOLD table, no vocab filter).
"""
import json
import os
import sys

from kittenml.kittentts2_tiny.frontend.espeak import EspeakG2P

NNBSP = " "

FR = [
    "Bonjour tout le monde.",
    "Le café est très chaud, mais l'été arrive bientôt.",
    "Les enfants ont mangé des pommes et des oranges.",
    "Ils ont arrivé hier, vous avez vu les amis ?",
    "Nous sommes allés chez eux, ils étaient contents de nous voir.",
    "Il est parti dans l'ancienne école de l'ami d'Hélène.",
    "L'homme qu'il a vu s'est enfui, n'est-ce pas ?",
    "Il y a 42 chats dans la maison.",
    "La température est de 18,5 degrés.",
    "Le nombre pi vaut environ 3.14 selon lui.",
    "Rendez-vous le 14 juillet 2024 à 20h30.",
    "Ça coûte 1 250 euros, soit 12,99 € par mois.",
    f"Il a dit : {chr(0xab)}{NNBSP}Je ne sais pas{NNBSP}{chr(0xbb)} et il est parti.",
    f"{chr(0xab)} Les amis arrivent {chr(0xbb)}, dit-elle.",
    "Elle a répondu “Oui, bien sûr” puis elle a souri.",
    'Il a crié "attention aux enfants" très fort.',
    "Mon frère (celui qui habite à Lyon) viendra demain.",
    "Il hésita... puis il partit sans un mot.",
    "Il hésita… puis il partit sans un mot.",
    "Attends— non, reste ici— s'il te plaît.",
    f"Quoi{NNBSP}! Vraiment{NNBSP}? Oui{NNBSP}; mais non{NNBSP}: peut-être.",
    "Quoi ! Vraiment ? Oui ; mais non : peut-être.",
    "Je travaille dans une start-up qui développe un nouveau smartphone.",
    "Il a regardé le football et mangé un hamburger avec du ketchup.",
    "Nous utilisons le logiciel Photoshop et Windows tous les jours.",
    "J'aime le jazz, le rock and roll et le week-end.",
    "",
    "   ",
    "\n",
    "Première ligne.\nDeuxième ligne, avec une virgule.\nTroisième ligne !",
    "Un deux trois\n\nquatre cinq six",
    "Le petit chat s'est endormi sur le canapé près de la fenêtre.",
    "Voici un texte avec des virgules, des points, des points-virgules ; et des deux-points : voilà.",
    "[Note] {accolades} et [crochets] dans le texte.",
    "Les États-Unis, la Chine et l'Inde sont de grands pays.",
    "Monsieur Dupont a 3 chiens, 2 chats et 15 poissons rouges.",
    "Le 1er mai, le 2e étage, la 3e fois.",
    "Un texte avec des espaces insécables.",
    "Aujourd'hui, c'est l'anniversaire de l'oncle d'Émilie.",
    "Qu'est-ce que c'est que ça ? C'est un œuf, un cœur et une sœur.",
    "Ne dites pas « non », dites « oui » (s'il vous plaît).",
    "...",
    "?!",
    "Salut, ça va ? Oui, ça va bien, merci beaucoup.",
]

OTHERS = {
    "en-us": [
        "Hello world, this is a test.",
        "The quick brown fox jumps over the lazy dog.",
        "I have 3 apples and 12 oranges, which costs $4.50.",
        'She said, "Wait for me (please)!" and left…',
        "Thomas went to Paris on the 14th of July.",
    ],
    "de": [
        "Guten Tag, wie geht es Ihnen heute?",
        "Die Straße ist sehr lang, aber der Weg ist schön.",
        "Ich habe 25 Euro und 3,5 Kilogramm Äpfel.",
        "Er sagte: „Komm bitte schnell“ und ging weg.",
        "Das Mädchen (acht Jahre alt) liest ein Buch.",
    ],
    "es": [
        "Hola, ¿cómo estás hoy?",
        "¡Qué día tan hermoso, vamos a la playa!",
        "Tengo 15 libros y 3,5 kilos de manzanas.",
        "El niño dijo: «No quiero ir» y se fue.",
        "La señora (mi abuela) vive en Sevilla.",
    ],
    "it": [
        "Buongiorno, come stai oggi?",
        "La città è molto bella, ma fa troppo caldo.",
        "Ho 12 mele e 3,5 chili di pane.",
        "Lui disse: «Non voglio andare» e se ne andò.",
        "Gli studenti (venti in tutto) hanno studiato molto.",
    ],
    "pt-br": [
        "Bom dia, como você está hoje?",
        "A criança comeu pão com queijo e bebeu leite.",
        "Eu tenho 20 reais e 3,5 quilos de maçãs.",
        "Ela disse: “Eu não quero ir” e saiu.",
        "O professor (meu pai) trabalha em São Paulo.",
    ],
    "ru": [
        "Здравствуйте, как у вас дела сегодня?",
        "Москва — столица России, а Петербург — культурная столица.",
        "У меня 15 книг и 3,5 килограмма яблок.",
        "Он сказал: «Я не хочу идти» и ушёл.",
        "Девочка (восьми лет) читает книгу.",
    ],
    "hi": [
        "नमस्ते, आप आज कैसे हैं?",
        "मेरे पास 15 किताबें और 3.5 किलो सेब हैं।",
        "भारत एक बहुत बड़ा देश है, और यहाँ कई भाषाएँ बोली जाती हैं।",
        "उसने कहा: “मैं नहीं जाना चाहता” और चला गया।",
        "लड़की (आठ साल की) किताब पढ़ रही है।",
    ],
}


FUZZ_WORDS = [
    "le", "la", "les", "des", "un", "une", "ils", "elles", "nous", "vous",
    "ami", "amis", "enfant", "enfants", "école", "été", "chat", "chats",
    "petit", "grand", "très", "bien", "chez", "dans", "sans", "avec",
    "l'ami", "d'abord", "qu'il", "n'est", "aujourd'hui", "peut-être",
    "Paris", "Marie", "42", "18,5", "3.14", "2024", "1er", "12", "100",
    "football", "weekend", "smartphone", "marketing", "pizza", "Google",
    "oui", "non", "merci", "bonjour", "hier", "demain", "toujours",
    "œuf", "cœur", "garçon", "français", "où", "là", "à", "ça",
]
FUZZ_MARKS = [
    ", ", ". ", " ! ", " ? ", " ; ", " : ", "... ", "\u2026 ", " \u2014 ",
    " (", ") ", " \u00ab ", " \u00bb ", " \u00ab\u202f", "\u202f\u00bb ",
    " \u201c", "\u201d ", ' "', '" ', " [", "] ", " {", "} ", "\n", ",", ".",
    "!", "?", "(", ")", "\u00ab", "\u00bb", "\u202f!", "\u202f?", " - ", "-",
]


def fuzz_texts(rng, n):
    for _ in range(n):
        parts = []
        for _ in range(rng.randint(2, 14)):
            parts.append(rng.choice(FUZZ_WORDS))
            if rng.random() < 0.45:
                parts.append(rng.choice(FUZZ_MARKS))
            else:
                parts.append(" ")
        yield "".join(parts).strip() if rng.random() < 0.8 else "".join(parts)


def main():
    import random

    out = []
    g2ps = {}

    def run(voice, text):
        if voice not in g2ps:
            g2ps[voice] = EspeakG2P(language=voice)
        expected = g2ps[voice](text)[0]
        out.append({"voice": voice, "text": text, "expected": expected})

    for t in FR:
        run("fr-fr", t)
    for voice, texts in OTHERS.items():
        for t in texts:
            run(voice, t)

    # Seeded random mixes of words and punctuation: stress the split/restore
    # and in-context grouping logic.
    rng = random.Random(20261130)
    for t in fuzz_texts(rng, 160):
        run("fr-fr", t)
    for voice in ("de", "en-us", "es"):
        for t in fuzz_texts(rng, 12):
            run(voice, t)

    dest = os.path.join(
        os.path.dirname(os.path.abspath(sys.argv[0] if sys.argv[0] else __file__)),
        "..", "test", "fixtures", "phonemizer", "espeak_g2p.json")
    dest = os.path.normpath(dest)
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    with open(dest, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
        f.write("\n")
    print(f"wrote {len(out)} fixtures to {dest}")


if __name__ == "__main__":
    main()
