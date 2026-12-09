/// Index and vertex formats: how a mesh's bytes are shaped, translated to and
/// from flutter_gpu's vocabulary.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;

import 'gpu_refusal.dart' show impellerRefusal;

/// Maps the engine's [IndexType] to its `package:flutter_gpu` equivalent.
extension IndexTypeToGpu on IndexType {
  /// Returns flutter_gpu's index type of the same name. Throws a
  /// [DeviceResourceException] for a value flutter_gpu has none for.
  gpu.IndexType toGpu() => switch (this) {
    IndexType.int16 => gpu.IndexType.int16,
    IndexType.int32 => gpu.IndexType.int32,
    _ => throw impellerRefusal(
      'toGpu',
      'flutter_gpu has no index type for $this',
    ),
  };
}

/// Maps `package:flutter_gpu`'s index type back to the engine's [IndexType].
extension IndexTypeFromGpu on gpu.IndexType {
  /// Returns the engine's index type of the same name; every value has one.
  IndexType toEngine() => switch (this) {
    gpu.IndexType.int16 => IndexType.int16,
    gpu.IndexType.int32 => IndexType.int32,
  };
}

/// Maps the engine's [VertexFormat] to its `package:flutter_gpu` equivalent.
extension VertexFormatToGpu on VertexFormat {
  /// Returns flutter_gpu's vertex format of the same name. Throws a
  /// [DeviceResourceException] for a value flutter_gpu has none for.
  gpu.VertexFormat toGpu() => switch (this) {
    VertexFormat.float32 => gpu.VertexFormat.float32,
    VertexFormat.float32x2 => gpu.VertexFormat.float32x2,
    VertexFormat.float32x3 => gpu.VertexFormat.float32x3,
    VertexFormat.float32x4 => gpu.VertexFormat.float32x4,
    VertexFormat.uint32 => gpu.VertexFormat.uint32,
    VertexFormat.uint32x2 => gpu.VertexFormat.uint32x2,
    VertexFormat.uint32x3 => gpu.VertexFormat.uint32x3,
    VertexFormat.uint32x4 => gpu.VertexFormat.uint32x4,
    VertexFormat.sint32 => gpu.VertexFormat.sint32,
    VertexFormat.sint32x2 => gpu.VertexFormat.sint32x2,
    VertexFormat.sint32x3 => gpu.VertexFormat.sint32x3,
    VertexFormat.sint32x4 => gpu.VertexFormat.sint32x4,
    _ => throw impellerRefusal(
      'toGpu',
      'flutter_gpu has no vertex format for $this',
    ),
  };
}

/// Maps `package:flutter_gpu`'s vertex format back to the engine's
/// [VertexFormat].
extension VertexFormatFromGpu on gpu.VertexFormat {
  /// Returns the engine's vertex format of the same name; every value has one.
  VertexFormat toEngine() => switch (this) {
    gpu.VertexFormat.float32 => VertexFormat.float32,
    gpu.VertexFormat.float32x2 => VertexFormat.float32x2,
    gpu.VertexFormat.float32x3 => VertexFormat.float32x3,
    gpu.VertexFormat.float32x4 => VertexFormat.float32x4,
    gpu.VertexFormat.uint32 => VertexFormat.uint32,
    gpu.VertexFormat.uint32x2 => VertexFormat.uint32x2,
    gpu.VertexFormat.uint32x3 => VertexFormat.uint32x3,
    gpu.VertexFormat.uint32x4 => VertexFormat.uint32x4,
    gpu.VertexFormat.sint32 => VertexFormat.sint32,
    gpu.VertexFormat.sint32x2 => VertexFormat.sint32x2,
    gpu.VertexFormat.sint32x3 => VertexFormat.sint32x3,
    gpu.VertexFormat.sint32x4 => VertexFormat.sint32x4,
  };
}

/// Maps the engine's [VertexStepMode] to its `package:flutter_gpu` equivalent.
extension VertexStepModeToGpu on VertexStepMode {
  /// Returns flutter_gpu's step mode of the same name. Throws a
  /// [DeviceResourceException] for a value flutter_gpu has none for.
  gpu.VertexStepMode toGpu() => switch (this) {
    VertexStepMode.vertex => gpu.VertexStepMode.vertex,
    VertexStepMode.instance => gpu.VertexStepMode.instance,
    _ => throw impellerRefusal(
      'toGpu',
      'flutter_gpu has no vertex step mode for $this',
    ),
  };
}

/// Maps `package:flutter_gpu`'s step mode back to the engine's
/// [VertexStepMode].
extension VertexStepModeFromGpu on gpu.VertexStepMode {
  /// Returns the engine's step mode of the same name; every value has one.
  VertexStepMode toEngine() => switch (this) {
    gpu.VertexStepMode.vertex => VertexStepMode.vertex,
    gpu.VertexStepMode.instance => VertexStepMode.instance,
  };
}

/// The whole layout, which is a structure rather than an enum and so is
/// translated by construction rather than by a `switch`.
extension VertexLayoutSpecToGpu on VertexLayoutDescriptor {
  /// Returns a flutter_gpu layout with the same buffers and attributes, each
  /// format and step mode translated. Throws a [DeviceResourceException] for a
  /// format or step mode flutter_gpu has none for.
  gpu.VertexLayout toGpu() => gpu.VertexLayout(
    buffers: <gpu.VertexBuffer>[
      for (final buffer in buffers)
        gpu.VertexBuffer(
          strideInBytes: buffer.strideInBytes,
          stepMode: buffer.stepMode.toGpu(),
          attributes: <gpu.VertexAttribute>[
            for (final attribute in buffer.attributes)
              gpu.VertexAttribute(
                name: attribute.name,
                format: attribute.format.toGpu(),
                offsetInBytes: attribute.offsetInBytes,
              ),
          ],
        ),
    ],
  );
}
