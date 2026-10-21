import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

/// The index sequence 0, 1, 2, … that a draw of unindexed vertices is made
/// through.
///
/// **`CommandEncoder.draw` in this engine is always indexed, and there is no
/// non-indexed path.** A draw with a vertex buffer and no index buffer bound
/// is a draw of nothing, silently. The renderer's debug overlay, `MeshOverlay`
/// and `SplatContributor` all draw vertex lists that way, and each keeps one
/// of these rather than its own copy of the growth arithmetic.
///
/// The buffer only grows. A grown buffer does not release the one before it
/// at once, because a draw encoded earlier in the same frame may still be
/// reading a slice of it; the outgrown ones are held until [release], which
/// gives back every buffer this ever uploaded when its owner is done.
final class IdentityIndices {
  /// The most vertices a 16-bit sequence covers: 0 to 65534. Not 65535,
  /// which a strip reads as its restart index.
  static const int shortLimit = 0xFFFF;

  /// The index type a view for [count] vertices is in: 16-bit while the
  /// sequence fits, so a draw of a few vertices needs no
  /// `DeviceFeature.indexUint32`; 32-bit past [shortLimit], which only a
  /// device with that feature draws.
  static IndexType typeFor(int count) =>
      count <= shortLimit ? IndexType.int16 : IndexType.int32;

  final _Sequence _short = _Sequence(wide: false);
  final _Sequence _wide = _Sequence(wide: true);

  /// A view over the sequence long enough for [count] vertices, in
  /// [typeFor]'s width, uploaded to [device] the first time [count]
  /// outgrows what is already there.
  GeometryBuffer view(GraphicsDevice device, int count) =>
      (count <= shortLimit ? _short : _wide).view(device, count);

  /// Gives the current buffers, and every one they outgrew, back to
  /// [device]; the next [view] uploads a fresh one.
  void release(GraphicsDevice device) {
    _short.release(device);
    _wide.release(device);
  }

  /// Drops the current buffers and every one they outgrew without giving
  /// them back, for a device that lost them; the next [view] uploads afresh.
  void forget() {
    _short.forget();
    _wide.forget();
  }
}

/// One width of [IdentityIndices]: a buffer that only grows.
final class _Sequence {
  _Sequence({required this.wide});

  /// Whether the indices are 32-bit; 16-bit, capped at
  /// [IdentityIndices.shortLimit] entries, otherwise.
  final bool wide;

  GeometryBuffer? _buffer;
  int _capacity = 0;

  /// Buffers a growth replaced, kept rather than dropped: nothing else holds
  /// them, so a buffer left out of here is one [release] can never return.
  final List<GeometryBuffer> _outgrown = <GeometryBuffer>[];

  int get _bytesPerIndex => wide ? 4 : 2;

  GeometryBuffer view(GraphicsDevice device, int count) {
    if (count > _capacity) {
      var capacity = math.max(_capacity * 2, 1024);
      while (capacity < count) {
        capacity *= 2;
      }
      if (!wide) capacity = math.min(capacity, IdentityIndices.shortLimit);
      final TypedData indices = wide
          ? (Uint32List(capacity)..setAll(0, _counting(capacity)))
          : (Uint16List(capacity)..setAll(0, _counting(capacity)));
      final previous = _buffer;
      if (previous != null) _outgrown.add(previous);
      _buffer = device.uploadGeometry(
        indices.buffer.asByteData(),
        GeometryUsage.indices,
      );
      _capacity = capacity;
    }
    return _buffer!.slice(length: count * _bytesPerIndex);
  }

  static Iterable<int> _counting(int n) => Iterable<int>.generate(n);

  void release(GraphicsDevice device) {
    final buffer = _buffer;
    if (buffer != null) device.releaseGeometry(buffer);
    _outgrown
      ..forEach(device.releaseGeometry)
      ..clear();
    _buffer = null;
    _capacity = 0;
  }

  void forget() {
    _outgrown.clear();
    _buffer = null;
    _capacity = 0;
  }
}
