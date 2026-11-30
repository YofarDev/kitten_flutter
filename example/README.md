# kitten_flutter example

Demo app for the `kitten_flutter` plugin: pick a language and a voice, adjust the speed, type some text and press Synthesize. The model of the selected language is downloaded on first use (about 19 MB for French) and the synthesis time is shown.

## Run

```bash
cd example
flutter pub get
flutter run -d macos     # or an iOS simulator/device, or an Android device/emulator
```

Notes:

- The first run of a language needs network access (Hugging Face).
- On iOS, use `flutter run` or a profile/release build: a debug `.app` launched outside `flutter run` shows a blank screen.
- Requirements: iOS 16.0+, macOS 14.0+, Android minSdk 24.
- Integration test: `flutter test integration_test -d <device>`.
- License reminder: this plugin bundles espeak-ng (GPL-3.0-or-later). See the top-level README.
