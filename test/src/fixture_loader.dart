import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Loads golden fixtures written by scripts/make_fixtures.py.
Map<String, dynamic> loadFixture(String name) {
  final file = File('test/fixtures/frontend/$name');
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

/// Decodes a base64 float32 array.
Float32List decodeFloat32(String b64) =>
    Uint8List.fromList(base64Decode(b64)).buffer.asFloat32List();
