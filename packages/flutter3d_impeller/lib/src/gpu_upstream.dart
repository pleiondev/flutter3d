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
/// floor for every app, so it is asked by the context members it added,
/// never by a type this package cannot import. What the probe finds is
/// reported as [DeviceFeature]s in `GpuRenderBackend.upstreamFeatures` and
/// in the words of every refusal; what the backend drives is in
/// `GpuRenderBackend.features`. Texture arrays and binding sets move there
/// when the backend drives them.
///
/// **Compute is driven since 1.0.0-rc.4, on Flutter beta, behind a flag.**
/// `ComputeEncoder` maps onto the merged `ComputePass` with no HAL change
/// (`gpu_compute_encoder.dart`, through `dynamic`, so the package still
/// compiles on 3.50). The device lists `DeviceFeature.compute` where the
/// running flutter_gpu has the pass ([FlutterGpuReach.computePass]) and the
/// engine's bundle carries its compute stages, which the build compiles
/// only with the user define `impellerCompute: true` under
/// `hooks: user_defines: flutter3d_impeller:` and only with an SDK whose
/// flutter_gpu has the pass. Everywhere else every compute call is refused
/// with [FlutterGpuReach.computeRefusal], which says which of the three is
/// missing.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

/// The upstream change that gives flutter_gpu its compute pass.
const String flutterGpuComputePr = 'flutter/flutter#193805';

/// The user define that compiles the engine's compute stages into its
/// bundle: `hooks: user_defines: flutter3d_impeller: impellerCompute: true`.
const String impellerComputeDefine = 'impellerCompute';

/// The first Flutter whose flutter_gpu has [flutterGpuComputePr]'s compute
/// pass: a beta, with no stable carrying it yet.
const String flutterGpuComputeFlutter = '3.51.0-0.1.pre (beta)';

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
    this.computeApi = false,
    this.computePass = false,
    this.textureArrays = false,
    this.bindingSets = false,
    this.cachedSlots = false,
  });

  /// Asks [context], a `gpu.GpuContext`, and, where one is handed in,
  /// [shader], a `gpu.Shader`: a compute API where the context has
  /// `createComputePipeline`, a compute pass where it also answers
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
        computeApi: _has(context, (dynamic c) => c.createComputePipeline),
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

  /// flutter_gpu here has the compute API of [flutterGpuComputePr], whether
  /// or not this context runs it: false on every stable to 3.50.
  final bool computeApi;

  /// flutter_gpu here has a compute pass and the context can run one: Metal
  /// and Vulkan on a Flutter with [computeApi]; never OpenGL ES.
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

  /// Why the backend refuses compute, in words that say what is missing:
  /// the API on this Flutter, the device's compute (OpenGL ES), or, where
  /// both are there, the compute stages the build leaves out unless
  /// [impellerComputeDefine] is set ([stages] false).
  String computeRefusal({bool stages = false}) => !computeApi
      ? 'flutter_gpu has no compute pass on this Flutter: '
            '$flutterGpuComputePr adds it, from Flutter '
            '$flutterGpuComputeFlutter and on no stable yet. On such a '
            'Flutter, set hooks: user_defines: flutter3d_impeller: '
            '$impellerComputeDefine: true (and the same under the '
            'application\'s own name where flutter3d_build\'s hook writes '
            'the bundle) and build again. Splats sort on the CPU here'
      : !computePass
      ? 'this flutter_gpu context runs no compute (supportsCompute is '
            'false): Impeller computes on Metal and Vulkan, and its OpenGL ES '
            'backend has no compute and is not getting it. Splats sort on '
            'the CPU here'
      : stages
      ? 'compute is on here'
      : 'this Flutter\'s flutter_gpu has a compute pass '
            '($flutterGpuComputePr), and the engine\'s bundle was built '
            'without its compute stages: set hooks: user_defines: '
            'flutter3d_impeller: $impellerComputeDefine: true in the '
            'application\'s pubspec (and the same under the application\'s '
            'own name where flutter3d_build\'s hook writes the bundle) and '
            'build again. Splats sort on the CPU here';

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
      other.computeApi == computeApi &&
      other.computePass == computePass &&
      other.textureArrays == textureArrays &&
      other.bindingSets == bindingSets &&
      other.cachedSlots == cachedSlots;

  @override
  int get hashCode => Object.hash(
    computeApi,
    computePass,
    textureArrays,
    bindingSets,
    cachedSlots,
  );

  @override
  String toString() =>
      'FlutterGpuReach(computeApi: $computeApi, computePass: $computePass, '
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

/// What flutter_gpu says about compute on a context that runs it — see
/// [flutterGpuComputeLimits].
typedef FlutterGpuComputeLimits = ({
  int invocations,
  int sizeX,
  int sizeY,
  int sizeZ,
  int groups,
  int sharedBytes,
  int storageAlignment,
});

/// What [context], a `gpu.GpuContext` with [FlutterGpuReach.computePass],
/// says about compute, asked by name as the probe asks: the most
/// invocations a workgroup runs, its size and count along each axis, its
/// shared memory, and the storage buffer offset alignment.
FlutterGpuComputeLimits flutterGpuComputeLimits(Object context) {
  // Dynamic for the probe's reason: the floor's GpuContext has none of
  // these members.
  final dynamic c = context;
  // ignore: avoid_dynamic_calls
  final dynamic size = c.maxComputeWorkgroupSize;
  // ignore: avoid_dynamic_calls
  final dynamic count = c.maxComputeWorkgroupCount;
  // ignore: avoid_dynamic_calls
  final counts = <int>[count.x as int, count.y as int, count.z as int];
  return (
    // ignore: avoid_dynamic_calls
    invocations: c.maxComputeWorkgroupInvocations as int,
    // ignore: avoid_dynamic_calls
    sizeX: size.x as int,
    // ignore: avoid_dynamic_calls
    sizeY: size.y as int,
    // ignore: avoid_dynamic_calls
    sizeZ: size.z as int,
    // The contract has one count for every axis: the least of the three.
    groups: counts.reduce((int a, int b) => a < b ? a : b),
    // ignore: avoid_dynamic_calls
    sharedBytes: c.maxComputeSharedMemorySizeInBytes as int,
    // ignore: avoid_dynamic_calls
    storageAlignment: c.minimumStorageBufferByteAlignment as int,
  );
}
