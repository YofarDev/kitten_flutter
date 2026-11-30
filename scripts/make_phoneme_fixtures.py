"""Dump golden phoneme fixtures from kittenml's EspeakG2P.

Run (isolated mode, uses the existing kittenml venv):

    /Users/yofardev/development/Projects/Agents/tts/.venv/bin/python -I \
        scripts/make_phoneme_fixtures.py

Writes test/fixtures/phonemizer/espeak_g2p.json: a list of
{voice, text, expected} where `expected` is exactly
`kittenml.kittentts2_tiny.frontend.espeak.EspeakG2P(language=voice)(text)[0]`
(no v1 FOLD table, no vocab filter).

It also writes the phonemizer v2 (kitten-tts-2-mini) fixtures:
  test/fixtures/phonemizer/frontend_v2.json   {language, text, chunks}: what
      `Frontend("v2", vocab, ...)(text, language)` returns (full front end:
      v2 FOLD, Hindi rules, vocab filter, sentence chunking)
  test/fixtures/frontend/vocab_v2.json        mini's vocab.json
  test/fixtures/catalog/config_<size>.json    the three pinned config.json
All downloaded at the pinned revisions (see scripts/gen_model_catalog.py).
"""
import json
import os
import sys

from huggingface_hub import hf_hub_download
from kittenml.kittentts2_tiny.frontend import Frontend
from kittenml.kittentts2_tiny.frontend.espeak import EspeakG2P

REVISIONS = {
    "pico": "a5632deac7d92f6178db814d933eba746a97f2dc",
    "nano": "0843ae614780b04e4260c91b601e374c4b81250d",
    "mini": "8e89ae2a718ee4bb893c67d67657e520e6112faf",
}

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


# Sentences of the mini languages (also used raw, 5 each, for the bundled
# espeak-ng data test). Numbers, quotes, parentheses, ellipses, dates.
NEW = {
    "da": [
        "Goddag, hvordan har du det i dag?",
        "Børnene spiller bold i den store have bag huset.",
        "Jeg har 25 kroner og 3,5 kilo æbler i tasken.",
        "Hun sagde: \u201cKom nu hurtigt!\u201d og gik ud af døren.",
        "København er Danmarks hovedstad, og byen er meget smuk om sommeren.",
        "Min bror (som bor i Aarhus) kommer på besøg i morgen.",
        "Vi mødes klokken 14.30 den 12. maj 2024 ved stationen.",
        "Det regner, men vi går alligevel en tur i skoven\u2026",
        "Æbleskiver og rødgrød med fløde er klassiske danske retter.",
        "Hvor er biblioteket, og hvornår lukker det i aften?",
    ],
    "fi": [
        "Hyvää päivää, mitä kuuluu tänään?",
        "Lapset leikkivät pihalla suuren koivun alla.",
        "Minulla on 25 euroa ja 3,5 kiloa omenoita.",
        "Hän sanoi: \u201cTule nopeasti!\u201d ja lähti ulos.",
        "Helsinki on Suomen pääkaupunki, ja kaupunki on kaunis kesällä.",
        "Veljeni (joka asuu Tampereella) tulee vierailulle huomenna.",
        "Tapaamme kello 14.30 toukokuun 12. päivänä 2024 asemalla.",
        "Sataa, mutta menemme silti kävelylle metsään\u2026",
        "Sauna ja kahvi ovat tärkeitä suomalaisessa elämässä.",
        "Missä kirjasto on, ja milloin se sulkeutuu illalla?",
    ],
    "ko": [
        "안녕하세요, 오늘 기분이 어떠세요?",
        "아이들이 집 뒤의 큰 정원에서 공놀이를 하고 있어요.",
        "저는 가방에 사과 3.5킬로그램과 2,500원이 있습니다.",
        "그녀는 \u201c빨리 와요!\u201d라고 말하고 문밖으로 나갔다.",
        "서울은 대한민국의 수도이며, 봄에는 벚꽃이 아름답습니다.",
        "제 동생(부산에 살고 있어요)이 내일 놀러 옵니다.",
        "2024년 5월 12일 오후 2시 30분에 역에서 만나요.",
        "비가 오지만 그래도 숲으로 산책을 갑니다\u2026",
        "김치와 비빔밥은 한국의 대표적인 음식입니다.",
        "도서관은 어디에 있고, 오늘 몇 시에 문을 닫나요?",
    ],
    "nl": [
        "Goedendag, hoe gaat het vandaag met u?",
        "De kinderen spelen met de bal in de grote tuin achter het huis.",
        "Ik heb 25 euro en 3,5 kilo appels in mijn tas.",
        "Zij zei: \u201cKom snel!\u201d en liep de deur uit.",
        "Amsterdam is de hoofdstad van Nederland, en de stad is mooi in de zomer.",
        "Mijn broer (die in Utrecht woont) komt morgen op bezoek.",
        "We ontmoeten elkaar om 14.30 uur op 12 mei 2024 bij het station.",
        "Het regent, maar we maken toch een wandeling door het bos\u2026",
        "Stroopwafels en kaas zijn bekende Nederlandse producten.",
        "Waar is de bibliotheek en hoe laat sluit hij vanavond?",
    ],
    "sv": [
        "God dag, hur mår du idag?",
        "Barnen leker med bollen i den stora trädgården bakom huset.",
        "Jag har 25 kronor och 3,5 kilo äpplen i väskan.",
        "Hon sa: \u201cKom snabbt!\u201d och gick ut genom dörren.",
        "Stockholm är Sveriges huvudstad, och staden är vacker på sommaren.",
        "Min bror (som bor i Göteborg) kommer på besök imorgon.",
        "Vi ses klockan 14.30 den 12 maj 2024 vid stationen.",
        "Det regnar, men vi går ändå en promenad i skogen\u2026",
        "Köttbullar och lingonsylt är en klassisk svensk rätt.",
        "Var ligger biblioteket, och när stänger det i kväll?",
    ],
    "sw": [
        "Habari za asubuhi, hali yako ikoje leo?",
        "Watoto wanacheza mpira katika bustani kubwa nyuma ya nyumba.",
        "Nina shilingi 2500 na kilo 3.5 za matunda kwenye mfuko.",
        "Alisema: \u201cNjoo haraka!\u201d kisha akatoka nje ya mlango.",
        "Dodoma ni mji mkuu wa Tanzania, na Nairobi ni mji mkuu wa Kenya.",
        "Kaka yangu (anayeishi Mombasa) atakuja kututembelea kesho.",
        "Tutakutana saa 8:30 mchana tarehe 12 Mei 2024 kituoni.",
        "Mvua inanyesha, lakini tunatembea msituni hata hivyo\u2026",
        "Ugali na samaki ni chakula maarufu pwani ya Afrika Mashariki.",
        "Maktaba iko wapi, na inafungwa saa ngapi usiku huu?",
    ],
    "tr": [
        "Merhaba, bugün nasılsınız?",
        "Çocuklar evin arkasındaki büyük bahçede top oynuyor.",
        "Çantamda 25 lira ve 3,5 kilo elma var.",
        "O, \u201cÇabuk gel!\u201d dedi ve kapıdan çıktı.",
        "Ankara Türkiye'nin başkentidir, İstanbul ise en büyük şehridir.",
        "Kardeşim (İzmir'de yaşıyor) yarın ziyarete gelecek.",
        "12 Mayıs 2024 tarihinde saat 14.30'da istasyonda buluşuyoruz.",
        "Yağmur yağıyor, ama yine de ormanda yürüyüşe çıkıyoruz\u2026",
        "Baklava ve çay Türk mutfağının vazgeçilmezleridir.",
        "Kütüphane nerede ve bu akşam saat kaçta kapanıyor?",
    ],
}
# Hindi: danda, double danda, flap letters (precomposed and decomposed), numbers
HI_V2 = [
    "नमस्ते, आप आज कैसे हैं?",
    "मेरे पास 15 किताबें और 3.5 किलो सेब हैं।",
    "भारत एक बहुत बड़ा देश है, और यहाँ कई भाषाएँ बोली जाती हैं।",
    "उसने कहा: \u201cमैं नहीं जाना चाहता\u201d और चला गया।",
    "लड़की (आठ साल की) किताब पढ़ रही है।",
    "आज बाज़ार में बहुत भीड़ है।",
    "पेड़ पर चिड़िया बैठी है। वह गाना गा रही है॥",
    "मेरी गाड़ी सड़क पर खड़ी है, और घोड़ा खेत में दौड़ रहा है।",
    "आषाढ़ के महीने में बारिश होती है।",
    "उसकी पढ़ाई पूरी हो गई है, अब वह नौकरी ढूँढ़ रहा है।",
    "संख्या 67 और 42 और 100 बोलिए।",
    "बड\u093cा घर और ढ\u093cोल, पेड\u093c पर चिड\u093cिया।",
    "क्या तुम आओगे? हाँ! ज़रूर।",
    "पहला वाक्य। दूसरा वाक्य। तीसरा वाक्य।",
    "दिल्ली (भारत की राजधानी) बहुत पुराना शहर है...",
    "वह बोला \u2014 \"चलो\"।",
    "पढ़ो।\n\nबढ़ो॥ चढ़ो।",
    "भीड़। गाड़ी, और खेड़ा!",
]
DE_V2 = OTHERS["de"] + [
    "Der Zug fährt um 14.30 Uhr von Gleis 7 ab.",
    "\u2018Guten Morgen\u2019, sagte er leise.",
    "Wir haben 3 Katzen, 2 Hunde und 15 Fische.",
    "Berlin ist die Hauptstadt, aber München ist größer als Köln?",
    "Er las die Zeitung (die gestern kam) und trank einen Kaffee\u2026",
]
RU_V2 = OTHERS["ru"] + [
    "Поезд отправляется в 14:30 с седьмого пути.",
    "\u2018Доброе утро\u2019, \u2014 тихо сказал он.",
    "У нас 3 кошки, 2 собаки и 15 рыб.",
    "Москва \u2014 столица, но Санкт-Петербург красивее?",
    "Он читал газету (вчерашнюю) и пил кофе\u2026",
]
# Marks the v2 FOLD_EXTRA removes or rewrites, around a base sentence.
V2_WRAPS = [
    "\u2018{}\u2019",
    "'{}'",
    "\u00ab{}\u00bb",
    "\u00ab\u2009{}\u2009\u00bb",
    "#{} ~ \u00b7 g",
    "{}\t{}",
    "{}\u2009! {}\u2009?",
    "{} (g) [x] {{y}}",
]


def v2_texts(lang):
    base = {"hi": HI_V2, "de": DE_V2, "ru": RU_V2, "fr": FR[:30]}.get(lang) or NEW[lang]
    texts = list(base)
    for i, wrap in enumerate(V2_WRAPS):
        texts.append(wrap.format(base[i % len(base)], base[(i + 3) % len(base)]))
    # chunking: several sentences (> 350 phonemes), and one endless sentence
    texts.append(" ".join(base[:10]))
    texts.append(" ".join(base[:10]) + " " + " ".join(base[2:8]))
    texts.append(", ".join(t.rstrip(".?!\u2026\u0964\u0965 ") for t in base[:10]) + ".")
    return texts


def write_v2_fixtures(root):
    out_dir = os.path.join(root, "test", "fixtures")
    paths = {
        size: hf_hub_download(
            f"KittenML/kitten-tts-2-{size}", "config.json", revision=rev)
        for size, rev in REVISIONS.items()
    }
    vocab_path = hf_hub_download(
        "KittenML/kitten-tts-2-mini", "vocab.json", revision=REVISIONS["mini"])
    os.makedirs(os.path.join(out_dir, "catalog"), exist_ok=True)
    for size, path in paths.items():
        with open(path, "rb") as f, open(os.path.join(out_dir, "catalog", f"config_{size}.json"), "wb") as o:
            o.write(f.read())
    with open(vocab_path, "rb") as f, open(os.path.join(out_dir, "frontend", "vocab_v2.json"), "wb") as o:
        o.write(f.read())
    with open(vocab_path, encoding="utf-8") as f:
        vocab = json.load(f)
    frontend = Frontend("v2", vocab, None)
    out = []
    for lang in ["da", "fi", "ko", "nl", "sv", "sw", "tr", "hi", "fr", "de", "ru"]:
        n_multi = 0
        for text in v2_texts(lang):
            chunks, _ = frontend(text, lang)
            n_multi += len(chunks) > 1
            out.append({"language": lang, "text": text, "chunks": chunks})
        print(f"v2 {lang}: {len(v2_texts(lang))} sentences, {n_multi} multi-chunk")
    dest = os.path.join(out_dir, "phonemizer", "frontend_v2.json")
    with open(dest, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
        f.write("\n")
    print(f"wrote {len(out)} v2 fixtures to {dest}")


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
    for lang, texts in NEW.items():
        for t in texts[:5]:
            run(lang, t)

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
    write_v2_fixtures(os.path.normpath(os.path.join(os.path.dirname(dest), "..", "..", "..")))


if __name__ == "__main__":
    main()
