/// `encodeTurntable` and `unpremultiplied`: the half of `ModelStudio` that
/// needs no device — `dart test test/render_model_test.dart`.
///
/// The pictures themselves are drawn and checked in
/// `packages/flutter3d_cpu/test/render_model_test.dart`, for the reason
/// `render_project_test.dart` gives: a real picture needs a real backend,
/// and this package may not depend on one.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart' show decodeImagePure;
import 'package:flutter3d_model_core/flutter3d_model_core.dart';
import 'package:test/test.dart';

/// The chunk types of [png], in order, with each chunk's data.
List<(String, Uint8List)> chunksOf(Uint8List png) {
  final view = ByteData.sublistView(png);
  final chunks = <(String, Uint8List)>[];
  var at = 8;
  while (at + 8 <= png.length) {
    final length = view.getUint32(at);
    chunks.add((
      String.fromCharCodes(png, at + 4, at + 8),
      Uint8List.sublistView(png, at + 8, at + 8 + length),
    ));
    at += 12 + length;
  }
  return chunks;
}

Uint8List solid(int r, int g, int b, int a, {int pixels = 4}) =>
    Uint8List.fromList(<int>[
      for (var i = 0; i < pixels; i++) ...<int>[r, g, b, a],
    ]);

void main() {
  test('a turntable is one animated PNG with a frame control per frame', () {
    // Mutation: write every frame as IDAT, or leave out acTL, and a browser
    // shows a still (or a broken image) instead of the turn.
    final png = encodeTurntable(
      <Uint8List>[solid(255, 0, 0, 255), solid(0, 255, 0, 255)],
      width: 2,
      height: 2,
      frameTime: const Duration(milliseconds: 50),
    );
    final types = <String>[for (final (t, _) in chunksOf(png)) t];
    expect(types.first, 'IHDR');
    expect(types[1], 'acTL');
    expect(types.where((t) => t == 'fcTL'), hasLength(2));
    expect(types, contains('IDAT'));
    expect(types, contains('fdAT'));
    expect(types.last, 'IEND');
    expect(
      types.indexOf('IDAT'),
      lessThan(types.lastIndexOf('fcTL')),
      reason: 'the first frame is the default image, ahead of the second',
    );

    final actl = chunksOf(png)[1].$2;
    expect(ByteData.sublistView(actl).getUint32(0), 2, reason: 'two frames');
    expect(ByteData.sublistView(actl).getUint32(4), 0, reason: 'loops');
    final fctl = chunksOf(png).firstWhere((c) => c.$1 == 'fcTL').$2;
    final control = ByteData.sublistView(fctl);
    expect(control.getUint16(20), 50, reason: 'delay numerator');
    expect(control.getUint16(22), 1000, reason: 'delay denominator');
    expect(fctl[25], 0, reason: 'each frame replaces the last whole');
  });

  test('and a reader that knows no animation reads its first frame', () async {
    // Mutation: put the second frame's data in IDAT, and the still a plain
    // reader shows is the wrong side of the product.
    final png = encodeTurntable(
      <Uint8List>[solid(10, 20, 30, 255), solid(200, 100, 50, 255)],
      width: 2,
      height: 2,
    );
    final still = await decodeImagePure(png);
    expect(still.width, 2);
    expect(still.pixels.sublist(0, 4), <int>[10, 20, 30, 255]);
  });

  test('the sequence numbers run unbroken across fcTL and fdAT', () {
    // Mutation: number fdAT from its own counter, and a strict decoder
    // refuses the file.
    final png = encodeTurntable(
      <Uint8List>[for (var i = 0; i < 3; i++) solid(i * 80, 0, 0, 255)],
      width: 2,
      height: 2,
    );
    final numbers = <int>[
      for (final (type, data) in chunksOf(png))
        if (type == 'fcTL' || type == 'fdAT')
          ByteData.sublistView(data).getUint32(0),
    ];
    expect(numbers, <int>[for (var i = 0; i < numbers.length; i++) i]);
  });

  test('a frame of the wrong size is refused, naming both sizes', () {
    expect(
      () => encodeTurntable(
        <Uint8List>[solid(0, 0, 0, 255), solid(0, 0, 0, 255, pixels: 3)],
        width: 2,
        height: 2,
      ),
      throwsA(
        isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          allOf(contains('12 bytes'), contains('16')),
        ),
      ),
    );
  });

  test('premultiplied colour comes back straight; clear stays black', () {
    // Mutation: write the readback into the PNG as it comes, and a half-
    // transparent edge reads half as bright over a page as it should.
    final pixels = Uint8List.fromList(<int>[
      64, 32, 0, 128, //
      9, 9, 9, 0,
      200, 100, 50, 255,
    ]);
    unpremultiplied(pixels);
    expect(pixels.sublist(0, 4), <int>[128, 64, 0, 128]);
    expect(pixels.sublist(4, 8), <int>[0, 0, 0, 0]);
    expect(pixels.sublist(8), <int>[200, 100, 50, 255]);
  });
}
