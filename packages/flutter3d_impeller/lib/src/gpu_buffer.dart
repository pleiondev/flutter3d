/// `GraphicsDevice.createBuffer` on flutter_gpu: a host-visible
/// `DeviceBuffer`, and the host's copy of what it holds.
///
/// **The host copy is the buffer's contents until a compute pass binds it.**
/// Without compute nothing but the host ever writes a buffer here: no copy
/// into a buffer anyone can read and no query resolve — each refused by
/// name. So every byte the `DeviceBuffer` holds arrived through
/// [GpuBuffer.write], which writes both, and `readBuffer` answering from
/// the copy is answering what the buffer holds. Since 1.0.0-rc.4 a compute
/// pass may write one ([writtenOnDevice]), and from then on `readBuffer`
/// reads it off the GPU (`readGpuBuffer` in `gpu_compute_encoder.dart`).
library;

import 'dart:typed_data';

import 'package:flutter_gpu/gpu.dart' as gpu;

/// What `StorageBuffer.backend` carries for a buffer this backend made.
final class GpuBuffer {
  /// A buffer of [lengthInBytes] bytes on both sides, zeroed on the host. The
  /// device side is rounded up to whole four-byte words, four at the least.
  GpuBuffer(int lengthInBytes)
    : host = Uint8List(lengthInBytes),
      // flutter_gpu refuses an empty allocation; a zero-length buffer is a
      // legitimate contract value, so it gets four bytes nobody can reach.
      // Whole words, so a read off the GPU copies whole RGBA8 texels.
      device = gpu.gpuContext.createDeviceBuffer(
        gpu.StorageMode.hostVisible,
        lengthInBytes == 0 ? 4 : (lengthInBytes + 3) & ~3,
      );

  /// Whether a compute pass has had it bound, and so may have written it:
  /// the host copy is then no longer what the buffer holds.
  bool writtenOnDevice = false;

  /// What a draw binds.
  final gpu.DeviceBuffer device;

  /// The bytes [device] holds, written alongside it — see the library doc.
  final Uint8List host;

  /// Writes [bytes] at [offsetInBytes] into both, flushing the device side:
  /// on unified memory a no-op, on a discrete GPU what moves the bytes across.
  void write(int offsetInBytes, ByteData bytes) {
    if (bytes.lengthInBytes == 0) return;
    host.setRange(
      offsetInBytes,
      offsetInBytes + bytes.lengthInBytes,
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
    final ok = device.overwrite(bytes, destinationOffsetInBytes: offsetInBytes);
    if (!ok) {
      throw StateError(
        'DeviceBuffer.overwrite refused ${bytes.lengthInBytes} bytes at '
        '$offsetInBytes',
      );
    }
    device.flush(
      offsetInBytes: offsetInBytes,
      lengthInBytes: bytes.lengthInBytes,
    );
  }

  /// A copy of [length] bytes from [offset].
  ByteData read(int offset, int length) => ByteData.sublistView(
    Uint8List.fromList(host.sublist(offset, offset + length)),
  );
}
