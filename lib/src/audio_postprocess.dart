/// Pure audio post-processing of KittenTTS 2 nano (kittenml
/// `KittenTTS2Tiny._chunk` / `generate`).
library;

import 'dart:typed_data';

/// Python's `round()` (round half to even) for a non-negative double.
int _roundHalfEven(double x) {
  final floor = x.floorToDouble();
  final diff = x - floor;
  if (diff > 0.5) return floor.toInt() + 1;
  if (diff < 0.5) return floor.toInt();
  return floor.toInt().isEven ? floor.toInt() : floor.toInt() + 1;
}

/// Turns the raw ONNX outputs of one chunk into its final samples.
///
/// - clip to [-1, 1]
/// - `spf = max(1, round(len / sum(durations)))` samples per duration frame
/// - the first chunk ([keepStart]) keeps its leading pause, later ones cut
///   `max(0, durations.first - 1) * spf` leading samples
/// - the end token's frames are cut: `max(0, durations.last - 1) * spf`
/// - ~5 ms linear fades (`min(120, len ~/ 8)` samples) in and out
///
/// With [trim] `false` the silence is kept (only clipping and fades apply).
/// [maxFadeSamples] is the fade length cap (120 samples is 5 ms at 24 kHz,
/// kittenml's value); `0` disables the fades.
///
/// Example:
/// ```dart
/// final w = postprocessChunk(rawWave, rawDurations, keepStart: i == 0);
/// ```
Float32List postprocessChunk(
  Float32List wav,
  List<int> durations, {
  required bool keepStart,
  bool trim = true,
  int maxFadeSamples = 120,
}) {
  var w = Float32List(wav.length);
  for (var i = 0; i < wav.length; i++) {
    final v = wav[i];
    // NaN / infinite samples become silence instead of poisoning the output.
    w[i] = !v.isFinite ? 0 : (v < -1 ? -1 : (v > 1 ? 1 : v));
  }
  if (durations.isEmpty) return w;

  var total = 0;
  for (final d in durations) {
    total += d;
  }
  final ratio = w.length / (total < 1 ? 1 : total);
  final rounded = _roundHalfEven(ratio);
  final spf = rounded < 1 ? 1 : rounded;
  final first = durations.first - 1;
  final last = durations.last - 1;
  final lead = !trim || keepStart ? 0 : (first > 0 ? first : 0) * spf;
  final trail = !trim ? 0 : (last > 0 ? last : 0) * spf;
  if (lead + trail + spf < w.length) {
    w = Float32List.fromList(w.sublist(lead, w.length - trail));
  }
  return _fade(w, maxFadeSamples);
}

/// Linear fade in and out over `min(maxFade, len ~/ 8)` samples, in place.
Float32List _fade(Float32List w, int maxFade) {
  final f = w.length ~/ 8 < maxFade ? w.length ~/ 8 : maxFade;
  if (f > 0) {
    final step = f > 1 ? 1.0 / (f - 1) : 0.0;
    for (var i = 0; i < f; i++) {
      final fadeIn = f > 1 ? (i == f - 1 ? 1.0 : i * step) : 0.0;
      final fadeOut = f > 1 ? (i == f - 1 ? 0.0 : 1.0 - i * step) : 1.0;
      w[i] = w[i] * fadeIn;
      final j = w.length - f + i;
      w[j] = w[j] * fadeOut;
    }
  }
  return w;
}

/// Number of silent samples between two chunks (`int(gap * sampleRate)`).
int gapSampleCount(double gapSeconds, int sampleRate) {
  final n = (gapSeconds * sampleRate).toInt();
  return n < 0 ? 0 : n;
}

/// Concatenates post-processed [chunks] with [gapSamples] zeros between them
/// (none after the last one).
Float32List joinChunks(List<Float32List> chunks, int gapSamples) {
  if (chunks.isEmpty) return Float32List(0);
  var length = gapSamples * (chunks.length - 1);
  for (final c in chunks) {
    length += c.length;
  }
  final out = Float32List(length);
  var offset = 0;
  for (var i = 0; i < chunks.length; i++) {
    out.setRange(offset, offset + chunks[i].length, chunks[i]);
    offset += chunks[i].length;
    if (i < chunks.length - 1) offset += gapSamples;
  }
  return out;
}
