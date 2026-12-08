// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_prefixes_dart_math

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter3d_hub/src/sha256.dart';
import 'package:test/test.dart';

Uint8List _ascii(String text) => Uint8List.fromList(ascii.encode(text));

void main() {
  test('the standard vectors', () {
    expect(
      sha256Hex(Uint8List(0)),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    );
    expect(
      sha256Hex(_ascii('abc')),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
    expect(
      sha256Hex(
        _ascii('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'),
      ),
      '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
    );
  });

  test('agrees with a second implementation at every block boundary', () {
    final random = Random(7);
    for (final length in <int>[
      1, 55, 56, 57, 63, 64, 65, 119, 120, 127, 128, 129, 1000, 70000, //
    ]) {
      final bytes = Uint8List.fromList(
        List<int>.generate(length, (_) => random.nextInt(256)),
      );
      expect(
        sha256Hex(bytes),
        crypto.sha256.convert(bytes).toString(),
        reason: '$length bytes',
      );
    }
  });

  test('reads a view into a larger buffer as the view alone', () {
    final buffer = Uint8List.fromList(List<int>.generate(300, (i) => i % 251));
    final view = Uint8List.sublistView(buffer, 17, 217);
    expect(sha256Hex(view), crypto.sha256.convert(view).toString());
  });
}
