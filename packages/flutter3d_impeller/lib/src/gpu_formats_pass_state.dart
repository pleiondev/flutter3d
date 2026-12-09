/// Pass and pipeline state — load and store actions, rasteriser and blend
/// settings — translated to flutter_gpu's vocabulary.
///
/// Write-only, so no reverse mapping here: nothing in this engine ever reads
/// this state back off a device. See the library comment on
/// `gpu_formats.dart`.
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;

import 'gpu_refusal.dart' show impellerRefusal;

/// Maps the engine's [LoadAction] to its `package:flutter_gpu` equivalent.
extension LoadActionToGpu on LoadAction {
  /// Returns flutter_gpu's load action of the same name. Throws a
  /// [DeviceResourceException] for a value flutter_gpu has none for.
  gpu.LoadAction toGpu() => switch (this) {
    LoadAction.dontCare => gpu.LoadAction.dontCare,
    LoadAction.load => gpu.LoadAction.load,
    LoadAction.clear => gpu.LoadAction.clear,
    _ => throw impellerRefusal(
      'toGpu',
      'flutter_gpu has no load action for $this',
    ),
  };
}

/// Maps the engine's [StoreAction] to its `package:flutter_gpu` equivalent.
extension StoreActionToGpu on StoreAction {
  /// Returns flutter_gpu's store action of the same name. Throws a
  /// [DeviceResourceException] for a value flutter_gpu has none for.
  gpu.StoreAction toGpu() => switch (this) {
    StoreAction.dontCare => gpu.StoreAction.dontCare,
    StoreAction.store => gpu.StoreAction.store,
    StoreAction.multisampleResolve => gpu.StoreAction.multisampleResolve,
    StoreAction.storeAndMultisampleResolve =>
      gpu.StoreAction.storeAndMultisampleResolve,
    _ => throw impellerRefusal(
      'toGpu',
      'flutter_gpu has no store action for $this',
    ),
  };
}

/// Maps the engine's [PrimitiveType] to its `package:flutter_gpu` equivalent.
extension PrimitiveTypeToGpu on PrimitiveType {
  /// Returns flutter_gpu's primitive type of the same name. Throws a
  /// [DeviceResourceException] for a value flutter_gpu has none for.
  gpu.PrimitiveType toGpu() => switch (this) {
    PrimitiveType.triangle => gpu.PrimitiveType.triangle,
    PrimitiveType.triangleStrip => gpu.PrimitiveType.triangleStrip,
    PrimitiveType.line => gpu.PrimitiveType.line,
    PrimitiveType.lineStrip => gpu.PrimitiveType.lineStrip,
    PrimitiveType.point => gpu.PrimitiveType.point,
    _ => throw impellerRefusal(
      'toGpu',
      'flutter_gpu has no primitive type for $this',
    ),
  };
}

/// Maps the engine's [CullMode] to its `package:flutter_gpu` equivalent.
extension CullModeToGpu on CullMode {
  /// Returns flutter_gpu's cull mode of the same name. Throws a
  /// [DeviceResourceException] for a value flutter_gpu has none for.
  gpu.CullMode toGpu() => switch (this) {
    CullMode.none => gpu.CullMode.none,
    CullMode.frontFace => gpu.CullMode.frontFace,
    CullMode.backFace => gpu.CullMode.backFace,
    _ => throw impellerRefusal(
      'toGpu',
      'flutter_gpu has no cull mode for $this',
    ),
  };
}

/// Maps the engine's [WindingOrder] to its `package:flutter_gpu` equivalent.
extension WindingOrderToGpu on WindingOrder {
  /// Returns flutter_gpu's winding order of the same name. Every value has one.
  gpu.WindingOrder toGpu() => switch (this) {
    WindingOrder.clockwise => gpu.WindingOrder.clockwise,
    WindingOrder.counterClockwise => gpu.WindingOrder.counterClockwise,
  };
}

/// Maps the engine's [PolygonMode] to its `package:flutter_gpu` equivalent.
extension PolygonModeToGpu on PolygonMode {
  /// Returns flutter_gpu's polygon mode of the same name. Throws a
  /// [DeviceResourceException] for a value flutter_gpu has none for.
  gpu.PolygonMode toGpu() => switch (this) {
    PolygonMode.fill => gpu.PolygonMode.fill,
    PolygonMode.line => gpu.PolygonMode.line,
    _ => throw impellerRefusal(
      'toGpu',
      'flutter_gpu has no polygon mode for $this',
    ),
  };
}

/// Maps the engine's [CompareFunction] to its `package:flutter_gpu`
/// equivalent.
extension CompareFunctionToGpu on CompareFunction {
  /// Returns flutter_gpu's compare function of the same name. Every value has
  /// one.
  gpu.CompareFunction toGpu() => switch (this) {
    CompareFunction.never => gpu.CompareFunction.never,
    CompareFunction.always => gpu.CompareFunction.always,
    CompareFunction.less => gpu.CompareFunction.less,
    CompareFunction.equal => gpu.CompareFunction.equal,
    CompareFunction.lessEqual => gpu.CompareFunction.lessEqual,
    CompareFunction.greater => gpu.CompareFunction.greater,
    CompareFunction.notEqual => gpu.CompareFunction.notEqual,
    CompareFunction.greaterEqual => gpu.CompareFunction.greaterEqual,
  };
}

/// Maps the engine's [StencilOperation] to its `package:flutter_gpu`
/// equivalent.
extension StencilOperationToGpu on StencilOperation {
  /// Returns flutter_gpu's stencil operation of the same name. Throws a
  /// [DeviceResourceException] for a value flutter_gpu has none for.
  gpu.StencilOperation toGpu() => switch (this) {
    StencilOperation.keep => gpu.StencilOperation.keep,
    StencilOperation.zero => gpu.StencilOperation.zero,
    StencilOperation.setToReferenceValue =>
      gpu.StencilOperation.setToReferenceValue,
    StencilOperation.incrementClamp => gpu.StencilOperation.incrementClamp,
    StencilOperation.decrementClamp => gpu.StencilOperation.decrementClamp,
    StencilOperation.invert => gpu.StencilOperation.invert,
    StencilOperation.incrementWrap => gpu.StencilOperation.incrementWrap,
    StencilOperation.decrementWrap => gpu.StencilOperation.decrementWrap,
    _ => throw impellerRefusal(
      'toGpu',
      'flutter_gpu has no stencil operation for $this',
    ),
  };
}

/// Maps the engine's [StencilState] to a `package:flutter_gpu`
/// `StencilConfig`, field for field.
///
/// A fresh object per call rather than a cache like the sampler's: the x-ray
/// stage sets this a handful of times per frame, not hundreds, and
/// `setStencilConfig` reads the fields out at once rather than holding the
/// object.
extension StencilStateToGpu on StencilState {
  /// Returns a new `StencilConfig` with the compare function, the three
  /// operations and both masks translated.
  gpu.StencilConfig toGpu() => gpu.StencilConfig(
    compareFunction: compare.toGpu(),
    stencilFailureOperation: failOp.toGpu(),
    depthFailureOperation: depthFailOp.toGpu(),
    depthStencilPassOperation: passOp.toGpu(),
    readMask: readMask,
    writeMask: writeMask,
  );
}

/// Maps the engine's [BlendFactor] to its `package:flutter_gpu` equivalent.
extension BlendFactorToGpu on BlendFactor {
  /// Returns flutter_gpu's blend factor of the same name. Throws an
  /// [UnsupportedCapabilityException] for the four second-source factors, which
  /// flutter_gpu lacks, and a [DeviceResourceException] for any other value it
  /// has none for.
  gpu.BlendFactor toGpu() => switch (this) {
    BlendFactor.zero => gpu.BlendFactor.zero,
    BlendFactor.one => gpu.BlendFactor.one,
    BlendFactor.sourceColor => gpu.BlendFactor.sourceColor,
    BlendFactor.oneMinusSourceColor => gpu.BlendFactor.oneMinusSourceColor,
    BlendFactor.sourceAlpha => gpu.BlendFactor.sourceAlpha,
    BlendFactor.oneMinusSourceAlpha => gpu.BlendFactor.oneMinusSourceAlpha,
    BlendFactor.destinationColor => gpu.BlendFactor.destinationColor,
    BlendFactor.oneMinusDestinationColor =>
      gpu.BlendFactor.oneMinusDestinationColor,
    BlendFactor.destinationAlpha => gpu.BlendFactor.destinationAlpha,
    BlendFactor.oneMinusDestinationAlpha =>
      gpu.BlendFactor.oneMinusDestinationAlpha,
    BlendFactor.sourceAlphaSaturated => gpu.BlendFactor.sourceAlphaSaturated,
    BlendFactor.blendColor => gpu.BlendFactor.blendColor,
    BlendFactor.oneMinusBlendColor => gpu.BlendFactor.oneMinusBlendColor,
    BlendFactor.blendAlpha => gpu.BlendFactor.blendAlpha,
    BlendFactor.oneMinusBlendAlpha => gpu.BlendFactor.oneMinusBlendAlpha,
    // TODO(impeller): flutter_gpu's BlendFactor has no second-source factors
    // and its pipelines no second fragment output — unblocked by an upstream
    // flutter_gpu BlendFactor.source1* (dual-source blending) API.
    BlendFactor.source1Color ||
    BlendFactor.oneMinusSource1Color ||
    BlendFactor.source1Alpha ||
    BlendFactor.oneMinusSource1Alpha => throw UnsupportedCapabilityException(
      DeviceFeature.dualSourceBlending,
      backend: 'Impeller',
      reason:
          'flutter_gpu has no BlendFactor.$name and no second fragment '
          'output to read it from',
    ),
    _ => throw impellerRefusal(
      'toGpu',
      'flutter_gpu has no blend factor for $this',
    ),
  };
}

/// Maps the engine's [BlendOperation] to its `package:flutter_gpu` equivalent.
extension BlendOperationToGpu on BlendOperation {
  /// Returns flutter_gpu's blend operation of the same name. Throws an
  /// [UnsupportedCapabilityException] for `min` and `max`, which flutter_gpu
  /// lacks, and a [DeviceResourceException] for any other value it has none
  /// for.
  gpu.BlendOperation toGpu() => switch (this) {
    BlendOperation.add => gpu.BlendOperation.add,
    BlendOperation.subtract => gpu.BlendOperation.subtract,
    BlendOperation.reverseSubtract => gpu.BlendOperation.reverseSubtract,
    // TODO(impeller): flutter_gpu's BlendOperation stops at reverseSubtract —
    // unblocked by upstream flutter_gpu gaining min and max, which Impeller's
    // own blend descriptor and both its APIs already have.
    BlendOperation.min ||
    BlendOperation.max => throw UnsupportedCapabilityException(
      DeviceFeature.minMaxBlend,
      backend: 'Impeller',
      reason: 'flutter_gpu has no BlendOperation.$name',
    ),
    _ => throw impellerRefusal(
      'toGpu',
      'flutter_gpu has no blend operation for $this',
    ),
  };
}
