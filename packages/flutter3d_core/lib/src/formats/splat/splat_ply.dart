// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Reading a fitted cloud out of a binary PLY — `gfx-80n`.
///
/// **This is the format captures actually ship in.** The 3D Gaussian Splatting
/// work published its results as PLY point clouds with a fixed set of named
/// scalar properties, and every trainer and viewer since has kept those names:
/// `x y z`, `f_dc_0..2`, `opacity`, `scale_0..2`, `rot_0..3`. The container is
/// ordinary PLY — a text header, then the rows — so the interesting part is not
/// the parsing but the three conventions the header does not mention.
///
/// **Those three, stated once.** `opacity` is a logit and needs a logistic;
/// `scale_*` are logarithms and need an exponential; `f_dc_*` are the zeroth
/// spherical-harmonic band and need the constant in [splatShC0] plus a half,
/// which gives an sRGB-encoded colour rather than a linear one.
/// A reader that skips any of them produces a cloud that loads, draws, and is
/// wrong in a way that reads as a bad capture rather than a bad reader — which
/// is why they are named here rather than left to the call site.
///
/// Higher spherical-harmonic bands (`f_rest_*`) are skipped by default: they
/// are what makes a splat change colour with the viewing angle, they are
/// forty-five floats a splat, and carrying them is four times the memory for
/// a difference nothing here can yet show. `keepHigherBands` reads them, for
/// a converter or a test that holds a cloud to another reader's.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show Flutter3dFormatException;

import 'splat_cloud.dart';

/// Thrown when a file is not a PLY this can read, with the reason in it.
final class SplatPlyException extends Flutter3dFormatException {
  /// A refusal whose [message] says what in the file is wrong.
  const SplatPlyException(this.message);
  @override
  final String message;
  @override
  String toString() => 'SplatPlyException: $message';
}

/// How wide each PLY scalar type is, and how to read it.
const Map<String, int> _scalarBytes = <String, int>{
  'char': 1, 'int8': 1, 'uchar': 1, 'uint8': 1, //
  'short': 2, 'int16': 2, 'ushort': 2, 'uint16': 2, //
  'int': 4, 'int32': 4, 'uint': 4, 'uint32': 4, 'float': 4, 'float32': 4, //
  'double': 8, 'float64': 8,
};

/// One property of the vertex element, as the header declared it.
final class _Property {
  const _Property({
    required this.name,
    required this.type,
    required this.offset,
  });

  final String name;
  final String type;

  /// Where in a row it starts, in bytes.
  final int offset;
}

/// The cloud in [bytes], or a thrown [SplatPlyException] saying why not.
///
/// [keepHigherBands] reads `f_rest_*` into [SplatCloud.shRest]. The file
/// lists them channel by channel — every red coefficient, then every green,
/// then every blue — and the cloud keeps each coefficient's `rgb` together,
/// so they are transposed on the way in.
///
/// [colorSpace] is what the band-0 colours were fitted in. The file cannot
/// say, and a trainer fits them to sRGB photographs, so sRGB is the default:
/// they are clamped and decoded to the linear light the engine blends in —
/// see [splatColor].
SplatCloud parseSplatPly(
  Uint8List bytes, {
  bool keepHigherBands = false,
  SplatColorSpace colorSpace = SplatColorSpace.srgb,
}) {
  final header = _readHeader(bytes);
  final stride = header.stride;
  final count = header.count;
  final data = ByteData.view(
    bytes.buffer,
    bytes.offsetInBytes + header.dataStart,
    bytes.lengthInBytes - header.dataStart,
  );

  double read(_Property p, int row) {
    final at = row * stride + p.offset;
    return switch (p.type) {
      'float' || 'float32' => data.getFloat32(at, Endian.little),
      'double' || 'float64' => data.getFloat64(at, Endian.little),
      'char' || 'int8' => data.getInt8(at).toDouble(),
      'uchar' || 'uint8' => data.getUint8(at).toDouble(),
      'short' || 'int16' => data.getInt16(at, Endian.little).toDouble(),
      'ushort' || 'uint16' => data.getUint16(at, Endian.little).toDouble(),
      'int' || 'int32' => data.getInt32(at, Endian.little).toDouble(),
      'uint' || 'uint32' => data.getUint32(at, Endian.little).toDouble(),
      _ => throw SplatPlyException('unreadable scalar type ${p.type}'),
    };
  }

  _Property need(String name) {
    final found = header.properties[name];
    if (found == null) {
      throw SplatPlyException(
        'The vertex element has no `$name` property, so this is a point cloud '
        'rather than a fitted Gaussian cloud. A splat PLY carries x, y, z, '
        'f_dc_0..2, opacity, scale_0..2 and rot_0..3.',
      );
    }
    return found;
  }

  final x = need('x'), y = need('y'), z = need('z');
  final dc0 = need('f_dc_0'), dc1 = need('f_dc_1'), dc2 = need('f_dc_2');
  final opacity = need('opacity');
  final s0 = need('scale_0'), s1 = need('scale_1'), s2 = need('scale_2');
  final r0 = need('rot_0'), r1 = need('rot_1');
  final r2 = need('rot_2'), r3 = need('rot_3');

  if (header.dataStart + count * stride > bytes.lengthInBytes) {
    throw SplatPlyException(
      'The header claims $count vertices of $stride bytes, which runs past the '
      'end of a ${bytes.lengthInBytes}-byte file.',
    );
  }

  final centers = Float32List(count * 3);
  final colors = Float32List(count * 4);
  final scales = Float32List(count * 3);
  final rotations = Float32List(count * 4);

  for (var i = 0; i < count; i++) {
    centers[i * 3] = read(x, i);
    centers[i * 3 + 1] = read(y, i);
    centers[i * 3 + 2] = read(z, i);

    colors[i * 4] = splatColor(read(dc0, i), colorSpace);
    colors[i * 4 + 1] = splatColor(read(dc1, i), colorSpace);
    colors[i * 4 + 2] = splatColor(read(dc2, i), colorSpace);
    colors[i * 4 + 3] = splatOpacity(read(opacity, i));

    scales[i * 3] = math.exp(read(s0, i));
    scales[i * 3 + 1] = math.exp(read(s1, i));
    scales[i * 3 + 2] = math.exp(read(s2, i));

    // **The file's quaternion is `w` first; this engine's is `w` last.** Not a
    // preference: `Quaternion` in `vector_math` takes xyzw, and a cloud read
    // in the file's order turns every splat by whatever rotation the
    // misreading happens to name — which looks like a capture full of streaks
    // rather than like a swapped component.
    final w = read(r0, i);
    final qx = read(r1, i);
    final qy = read(r2, i);
    final qz = read(r3, i);
    // Normalised on the way in: a trainer writes whatever it converged to, and
    // an unnormalised quaternion scales the ellipsoid as well as turning it.
    final length = math.sqrt(w * w + qx * qx + qy * qy + qz * qz);
    final scale = length > 1e-12 ? 1.0 / length : 0.0;
    rotations[i * 4] = qx * scale;
    rotations[i * 4 + 1] = qy * scale;
    rotations[i * 4 + 2] = qz * scale;
    // A zero-length quaternion is not a rotation; the identity is the only
    // answer that is not a division by nothing.
    rotations[i * 4 + 3] = length > 1e-12 ? w * scale : 1.0;
  }

  // `f_rest_0` onwards, as far as they run unbroken; a count that is not
  // three times a whole band set is not a spherical-harmonic layout.
  final rest = <_Property>[
    if (keepHigherBands)
      for (var k = 0; header.properties.containsKey('f_rest_$k'); k++)
        header.properties['f_rest_$k']!,
  ];
  final degree = switch (rest.length) {
    0 => 0,
    9 => 1,
    24 => 2,
    45 => 3,
    72 => 4,
    _ => throw SplatPlyException(
      '${rest.length} f_rest properties, which is no whole number of '
      'spherical-harmonic bands (9, 24, 45 or 72)',
    ),
  };
  final dim = rest.length ~/ 3;
  final shRest = Float32List(count * rest.length);
  for (var i = 0; i < count; i++) {
    for (var k = 0; k < dim; k++) {
      for (var c = 0; c < 3; c++) {
        shRest[(i * dim + k) * 3 + c] = read(rest[c * dim + k], i);
      }
    }
  }

  return SplatCloud(
    centers: centers,
    colors: colors,
    scales: scales,
    rotations: rotations,
    shDegree: degree,
    shRest: shRest,
  );
}

/// What the header says: how many vertex rows, how wide each is in bytes,
/// where the rows start, and the vertex element's properties by name.
final class _Header {
  const _Header({
    required this.count,
    required this.stride,
    required this.dataStart,
    required this.properties,
  });

  final int count;
  final int stride;
  final int dataStart;
  final Map<String, _Property> properties;
}

_Header _readHeader(Uint8List bytes) {
  // The header is ASCII and ends at `end_header`, so it is read as lines out of
  // the front of the file rather than by decoding the whole thing — a capture
  // is hundreds of megabytes and almost none of it is text.
  const limit = 1 << 16;
  final window = bytes.sublist(0, math.min(limit, bytes.length));
  final text = latin1.decode(window, allowInvalid: true);
  final endIndex = text.indexOf('end_header');
  if (!text.startsWith('ply')) {
    throw const SplatPlyException('not a PLY file: no `ply` magic');
  }
  if (endIndex < 0) {
    throw const SplatPlyException(
      'no `end_header` in the first 64 KiB, so this is not a PLY header',
    );
  }
  // Past the word and its line ending, whichever the writer used.
  var dataStart = endIndex + 'end_header'.length;
  if (dataStart < bytes.length && bytes[dataStart] == 0x0D) dataStart++;
  if (dataStart < bytes.length && bytes[dataStart] == 0x0A) dataStart++;

  final lines = text.substring(0, endIndex).split(RegExp(r'\r?\n'));
  var format = '';
  var count = -1;
  var inVertex = false;
  var stride = 0;
  final properties = <String, _Property>{};

  for (final line in lines) {
    final words = line.trim().split(RegExp(r'\s+'));
    switch (words.first) {
      case 'format':
        if (words.length > 1) format = words[1];
      case 'element':
        if (words.length < 3) continue;
        inVertex = words[1] == 'vertex';
        if (inVertex) count = int.tryParse(words[2]) ?? -1;
      case 'property':
        if (!inVertex || words.length < 3) continue;
        if (words[1] == 'list') {
          throw const SplatPlyException(
            'the vertex element has a list property, which a fitted cloud does '
            'not use and which would make the rows a variable width',
          );
        }
        final width = _scalarBytes[words[1]];
        if (width == null) {
          throw SplatPlyException('unknown scalar type `${words[1]}`');
        }
        properties[words[2]] = _Property(
          name: words[2],
          type: words[1],
          offset: stride,
        );
        stride += width;
    }
  }

  if (format != 'binary_little_endian') {
    throw SplatPlyException(
      'format is `$format`; only binary_little_endian is read here. An ASCII '
      'PLY of a million splats is a hundred times the file for the same '
      'numbers, and no trainer writes one.',
    );
  }
  if (count < 0) {
    throw const SplatPlyException('the header declares no vertex element');
  }

  return _Header(
    count: count,
    stride: stride,
    dataStart: dataStart,
    properties: properties,
  );
}
