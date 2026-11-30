/// Gender of a KittenTTS voice (derived from the voice description).
enum TTSVoiceGender {
  /// A female voice.
  female,

  /// A male voice.
  male,
}

/// A KittenTTS 2 nano voice.
///
/// Each language has its own voice pack (`voices_<lang>.npz`, one
/// `[510, 256]` style matrix per voice). The catalog mirrors the model's
/// `config.json`: 10 English voices, 4 voices each for German, Spanish,
/// Italian, Portuguese, Russian and Hindi, and 3 for French (Juliette,
/// Gabriel, Nicolas).
///
/// Example:
/// ```dart
/// final voice = TTSVoice.find('fr', 'Juliette');
/// print(voice?.description); // Female 1
///
/// for (final v in TTSVoice.forLanguage('fr')) {
///   print('${v.name} (${v.gender.name})');
/// }
///
/// await tts.synthesize('Bonjour !', voice: TTSVoice.juliette.key);
/// ```
///
/// See also:
/// - [forLanguage] to list the voices of a language
/// - [find] to look a voice up by key or name
class TTSVoice {
  /// Key of the voice, also its member name in the `.npz` pack (e.g. `juliette`).
  ///
  /// Pass it as the `voice` argument of `KittenTTS.synthesize`.
  final String key;

  /// Display name (e.g. `Juliette`).
  final String name;

  /// Short description from the model's `config.json`.
  final String description;

  /// Code of the language this voice speaks.
  final String language;

  /// Gender of the voice.
  final TTSVoiceGender gender;

  /// Creates a voice definition.
  const TTSVoice({
    required this.key,
    required this.name,
    required this.description,
    required this.language,
    required this.gender,
  });

  // --- en ---
  /// Eleanor: Somber historian (female).
  static const eleanor = TTSVoice(
    key: 'eleanor',
    name: 'Eleanor',
    description: 'Somber historian (female)',
    language: 'en',
    gender: TTSVoiceGender.female,
  );

  /// Martha: Weathered radio journalist (female).
  static const martha = TTSVoice(
    key: 'martha',
    name: 'Martha',
    description: 'Weathered radio journalist (female)',
    language: 'en',
    gender: TTSVoiceGender.female,
  );

  /// Serena: Gentle yoga instructor (female).
  static const serena = TTSVoice(
    key: 'serena',
    name: 'Serena',
    description: 'Gentle yoga instructor (female)',
    language: 'en',
    gender: TTSVoiceGender.female,
  );

  /// Iris: Hushed museum guide (female).
  static const iris = TTSVoice(
    key: 'iris',
    name: 'Iris',
    description: 'Hushed museum guide (female)',
    language: 'en',
    gender: TTSVoiceGender.female,
  );

  /// Grace: Soothing nurse (female).
  static const grace = TTSVoice(
    key: 'grace',
    name: 'Grace',
    description: 'Soothing nurse (female)',
    language: 'en',
    gender: TTSVoiceGender.female,
  );

  /// Edith: Elderly grandmother soft (female).
  static const edith = TTSVoice(
    key: 'edith',
    name: 'Edith',
    description: 'Elderly grandmother soft (female)',
    language: 'en',
    gender: TTSVoiceGender.female,
  );

  /// Otis: Rumbling blues musician (male).
  static const otis = TTSVoice(
    key: 'otis',
    name: 'Otis',
    description: 'Rumbling blues musician (male)',
    language: 'en',
    gender: TTSVoiceGender.male,
  );

  /// Vincent: Hushed museum guide (male).
  static const vincent = TTSVoice(
    key: 'vincent',
    name: 'Vincent',
    description: 'Hushed museum guide (male)',
    language: 'en',
    gender: TTSVoiceGender.male,
  );

  /// Max: Energetic sports announcer (male).
  static const max = TTSVoice(
    key: 'max',
    name: 'Max',
    description: 'Energetic sports announcer (male)',
    language: 'en',
    gender: TTSVoiceGender.male,
  );

  /// Danny: Cheerful podcast host (male).
  static const danny = TTSVoice(
    key: 'danny',
    name: 'Danny',
    description: 'Cheerful podcast host (male)',
    language: 'en',
    gender: TTSVoiceGender.male,
  );

  // --- de ---
  /// Anna: Female 1.
  static const anna = TTSVoice(
    key: 'anna',
    name: 'Anna',
    description: 'Female 1',
    language: 'de',
    gender: TTSVoiceGender.female,
  );

  /// Mia: Female 2.
  static const mia = TTSVoice(
    key: 'mia',
    name: 'Mia',
    description: 'Female 2',
    language: 'de',
    gender: TTSVoiceGender.female,
  );

  /// Lukas: Male 1.
  static const lukas = TTSVoice(
    key: 'lukas',
    name: 'Lukas',
    description: 'Male 1',
    language: 'de',
    gender: TTSVoiceGender.male,
  );

  /// Paul: Male 2.
  static const paul = TTSVoice(
    key: 'paul',
    name: 'Paul',
    description: 'Male 2',
    language: 'de',
    gender: TTSVoiceGender.male,
  );

  // --- es ---
  /// Sofia: Female 1.
  static const sofia = TTSVoice(
    key: 'sofia',
    name: 'Sofia',
    description: 'Female 1',
    language: 'es',
    gender: TTSVoiceGender.female,
  );

  /// Elena: Female 2.
  static const elena = TTSVoice(
    key: 'elena',
    name: 'Elena',
    description: 'Female 2',
    language: 'es',
    gender: TTSVoiceGender.female,
  );

  /// Pablo: Male 1.
  static const pablo = TTSVoice(
    key: 'pablo',
    name: 'Pablo',
    description: 'Male 1',
    language: 'es',
    gender: TTSVoiceGender.male,
  );

  /// Mateo: Male 2.
  static const mateo = TTSVoice(
    key: 'mateo',
    name: 'Mateo',
    description: 'Male 2',
    language: 'es',
    gender: TTSVoiceGender.male,
  );

  // --- it ---
  /// Francesca: Female 1.
  static const francesca = TTSVoice(
    key: 'francesca',
    name: 'Francesca',
    description: 'Female 1',
    language: 'it',
    gender: TTSVoiceGender.female,
  );

  /// Alessandro: Male 1.
  static const alessandro = TTSVoice(
    key: 'alessandro',
    name: 'Alessandro',
    description: 'Male 1',
    language: 'it',
    gender: TTSVoiceGender.male,
  );

  /// Giorgio: Male 2.
  static const giorgio = TTSVoice(
    key: 'giorgio',
    name: 'Giorgio',
    description: 'Male 2',
    language: 'it',
    gender: TTSVoiceGender.male,
  );

  /// Davide: Male 3.
  static const davide = TTSVoice(
    key: 'davide',
    name: 'Davide',
    description: 'Male 3',
    language: 'it',
    gender: TTSVoiceGender.male,
  );

  // --- pt ---
  /// Juliana: Female 1.
  static const juliana = TTSVoice(
    key: 'juliana',
    name: 'Juliana',
    description: 'Female 1',
    language: 'pt',
    gender: TTSVoiceGender.female,
  );

  /// Larissa: Female 2.
  static const larissa = TTSVoice(
    key: 'larissa',
    name: 'Larissa',
    description: 'Female 2',
    language: 'pt',
    gender: TTSVoiceGender.female,
  );

  /// Gustavo: Male 1.
  static const gustavo = TTSVoice(
    key: 'gustavo',
    name: 'Gustavo',
    description: 'Male 1',
    language: 'pt',
    gender: TTSVoiceGender.male,
  );

  /// Caio: Male 2.
  static const caio = TTSVoice(
    key: 'caio',
    name: 'Caio',
    description: 'Male 2',
    language: 'pt',
    gender: TTSVoiceGender.male,
  );

  // --- ru ---
  /// Olga: Female 1.
  static const olga = TTSVoice(
    key: 'olga',
    name: 'Olga',
    description: 'Female 1',
    language: 'ru',
    gender: TTSVoiceGender.female,
  );

  /// Tatiana: Female 2.
  static const tatiana = TTSVoice(
    key: 'tatiana',
    name: 'Tatiana',
    description: 'Female 2',
    language: 'ru',
    gender: TTSVoiceGender.female,
  );

  /// Sergei: Male 1.
  static const sergei = TTSVoice(
    key: 'sergei',
    name: 'Sergei',
    description: 'Male 1',
    language: 'ru',
    gender: TTSVoiceGender.male,
  );

  /// Alexei: Male 2.
  static const alexei = TTSVoice(
    key: 'alexei',
    name: 'Alexei',
    description: 'Male 2',
    language: 'ru',
    gender: TTSVoiceGender.male,
  );

  // --- hi ---
  /// Priya: Female 1.
  static const priya = TTSVoice(
    key: 'priya',
    name: 'Priya',
    description: 'Female 1',
    language: 'hi',
    gender: TTSVoiceGender.female,
  );

  /// Ananya: Female 2.
  static const ananya = TTSVoice(
    key: 'ananya',
    name: 'Ananya',
    description: 'Female 2',
    language: 'hi',
    gender: TTSVoiceGender.female,
  );

  /// Arjun: Male 1.
  static const arjun = TTSVoice(
    key: 'arjun',
    name: 'Arjun',
    description: 'Male 1',
    language: 'hi',
    gender: TTSVoiceGender.male,
  );

  /// Vikram: Male 2.
  static const vikram = TTSVoice(
    key: 'vikram',
    name: 'Vikram',
    description: 'Male 2',
    language: 'hi',
    gender: TTSVoiceGender.male,
  );

  // --- fr ---
  /// Juliette: Female 1.
  static const juliette = TTSVoice(
    key: 'juliette',
    name: 'Juliette',
    description: 'Female 1',
    language: 'fr',
    gender: TTSVoiceGender.female,
  );

  /// Gabriel: Male 1.
  static const gabriel = TTSVoice(
    key: 'gabriel',
    name: 'Gabriel',
    description: 'Male 1',
    language: 'fr',
    gender: TTSVoiceGender.male,
  );

  /// Nicolas: Male 2.
  static const nicolas = TTSVoice(
    key: 'nicolas',
    name: 'Nicolas',
    description: 'Male 2',
    language: 'fr',
    gender: TTSVoiceGender.male,
  );

  /// All voices, per language code.
  static const Map<String, List<TTSVoice>> all = {
    'en': [
      eleanor,
      martha,
      serena,
      iris,
      grace,
      edith,
      otis,
      vincent,
      max,
      danny
    ],
    'de': [anna, mia, lukas, paul],
    'es': [sofia, elena, pablo, mateo],
    'it': [francesca, alessandro, giorgio, davide],
    'pt': [juliana, larissa, gustavo, caio],
    'ru': [olga, tatiana, sergei, alexei],
    'hi': [priya, ananya, arjun, vikram],
    'fr': [juliette, gabriel, nicolas],
  };

  /// The voices of [language], or an empty list for an unknown language.
  static List<TTSVoice> forLanguage(String language) =>
      all[language] ?? const [];

  /// The default voice of [language] (its first one), or `null`.
  static TTSVoice? defaultFor(String language) {
    final voices = forLanguage(language);
    return voices.isEmpty ? null : voices.first;
  }

  /// Finds a voice by key, name or description (case-insensitive).
  ///
  /// When [language] is `null` all languages are searched, English first.
  /// Returns `null` when nothing matches.
  static TTSVoice? find(String? language, String query) {
    final want = query.toLowerCase();
    final voices = language != null
        ? forLanguage(language)
        : [for (final list in all.values) ...list];
    for (final v in voices) {
      if (v.key == want ||
          v.name.toLowerCase() == want ||
          v.description.toLowerCase() == want) {
        return v;
      }
    }
    return null;
  }

  @override
  String toString() => key;
}
