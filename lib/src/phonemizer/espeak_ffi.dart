/// Hand-written `dart:ffi` bindings for the few espeak-ng functions the
/// phonemizer needs, plus [EspeakRuntime], the process-wide guard around
/// espeak-ng's global state.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:logger/logger.dart';

final Logger _log = Logger(printer: SimplePrinter(), level: Level.warning);

/// `espeak_Initialize` output mode: synchronous, no audio (what phonemizer
/// uses).
const int _audioOutputSynchronous = 0x02;

/// `espeakINITIALIZE_DONT_EXIT`: report init errors instead of calling
/// `exit(1)`.
const int _initializeDontExit = 0x8000;

/// `espeak_TextToPhonemes` text mode: UTF-8 input.
const int _textModeUtf8 = 1;

/// The tie character espeak-ng places inside multi-letter phoneme names.
const int _tieCodePoint = 0x0361;

/// `phonemes_mode` phonemizer passes when a tie is requested:
/// `0x02 | 0x01 << 7 | ord('͡') << 8` — IPA names, tie U+0361 within
/// multi-letter phonemes, no separator between phonemes.
const int espeakIpaTieMode = 0x02 | (0x01 << 7) | (_tieCodePoint << 8);

/// espeak-ng keeps the data path in a `char[160]` buffer (non-Windows
/// default) and silently falls back to its built-in path when longer.
const int _maxDataPathBytes = 160;

/// Initial fields of `espeak_VOICE` (only these are read).
final class EspeakVoiceStruct extends Struct {
  /// `const char *name`.
  external Pointer<Utf8> name;

  /// `const char *languages`: priority byte, then NUL separated codes.
  external Pointer<Utf8> languages;

  /// `const char *identifier`.
  external Pointer<Utf8> identifier;
}

typedef EspeakInitializeNative = Int32 Function(
    Int32, Int32, Pointer<Utf8>, Int32);
typedef EspeakInitializeFn = int Function(int, int, Pointer<Utf8>, int);
typedef EspeakSetVoiceByNameNative = Int32 Function(Pointer<Utf8>);
typedef EspeakSetVoiceByNameFn = int Function(Pointer<Utf8>);
typedef EspeakTextToPhonemesNative = Pointer<Utf8> Function(
  Pointer<Pointer<Void>>,
  Int32,
  Int32,
);
typedef EspeakTextToPhonemesFn = Pointer<Utf8> Function(
  Pointer<Pointer<Void>>,
  int,
  int,
);
typedef EspeakTerminateNative = Int32 Function();
typedef EspeakTerminateFn = int Function();
typedef EspeakInfoNative = Pointer<Utf8> Function(Pointer<Pointer<Utf8>>);
typedef EspeakInfoFn = Pointer<Utf8> Function(Pointer<Pointer<Utf8>>);
typedef EspeakListVoicesNative = Pointer<Pointer<EspeakVoiceStruct>> Function(
  Pointer<Void>,
);
typedef EspeakListVoicesFn = Pointer<Pointer<EspeakVoiceStruct>> Function(
  Pointer<Void>,
);

/// Raw espeak-ng entry points bound from a [DynamicLibrary].
class EspeakFfi {
  /// Binds the espeak-ng functions found in [library].
  EspeakFfi(this.library, this.libraryId)
      : initialize =
            library.lookupFunction<EspeakInitializeNative, EspeakInitializeFn>(
                'espeak_Initialize'),
        setVoiceByName = library
            .lookupFunction<EspeakSetVoiceByNameNative, EspeakSetVoiceByNameFn>(
          'espeak_SetVoiceByName',
        ),
        textToPhonemes = library
            .lookupFunction<EspeakTextToPhonemesNative, EspeakTextToPhonemesFn>(
          'espeak_TextToPhonemes',
        ),
        terminate =
            library.lookupFunction<EspeakTerminateNative, EspeakTerminateFn>(
                'espeak_Terminate'),
        info = library
            .lookupFunction<EspeakInfoNative, EspeakInfoFn>('espeak_Info'),
        listVoices =
            library.lookupFunction<EspeakListVoicesNative, EspeakListVoicesFn>(
                'espeak_ListVoices');

  /// The loaded library.
  final DynamicLibrary library;

  /// Identifier of the library (path or name it was opened with).
  final String libraryId;

  /// `espeak_Initialize`.
  final EspeakInitializeFn initialize;

  /// `espeak_SetVoiceByName`.
  final EspeakSetVoiceByNameFn setVoiceByName;

  /// `espeak_TextToPhonemes`.
  final EspeakTextToPhonemesFn textToPhonemes;

  /// `espeak_Terminate`.
  final EspeakTerminateFn terminate;

  /// `espeak_Info`.
  final EspeakInfoFn info;

  /// `espeak_ListVoices`.
  final EspeakListVoicesFn listVoices;

  /// Opens espeak-ng for the current platform.
  ///
  /// [libraryPath] overrides the platform default (used by tests and by apps
  /// that ship the library elsewhere).
  static EspeakFfi open({String? libraryPath}) {
    if (libraryPath != null) {
      return EspeakFfi(DynamicLibrary.open(libraryPath), libraryPath);
    }
    if (Platform.isIOS) {
      // The static library is linked into the app binary.
      return EspeakFfi(DynamicLibrary.process(), 'process');
    }
    final candidates = <String>[
      if (Platform.isMacOS) ...[
        '@rpath/libespeak-ng.dylib',
        '${File(Platform.resolvedExecutable).parent.parent.path}'
            '/Frameworks/libespeak-ng.dylib',
        'libespeak-ng.dylib',
      ],
      if (Platform.isLinux) ...['libespeak-ng.so.1', 'libespeak-ng.so'],
      if (Platform.isAndroid) 'libespeak-ng.so',
      if (Platform.isWindows) 'libespeak-ng.dll',
    ];
    Object? lastError;
    for (final name in candidates) {
      try {
        return EspeakFfi(DynamicLibrary.open(name), name);
      } on Object catch (e) {
        lastError = e;
      }
    }
    throw UnsupportedError(
      'Could not load the espeak-ng library on ${Platform.operatingSystem} '
      '(tried $candidates): $lastError',
    );
  }
}

/// Process-wide espeak-ng instance.
///
/// espeak-ng keeps all its state in globals and is not thread-safe, so the
/// library is initialized once per loaded library and shared by every
/// `EspeakG2P`. The selected voice is tracked and re-selected only when a
/// different voice is requested, so two G2P objects with different voices can
/// coexist (each call re-selects its own voice first).
class EspeakRuntime {
  EspeakRuntime._(this._ffi, this.dataPath, this._dataArg, this._linkDir);

  static EspeakRuntime? _instance;

  final EspeakFfi _ffi;

  /// The data directory espeak-ng was initialized with.
  final String dataPath;

  // Native copy of the data path argument, kept alive for espeak-ng.
  final Pointer<Utf8> _dataArg;

  // Temporary directory holding a short symlink to the data, if one was
  // needed.
  final Directory? _linkDir;

  int _refCount = 0;
  String? _currentVoice;
  Map<String, String>? _voiceIds;

  /// The library identifier the runtime is bound to.
  String get libraryId => _ffi.libraryId;

  /// Acquires the shared runtime, initializing espeak-ng if needed.
  ///
  /// Every successful [acquire] must be paired with a [release].
  ///
  /// Throws [StateError] if espeak-ng is already running with a different
  /// library or data folder, and [ArgumentError] / [StateError] when the data
  /// folder is invalid or espeak-ng fails to initialize.
  static EspeakRuntime acquire({
    required String dataPath,
    String? libraryPath,
  }) {
    final existing = _instance;
    if (existing != null) {
      final sameData = _normalize(existing.dataPath) == _normalize(dataPath);
      final sameLib = libraryPath == null || libraryPath == existing.libraryId;
      if (!sameData || !sameLib) {
        throw StateError(
          'espeak-ng is already initialized with data '
          '"${existing.dataPath}" and library "${existing.libraryId}"; '
          'dispose every EspeakG2P before using other paths.',
        );
      }
      existing._refCount++;
      return existing;
    }

    final data = _resolveDataDir(dataPath);
    final ffi = EspeakFfi.open(libraryPath: libraryPath);

    Directory? linkDir;
    var effectivePath = data;
    if (_utf8Length(data) >= _maxDataPathBytes) {
      // espeak-ng would silently ignore a path this long: expose the data
      // through a shorter symlink instead (as phonemizer does).
      try {
        linkDir = Directory.systemTemp.createTempSync('esp');
        Link('${linkDir.path}/espeak-ng-data').createSync(data);
        effectivePath = linkDir.path;
      } on FileSystemException catch (e) {
        linkDir?.deleteSync(recursive: true);
        throw StateError(
          'The espeak-ng data path is longer than ${_maxDataPathBytes - 1} '
          'bytes and a shorter link to it cannot be made: $e',
        );
      }
      _log.w('espeak-ng data path too long, using a symlink: $effectivePath');
    }

    final arg = effectivePath.toNativeUtf8();
    final rate = ffi.initialize(
      _audioOutputSynchronous,
      0,
      arg,
      _initializeDontExit,
    );
    if (rate <= 0) {
      malloc.free(arg);
      linkDir?.deleteSync(recursive: true);
      throw StateError('espeak_Initialize failed (data: $dataPath)');
    }
    final runtime = EspeakRuntime._(ffi, dataPath, arg, linkDir);
    runtime._refCount = 1;
    _instance = runtime;
    return runtime;
  }

  static String _normalize(String p) =>
      p.endsWith('/') && p.length > 1 ? p.substring(0, p.length - 1) : p;

  static int _utf8Length(String s) => const Utf8Encoder().convert(s).length;

  /// The directory espeak-ng wants: [dataPath] itself when it holds
  /// `phontab`, else its `espeak-ng-data` child.
  static String _resolveDataDir(String dataPath) {
    if (File('$dataPath/phontab').existsSync()) {
      return dataPath;
    }
    if (File('$dataPath/espeak-ng-data/phontab').existsSync()) {
      return '$dataPath/espeak-ng-data';
    }
    throw ArgumentError.value(
      dataPath,
      'dataPath',
      'no espeak-ng data found (missing phontab)',
    );
  }

  /// Releases one reference; the last one terminates espeak-ng.
  void release() {
    _refCount--;
    if (_refCount > 0) {
      return;
    }
    _ffi.terminate();
    malloc.free(_dataArg);
    _linkDir?.deleteSync(recursive: true);
    if (identical(_instance, this)) {
      _instance = null;
    }
  }

  /// `language code -> voice identifier`, built like phonemizer's
  /// `EspeakWrapper.set_voice`: the first voice listed for a code wins and
  /// mbrola (`mb/`) voices are skipped.
  Map<String, String> get _voices {
    final cached = _voiceIds;
    if (cached != null) {
      return cached;
    }
    final result = <String, String>{};
    final list = _ffi.listVoices(nullptr);
    for (var i = 0; list[i] != nullptr; i++) {
      final voice = list[i].ref;
      final identifier = voice.identifier.toDartString();
      if (identifier.replaceAll(r'\', '/').startsWith('mb/')) {
        continue;
      }
      // `languages` is a priority byte followed by the first language code.
      final raw = voice.languages.cast<Uint8>();
      final bytes = <int>[];
      for (var j = 1; raw[j] != 0; j++) {
        bytes.add(raw[j]);
      }
      final language = String.fromCharCodes(bytes);
      result.putIfAbsent(language, () => identifier);
    }
    return _voiceIds = result;
  }

  /// Selects [voice] (a language code such as `fr-fr`), if not already
  /// selected.
  ///
  /// Throws [ArgumentError] when espeak-ng has no such voice.
  void selectVoice(String voice) {
    if (_currentVoice == voice) {
      return;
    }
    final identifier = _voices[voice] ?? _voices[voice.toLowerCase()];
    if (identifier == null) {
      throw ArgumentError.value(voice, 'voice', 'invalid espeak-ng voice code');
    }
    final name = identifier.toNativeUtf8();
    try {
      if (_ffi.setVoiceByName(name) != 0) {
        throw StateError('failed to load espeak-ng voice "$voice"');
      }
    } finally {
      malloc.free(name);
    }
    _currentVoice = voice;
  }

  /// Equivalent of phonemizer's `EspeakWrapper.text_to_phonemes(text, tie)`:
  /// IPA phonemes with U+0361 ties, clauses joined with a space.
  ///
  /// The voice must have been selected with [selectVoice].
  String textToPhonemes(String text) {
    final bytes = const Utf8Encoder().convert(text);
    final buffer = malloc<Uint8>(bytes.length + 1);
    final cursor = malloc<Pointer<Void>>();
    try {
      buffer.asTypedList(bytes.length + 1)
        ..setAll(0, bytes)
        ..[bytes.length] = 0;
      cursor.value = buffer.cast();
      final result = <String>[];
      while (cursor.value != nullptr) {
        final before = cursor.value.address;
        final out =
            _ffi.textToPhonemes(cursor, _textModeUtf8, espeakIpaTieMode);
        if (out != nullptr) {
          final phonemes = out.toDartString();
          if (phonemes.isNotEmpty) {
            result.add(phonemes);
          }
        }
        if (cursor.value.address == before) {
          // espeak-ng made no progress (decode error): avoid looping forever
          break;
        }
      }
      return result.join(' ');
    } finally {
      malloc.free(cursor);
      malloc.free(buffer);
    }
  }

  /// espeak-ng version string, e.g. `1.52.0`.
  String get version {
    final path = malloc<Pointer<Utf8>>();
    try {
      return _ffi.info(path).toDartString().split(' ').first;
    } finally {
      malloc.free(path);
    }
  }
}
