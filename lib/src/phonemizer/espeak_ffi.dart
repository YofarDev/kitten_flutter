/// Hand-written `dart:ffi` bindings for the few espeak-ng functions the
/// phonemizer needs, plus [EspeakRuntime], the process-wide guard around
/// espeak-ng's global state.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:logger/logger.dart';

final Logger _log = Logger(printer: SimplePrinter(), level: Level.warning);

/// `ENOUTPUT_MODE_SYNCHRONOUS` of `espeak_ng_InitializeOutput`: synchronous,
/// no audio playback (what phonemizer uses).
const int _outputModeSynchronous = 0x0001;

/// `ENS_OK`, the success status of the `espeak_ng_*` functions.
const int _statusOk = 0;

/// Files espeak-ng cannot start without (the data folder must hold them, not
/// empty).
const List<String> _requiredDataFiles = [
  'phontab',
  'phondata',
  'phonindex',
  'intonations',
];

/// Name of the process-wide environment variable recording which isolate
/// holds espeak-ng (see [EspeakRuntime]).
const String _ownerVariable = 'KITTEN_ESPEAK_OWNER';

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

typedef EspeakInitializePathNative = Void Function(Pointer<Utf8>);
typedef EspeakInitializePathFn = void Function(Pointer<Utf8>);
typedef EspeakNgInitializeNative = Int32 Function(Pointer<Pointer<Void>>);
typedef EspeakNgInitializeFn = int Function(Pointer<Pointer<Void>>);
typedef EspeakInitializeOutputNative = Int32 Function(
    Int32, Int32, Pointer<Utf8>);
typedef EspeakInitializeOutputFn = int Function(int, int, Pointer<Utf8>);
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
      : initializePath = library.lookupFunction<EspeakInitializePathNative,
            EspeakInitializePathFn>('espeak_ng_InitializePath'),
        initialize = library.lookupFunction<EspeakNgInitializeNative,
            EspeakNgInitializeFn>('espeak_ng_Initialize'),
        initializeOutput = library.lookupFunction<EspeakInitializeOutputNative,
            EspeakInitializeOutputFn>('espeak_ng_InitializeOutput'),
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

  /// `espeak_ng_InitializePath`.
  final EspeakInitializePathFn initializePath;

  /// `espeak_ng_Initialize`: loads the data, returns an `espeak_ng_STATUS`.
  final EspeakNgInitializeFn initialize;

  /// `espeak_ng_InitializeOutput`: returns an `espeak_ng_STATUS`.
  final EspeakInitializeOutputFn initializeOutput;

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

typedef _GetenvNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _GetenvFn = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _SetenvNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Int32);
typedef _SetenvFn = int Function(Pointer<Utf8>, Pointer<Utf8>, int);
typedef _PutenvSNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _PutenvSFn = int Function(Pointer<Utf8>, Pointer<Utf8>);

/// Records, in a process-wide environment variable, which isolate holds
/// espeak-ng. Dart statics are per isolate, but espeak-ng's globals are per
/// process, so the in-isolate reference count alone cannot see another
/// isolate using the library.
class _ProcessOwner {
  static final DynamicLibrary? _libc = _openLibc();
  static final _GetenvFn? _getenv = _find(
    () => _libc?.lookupFunction<_GetenvNative, _GetenvFn>('getenv'),
  );
  static final _SetenvFn? _setenv = Platform.isWindows
      ? null
      : _find(
          () => _libc?.lookupFunction<_SetenvNative, _SetenvFn>('setenv'),
        );
  static final _PutenvSFn? _putenvS = !Platform.isWindows
      ? null
      : _find(
          () => _libc?.lookupFunction<_PutenvSNative, _PutenvSFn>('_putenv_s'),
        );

  static DynamicLibrary? _openLibc() {
    try {
      return Platform.isWindows
          ? DynamicLibrary.open('ucrtbase.dll')
          : DynamicLibrary.process();
    } on Object {
      return null;
    }
  }

  static T? _find<T>(T? Function() lookup) {
    try {
      return lookup();
    } on Object {
      return null;
    }
  }

  /// A token identifying the current isolate.
  static String get _me =>
      '${Isolate.current.debugName}:${Isolate.current.controlPort.hashCode}';

  static String? _read() {
    final get = _getenv;
    if (get == null) return null;
    final name = _ownerVariable.toNativeUtf8();
    try {
      final value = get(name);
      if (value == nullptr) return null;
      final text = value.toDartString();
      return text.isEmpty ? null : text;
    } finally {
      malloc.free(name);
    }
  }

  static void _write(String value) {
    final name = _ownerVariable.toNativeUtf8();
    final v = value.toNativeUtf8();
    try {
      if (_setenv != null) {
        _setenv!(name, v, 1);
      } else {
        _putenvS?.call(name, v);
      }
    } finally {
      malloc.free(name);
      malloc.free(v);
    }
  }

  /// Marks this isolate as the holder of espeak-ng.
  ///
  /// Throws [StateError] when another isolate holds it. A different isolate
  /// that is also named `main` is a hot restart of the same app: it takes
  /// over (the old isolate is gone).
  static void claim() {
    final owner = _read();
    final me = _me;
    if (owner != null && owner != me) {
      final bothMain = owner.startsWith('main:') && me.startsWith('main:');
      if (!bothMain) {
        throw StateError(
          'espeak-ng is already in use by another isolate ($owner). '
          'It keeps process-wide state: use it from one isolate per process, '
          'and dispose every EspeakG2P / KittenTTS there first.',
        );
      }
      _log.w('espeak-ng owner changed from $owner to $me (hot restart?)');
    }
    _write(me);
  }

  /// Clears the mark when it is this isolate's.
  static void unclaim() {
    if (_read() == _me) _write('');
  }
}

/// Process-wide espeak-ng instance.
///
/// espeak-ng keeps all its state in globals and is not thread-safe, so the
/// library is initialized once per loaded library and shared by every
/// `EspeakG2P`. One isolate per process may use it at a time: acquiring from
/// a second isolate while the first holds it throws a [StateError]. The selected voice is tracked and re-selected only when a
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
    _checkDataFiles(data);
    final ffi = EspeakFfi.open(libraryPath: libraryPath);
    _ProcessOwner.claim();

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
        _ProcessOwner.unclaim();
        throw StateError(
          'The espeak-ng data path is longer than ${_maxDataPathBytes - 1} '
          'bytes and a shorter link to it cannot be made: $e',
        );
      }
      _log.w('espeak-ng data path too long, using a symlink: $effectivePath');
    }

    final arg = effectivePath.toNativeUtf8();
    // The espeak_ng_* calls report real statuses; `espeak_Initialize` only
    // returns the sample rate, which stays valid after an earlier init even
    // when the data of this one failed to load.
    ffi.initializePath(arg);
    var status = ffi.initialize(nullptr);
    if (status == _statusOk) {
      status = ffi.initializeOutput(_outputModeSynchronous, 0, nullptr);
    }
    if (status != _statusOk) {
      malloc.free(arg);
      linkDir?.deleteSync(recursive: true);
      _ProcessOwner.unclaim();
      throw StateError(
        'espeak-ng failed to initialize (status 0x'
        '${status.toRadixString(16)}, data: $dataPath)',
      );
    }
    final runtime = EspeakRuntime._(ffi, dataPath, arg, linkDir);
    runtime._refCount = 1;
    _instance = runtime;
    return runtime;
  }

  /// Throws when a file espeak-ng needs is missing or empty in [dir].
  static void _checkDataFiles(String dir) {
    for (final name in _requiredDataFiles) {
      final file = File('$dir/$name');
      if (!file.existsSync() || file.lengthSync() == 0) {
        throw StateError(
          'espeak-ng data in "$dir" is incomplete: $name is missing or empty',
        );
      }
    }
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
    _ProcessOwner.unclaim();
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
