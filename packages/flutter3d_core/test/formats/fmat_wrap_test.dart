/// A `.fmat` texture slot reads back every wrap word it writes.
///
///     dart test test/formats/fmat_wrap_test.dart
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:test/test.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

void main() {
  test('every wrap word a slot is written with is read back as itself', () {
    // Mutation: drop 'clampToBorder' from `_wrap` in fmat.dart — the writer
    // says clampToBorder, the reader falls through to repeat, and a decal
    // that was clamped to its border tiles across the surface after a save.
    for (final word in <String>[
      'clampToEdge',
      'mirroredRepeat',
      'clampToBorder',
    ]) {
      final first = readFmat(
        _bytes(
          '{"fmat": 1, "textures": {"albedo": '
          '{"path": "a.png", "wrapS": "$word", "wrapT": "$word"}}}',
        ),
      );
      final again = readFmat(_bytes(writeFmat(first)));
      final written =
          (json.decode(writeFmat(again)) as Map<String, Object?>)['textures']!
              as Map<String, Object?>;
      expect(written['albedo'], <String, Object?>{
        'path': 'a.png',
        'wrapS': word,
        'wrapT': word,
      }, reason: word);
    }
  });
}
