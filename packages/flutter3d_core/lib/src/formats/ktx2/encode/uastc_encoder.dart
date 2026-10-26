/// Encodes RGBA8 as Basis Universal UASTC LDR 4×4 — the format every
/// Basis-aware tool reads, `KHR_texture_basisu` among them, and the one
/// `basis_universal/uastc_decoder.dart` opens.
///
/// **Four of the nineteen modes, chosen so every one is plain bits.** A
/// UASTC block may be any of its modes, and a decoder reads whichever it
/// finds, so an encoder that writes a subset writes valid UASTC. This one
/// writes mode 8 for a block of one colour, which is exact; modes 5 (RGB,
/// eight-bit endpoints, eight weight levels) and 18 (RGB, five-bit endpoints,
/// thirty-two levels) for an opaque block, whichever comes out closer; and
/// mode 14 (RGBA, eight-bit endpoints, four levels) for a block with alpha.
/// None of the four stores its endpoints with ASTC's trits or quints, so the
/// writer is a bit cursor and nothing else. The partitioned and dual-plane
/// modes are left out, and with them the quality a full encoder reaches on a
/// block with two colours in it.
///
/// **The hints are written as zeros.** A transcoder that repacks UASTC into
/// BC1 or ETC1 reads hints the encoder leaves it; one that finds zeros works
/// the block out itself, slower and a little worse. This engine's loader
/// unpacks the blocks and reads no hint.
///
/// Every texel's weight is the level whose decoded colour, through the
/// decoder's own interpolation, is nearest the source: what is chosen here
/// is what comes back.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'rgba8_image.dart';

/// Encodes [image] as UASTC LDR 4×4: sixteen bytes per 4×4 tile, row-major.
/// Throws an [ArgumentError] unless the image is whole 4×4 blocks.
Uint8List encodeUastc(Rgba8Image image) {
  requireWholeBlocks(image, 'encodeUastc');
  final blocksX = image.width ~/ 4;
  final blocksY = image.height ~/ 4;
  final out = Uint8List(blocksX * blocksY * 16);
  var offset = 0;
  for (var by = 0; by < blocksY; by++) {
    for (var bx = 0; bx < blocksX; bx++) {
      out.setRange(
        offset,
        offset + 16,
        encodeUastcBlock(readBlock(image, bx, by)),
      );
      offset += 16;
    }
  }
  return out;
}

/// One UASTC block from sixteen texels, row-major.
Uint8List encodeUastcBlock(List<Rgba8Texel> pixels) {
  if (pixels.length != 16) {
    throw ArgumentError('A UASTC block is 16 texels, not ${pixels.length}.');
  }
  final first = pixels.first;
  if (pixels.every((p) => p == first)) return _solid(first);
  final opaque = pixels.every((p) => p.a == 255);
  if (!opaque) return _fit(pixels, _mode14).bytes;
  final eight = _fit(pixels, _mode5);
  final five = _fit(pixels, _mode18);
  return five.error < eight.error ? five.bytes : eight.bytes;
}

/// The data format descriptor of a KTX2 file holding UASTC: one basic
/// block naming `KHR_DF_MODEL_UASTC`, BT.709 primaries, the sRGB transfer
/// function `basisu` writes by default, 4×4 texels in sixteen bytes, and
/// one sample whose channel says whether the blocks carry alpha — what
/// `writeKtx2(dataFormatDescriptor:)` takes.
Uint8List uastcDataFormatDescriptor({required bool alpha}) {
  const blockBytes = 24 + 16;
  final bytes = Uint8List(4 + blockBytes);
  final view = ByteData.sublistView(bytes)
    ..setUint32(0, bytes.length, Endian.little)
    // Vendor Khronos and type basic are both nought.
    ..setUint32(4, 0, Endian.little)
    ..setUint16(8, 2, Endian.little) // version 1.3 of the descriptor
    ..setUint16(10, blockBytes, Endian.little);
  bytes
    ..[12] =
        166 // KHR_DF_MODEL_UASTC
    ..[13] =
        1 // KHR_DF_PRIMARIES_BT709
    ..[14] =
        2 // KHR_DF_TRANSFER_SRGB
    ..[15] = 0
    ..[16] = 3
    ..[17] = 3
    ..[20] = 16;
  // The sample: bit offset nought, 128 bits, the channel, then lower and
  // upper over the whole range.
  view
    ..setUint16(28, 0, Endian.little)
    ..setUint8(30, 127);
  bytes[31] = alpha ? 3 : 0; // KHR_DF_CHANNEL_UASTC_RGBA / _RGB
  view
    ..setUint32(36, 0, Endian.little)
    ..setUint32(40, 0xFFFFFFFF, Endian.little);
  return bytes;
}

/// What one mode stores: its Huffman code, the hint bits after it, the
/// components of its endpoints and their bits, and the bits of a weight.
final class _Mode {
  const _Mode({
    required this.code,
    required this.codeBits,
    required this.hintBits,
    required this.components,
    required this.endpointBits,
    required this.weightBits,
    required this.weights,
  });

  final int code;
  final int codeBits;
  final int hintBits;
  final int components;
  final int endpointBits;
  final int weightBits;

  /// What each weight index means on the 0..64 scale.
  final List<int> weights;
}

const _Mode _mode5 = _Mode(
  code: 11,
  codeBits: 5,
  hintBits: 15,
  components: 3,
  endpointBits: 8,
  weightBits: 3,
  weights: <int>[0, 9, 18, 27, 37, 46, 55, 64],
);

const _Mode _mode14 = _Mode(
  code: 13,
  codeBits: 5,
  hintBits: 23,
  components: 4,
  endpointBits: 8,
  weightBits: 2,
  weights: <int>[0, 21, 43, 64],
);

const _Mode _mode18 = _Mode(
  code: 9,
  codeBits: 4,
  hintBits: 15,
  components: 3,
  endpointBits: 5,
  weightBits: 5,
  weights: <int>[
    0, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30, //
    34, 36, 38, 40, 42, 44, 46, 48, 50, 52, 54, 56, 58, 60, 62, 64,
  ],
);

/// A block written, and its squared error against the source.
final class _Encoded {
  const _Encoded(this.bytes, this.error);

  final Uint8List bytes;
  final int error;
}

/// Mode 8: the colour, exactly.
Uint8List _solid(Rgba8Texel colour) {
  final bits = _BitWriter()
    ..write(23, 5)
    ..write(colour.r, 8)
    ..write(colour.g, 8)
    ..write(colour.b, 8)
    ..write(colour.a, 8);
  return bits.bytes;
}

/// [pixels] in [mode]: endpoints at the two texels furthest apart along the
/// block's principal axis, quantised to the mode's bits, and each texel the
/// nearest level between them.
_Encoded _fit(List<Rgba8Texel> pixels, _Mode mode) {
  final n = mode.components;
  final channels = <List<int>>[
    for (final p in pixels) <int>[p.r, p.g, p.b, p.a],
  ];
  final axis = _principalAxis(channels, n);
  var lowIndex = 0, highIndex = 0;
  var lowT = double.infinity, highT = -double.infinity;
  for (var i = 0; i < 16; i++) {
    var t = 0.0;
    for (var c = 0; c < n; c++) {
      t += channels[i][c] * axis[c];
    }
    if (t < lowT) (lowT, lowIndex) = (t, i);
    if (t > highT) (highT, highIndex) = (t, i);
  }

  final stored = <int>[
    for (var c = 0; c < n; c++) ...<int>[
      _quantise(channels[lowIndex][c], mode.endpointBits),
      _quantise(channels[highIndex][c], mode.endpointBits),
    ],
  ];
  final endpoints = <int>[
    for (final value in stored) _unquantise(value, mode.endpointBits),
  ];

  final levels = mode.weights.length;
  final weights = Uint8List(16);
  var error = 0;
  for (var i = 0; i < 16; i++) {
    var best = 0, bestError = -1;
    for (var level = 0; level < levels; level++) {
      var e = 0;
      for (var c = 0; c < 4; c++) {
        final decoded = c < n
            ? _interpolate(
                endpoints[c * 2],
                endpoints[c * 2 + 1],
                mode.weights[level],
              )
            : 255;
        final d = decoded - channels[i][c];
        e += d * d;
      }
      if (bestError < 0 || e < bestError) (best, bestError) = (level, e);
    }
    weights[i] = best;
    error += bestError;
  }

  // The first texel's weight goes without its top bit, so it must sit in
  // the lower half: where it does not, the endpoints swap and every weight
  // turns over, which decodes to the same colours.
  if (weights[0] >= levels ~/ 2) {
    for (var c = 0; c < n; c++) {
      final low = stored[c * 2];
      stored[c * 2] = stored[c * 2 + 1];
      stored[c * 2 + 1] = low;
    }
    for (var i = 0; i < 16; i++) {
      weights[i] = levels - 1 - weights[i];
    }
  }

  final bits = _BitWriter()
    ..write(mode.code, mode.codeBits)
    ..skip(mode.hintBits);
  for (final value in stored) {
    bits.write(value, mode.endpointBits);
  }
  for (var i = 0; i < 16; i++) {
    bits.write(weights[i], i == 0 ? mode.weightBits - 1 : mode.weightBits);
  }
  return _Encoded(bits.bytes, error);
}

/// The direction the first [n] channels of [texels] vary along most, by a
/// few rounds of power iteration on their covariance.
List<double> _principalAxis(List<List<int>> texels, int n) {
  final mean = List<double>.filled(n, 0);
  for (final t in texels) {
    for (var c = 0; c < n; c++) {
      mean[c] += t[c] / 16;
    }
  }
  final covariance = List<double>.filled(n * n, 0);
  for (final t in texels) {
    for (var a = 0; a < n; a++) {
      for (var b = 0; b < n; b++) {
        covariance[a * n + b] += (t[a] - mean[a]) * (t[b] - mean[b]);
      }
    }
  }
  // Seeded with the row sums, as `principal_axis.dart` seeds its own.
  var axis = <double>[
    for (var a = 0; a < n; a++)
      <double>[
        for (var b = 0; b < n; b++) covariance[a * n + b],
      ].fold(0.0, (sum, v) => sum + v),
  ];
  for (var round = 0; round < 8; round++) {
    final next = <double>[
      for (var a = 0; a < n; a++)
        <double>[
          for (var b = 0; b < n; b++) covariance[a * n + b] * axis[b],
        ].fold(0.0, (sum, v) => sum + v),
    ];
    final length = math.sqrt(next.fold(0.0, (sum, v) => sum + v * v));
    if (length == 0) break;
    axis = <double>[for (final v in next) v / length];
  }
  // A direction of nought is a block of one colour along these channels;
  // any axis picks the same texel twice.
  return axis.every((v) => v == 0)
      ? <double>[1, for (var c = 1; c < n; c++) 0]
      : axis;
}

/// [value], eight bits, as the [bits]-bit endpoint that widens nearest it.
int _quantise(int value, int bits) {
  if (bits == 8) return value;
  var best = 0, bestError = 256;
  for (var q = 0; q < 1 << bits; q++) {
    final error = (_unquantise(q, bits) - value).abs();
    if (error < bestError) (best, bestError) = (q, error);
  }
  return best;
}

/// A [bits]-bit endpoint widened to eight bits by repeating its bits, as the
/// decoder widens a range that is only bits.
int _unquantise(int value, int bits) =>
    bits == 8 ? value : (value << (8 - bits)) | (value >> (2 * bits - 8));

/// The decoder's `astc_interpolate`: endpoints widened to sixteen bits,
/// mixed on the 0..64 scale with rounding, the top byte kept.
int _interpolate(int low, int high, int weight) {
  final l = (low << 8) | low;
  final h = (high << 8) | high;
  return ((l * (64 - weight) + h * weight + 32) >> 6) >> 8;
}

/// A block's 128 bits written least significant first, as the decoder reads
/// them.
final class _BitWriter {
  final Uint8List bytes = Uint8List(16);
  int _position = 0;

  void write(int value, int count) {
    for (var i = 0; i < count; i++) {
      if ((value >> i) & 1 != 0) {
        bytes[(_position + i) >> 3] |= 1 << ((_position + i) & 7);
      }
    }
    _position += count;
  }

  void skip(int count) => _position += count;
}
