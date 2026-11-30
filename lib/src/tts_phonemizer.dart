/// A custom text-to-phoneme converter for one language.
///
/// When set for a language (see the `phonemizers` argument of [KittenTTS]) it
/// replaces espeak-ng for that language. Its output still goes through the
/// model's FOLD table (v1 or v2), the vocabulary filter and the 350-phoneme
/// chunking, exactly like espeak-ng output. This is how an app gets Japanese
/// text (kittenml uses misaki there, which the plugin does not port) or a
/// better English grapheme-to-phoneme step.
///
/// The returned string must be IPA written with the symbols of the model's
/// `vocab.json`; anything outside the vocabulary is dropped.
///
/// Example:
/// ```dart
/// class MyJapanesePhonemizer implements TTSPhonemizer {
///   @override
///   Future<String> phonemize(String text, String language) async {
///     return await myJapaneseG2P(text); // e.g. 'konnitɕiwa.'
///   }
/// }
///
/// final tts = KittenTTS(
///   model: TTSModel.mini,
///   phonemizers: {'ja': MyJapanesePhonemizer()},
/// );
/// await tts.initialize(language: 'ja');
/// await tts.synthesize('こんにちは。', language: 'ja');
/// ```
///
/// See also:
/// - [KittenTTS.synthesizeFromPhonemes] to speak phonemes you already have
abstract interface class TTSPhonemizer {
  /// Converts [text] written in [language] (a code such as `ja`) to IPA.
  Future<String> phonemize(String text, String language);
}
