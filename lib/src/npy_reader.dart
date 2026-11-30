import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// A float32 array read from a NumPy `.npy` file.
///
/// Example:
/// ```dart
/// final voices = parseNpz(File('voices_fr.npz').readAsBytesSync());
/// final juliette = voices['juliette']!; // shape [510, 256]
/// final row = juliette.row(42);         // Float32List(256)
/// ```
///
/// See also:
/// - [parseNpy] for a single `.npy` buffer
/// - [parseNpz] for a zip of arrays (the voice packs)
class NpyArray {
  /// Dimensions, e.g. `[510, 256]` for a voice pack.
  final List<int> shape;

  /// Elements in C (row-major) order.
  final Float32List data;

  /// Creates an array. [data] must hold `shape.reduce(*)` elements.
  NpyArray(this.shape, this.data);

  /// Number of elements per index of the first dimension.
  int get rowLength => shape.length < 2 ? 1 : data.length ~/ shape.first;

  /// Returns row [index] (first dimension) as a copy.
  Float32List row(int index) {
    final len = rowLength;
    return Float32List.fromList(data.sublist(index * len, (index + 1) * len));
  }
}

const List<int> _magic = [0x93, 0x4e, 0x55, 0x4d, 0x50, 0x59]; // \x93NUMPY

/// Parses one `.npy` buffer holding a C-ordered `<f4` (or `<f8`) array.
///
/// Throws a [FormatException] for any other layout.
NpyArray parseNpy(Uint8List bytes) {
  if (bytes.length < 10) {
    throw const FormatException('npy: file too short');
  }
  for (var i = 0; i < _magic.length; i++) {
    if (bytes[i] != _magic[i]) {
      throw const FormatException('npy: bad magic string');
    }
  }
  final major = bytes[6];
  final view = ByteData.sublistView(bytes);
  late final int headerLen;
  late final int headerStart;
  if (major == 1) {
    headerLen = view.getUint16(8, Endian.little);
    headerStart = 10;
  } else if (major == 2 || major == 3) {
    headerLen = view.getUint32(8, Endian.little);
    headerStart = 12;
  } else {
    throw FormatException('npy: unsupported version $major');
  }
  final dataStart = headerStart + headerLen;
  if (dataStart > bytes.length) {
    throw const FormatException('npy: truncated header');
  }
  final header = latin1.decode(bytes.sublist(headerStart, dataStart));

  final descr = RegExp(r"'descr'\s*:\s*'([^']+)'").firstMatch(header)?.group(1);
  final fortran = RegExp(r"'fortran_order'\s*:\s*(True|False)")
      .firstMatch(header)
      ?.group(1);
  final shapeText =
      RegExp(r"'shape'\s*:\s*\(([^)]*)\)").firstMatch(header)?.group(1);
  if (descr == null || fortran == null || shapeText == null) {
    throw FormatException('npy: cannot parse header: $header');
  }
  if (fortran == 'True') {
    throw const FormatException('npy: fortran_order arrays are not supported');
  }
  final shape = shapeText
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .map(int.parse)
      .toList();
  final count = shape.fold<int>(1, (a, b) => a * b);

  final payload = bytes.sublist(dataStart); // copy: guarantees alignment
  final pview = ByteData.sublistView(payload);
  final Float32List data;
  switch (descr) {
    case '<f4':
    case '=f4':
      if (payload.length < count * 4) {
        throw const FormatException('npy: truncated data');
      }
      data = Float32List(count);
      for (var i = 0; i < count; i++) {
        data[i] = pview.getFloat32(i * 4, Endian.little);
      }
    case '<f8':
    case '=f8':
      if (payload.length < count * 8) {
        throw const FormatException('npy: truncated data');
      }
      data = Float32List(count);
      for (var i = 0; i < count; i++) {
        data[i] = pview.getFloat64(i * 8, Endian.little);
      }
    default:
      throw FormatException('npy: unsupported dtype $descr (need <f4 or <f8)');
  }
  return NpyArray(shape, data);
}

/// Parses an `.npz` (zip of `.npy`) buffer into `{member name: array}`.
///
/// The `.npy` extension is stripped from the names, so a KittenTTS voice pack
/// yields keys such as `juliette`, `gabriel` and `nicolas`.
Map<String, NpyArray> parseNpz(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  final arrays = <String, NpyArray>{};
  for (final file in archive) {
    if (!file.isFile || !file.name.endsWith('.npy')) continue;
    final name = file.name.substring(0, file.name.length - 4);
    arrays[name] = parseNpy(Uint8List.fromList(file.content));
  }
  return arrays;
}
