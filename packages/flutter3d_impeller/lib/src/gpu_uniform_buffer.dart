/// The range `PassEncoder.bindUniformBuffer` binds on flutter_gpu, checked
/// before anything reaches it: [impellerUniformRange].
///
/// **flutter_gpu's `bindUniform` takes any `BufferView`.** It routes every
/// view through `DeviceBuffer`'s own bind, whether the view came from the
/// per-frame `HostBuffer` or from a buffer the application made, so a block
/// that lives in a `createBuffer` buffer binds with no copy and no emplace:
/// a material's or a light's block written once and bound every frame. What
/// flutter_gpu does not check is everything the contract asks for, so it is
/// checked here, with the words WebGL2 and WebGPU refuse in.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

/// The bytes a `bindUniformBuffer` of [sizeInBytes] bytes from
/// [offsetInBytes] binds, out of a buffer of [bufferLength] bytes made with
/// [usage]: [sizeInBytes], or the rest of the buffer where it is null.
///
/// Throws an [ArgumentError] for a buffer not made with
/// [BufferUsage.uniform] or an offset that is not a multiple of
/// [alignment] (`DeviceLimits.minUniformBufferOffsetAlignment`, which is
/// flutter_gpu's `minimumUniformByteAlignment` here), and a [RangeError]
/// for a range that does not lie inside the buffer.
int impellerUniformRange({
  required BufferUsage usage,
  required int bufferLength,
  required int offsetInBytes,
  required int? sizeInBytes,
  required int alignment,
}) {
  if (!usage.contains(BufferUsage.uniform)) {
    throw ArgumentError.value(
      usage,
      'buffer',
      'was not made with BufferUsage.uniform',
    );
  }
  final length = sizeInBytes ?? bufferLength - offsetInBytes;
  if (offsetInBytes < 0 ||
      length < 0 ||
      offsetInBytes + length > bufferLength) {
    throw RangeError(
      '$length bytes from $offsetInBytes do not lie inside a '
      '$bufferLength-byte buffer',
    );
  }
  if (alignment > 0 && offsetInBytes % alignment != 0) {
    throw ArgumentError.value(
      offsetInBytes,
      'offsetInBytes',
      'is not a multiple of minUniformBufferOffsetAlignment ($alignment)',
    );
  }
  return length;
}
