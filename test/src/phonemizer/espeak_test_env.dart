import 'dart:io';

/// Where the phonemizer tests find espeak-ng.
///
/// `KITTEN_ESPEAK_LIB` / `KITTEN_ESPEAK_DATA` override the paths; otherwise
/// the library and data shipped by Python's `espeakng_loader` (the exact
/// espeak-ng 1.52.0 kittenml uses) are tried.
class EspeakTestEnv {
  EspeakTestEnv._(this.libraryPath, this.dataPath);

  /// Path of the espeak-ng shared library.
  final String libraryPath;

  /// Path of the espeak-ng data directory.
  final String dataPath;

  static const String _loader = '/Users/yofardev/development/Projects/Agents/'
      'tts/.venv/lib/python3.12/site-packages/espeakng_loader';

  /// Resolves the environment, or `null` when espeak-ng cannot be found.
  static EspeakTestEnv? resolve() {
    final env = Platform.environment;
    final lib =
        env['KITTEN_ESPEAK_LIB'] ?? '$_loader/libespeak-ng.1.52.0.dylib';
    final data = env['KITTEN_ESPEAK_DATA'] ?? '$_loader/espeak-ng-data';
    if (File(lib).existsSync() && File('$data/phontab').existsSync()) {
      return EspeakTestEnv._(lib, data);
    }
    return null;
  }

  /// Skip message to use when [resolve] returned `null`.
  static const String skipMessage =
      'espeak-ng not found: set KITTEN_ESPEAK_LIB and KITTEN_ESPEAK_DATA '
      '(or install Python espeakng_loader at the default path).';
}
