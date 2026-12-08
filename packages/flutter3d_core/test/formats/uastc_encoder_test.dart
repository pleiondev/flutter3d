// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// RGBA8 encoded as UASTC, written as a Basis Universal KTX2 and read back
/// through the loader's UASTC path, which `uastc_test.dart` holds byte for
/// byte to the reference transcoder.
///
///     dart test test/formats/uastc_encoder_test.dart
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_core/src/formats/ktx2/basis_universal/uastc_decoder.dart'
    show decodeUastcToRgba8;
import 'package:test/test.dart';

/// `g_uastc_huff_modes`, as `uastc_test.dart` keeps it: a block's low seven
/// bits to its mode.
const List<int> _huffModes = <int>[
  11, 0, 10, 3, 11, 15, 12, 7, 11, 18, 10, 5, 11, 14, 12, 9, //
  11, 0, 10, 4, 11, 16, 12, 8, 11, 18, 10, 6, 11, 2, 12, 13,
  11, 0, 10, 3, 11, 17, 12, 7, 11, 18, 10, 5, 11, 14, 12, 9,
  11, 0, 10, 4, 11, 1, 12, 8, 11, 18, 10, 6, 11, 2, 12, 13,
  11, 0, 10, 3, 11, 19, 12, 7, 11, 18, 10, 5, 11, 14, 12, 9,
  11, 0, 10, 4, 11, 16, 12, 8, 11, 18, 10, 6, 11, 2, 12, 13,
  11, 0, 10, 3, 11, 17, 12, 7, 11, 18, 10, 5, 11, 14, 12, 9,
  11, 0, 10, 4, 11, 1, 12, 8, 11, 18, 10, 6, 11, 2, 12, 13,
];

/// A [size]×[size] image: a smooth two-colour sweep in the top half, a
/// seeded noise in the bottom half, a solid corner, and alpha from [alpha].
Rgba8Image _image(int size, {int Function(int x, int y)? alpha}) {
  final random = math.Random(7);
  final pixels = Uint8List(size * size * 4);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final at = (y * size + x) * 4;
      final solid = x < 8 && y < 8;
      final smooth = y < size ~/ 2;
      pixels
        ..[at] = solid ? 40 : (smooth ? x * 255 ~/ size : random.nextInt(256))
        ..[at + 1] = solid
            ? 120
            : (smooth ? 255 - y * 255 ~/ size : random.nextInt(256))
        ..[at + 2] = solid ? 200 : (smooth ? 90 : random.nextInt(256))
        ..[at + 3] = alpha == null || solid ? 255 : alpha(x, y);
    }
  }
  return Rgba8Image(width: size, height: size, pixels: pixels);
}

/// Peak signal to noise of [actual] against [expected] over the texels of
/// rows [fromRow] to [toRow], in decibels.
double _psnr(
  Uint8List expected,
  Uint8List actual,
  int width, {
  required int fromRow,
  required int toRow,
}) {
  var sum = 0.0;
  for (var i = fromRow * width * 4; i < toRow * width * 4; i++) {
    final d = expected[i] - actual[i];
    sum += d * d;
  }
  final mse = sum / ((toRow - fromRow) * width * 4);
  return mse == 0
      ? double.infinity
      : 10 * math.log(255 * 255 / mse) / math.ln10;
}

Set<int> _modes(Uint8List blocks) => <int>{
  for (var at = 0; at < blocks.length; at += 16) _huffModes[blocks[at] & 127],
};

Uint8List _ktx2(Rgba8Image image, Uint8List blocks, {required bool alpha}) =>
    writeKtx2(
      vkFormat: VkFormat.undefined,
      pixelWidth: image.width,
      pixelHeight: image.height,
      levels: <Uint8List>[blocks],
      dataFormatDescriptor: uastcDataFormatDescriptor(alpha: alpha),
    );

void main() {
  test('a block of one colour is mode 8 and comes back exact', () {
    const texel = Rgba8Texel(r: 12, g: 200, b: 77, a: 140);
    final block = encodeUastcBlock(List<Rgba8Texel>.filled(16, texel));
    expect(_huffModes[block[0] & 127], 8);
    final pixels = decodeUastcToRgba8(block, width: 4, height: 4);
    for (var i = 0; i < 64; i += 4) {
      expect(pixels.sublist(i, i + 4), <int>[12, 200, 77, 140]);
    }
  });

  test('an opaque image reads back through the loader close to its source, '
      'in the RGB modes', () {
    final image = _image(64);
    final blocks = encodeUastc(image);
    expect(blocks, hasLength(16 * 16 * 16));
    final modes = _modes(blocks);
    expect(modes, containsAll(<int>[5, 8, 18]));
    expect(modes.difference(<int>{5, 8, 18}), isEmpty);

    final texture = Ktx2Container.parse(_ktx2(image, blocks, alpha: false));
    expect(texture.vkFormat, VkFormat.r8g8b8a8UNorm);
    final read = Uint8List.sublistView(texture.levels.single);
    expect(
      _psnr(image.pixels, read, 64, fromRow: 0, toRow: 32),
      greaterThan(40),
      reason: 'the smooth half',
    );
    expect(
      _psnr(image.pixels, read, 64, fromRow: 32, toRow: 64),
      greaterThan(14),
      reason: 'the noise, which one line through colour cannot hold',
    );
    for (var i = 3; i < read.length; i += 4) {
      expect(read[i], 255);
    }
  });

  test('alpha is kept, in mode 14', () {
    final image = _image(32, alpha: (x, y) => x * 8);
    final blocks = encodeUastc(image);
    expect(_modes(blocks), containsAll(<int>[8, 14]));
    final read = Uint8List.sublistView(
      Ktx2Container.parse(_ktx2(image, blocks, alpha: true)).levels.single,
    );
    var worstAlpha = 0;
    for (var i = 3; i < read.length; i += 4) {
      worstAlpha = math.max(worstAlpha, (read[i] - image.pixels[i]).abs());
    }
    expect(worstAlpha, lessThan(32));
    expect(
      _psnr(image.pixels, read, 32, fromRow: 0, toRow: 16),
      greaterThan(30),
    );
  });

  test('the descriptor names UASTC and the levels start on sixteen bytes', () {
    final image = _image(16);
    final file = _ktx2(image, encodeUastc(image), alpha: false);
    final view = ByteData.sublistView(file);
    final dfd = view.getUint32(
      ktx2IndexOffset + Ktx2IndexField.dfdByteOffset,
      Endian.little,
    );
    expect(file[dfd + 12], Ktx2ColorModel.uastc);
    expect(view.getUint32(dfd, Endian.little), 44);
    expect(view.getUint32(ktx2LevelIndexOffset, Endian.little) % 16, 0);
  });

  test('an image that is not whole blocks is refused', () {
    expect(
      () => encodeUastc(
        Rgba8Image(width: 6, height: 4, pixels: Uint8List(6 * 4 * 4)),
      ),
      throwsArgumentError,
    );
  });
}
