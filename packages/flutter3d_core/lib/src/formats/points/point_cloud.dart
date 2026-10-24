/// Plain point clouds — a scan, a survey, a lidar sweep — and the two files
/// they most often come in: PLY and LAS.
///
/// **Positions are float32 relative to [PointCloud.origin]**, which is in
/// doubles. A LAS survey stores coordinates in a national grid, six or seven
/// digits of metres before the point, where float32 keeps half a metre; read
/// relative to the cloud's own corner the same points keep a millimetre.
/// That is CONTRACTS' **World positions are `WorldPosition`**, applied to a
/// format: the origin is where a `PointCloudNode` is placed, and nothing
/// below it is ever further from it than the cloud is wide.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show WorldPosition;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show Flutter3dFormatException;

/// Points with a colour each: [count] of them, three floats a point in
/// [positions] relative to [origin], and four bytes a point in [colors]
/// (sRGB, alpha last), or null where the file had none.
final class PointCloud {
  /// A cloud of the given arrays; refuses arrays of different lengths.
  PointCloud({
    required this.positions,
    this.colors,
    this.origin = WorldPosition.origin,
  }) : count = positions.length ~/ 3 {
    if (positions.length % 3 != 0) {
      throw ArgumentError('positions hold ${positions.length} floats');
    }
    final c = colors;
    if (c != null && c.length != count * 4) {
      throw ArgumentError('colors hold ${c.length} bytes for $count points');
    }
  }

  /// How many points.
  final int count;

  /// x, y, z of each point, in metres from [origin].
  final Float32List positions;

  /// r, g, b, a of each point, sRGB-encoded bytes; null for none.
  final Uint8List? colors;

  /// Where the positions are measured from.
  final WorldPosition origin;
}

/// Thrown when a file is not a point cloud this can read, saying why.
final class PointCloudFormatException extends Flutter3dFormatException {
  /// A refusal whose [message] says what in the file is wrong.
  const PointCloudFormatException(this.message);

  @override
  final String message;

  @override
  String toString() => 'PointCloudFormatException: $message';
}

// ------------------------------------------------------------------- PLY

const Map<String, int> _plyBytes = <String, int>{
  'char': 1, 'int8': 1, 'uchar': 1, 'uint8': 1, //
  'short': 2, 'int16': 2, 'ushort': 2, 'uint16': 2, //
  'int': 4, 'int32': 4, 'uint': 4, 'uint32': 4, 'float': 4, 'float32': 4, //
  'double': 8, 'float64': 8,
};

/// The points of the `vertex` element of a PLY file — ASCII, binary little
/// or big endian — with its colour from `red green blue [alpha]` (or the
/// `diffuse_` names some scanners write), eight- or sixteen-bit, or grey
/// from `intensity` or `scalar_intensity` when there is no colour.
///
/// The origin is the first point's position, rounded to the metre, so a
/// cloud far from zero keeps its precision; other elements (faces) are
/// skipped.
PointCloud decodePointPly(Uint8List bytes) {
  final header = _readPlyHeader(bytes);
  final vertex = header.elements.firstWhere(
    (e) => e.name == 'vertex',
    orElse: () => throw const PointCloudFormatException('no vertex element'),
  );
  int find(List<String> names) {
    for (final name in names) {
      final i = vertex.properties.indexWhere((p) => p.name == name);
      if (i >= 0) return i;
    }
    return -1;
  }

  final ix = find(const <String>['x']);
  final iy = find(const <String>['y']);
  final iz = find(const <String>['z']);
  if (ix < 0 || iy < 0 || iz < 0) {
    throw const PointCloudFormatException('the vertex has no x, y and z');
  }
  final ir = find(const <String>['red', 'diffuse_red', 'r']);
  final ig = find(const <String>['green', 'diffuse_green', 'g']);
  final ib = find(const <String>['blue', 'diffuse_blue', 'b']);
  final ia = find(const <String>['alpha', 'diffuse_alpha', 'a']);
  final ii = find(const <String>['intensity', 'scalar_intensity']);
  final hasColor = ir >= 0 && ig >= 0 && ib >= 0;
  final hasGrey = !hasColor && ii >= 0;

  final count = vertex.count;
  final values = Float64List(vertex.properties.length);
  final positions = Float32List(count * 3);
  final colors = hasColor || hasGrey ? Uint8List(count * 4) : null;
  double? ox, oy, oz;
  var greyMax = 1.0;
  final greys = hasGrey ? Float64List(count) : null;

  final reader = header.format == 'ascii'
      ? _AsciiRows(bytes, header.dataStart)
      : _BinaryRows(
          bytes,
          header.dataStart,
          header.format == 'binary_little_endian' ? Endian.little : Endian.big,
        );
  for (final element in header.elements) {
    // Elements come in the header's order; whatever precedes the vertices
    // is read past, whatever follows them is never reached.
    if (!identical(element, vertex)) {
      reader.skip(element);
      continue;
    }
    for (var n = 0; n < count; n++) {
      reader.row(element, values);
      ox ??= values[ix].roundToDouble();
      oy ??= values[iy].roundToDouble();
      oz ??= values[iz].roundToDouble();
      positions[n * 3] = values[ix] - ox;
      positions[n * 3 + 1] = values[iy] - oy;
      positions[n * 3 + 2] = values[iz] - oz;
      if (colors != null && hasColor) {
        final scale = _channelScale(vertex.properties[ir].type);
        colors[n * 4] = (values[ir] * scale).round().clamp(0, 255);
        colors[n * 4 + 1] = (values[ig] * scale).round().clamp(0, 255);
        colors[n * 4 + 2] = (values[ib] * scale).round().clamp(0, 255);
        colors[n * 4 + 3] = ia >= 0
            ? (values[ia] * _channelScale(vertex.properties[ia].type))
                  .round()
                  .clamp(0, 255)
            : 255;
      } else if (greys != null) {
        greys[n] = values[ii];
        if (values[ii] > greyMax) greyMax = values[ii];
      }
    }
    break;
  }
  if (colors != null && greys != null) {
    for (var n = 0; n < count; n++) {
      final g = (greys[n] / greyMax * 255.0).round().clamp(0, 255);
      colors
        ..[n * 4] = g
        ..[n * 4 + 1] = g
        ..[n * 4 + 2] = g
        ..[n * 4 + 3] = 255;
    }
  }
  return PointCloud(
    positions: positions,
    colors: colors,
    origin: WorldPosition(ox ?? 0.0, oy ?? 0.0, oz ?? 0.0),
  );
}

/// What multiplies a colour channel of [type] into a byte: one for eight
/// bits, 1/257 for sixteen, 255 for a float in nought to one.
double _channelScale(String type) => switch (_plyBytes[type]) {
  1 => 1.0,
  2 => 1.0 / 257.0,
  _ when type.startsWith('float') || type == 'double' => 255.0,
  _ => 1.0,
};

final class _PlyProperty {
  _PlyProperty(this.name, this.type, {this.listCount, this.listItem});
  final String name;
  final String type;
  final String? listCount;
  final String? listItem;
  bool get isList => listCount != null;
}

final class _PlyElement {
  _PlyElement(this.name, this.count);
  final String name;
  final int count;
  final List<_PlyProperty> properties = <_PlyProperty>[];
}

final class _PlyHeader {
  _PlyHeader(this.format, this.elements, this.dataStart);
  final String format;
  final List<_PlyElement> elements;
  final int dataStart;
}

_PlyHeader _readPlyHeader(Uint8List bytes) {
  const marker = 'end_header';
  final limit = bytes.length < 65536 ? bytes.length : 65536;
  final text = latin1.decode(bytes.sublist(0, limit));
  if (!text.startsWith('ply')) {
    throw const PointCloudFormatException('not a PLY file');
  }
  final end = text.indexOf(marker);
  if (end < 0) throw const PointCloudFormatException('no end_header');
  var dataStart = end + marker.length;
  if (dataStart < text.length && text[dataStart] == '\r') dataStart++;
  if (dataStart < text.length && text[dataStart] == '\n') dataStart++;
  String? format;
  final elements = <_PlyElement>[];
  for (final raw in text.substring(0, end).split('\n')) {
    final words = raw.trim().split(RegExp(r'\s+'));
    if (words.isEmpty) continue;
    switch (words.first) {
      case 'format':
        format = words[1];
      case 'element':
        elements.add(_PlyElement(words[1], int.parse(words[2])));
      case 'property':
        if (elements.isEmpty) {
          throw const PointCloudFormatException('a property before elements');
        }
        final property = words[1] == 'list'
            ? _PlyProperty(
                words[4],
                words[3],
                listCount: words[2],
                listItem: words[3],
              )
            : _PlyProperty(words[2], words[1]);
        if (!_plyBytes.containsKey(property.type) ||
            (property.isList && !_plyBytes.containsKey(property.listCount))) {
          throw PointCloudFormatException(
            'property ${property.name} has a type this reader does not '
            'know: ${property.type}',
          );
        }
        elements.last.properties.add(property);
    }
  }
  if (format != 'ascii' &&
      format != 'binary_little_endian' &&
      format != 'binary_big_endian') {
    throw PointCloudFormatException('format $format');
  }
  return _PlyHeader(format!, elements, dataStart);
}

abstract class _Rows {
  void row(_PlyElement element, Float64List out);
  void skip(_PlyElement element);
}

final class _BinaryRows implements _Rows {
  _BinaryRows(Uint8List bytes, this._at, this._endian)
    : _data = ByteData.sublistView(bytes);
  final ByteData _data;
  final Endian _endian;
  int _at;

  double _read(String type) {
    if (_at + (_plyBytes[type] ?? 0) > _data.lengthInBytes) {
      throw const PointCloudFormatException('the file ends inside a row');
    }
    final double v = switch (type) {
      'char' || 'int8' => _data.getInt8(_at).toDouble(),
      'uchar' || 'uint8' => _data.getUint8(_at).toDouble(),
      'short' || 'int16' => _data.getInt16(_at, _endian).toDouble(),
      'ushort' || 'uint16' => _data.getUint16(_at, _endian).toDouble(),
      'int' || 'int32' => _data.getInt32(_at, _endian).toDouble(),
      'uint' || 'uint32' => _data.getUint32(_at, _endian).toDouble(),
      'float' || 'float32' => _data.getFloat32(_at, _endian),
      _ => _data.getFloat64(_at, _endian),
    };
    _at += _plyBytes[type]!;
    return v;
  }

  @override
  void row(_PlyElement element, Float64List out) {
    for (var i = 0; i < element.properties.length; i++) {
      final p = element.properties[i];
      if (p.isList) {
        final n = _read(p.listCount!).toInt();
        for (var k = 0; k < n; k++) {
          _read(p.listItem!);
        }
        out[i] = 0;
      } else {
        out[i] = _read(p.type);
      }
    }
  }

  @override
  void skip(_PlyElement element) {
    final scratch = Float64List(element.properties.length);
    for (var n = 0; n < element.count; n++) {
      row(element, scratch);
    }
  }
}

final class _AsciiRows implements _Rows {
  _AsciiRows(Uint8List bytes, int start)
    : _lines = latin1
          .decode(bytes.sublist(start))
          .split('\n')
          .where((l) => l.trim().isNotEmpty)
          .iterator;
  final Iterator<String> _lines;

  @override
  void row(_PlyElement element, Float64List out) {
    if (!_lines.moveNext()) {
      throw const PointCloudFormatException('the file ends before its rows');
    }
    final words = _lines.current.trim().split(RegExp(r'\s+'));
    var w = 0;
    for (var i = 0; i < element.properties.length; i++) {
      final p = element.properties[i];
      if (p.isList) {
        final n = int.parse(words[w++]);
        w += n;
        out[i] = 0;
      } else {
        out[i] = double.parse(words[w++]);
      }
    }
  }

  @override
  void skip(_PlyElement element) {
    for (var n = 0; n < element.count; n++) {
      _lines.moveNext();
    }
  }
}

// ------------------------------------------------------------------- LAS

/// The points of a LAS file, versions 1.0 to 1.4, point formats 0 to 10:
/// each record's scaled integer coordinates, and its colour where the format
/// carries one (2, 3, 5, 7, 8 and 10; sixteen bits a channel, kept as the
/// high byte) or its intensity as grey where it does not.
///
/// The origin is the header's minimum corner, so every position is a
/// distance across the survey, not across the country. LAZ (compressed)
/// files are refused by name: their reader is a package of its own.
PointCloud decodeLas(Uint8List bytes) {
  if (bytes.length < 227 ||
      bytes[0] != 0x4C || // L
      bytes[1] != 0x41 || // A
      bytes[2] != 0x53 || // S
      bytes[3] != 0x46) {
    throw const PointCloudFormatException('not a LAS file (no LASF)');
  }
  final data = ByteData.sublistView(bytes);
  final versionMinor = data.getUint8(25);
  final offsetToPoints = data.getUint32(96, Endian.little);
  final formatByte = data.getUint8(104);
  if (formatByte & 0x80 != 0 || formatByte & 0x40 != 0) {
    throw const PointCloudFormatException(
      'a compressed (LAZ) file; read it with a LAZ reader',
    );
  }
  final format = formatByte & 0x3F;
  final recordLength = data.getUint16(105, Endian.little);
  var count = data.getUint32(107, Endian.little);
  if (versionMinor >= 4 && bytes.length >= 375 && count == 0) {
    count = data.getUint64(247, Endian.little);
  }
  final scaleX = data.getFloat64(131, Endian.little);
  final scaleY = data.getFloat64(139, Endian.little);
  final scaleZ = data.getFloat64(147, Endian.little);
  final offX = data.getFloat64(155, Endian.little);
  final offY = data.getFloat64(163, Endian.little);
  final offZ = data.getFloat64(171, Endian.little);
  final minX = data.getFloat64(187, Endian.little);
  final minY = data.getFloat64(203, Endian.little);
  final minZ = data.getFloat64(219, Endian.little);
  if (format > 10) {
    throw PointCloudFormatException('point format $format');
  }
  if (offsetToPoints + count * recordLength > bytes.length) {
    throw PointCloudFormatException(
      'the header promises $count points of $recordLength bytes and the file '
      'ends before them',
    );
  }

  // Where each format keeps its colour: after the GPS time in 3, 5, 7, 8
  // and 10, straight after the core record in 2; none in 0, 1, 4, 6, 9.
  final int? rgbAt = switch (format) {
    2 => 20,
    3 || 5 => 28,
    7 || 8 || 10 => 30,
    _ => null,
  };
  final positions = Float32List(count * 3);
  final colors = Uint8List(count * 4);
  var intensityMax = 1;
  for (var n = 0; n < count; n++) {
    final at = offsetToPoints + n * recordLength;
    final x = data.getInt32(at, Endian.little) * scaleX + offX;
    final y = data.getInt32(at + 4, Endian.little) * scaleY + offY;
    final z = data.getInt32(at + 8, Endian.little) * scaleZ + offZ;
    positions[n * 3] = x - minX;
    positions[n * 3 + 1] = y - minY;
    positions[n * 3 + 2] = z - minZ;
    if (rgbAt != null) {
      colors[n * 4] = data.getUint16(at + rgbAt, Endian.little) >> 8;
      colors[n * 4 + 1] = data.getUint16(at + rgbAt + 2, Endian.little) >> 8;
      colors[n * 4 + 2] = data.getUint16(at + rgbAt + 4, Endian.little) >> 8;
    } else {
      final i = data.getUint16(at + 12, Endian.little);
      colors[n * 4] = i >> 8;
      if (i > intensityMax) intensityMax = i;
    }
    colors[n * 4 + 3] = 255;
  }
  if (rgbAt == null) {
    // Intensity spans whatever the scanner wrote; stretched to the byte.
    for (var n = 0; n < count; n++) {
      final at = offsetToPoints + n * recordLength;
      final g = (data.getUint16(at + 12, Endian.little) * 255 ~/ intensityMax)
          .clamp(0, 255);
      colors
        ..[n * 4] = g
        ..[n * 4 + 1] = g
        ..[n * 4 + 2] = g;
    }
  }
  return PointCloud(
    positions: positions,
    colors: colors,
    origin: WorldPosition(minX, minY, minZ),
  );
}
