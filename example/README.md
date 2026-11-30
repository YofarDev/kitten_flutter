# kitten_flutter example

Demo of every feature of the `kitten_flutter` plugin:

- **Model**: size (pico, nano, mini) and precision (int8, int4), with the download size of the selected language. Switching model disposes the old engine and creates a new one.
- **Language**: chips for the languages of the model, a check badge once downloaded; Japanese is marked "phoneme input" (Speak then uses the phoneme field).
- **Voice**: chips with a gender icon and the description as tooltip; **Mix** blends a second voice with a ratio slider.
- **Speed** and **gap** sliders; **Advanced**: fade (ms), trim silence, max phonemes per chunk, streaming playback (plays chunks as they are ready), ONNX threads and execution provider (CPU, XNNPACK, Core ML on Apple, NNAPI on Android).
- **Phonemes**: "Show phonemes" fills an editable IPA field, "Speak phonemes" uses `synthesizeFromPhonemes`.
- **Download all languages** of the model (with progress) and **Delete cache** of the model (shows the MB freed).
- A stats line: synthesis time, audio length, real-time factor, chunks, model and precision.

Models are downloaded on first use (about 19 MB for nano French, 87 MB for mini).

Code: `lib/demo_controller.dart` (state, a `ChangeNotifier`), `lib/demo_page.dart`, `lib/widgets/`.

## Run

```bash
cd example
flutter pub get
flutter run -d macos     # or an iOS simulator/device, or an Android device/emulator
```

On iOS a debug `.app` launched outside `flutter run` shows a blank screen (normal Flutter debug-mode behaviour): use `flutter run`, or a profile/release build.

## Integration tests

```bash
# macOS: every size and precision in French, mini in all its languages
flutter test integration_test/synthesis_test.dart -d macos

# iOS simulator / Android emulator: pico int4 fr, mini int8 ko, nano int8 fr
flutter test integration_test/mobile_subset_test.dart -d <device id>
```

They write WAV files in `<application support>/samples` (the path is logged as `SAMPLES_DIR`).
