/// Languages supported by the KittenTTS 2 models (16 in total).
///
/// pico and nano speak 8 of them (`en de es it pt ru hi fr`), mini all 16
/// (it adds `da fi ja ko nl sv sw tr`); see [TTSModel.languages]. Each
/// language knows its espeak-ng voice code (used for text-to-phoneme
/// conversion, kittenml's `ESPEAK_VOICE` map). Japanese has none: kittenml
/// converts it with misaki, which this plugin does not port, so Japanese needs
/// a custom [TTSPhonemizer] or ready-made phonemes
/// ([KittenTTS.synthesizeFromPhonemes]).
///
/// Note: kittenml uses misaki/CMUdict for English; this plugin routes English
/// through espeak-ng `en-us` like the other languages (a documented deviation).
///
/// Example:
/// ```dart
/// final lang = TTSLanguage.fromCode('fr');
/// print(lang.name);        // 'French'
/// print(lang.nativeName);  // 'Français'
/// print(lang.espeakVoice); // 'fr-fr'
///
/// for (final lang in TTSModel.mini.languages) {
///   print('${lang.code}: ${lang.nativeName}');
/// }
/// ```
///
/// See also:
/// - [TTSModel.languages] for the languages of one model
/// - [TTSTestStrings] for sample text in each language
class TTSLanguage {
  /// ISO 639-1 code (`en`, `fr`, ...). Also the suffix of the voice packs.
  final String code;

  /// English name of the language.
  final String name;

  /// Name of the language in itself.
  final String nativeName;

  /// espeak-ng voice used to phonemize this language, or `null` when the
  /// language cannot be phonemized with espeak-ng (Japanese).
  final String? espeakVoice;

  /// Creates a language definition.
  const TTSLanguage({
    required this.code,
    required this.name,
    required this.nativeName,
    required this.espeakVoice,
  });

  /// English. Code: `en`, espeak voice `en-us`.
  static const english = TTSLanguage(
      code: 'en', name: 'English', nativeName: 'English', espeakVoice: 'en-us');

  /// German. Code: `de`, espeak voice `de`.
  static const german = TTSLanguage(
      code: 'de', name: 'German', nativeName: 'Deutsch', espeakVoice: 'de');

  /// Spanish. Code: `es`, espeak voice `es`.
  static const spanish = TTSLanguage(
      code: 'es', name: 'Spanish', nativeName: 'Español', espeakVoice: 'es');

  /// Italian. Code: `it`, espeak voice `it`.
  static const italian = TTSLanguage(
      code: 'it', name: 'Italian', nativeName: 'Italiano', espeakVoice: 'it');

  /// Portuguese (Brazilian). Code: `pt`, espeak voice `pt-br`.
  static const portuguese = TTSLanguage(
      code: 'pt',
      name: 'Portuguese',
      nativeName: 'Português',
      espeakVoice: 'pt-br');

  /// Russian. Code: `ru`, espeak voice `ru`.
  static const russian = TTSLanguage(
      code: 'ru', name: 'Russian', nativeName: 'Русский', espeakVoice: 'ru');

  /// Hindi. Code: `hi`, espeak voice `hi`.
  static const hindi = TTSLanguage(
      code: 'hi', name: 'Hindi', nativeName: 'हिन्दी', espeakVoice: 'hi');

  /// French. Code: `fr`, espeak voice `fr-fr`.
  static const french = TTSLanguage(
      code: 'fr', name: 'French', nativeName: 'Français', espeakVoice: 'fr-fr');

  /// Danish. Code: `da`, espeak voice `da`.
  static const danish = TTSLanguage(
      code: 'da', name: 'Danish', nativeName: 'Dansk', espeakVoice: 'da');

  /// Finnish. Code: `fi`, espeak voice `fi`.
  static const finnish = TTSLanguage(
      code: 'fi', name: 'Finnish', nativeName: 'Suomi', espeakVoice: 'fi');

  /// Japanese. Code: `ja`, no espeak voice: needs a custom [TTSPhonemizer]
  /// or ready-made phonemes.
  static const japanese = TTSLanguage(
      code: 'ja', name: 'Japanese', nativeName: '日本語', espeakVoice: null);

  /// Korean. Code: `ko`, espeak voice `ko`.
  static const korean = TTSLanguage(
      code: 'ko', name: 'Korean', nativeName: '한국어', espeakVoice: 'ko');

  /// Dutch. Code: `nl`, espeak voice `nl`.
  static const dutch = TTSLanguage(
      code: 'nl', name: 'Dutch', nativeName: 'Nederlands', espeakVoice: 'nl');

  /// Swedish. Code: `sv`, espeak voice `sv`.
  static const swedish = TTSLanguage(
      code: 'sv', name: 'Swedish', nativeName: 'Svenska', espeakVoice: 'sv');

  /// Swahili. Code: `sw`, espeak voice `sw`.
  static const swahili = TTSLanguage(
      code: 'sw', name: 'Swahili', nativeName: 'Kiswahili', espeakVoice: 'sw');

  /// Turkish. Code: `tr`, espeak voice `tr`.
  static const turkish = TTSLanguage(
      code: 'tr', name: 'Turkish', nativeName: 'Türkçe', espeakVoice: 'tr');

  /// The 16 languages of KittenTTS 2 (mini speaks all of them, pico and nano
  /// the first 8).
  static const all = [
    english,
    german,
    spanish,
    italian,
    portuguese,
    russian,
    hindi,
    french,
    danish,
    finnish,
    japanese,
    korean,
    dutch,
    swedish,
    swahili,
    turkish,
  ];

  /// The default language (`en`, as in the models' `config.json`).
  static const defaultLanguage = english;

  /// Returns the language for [code], or `null` when unsupported.
  static TTSLanguage? tryFromCode(String code) {
    for (final lang in all) {
      if (lang.code == code) return lang;
    }
    return null;
  }

  /// Returns the language for [code].
  ///
  /// Throws an [ArgumentError] when [code] is not one of [all].
  static TTSLanguage fromCode(String code) {
    final lang = tryFromCode(code);
    if (lang == null) {
      throw ArgumentError.value(
        code,
        'code',
        'Unsupported language. Supported: ${all.map((l) => l.code).join(', ')}',
      );
    }
    return lang;
  }

  @override
  String toString() => code;
}

/// Sample sentences per language, handy to test synthesis.
///
/// Example:
/// ```dart
/// final text = TTSTestStrings.forLanguage('fr');
/// final result = await tts.synthesize(text);
/// ```
class TTSTestStrings {
  static const Map<String, String> _strings = {
    'en':
        'Hello, this is a test of the KittenTTS text-to-speech system. The quick brown fox jumps over the lazy dog.',
    'de':
        'Hallo, dies ist ein Test des KittenTTS Sprachsynthese-Systems. Der schnelle braune Fuchs springt über den faulen Hund.',
    'es':
        'Hola, esta es una prueba del sistema de síntesis de voz KittenTTS. El rápido zorro marrón salta sobre el perro perezoso.',
    'it':
        'Ciao, questo è un test del sistema di sintesi vocale KittenTTS. La rapida volpe marrone salta sopra il cane pigro.',
    'pt':
        'Olá, este é um teste do sistema de síntese de voz KittenTTS. A rápida raposa marrom salta sobre o cachorro preguiçoso.',
    'ru':
        'Здравствуйте, это тест системы синтеза речи KittenTTS. Быстрая коричневая лиса перепрыгивает через ленивую собаку.',
    'hi':
        'नमस्ते, यह कीटनटीटीएस टेक्स्ट-टू-स्पीच प्रणाली का परीक्षण है। तेज़ भूरी लोमड़ी आलसी कुत्ते के ऊपर से कूदती है।',
    'fr':
        'Bonjour, ceci est un test du système de synthèse vocale KittenTTS. Le rapide renard brun saute par-dessus le chien paresseux.',
    'da':
        'Hej, dette er en test af KittenTTS tale-syntesesystemet. Den hurtige brune ræv hopper over den dovne hund.',
    'fi':
        'Hei, tämä on testi KittenTTS-puhesynteesijärjestelmästä. Nopea ruskea kettu hyppää laiskan koiran yli.',
    'ja': 'こんにちは、これはKittenTTS音声合成システムのテストです。素早い茶色の狐がのろまな犬を飛び越えます。',
    'ko': '안녕하세요, 이것은 KittenTTS 음성 합성 시스템의 테스트입니다. 빠른 갈색 여우가 게으른 개를 뛰어넘습니다.',
    'nl':
        'Hallo, dit is een test van het KittenTTS spraaksynthesesysteem. De snelle bruine vos springt over de luie hond.',
    'sv':
        'Hej, det här är ett test av KittenTTS talsyntessystem. Den snabba bruna räven hoppar över den lata hunden.',
    'sw':
        'Habari, huu ni jaribio la mfumo wa usanisi wa usemi wa KittenTTS. Mbweha mwepesi wa kahawia anaruka juu ya mbwa mvivu.',
    'tr':
        'Merhaba, bu KittenTTS konuşma sentezi sisteminin bir testidir. Hızlı kahverengi tilki tembel köpeğin üzerinden atlar.',
  };

  static const Map<String, String> _shortStrings = {
    'en': 'Hello, this is a test.',
    'de': 'Hallo, dies ist ein Test.',
    'es': 'Hola, esta es una prueba.',
    'it': 'Ciao, questo è un test.',
    'pt': 'Olá, este é um teste.',
    'ru': 'Здравствуйте, это тест.',
    'hi': 'नमस्ते, यह एक परीक्षण है।',
    'fr': 'Bonjour, ceci est un test.',
    'da': 'Hej, dette er en test.',
    'fi': 'Hei, tämä on testi.',
    'ja': 'こんにちは、これはテストです。',
    'ko': '안녕하세요, 이것은 테스트입니다.',
    'nl': 'Hallo, dit is een test.',
    'sv': 'Hej, det här är ett test.',
    'sw': 'Habari, huu ni jaribio.',
    'tr': 'Merhaba, bu bir testtir.',
  };

  /// IPA for "konnichiwa, kyou wa ii tenki desu ne" (hello, the weather is
  /// nice today): Japanese has no espeak-ng voice, so this is the sample to
  /// speak with `KittenTTS.synthesizeFromPhonemes`.
  static const String japanesePhonemes = 'konnitɕiwa, kʲoːwa iitenki desɯ ne.';

  /// A two-sentence sample for [langCode] (falls back to English).
  static String forLanguage(String langCode) =>
      _strings[langCode] ?? _strings['en']!;

  /// A one-sentence sample for [langCode] (falls back to English).
  static String shortForLanguage(String langCode) =>
      _shortStrings[langCode] ?? _shortStrings['en']!;
}
