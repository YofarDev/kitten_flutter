import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_flutter/src/tts_languages.dart';
import 'package:kitten_flutter/src/tts_model.dart';
import 'package:kitten_flutter/src/tts_model_catalog.g.dart';
import 'package:kitten_flutter/src/tts_voices.dart';

Map<String, dynamic> _config(String size) => jsonDecode(
      File('test/fixtures/catalog/config_$size.json').readAsStringSync(),
    ) as Map<String, dynamic>;

void main() {
  group('TTSModel', () {
    test('const, comparable and usable as a map key', () {
      expect(TTSModel.nano, const TTSModel(TTSModelSize.nano));
      expect(
          TTSModel.nano.hashCode, const TTSModel(TTSModelSize.nano).hashCode);
      expect(TTSModel.nano,
          isNot(const TTSModel(TTSModelSize.nano, TTSPrecision.int4)));
      final map = <TTSModel, int>{TTSModel.mini: 1};
      map[const TTSModel(TTSModelSize.mini)] = 2;
      expect(map, {TTSModel.mini: 2});
      expect(TTSModel.nano.toString(), 'nano/int8');
    });

    test('all is the six combinations', () {
      expect(TTSModel.all.length, 6);
      expect(TTSModel.all.toSet().length, 6);
      expect(
          TTSModel.all.map((m) => m.size).toSet(), TTSModelSize.values.toSet());
    });

    test('pinned revisions, repos and phonemizer versions', () {
      expect(
          TTSModel.pico.revision, 'a5632deac7d92f6178db814d933eba746a97f2dc');
      expect(
          TTSModel.nano.revision, '0843ae614780b04e4260c91b601e374c4b81250d');
      expect(
          TTSModel.mini.revision, '8e89ae2a718ee4bb893c67d67657e520e6112faf');
      expect(TTSModel.mini.repoId, 'KittenML/kitten-tts-2-mini');
      expect([
        for (final m in [TTSModel.pico, TTSModel.nano, TTSModel.mini])
          m.phonemizerVersion
      ], [
        'v1',
        'v1',
        'v2'
      ]);
      expect([
        for (final m in [TTSModel.pico, TTSModel.nano, TTSModel.mini])
          m.isMultilingual
      ], [
        false,
        false,
        true
      ]);
      expect(TTSModel.nano.cacheDirName, 'kitten-tts-2-nano_0843ae61');
      expect(const TTSModel(TTSModelSize.nano, TTSPrecision.int4).cacheDirName,
          TTSModel.nano.cacheDirName);
    });

    test('file names', () {
      expect(TTSModel.nano.modelFile('fr'), 'kitten_tts_2_nano_fr.onnx');
      expect(
          const TTSModel(TTSModelSize.nano, TTSPrecision.int4).modelFile('fr'),
          'kitten_tts_2_nano_fr_int4.onnx');
      expect(TTSModel.pico.modelFile('hi'), 'kitten_tts_2_pico_hi.onnx');
      expect(TTSModel.mini.modelFile('ko'), 'kitten_tts_2_mini.onnx');
      expect(
          const TTSModel(TTSModelSize.mini, TTSPrecision.int4).modelFile('ko'),
          'kitten_tts_2_mini_int4.onnx');
      expect(TTSModel.mini.voicesFile('ko'), 'voices_ko.npz');
      expect(TTSModel.nano.filesFor('fr'), [
        'config.json',
        'vocab.json',
        'kitten_tts_2_nano_fr.onnx',
        'voices_fr.npz',
      ]);
    });

    test('a language the model does not speak throws', () {
      expect(() => TTSModel.nano.modelFile('ko'), throwsArgumentError);
      expect(() => TTSModel.nano.voices('ja'), throwsArgumentError);
      expect(TTSModel.nano.supportsLanguage('ko'), isFalse);
      expect(TTSModel.mini.supportsLanguage('ko'), isTrue);
    });

    test('supportsText is false only for Japanese', () {
      for (final l in TTSModel.mini.languages) {
        expect(TTSModel.mini.supportsText(l.code), l.code != 'ja',
            reason: l.code);
      }
      expect(TTSModel.nano.supportsText('ja'), isFalse);
    });
  });

  group('generated catalog', () {
    for (final model in TTSModel.all) {
      test(
          '${model.size.name}/${model.precision.name}: every language has '
          'files, sizes, sha256 and voices', () {
        expect(model.languages, isNotEmpty);
        for (final lang in model.languages) {
          final code = lang.code;
          for (final file in model.filesFor(code)) {
            expect(model.fileBytes(file), greaterThan(0),
                reason: '$code $file');
            expect(model.fileSha256(file), matches(RegExp(r'^[0-9a-f]{64}$')),
                reason: '$code $file');
          }
          final voices = model.voices(code);
          expect(voices, isNotEmpty, reason: code);
          expect(model.defaultVoice(code), voices.first);
          expect(
              voices.every((v) => v.language == code && v.size == model.size),
              isTrue);
          expect(model.downloadBytes(code), greaterThan(0));
        }
      });
    }

    for (final size in TTSModelSize.values) {
      test('${size.name}: matches the pinned config.json', () {
        final model = TTSModel(size);
        final config = _config(size.name);
        final languages = config['languages'] as Map<String, dynamic>;
        final voices = config['voices'] as Map<String, dynamic>;
        expect(
            model.languages.map((l) => l.code).toSet(), languages.keys.toSet());
        expect(model.phonemizerVersion, config['phonemizer']);
        expect(model.sampleRate, config['sample_rate']);
        for (final code in languages.keys) {
          final entry = languages[code] as Map<String, dynamic>;
          expect(model.modelFile(code), entry['model_files']['int8']);
          expect(TTSModel(size, TTSPrecision.int4).modelFile(code),
              entry['model_files']['int4']);
          expect(model.voicesFile(code), entry['voices']);
          final expected = (voices[code] as List).cast<Map<String, dynamic>>();
          final actual = model.voices(code);
          expect(actual.map((v) => v.key), expected.map((v) => v['key']));
          expect(actual.map((v) => v.name), expected.map((v) => v['name']));
          expect(actual.map((v) => v.description),
              expected.map((v) => v['description']));
        }
        // config.json itself is part of the catalog and has the pinned hash.
        expect(
            model.fileBytes('config.json'),
            File('test/fixtures/catalog/config_${size.name}.json')
                .lengthSync());
      });
    }

    test('voice lists differ per model (French)', () {
      expect(TTSModel.pico.voices('fr').map((v) => v.name),
          ['Amelie', 'Lea', 'Theo', 'Baptiste']);
      expect(TTSModel.nano.voices('fr').map((v) => v.name),
          ['Juliette', 'Gabriel', 'Nicolas']);
      expect(TTSModel.mini.voices('fr').length, 8);
      expect(TTSModel.mini.defaultVoice('fr').key, 'camille');
      expect(TTSModel.mini.voices('de').map((v) => v.key), contains('eleanor'),
          reason: 'mini offers English voices in other languages');
    });

    test('gender is parsed from the description', () {
      expect(
          TTSModel.nano.voices('en').firstWhere((v) => v.key == 'otis').gender,
          TTSVoiceGender.male);
      expect(TTSModel.nano.voices('en').first.gender, TTSVoiceGender.female);
      expect(TTSModel.nano.voices('fr').map((v) => v.gender),
          [TTSVoiceGender.female, TTSVoiceGender.male, TTSVoiceGender.male]);
      expect(TTSVoiceGender.fromDescription('Female 3'), TTSVoiceGender.female);
      expect(
          TTSVoiceGender.fromDescription('Narrator'), TTSVoiceGender.unknown);
    });

    test('download sizes: shared files are left out on request', () {
      final nano = TTSModel.nano;
      final all = nano.downloadBytes('fr');
      final own = nano.downloadBytes('fr', includeShared: false);
      expect(all - own,
          nano.fileBytes('config.json')! + nano.fileBytes('vocab.json')!);
      const mini = TTSModel.mini;
      expect(
          mini.downloadBytes('fr') -
              mini.downloadBytes('fr', includeShared: false),
          mini.fileBytes('config.json')! +
              mini.fileBytes('vocab.json')! +
              mini.fileBytes('kitten_tts_2_mini.onnx')!);
      // int4 is about half the size of int8
      const int4 = TTSModel(TTSModelSize.mini, TTSPrecision.int4);
      expect(int4.downloadBytes('fr'), lessThan(mini.downloadBytes('fr')));
      expect(nano.downloadBytes('fr') / 1e6, closeTo(19.0, 0.5));
    });

    test('catalog files include only known file kinds', () {
      for (final entry in modelCatalog.entries) {
        for (final f in entry.value.files.keys) {
          expect(
              f,
              matches(RegExp(
                  r'^(config\.json|vocab\.json|.+\.onnx|voices_[a-z]+\.npz)$')));
        }
      }
    });
  });

  group('TTSVoice.find', () {
    test('matches key, name and description, case-insensitively', () {
      final nano = TTSModel.nano;
      expect(TTSVoice.find(nano, 'JULIETTE', language: 'fr')?.key, 'juliette');
      expect(TTSVoice.find(nano, 'Gabriel', language: 'fr')?.key, 'gabriel');
      expect(
          TTSVoice.find(nano, 'somber historian (FEMALE)', language: 'en')?.key,
          'eleanor');
      expect(TTSVoice.find(nano, 'Anna')?.language, 'de');
      expect(TTSVoice.find(nano, 'anna', language: 'fr'), isNull);
    });

    test('a name several languages share prefers English, else is ambiguous',
        () {
      // mini has English voices in German too: 'eleanor' is in en and de ...
      final eleanor = TTSVoice.find(TTSModel.mini, 'eleanor');
      expect(eleanor?.language, 'en');
      // 'Female 1' exists in several non-English languages and not in English.
      expect(
          () => TTSVoice.find(TTSModel.nano, 'Female 1'), throwsArgumentError);
      expect(TTSVoice.find(TTSModel.nano, 'Female 1', language: 'fr')?.key,
          'juliette');
    });

    test('toString is the key, equality is by model size, language and key',
        () {
      final a = TTSModel.nano.voices('fr').first;
      expect(a.toString(), 'juliette');
      expect(a, TTSModel.nano.voices('fr').first);
      expect(a, isNot(TTSModel.pico.voices('fr').first));
    });
  });

  test('catalog language list equals TTSLanguage codes', () {
    for (final entry in modelCatalog.entries) {
      for (final code in entry.value.languages.keys) {
        expect(TTSLanguage.tryFromCode(code), isNotNull, reason: code);
      }
    }
  });
}
