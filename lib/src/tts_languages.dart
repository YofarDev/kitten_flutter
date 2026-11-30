/// Languages supported by KittenTTS 2 nano.
///
/// The nano family ships **one model per language** (8 languages). Each
/// language knows its espeak-ng voice code (used for text-to-phoneme
/// conversion, kittenml's `ESPEAK_VOICE` map) and the file names of its
/// ONNX model and voice pack in the `KittenML/kitten-tts-2-nano` repository.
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
/// for (final lang in TTSLanguage.all) {
///   print('${lang.code}: ${lang.nativeName}');
/// }
/// ```
///
/// See also:
/// - [TTSTestStrings] for sample text in each language
class TTSLanguage {
  /// ISO 639-1 code (`en`, `fr`, ...). Also the suffix of the model files.
  final String code;

  /// English name of the language.
  final String name;

  /// Name of the language in itself.
  final String nativeName;

  /// espeak-ng voice used to phonemize this language.
  final String espeakVoice;

  /// Creates a language definition.
  const TTSLanguage({
    required this.code,
    required this.name,
    required this.nativeName,
    required this.espeakVoice,
  });

  /// File name of the int8 ONNX model, e.g. `kitten_tts_2_nano_fr.onnx`.
  String get modelFile => 'kitten_tts_2_nano_$code.onnx';

  /// File name of the voice pack, e.g. `voices_fr.npz`.
  String get voicesFile => 'voices_$code.npz';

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

  /// The 8 languages of KittenTTS 2 nano.
  static const all = [
    english,
    german,
    spanish,
    italian,
    portuguese,
    russian,
    hindi,
    french,
  ];

  /// The default language (`en`, as in the model's `config.json`).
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
  };

  /// A two-sentence sample for [langCode] (falls back to English).
  static String forLanguage(String langCode) =>
      _strings[langCode] ?? _strings['en']!;

  /// A one-sentence sample for [langCode] (falls back to English).
  static String shortForLanguage(String langCode) =>
      _shortStrings[langCode] ?? _shortStrings['en']!;
}
