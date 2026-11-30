import 'tts_model.dart';

/// Gender of a KittenTTS voice (derived from the voice description).
enum TTSVoiceGender {
  /// A female voice.
  female,

  /// A male voice.
  male,

  /// The description does not say.
  unknown;

  /// Parses `female`, `male` (any case); anything else is [unknown].
  static TTSVoiceGender fromName(String name) => switch (name.toLowerCase()) {
        'female' => female,
        'male' => male,
        _ => unknown,
      };

  /// Gender named by a voice [description] such as `Somber historian
  /// (female)` or `Male 2`.
  static TTSVoiceGender fromDescription(String description) {
    final d = description.toLowerCase();
    if (d.contains('female')) return female;
    if (d.contains('male')) return male;
    return unknown;
  }
}

/// A KittenTTS 2 voice of one model and language.
///
/// Each language has its own voice pack (`voices_<lang>.npz`, one
/// `[510, 256]` style matrix per voice). The voice lists differ per model (for
/// example French is Amelie/Lea/Theo/Baptiste in pico, Juliette/Gabriel/Nicolas
/// in nano and eight voices in mini), so voices are read from the generated
/// catalog through [TTSModel.voices], never hard-coded.
///
/// Example:
/// ```dart
/// for (final v in TTSModel.nano.voices('fr')) {
///   print('${v.name} (${v.gender.name}): ${v.description}');
/// }
///
/// final voice = TTSVoice.find(TTSModel.nano, 'Juliette', language: 'fr');
/// await tts.synthesize('Bonjour !', voice: voice?.key);
/// ```
///
/// See also:
/// - [TTSModel.voices] to list the voices of a language
/// - [find] to look a voice up by key, name or description
class TTSVoice {
  /// Creates a voice definition.
  const TTSVoice({
    required this.key,
    required this.name,
    required this.description,
    required this.language,
    required this.gender,
    required this.size,
  });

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

  /// Gender of the voice, parsed from [description].
  final TTSVoiceGender gender;

  /// The model size this voice belongs to.
  final TTSModelSize size;

  /// Finds a voice of [model] by key, name or description (case-insensitive),
  /// the same rules as kittenml's `resolve_voice`.
  ///
  /// With [language] only that language is searched. Without it all the
  /// languages of the model are, and a name several languages share resolves
  /// to the English voice when there is one.
  ///
  /// Returns `null` when nothing matches.
  ///
  /// Example:
  /// ```dart
  /// TTSVoice.find(TTSModel.nano, 'gabriel', language: 'fr'); // Gabriel
  /// TTSVoice.find(TTSModel.nano, 'Anna');                    // German Anna
  /// ```
  ///
  /// Throws an [ArgumentError] when the query is ambiguous: several voices
  /// match and none of them can be preferred; pass [language].
  static TTSVoice? find(TTSModel model, String query, {String? language}) {
    final want = query.toLowerCase();
    final languages = language != null
        ? [language]
        : [for (final l in model.languages) l.code];
    final hits = <TTSVoice>[];
    for (final code in languages) {
      for (final v in model.voices(code)) {
        if (v.key.toLowerCase() == want ||
            v.name.toLowerCase() == want ||
            v.description.toLowerCase() == want) {
          hits.add(v);
        }
      }
    }
    if (hits.isEmpty) return null;
    if (hits.length == 1) return hits.first;
    if (language == null) {
      for (final h in hits) {
        if (h.language == 'en') return h;
      }
    }
    throw ArgumentError.value(
      query,
      'query',
      'Ambiguous voice: matches '
          '${hits.map((h) => '${h.language}/${h.key}').join(', ')}. '
          'Pass a language.',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TTSVoice &&
      other.size == size &&
      other.language == language &&
      other.key == key;

  @override
  int get hashCode => Object.hash(size, language, key);

  @override
  String toString() => key;
}
