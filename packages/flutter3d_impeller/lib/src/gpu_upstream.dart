/// What the flutter_gpu an app runs on offers past the Flutter floor this
/// backend is written against, found at run time: [FlutterGpuReach].
///
/// **One floor, read at run time.** flutter_gpu ships inside the Flutter
/// SDK, so the API this package can name is the one on the oldest Flutter
/// it supports. Four facilities this backend's HAL room was shaped for have
/// since merged upstream: the compute pass (flutter/flutter#193805, merged
/// 2026-10-26, on no stable before 3.53), 2D texture arrays
/// (flutter/flutter#190036), binding sets (flutter/flutter#190400) and
/// uniform slots that cache their reflection index
/// (flutter/flutter#189820), the last three in Flutter 3.50. The floor is
/// 3.50 now, so the last three are in every SDK this package resolves on:
/// `TextureType.texture2DArray` is named directly, and what is left to ask
/// is whether the device can make an array (`doesSupportTextureArrays`).
/// The compute pass is still past the floor, and naming it would raise the
/// floor for every app, so it is asked by the context member it added,
/// never by a type this package cannot import. What the probe finds is
/// reported as [DeviceFeature]s in `GpuRenderBackend.upstreamFeatures` and
/// in the words of every refusal; what the backend drives stays in
/// `GpuRenderBackend.features`, which has none of them yet. Texture arrays
/// and binding sets move into `features` when the backend drives them, and
/// `ComputeEncoder` maps onto the merged `ComputePass` when the floor
/// reaches 3.53, with no HAL change.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

/// The upstream change that gives flutter_gpu its compute pass.
const String flutterGpuComputePr = 'flutter/flutter#193805';

/// The upstream change that gives flutter_gpu 2D texture arrays.
const String flutterGpuTextureArraysPr = 'flutter/flutter#190036';

/// The upstream change that gives flutter_gpu binding sets.
const String flutterGpuBindingSetsPr = 'flutter/flutter#190400';

/// The upstream change that makes a flutter_gpu uniform slot cache its
/// reflection index.
const String flutterGpuCachedSlotsPr = 'flutter/flutter#189820';

/// What the running flutter_gpu has beyond the floor: each answer is the
/// SDK's own, asked by name at run time.
final class FlutterGpuReach {
  /// The answers given.
  const FlutterGpuReach({
    this.computePass = false,
    this.textureArrays = false,
    this.bindingSets = false,
    this.cachedSlots = false,
  });

  /// Asks [context], a `gpu.GpuContext`, and, where one is handed in,
  /// [shader], a `gpu.Shader`: a compute pass where the context answers
  /// `supportsCompute` true, texture arrays where it answers
  /// `doesSupportTextureArrays` true (flutter_gpu has `texture2DArray` on
  /// every Flutter from the floor, so the device is the whole question),
  /// binding sets where the context has `createBindingSet`, and cached
  /// slots where the shader hands out the same `UniformSlot` twice for one
  /// name. A member the object does not have is an answer of no, and so is
  /// a missing [shader].
  factory FlutterGpuReach.probe(Object context, {Object? shader}) =>
      FlutterGpuReach(
        // Dynamic on purpose: the floor's GpuContext has no `supportsCompute`,
        // so a typed call would not compile there, and a missing member is the
        // answer. The others are asked the same way so that a stand-in context
        // answers them in a test on the VM.
        // ignore: avoid_dynamic_calls
        computePass: _answers(context, (dynamic c) => c.supportsCompute),
        textureArrays: _answers(
          context,
          // ignore: avoid_dynamic_calls
          (dynamic c) => c.doesSupportTextureArrays,
        ),
        // The tear-off, never the call: making a set needs slots and buffers,
        // and having the method is the whole question.
        // ignore: avoid_dynamic_calls
        bindingSets: _has(context, (dynamic c) => c.createBindingSet),
        // 3.50 memoizes the slot per name so its cached index survives from one
        // draw to the next; a flutter_gpu before it made a new slot at every
        // call. Neither call reaches the native side.
        cachedSlots: shader != null && _answers(shader, _slotsMemoized),
      );

  /// The answer of a context that has none of them: nothing to drive.
  static const FlutterGpuReach floor = FlutterGpuReach();

  /// flutter_gpu here has a compute pass and the context can run one.
  final bool computePass;

  /// flutter_gpu here has 2D texture arrays and the context can make one.
  final bool textureArrays;

  /// flutter_gpu here makes binding sets: a material's uniforms and textures
  /// resolved once and bound with one call.
  final bool bindingSets;

  /// flutter_gpu here keeps one uniform slot per name, with its reflection
  /// index cached after the first bind, so the per-stage slot cache of
  /// `gpu_uniform_layout.dart` stops saving anything. Not a [DeviceFeature]:
  /// it changes what a bind costs, not what a device can draw, so it is in
  /// [toString] and not in [features].
  final bool cachedSlots;

  /// What this flutter_gpu has, as the features the backend would list for
  /// it.
  Set<DeviceFeature> get features =>
      Set<DeviceFeature>.unmodifiable(<DeviceFeature>[
        if (computePass) DeviceFeature.compute,
        if (textureArrays) DeviceFeature.textureArrays,
        if (bindingSets) DeviceFeature.bindingSets,
      ]);

  /// Why the backend refuses compute, in words that say what this Flutter
  /// has and when the feature lights up.
  String get computeRefusal => computePass
      ? 'this Flutter\'s flutter_gpu has a compute pass ($flutterGpuComputePr), '
            'and this release is built for the supported Flutter stable, '
            'which does not; it lights up when that stable carries '
            '$flutterGpuComputePr. Splats sort on the CPU here'
      : 'flutter_gpu has no compute pass on this Flutter; '
            '$flutterGpuComputePr adds it and is not yet on the supported '
            'Flutter stable, and compute lights up when it is. Splats sort on '
            'the CPU here';

  /// Why the backend refuses a 2D texture array, as [computeRefusal] does.
  String get textureArraysRefusal => textureArrays
      ? 'this Flutter\'s flutter_gpu has 2D texture arrays '
            '($flutterGpuTextureArraysPr) and this device can make one, and '
            'this backend does not create one yet; they light up when it does'
      : 'this device\'s flutter_gpu context cannot make a 2D texture array '
            '(doesSupportTextureArrays is false; $flutterGpuTextureArraysPr)';

  @override
  bool operator ==(Object other) =>
      other is FlutterGpuReach &&
      other.computePass == computePass &&
      other.textureArrays == textureArrays &&
      other.bindingSets == bindingSets &&
      other.cachedSlots == cachedSlots;

  @override
  int get hashCode =>
      Object.hash(computePass, textureArrays, bindingSets, cachedSlots);

  @override
  String toString() =>
      'FlutterGpuReach(computePass: $computePass, '
      'textureArrays: $textureArrays, bindingSets: $bindingSets, '
      'cachedSlots: $cachedSlots)';
}

/// The name the cached-slot probe asks for. A slot is made for any name,
/// declared or not, and nothing is resolved until it is bound.
const String _probeSlot = 'Flutter3dReachProbe';

/// Whether [ask] of [target] answers true, false where the member does not
/// exist on this SDK.
bool _answers(Object target, Object? Function(dynamic target) ask) {
  try {
    return ask(target) == true;
  } on NoSuchMethodError {
    return false;
  }
}

/// Whether [shader] hands out one slot object for one name twice running.
bool _slotsMemoized(dynamic shader) {
  // ignore: avoid_dynamic_calls
  final Object? first = shader.getUniformSlot(_probeSlot);
  // ignore: avoid_dynamic_calls
  return identical(first, shader.getUniformSlot(_probeSlot));
}

/// Whether [target] has the member [tearOff] reads: the tear-off is an
/// object where the member exists and a [NoSuchMethodError] where it does
/// not.
bool _has(Object target, Object? Function(dynamic target) tearOff) {
  try {
    return tearOff(target) != null;
  } on NoSuchMethodError {
    return false;
  }
}
