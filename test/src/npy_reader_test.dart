import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitten_tts_flutter/src/npy_reader.dart';

/// Builds a v1 `.npy` buffer (C order, little endian).
Uint8List makeNpy(List<double> values, List<int> shape,
    {String descr = '<f4', int version = 1, bool fortran = false}) {
  final shapeText =
      shape.length == 1 ? '(${shape.first},)' : '(${shape.join(', ')})';
  var header =
      "{'descr': '$descr', 'fortran_order': ${fortran ? 'True' : 'False'}, 'shape': $shapeText, }";
  final prefixLen = version == 1 ? 10 : 12;
  // pad so that prefix + header + '\n' is a multiple of 64
  final total = prefixLen + header.length + 1;
  header += ' ' * ((64 - total % 64) % 64) + '\n';
  final itemSize = descr.endsWith('f8') ? 8 : 4;
  final out = BytesBuilder();
  out.add([0x93, 0x4e, 0x55, 0x4d, 0x50, 0x59, version, 0]);
  final len = ByteData(version == 1 ? 2 : 4);
  if (version == 1) {
    len.setUint16(0, header.length, Endian.little);
  } else {
    len.setUint32(0, header.length, Endian.little);
  }
  out.add(len.buffer.asUint8List());
  out.add(latin1.encode(header));
  final data = ByteData(values.length * itemSize);
  for (var i = 0; i < values.length; i++) {
    if (itemSize == 4) {
      data.setFloat32(i * 4, values[i], Endian.little);
    } else {
      data.setFloat64(i * 8, values[i], Endian.little);
    }
  }
  out.add(data.buffer.asUint8List());
  return out.toBytes();
}

void main() {
  group('parseNpy', () {
    test('reads a float32 matrix', () {
      final npy = parseNpy(makeNpy([1, 2, 3, 4, 5, 6], [2, 3]));
      expect(npy.shape, [2, 3]);
      expect(npy.data, [1, 2, 3, 4, 5, 6]);
      expect(npy.rowLength, 3);
      expect(npy.row(1), [4, 5, 6]);
    });

    test('reads a 1-D array', () {
      final npy = parseNpy(makeNpy([0.5, -1.5], [2]));
      expect(npy.shape, [2]);
      expect(npy.data, [0.5, -1.5]);
    });

    test('reads a version 2 header', () {
      final npy = parseNpy(makeNpy([7, 8], [1, 2], version: 2));
      expect(npy.row(0), [7, 8]);
    });

    test('converts float64 to float32', () {
      final npy = parseNpy(makeNpy([0.25, 2.5], [2], descr: '<f8'));
      expect(npy.data, [0.25, 2.5]);
    });

    test('rejects other dtypes, fortran order, bad magic and truncation', () {
      expect(() => parseNpy(makeNpy([1], [1], descr: '<i4')),
          throwsFormatException);
      expect(() => parseNpy(makeNpy([1, 2], [1, 2], fortran: true)),
          throwsFormatException);
      expect(() => parseNpy(Uint8List.fromList(List.filled(32, 7))),
          throwsFormatException);
      final good = makeNpy([1, 2, 3, 4], [2, 2]);
      expect(() => parseNpy(good.sublist(0, good.length - 4)),
          throwsFormatException);
    });

    test('handles an unaligned view', () {
      final npy = makeNpy([9, 8, 7], [3]);
      final shifted = Uint8List(npy.length + 1)
        ..setRange(1, npy.length + 1, npy);
      expect(parseNpy(Uint8List.sublistView(shifted, 1)).data, [9, 8, 7]);
    });
  });

  group('parseNpz', () {
    test('reads members and strips the .npy extension', () {
      final archive = Archive()
        ..addFile(
            ArchiveFile.bytes('juliette.npy', makeNpy([1, 2, 3, 4], [2, 2])))
        ..addFile(ArchiveFile.bytes('gabriel.npy', makeNpy([5, 6], [1, 2])))
        ..addFile(ArchiveFile.bytes('readme.txt', utf8.encode('ignored')));
      final bytes = Uint8List.fromList(ZipEncoder().encode(archive));
      final arrays = parseNpz(bytes);
      expect(arrays.keys.toSet(), {'juliette', 'gabriel'});
      expect(arrays['juliette']!.shape, [2, 2]);
      expect(arrays['gabriel']!.data, [5, 6]);
    });
  });
}
