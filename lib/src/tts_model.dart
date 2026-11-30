import 'tts_languages.dart';
import 'tts_model_catalog.g.dart';
import 'tts_voices.dart';

/// Size of a KittenTTS 2 model family.
///
/// - [pico]: smallest (about 8 MB per language at int8), one model per language
/// - [nano]: about 17 MB per language at int8, one model per language
/// - [mini]: one multilingual model (83 MB at int8) for all 16 languages
enum TTSModelSize {
  /// The smallest family (8 languages, one ONNX model per language).
  pico,

  /// The default family (8 languages, one ONNX model per language).
  nano,

  /// The largest family (16 languages, a single multilingual ONNX model).
  mini,
}

/// Weight precision of a model file.
enum TTSPrecision {
  /// int8 weights, the default. Runs on every ONNX Runtime version.
  int8,

  /// int4 weights, about half the size of int8. The files are ONNX opset 21,
  /// which needs ONNX Runtime 1.20 or newer.
  int4,
}

/// One downloadable model variant: a [size] at a [precision].
///
/// A `TTSModel` is const, comparable and can be used as a map key. Everything
/// else the plugin knows about a variant (languages, file names, download
/// sizes, voices) comes from a catalog generated from the pinned Hugging Face
/// repositories (`scripts/gen_model_catalog.py`).
///
/// Example:
/// ```dart
/// const model = TTSModel(TTSModelSize.mini, TTSPrecision.int4);
/// print(model.languages.length);          // 16
/// print(model.downloadBytes('fr'));       // bytes to fetch for French
/// print(model.defaultVoice('fr').name);   // Camille
///
/// final tts = KittenTTS(model: model);
/// ```
///
/// See also:
/// - [KittenTTS] to run a model
/// - [TTSVoice] for the voices of a model
class TTSModel {
  /// Creates the variant [size] at [precision] (int8 by default).
  const TTSModel(this.size, [this.precision = TTSPrecision.int8]);

  /// The model family.
  final TTSModelSize size;

  /// The weight precision.
  final TTSPrecision precision;

  /// pico at int8.
  static const pico = TTSModel(TTSModelSize.pico);

  /// nano at int8 (the default of [KittenTTS]).
  static const nano = TTSModel(TTSModelSize.nano);

  /// mini at int8.
  static const mini = TTSModel(TTSModelSize.mini);

  /// The six size and precision combinations.
  static const all = [
    TTSModel(TTSModelSize.pico),
    TTSModel(TTSModelSize.pico, TTSPrecision.int4),
    TTSModel(TTSModelSize.nano),
    TTSModel(TTSModelSize.nano, TTSPrecision.int4),
    TTSModel(TTSModelSize.mini),
    TTSModel(TTSModelSize.mini, TTSPrecision.int4),
  ];

  CatalogModel get _catalog => modelCatalog[size.name]!;

  CatalogLanguage _entry(String language) {
    final entry = _catalog.languages[language];
    if (entry == null) {
      throw ArgumentError.value(
        language,
        'language',
        '${size.name} does not speak "$language". Languages: '
            '${_catalog.languages.keys.join(', ')}',
      );
    }
    return entry;
  }

  /// Hugging Face repository of this size, e.g. `KittenML/kitten-tts-2-mini`.
  String get repoId => 'KittenML/kitten-tts-2-${size.name}';

  /// Commit of [repoId] the plugin is built against. Files are fetched from
  /// this exact revision, never `main`.
  String get revision => _catalog.revision;

  /// Name of the cache folder of this size (shared by int8 and int4):
  /// `kitten-tts-2-<size>_<first 8 chars of the revision>`.
  String get cacheDirName =>
      'kitten-tts-2-${size.name}_${revision.substring(0, 8)}';

  /// Phonemizer version of the model: `v1` (pico, nano) or `v2` (mini).
  String get phonemizerVersion => _catalog.phonemizer;

  /// Whether one ONNX file serves every language (mini). pico and nano have
  /// one ONNX file per language.
  bool get isMultilingual => size == TTSModelSize.mini;

  /// Output sample rate in Hz.
  int get sampleRate => _catalog.sampleRate;

  /// The languages this model speaks.
  List<TTSLanguage> get languages => [
        for (final l in TTSLanguage.all)
          if (_catalog.languages.containsKey(l.code)) l,
      ];

  /// Whether this model speaks [language] (a code such as `fr`).
  bool supportsLanguage(String language) =>
      _catalog.languages.containsKey(language);

  /// File name of the ONNX model for [language] at this [precision], e.g.
  /// `kitten_tts_2_nano_fr_int4.onnx`.
  ///
  /// Throws an [ArgumentError] when the model does not speak [language].
  String modelFile(String language) {
    final entry = _entry(language);
    return precision == TTSPrecision.int8 ? entry.int8File : entry.int4File;
  }

  /// File name of the voice pack of [language], e.g. `voices_fr.npz`.
  ///
  /// Throws an [ArgumentError] when the model does not speak [language].
  String voicesFile(String language) => _entry(language).voicesFile;

  /// Names of every file needed to run [language]: `config.json`,
  /// `vocab.json`, the ONNX model and the voice pack.
  List<String> filesFor(String language) => [
        'config.json',
        'vocab.json',
        modelFile(language),
        voicesFile(language),
      ];

  /// Size in bytes of one catalog file, or `null` when unknown.
  int? fileBytes(String file) => _catalog.files[file]?.size;

  /// Expected SHA-256 (lowercase hex) of one catalog file, or `null`.
  String? fileSha256(String file) => _catalog.files[file]?.sha256;

  /// Bytes to download to run [language] from an empty cache.
  ///
  /// With [includeShared] `false` the files shared between languages are left
  /// out: `config.json`, `vocab.json` and, for mini, the single ONNX model.
  /// That is what each additional language costs once one is installed.
  ///
  /// Example:
  /// ```dart
  /// final mb = TTSModel.nano.downloadBytes('fr') / 1e6; // about 19
  /// ```
  int downloadBytes(String language, {bool includeShared = true}) {
    var total = 0;
    for (final f in filesFor(language)) {
      final shared = f == 'config.json' ||
          f == 'vocab.json' ||
          (isMultilingual && f == modelFile(language));
      if (shared && !includeShared) continue;
      total += fileBytes(f) ?? 0;
    }
    return total;
  }

  /// The voices of [language] in `config.json` order (the first one is the
  /// default). Voice lists differ between models.
  ///
  /// Throws an [ArgumentError] when the model does not speak [language].
  List<TTSVoice> voices(String language) => [
        for (final v in _entry(language).voices)
          TTSVoice(
            key: v.key,
            name: v.name,
            description: v.description,
            language: language,
            gender: TTSVoiceGender.fromName(v.gender),
            size: size,
          ),
      ];

  /// The default voice of [language]: its first voice, as kittenml does.
  TTSVoice defaultVoice(String language) => voices(language).first;

  /// Whether text in [language] can be phonemized by the plugin itself
  /// (espeak-ng). `false` for Japanese, which needs a custom [TTSPhonemizer]
  /// or ready-made phonemes.
  bool supportsText(String language) =>
      supportsLanguage(language) &&
      TTSLanguage.tryFromCode(language)?.espeakVoice != null;

  @override
  bool operator ==(Object other) =>
      other is TTSModel && other.size == size && other.precision == precision;

  @override
  int get hashCode => Object.hash(size, precision);

  @override
  String toString() => '${size.name}/${precision.name}';
}
