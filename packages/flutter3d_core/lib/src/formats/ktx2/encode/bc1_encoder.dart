import 'dart:typed_data';

import 'principal_axis.dart';
import 'rgba8_image.dart';

/// Encodes [image] as BC1 (`vkFormat.bc1RgbaUNormBlock`): one 8-byte block
/// per 4×4 tile, two RGB565 endpoints and sixteen 2-bit palette picks.
///
/// **Always four-color mode.** BC1 also has a three-color-plus-transparent
/// mode, signalled by writing the first endpoint as the numerically smaller
/// of the two — this encoder never does, because nothing here ever wants a
/// transparent pixel out of a *colour* block (alpha, when a texture has it,
/// is BC3's separate half). [_orderEndpoints] enforces this by swapping and,
/// on a tie, nudging one channel by one step — see its own doc comment for
/// why a tie is not a curiosity to leave alone.
///
/// **Endpoints from a principal-axis fit, not a bounding box** — see
/// [blockEndpoints], which every block encoder here shares.
Uint8List encodeBc1(Rgba8Image image) {
  requireWholeBlocks(image, 'encodeBc1');
  final blocksX = image.width ~/ 4;
  final blocksY = image.height ~/ 4;
  final out = Uint8List(blocksX * blocksY * 8);
  var offset = 0;
  for (var by = 0; by < blocksY; by++) {
    for (var bx = 0; bx < blocksX; bx++) {
      final block = encodeBc1Block(readBlock(image, bx, by));
      out.setRange(offset, offset + 8, block);
      offset += 8;
    }
  }
  return out;
}

/// Encodes one 4×4 block (sixteen `(r, g, b, a)` tuples, row-major) as the
/// eight bytes of a single BC1 block. Alpha is ignored — BC1 has none.
Uint8List encodeBc1Block(List<Rgba8Texel> pixels) {
  final BlockEndpoints(:high, :low) = blockEndpoints(pixels);
  final packed = _orderEndpoints(
    _quantize565(high.r, high.g, high.b),
    _quantize565(low.r, low.g, low.b),
  );
  final pack0 = packed.pack0;
  final pack1 = packed.pack1;

  final palette = bc1Palette(pack0, pack1);

  var indices = 0;
  for (var i = 0; i < 16; i++) {
    final Rgba8Texel(:r, :g, :b) = pixels[i];
    var best = 0;
    var bestError = 1 << 30;
    for (var p = 0; p < 4; p++) {
      final dr = r - palette[3 * p];
      final dg = g - palette[3 * p + 1];
      final db = b - palette[3 * p + 2];
      final error = dr * dr + dg * dg + db * db;
      if (error < bestError) {
        bestError = error;
        best = p;
      }
    }
    indices |= best << (2 * i);
  }

  final out = Uint8List(8);
  final view = ByteData.sublistView(out);
  view.setUint16(0, pack0, Endian.little);
  view.setUint16(2, pack1, Endian.little);
  view.setUint32(4, indices, Endian.little);
  return out;
}

/// The two endpoints as a BC1 block stores them, and whether ordering had to
/// swap the pair — `gfx-83n`.
///
/// The universal-block transcoder arrives with endpoints already chosen and
/// needs BC1's quantisation, its four-colour ordering and the tie nudge
/// [_orderEndpoints] documents, without the fit or the index search. It has to
/// know about [swapped] because its own weights are written against the
/// endpoints in the order it holds them.
Bc1Endpoints packBc1Endpoints(RgbEndpoint e0, RgbEndpoint e1) =>
    _orderEndpoints(
      _quantize565(e0.r.toDouble(), e0.g.toDouble(), e0.b.toDouble()),
      _quantize565(e1.r.toDouble(), e1.g.toDouble(), e1.b.toDouble()),
    );

/// Two BC1 endpoints packed 5:6:5, in the order the block stores them.
final class Bc1Endpoints {
  /// The pair [pack0], [pack1], and whether ordering [swapped] them.
  const Bc1Endpoints(this.pack0, this.pack1, {required this.swapped});

  /// The first endpoint as stored — always the larger, so the block decodes
  /// in four-colour mode.
  final int pack0;

  /// The second endpoint as stored.
  final int pack1;

  /// Whether the pair came in the other way round.
  final bool swapped;
}

int _quantize565(double r, double g, double b) {
  final r5 = (r * 31 / 255).round().clamp(0, 31);
  final g6 = (g * 63 / 255).round().clamp(0, 63);
  final b5 = (b * 31 / 255).round().clamp(0, 31);
  return (r5 << 11) | (g6 << 5) | b5;
}

/// BC1's four-colour palette for a pair of packed endpoints: the two
/// endpoints, then the ⅔ and ⅓ blends.
///
/// The interpolation every BC1 decoder performs, reproduced so that an index
/// chosen against it is the index that decoder resolves back to the colour it
/// was chosen for — not to the un-quantised endpoint. Public since `gfx-83n`,
/// for the universal-block transcoder, which picks indices against BC1's
/// palette without running BC1's fit.
///
/// Twelve bytes: entry `p`'s red, green and blue at `3p`, `3p + 1`, `3p + 2`.
Uint8List bc1Palette(int pack0, int pack1) {
  final r0 = _expand5(pack0 >> 11), g0 = _expand6(pack0 >> 5);
  final b0 = _expand5(pack0);
  final r1 = _expand5(pack1 >> 11), g1 = _expand6(pack1 >> 5);
  final b1 = _expand5(pack1);
  return Uint8List.fromList(<int>[
    r0, g0, b0, //
    r1, g1, b1,
    (2 * r0 + r1) ~/ 3, (2 * g0 + g1) ~/ 3, (2 * b0 + b1) ~/ 3,
    (r0 + 2 * r1) ~/ 3, (g0 + 2 * g1) ~/ 3, (b0 + 2 * b1) ~/ 3,
  ]);
}

/// The low five bits of [bits] widened to eight, top bits repeated below.
int _expand5(int bits) {
  final v = bits & 0x1F;
  return (v << 3) | (v >> 2);
}

/// The low six bits of [bits] widened to eight, top bits repeated below.
int _expand6(int bits) {
  final v = bits & 0x3F;
  return (v << 2) | (v >> 4);
}

/// Makes `pack0 > pack1`, so a decoder reads four-color mode — see the
/// library doc comment on why this encoder never wants the alternative.
///
/// **A tie survives quantization more often than the two source colours
/// would suggest.** Two visibly different endpoints can round to the same
/// 565 value — a block whose whole range is four levels of blue, say, is
/// nowhere near BC1's precision limit but can still tie in R and G. Left
/// alone, `pack0 == pack1` fails `pack0 > pack1` and the block silently
/// becomes a transparent-mode block despite carrying no alpha channel at
/// all — a block that should be a flat colour instead samples black on
/// whichever texel a real GPU treats as the transparent index. The smallest
/// step BC1 can express, added to one endpoint, costs nothing visible and
/// removes the case entirely.
Bc1Endpoints _orderEndpoints(int first, int second) {
  final swapped = first < second;
  final high = swapped ? second : first;
  final low = swapped ? first : second;
  if (high != low) return Bc1Endpoints(high, low, swapped: swapped);
  // The packed value is a plain 16-bit integer, so `+1` always yields a
  // strictly greater one — it is only ever blue that ripples into green
  // and red on the way, the same carry any 5:6:5 addition has. `0xFFFF`
  // (pure white, every channel saturated) is the one value with no
  // greater neighbour, so there `pack1` is nudged down instead.
  return high == 0xFFFF
      ? Bc1Endpoints(high, low - 1, swapped: swapped)
      : Bc1Endpoints(high + 1, low, swapped: swapped);
}
