/// What the flutter_gpu an app runs on offers past the Flutter floor this
/// backend is written against, found at run time: [FlutterGpuReach].
///
/// **One floor, read at run time.** flutter_gpu ships inside the Flutter
/// SDK, so the API this package can name is the one on the oldest Flutter
/// it supports. Two facilities this backend's HAL room was shaped for have
/// since merged upstream: the compute pass and binding sets
/// (flutter/flutter#193805, merged 2026-10-26) and 2D texture arrays
/// (flutter/flutter#190036, merged 2026-09-24). Neither is on the supported
/// Flutter stable yet, and naming either here would raise the floor for
/// every app. So the backend asks the running SDK instead: by the enum
/// value and the context getter each one added, never by a type it cannot
/// import. What it finds is reported as [DeviceFeature]s in
/// `GpuRenderBackend.upstreamFeatures` and in the words of every refusal;
/// what the backend drives stays in `GpuRenderBackend.features`, which on
/// the floor has neither. When the floor reaches a Flutter that carries
/// both, `ComputeEncoder` maps onto the merged `ComputePass` and binding
/// sets with no HAL change, and the two features move into `features`.
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

/// The upstream change that gives flutter_gpu its compute pass.
const String flutterGpuComputePr = 'flutter/flutter#193805';

/// The upstream change that gives flutter_gpu 2D texture arrays.
const String flutterGpuTextureArraysPr = 'flutter/flutter#190036';

/// What the running flutter_gpu has beyond the floor: each answer is the
/// SDK's own, asked by name at run time.
final class FlutterGpuReach {
  /// The answers given.
  const FlutterGpuReach({this.computePass = false, this.textureArrays = false});

  /// Asks [context], a `gpu.GpuContext`, and the names of flutter_gpu's
  /// `TextureType` values: a compute pass where the context answers
  /// `supportsCompute` true, texture arrays where `TextureType` has
  /// `texture2DArray` and the context answers `doesSupportTextureArrays`
  /// true. A getter the SDK does not have is an answer of no.
  factory FlutterGpuReach.probe(
    Object context, {
    required Iterable<String> textureTypes,
  }) => FlutterGpuReach(
    // Dynamic on purpose: the floor's GpuContext has neither getter, so a
    // typed call would not compile there, and a missing one is the answer.
    // ignore: avoid_dynamic_calls
    computePass: _answers(context, (dynamic c) => c.supportsCompute),
    textureArrays:
        textureTypes.contains('texture2DArray') &&
        // ignore: avoid_dynamic_calls
        _answers(context, (dynamic c) => c.doesSupportTextureArrays),
  );

  /// The floor's answer: nothing past it.
  static const FlutterGpuReach floor = FlutterGpuReach();

  /// flutter_gpu here has a compute pass and the context can run one.
  final bool computePass;

  /// flutter_gpu here has 2D texture arrays and the context can make one.
  final bool textureArrays;

  /// What this flutter_gpu has, as the features the backend would list for
  /// it.
  Set<DeviceFeature> get features =>
      Set<DeviceFeature>.unmodifiable(<DeviceFeature>[
        if (computePass) DeviceFeature.compute,
        if (textureArrays) DeviceFeature.textureArrays,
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
            '($flutterGpuTextureArraysPr), and this release is built for the '
            'supported Flutter stable, which does not; they light up when '
            'that stable carries $flutterGpuTextureArraysPr'
      : 'flutter_gpu has no 2D texture array on this Flutter; '
            '$flutterGpuTextureArraysPr adds it and is not yet on the '
            'supported Flutter stable, and arrays light up when it is';

  @override
  bool operator ==(Object other) =>
      other is FlutterGpuReach &&
      other.computePass == computePass &&
      other.textureArrays == textureArrays;

  @override
  int get hashCode => Object.hash(computePass, textureArrays);

  @override
  String toString() =>
      'FlutterGpuReach(computePass: $computePass, '
      'textureArrays: $textureArrays)';
}

/// Whether [ask] of [context] answers true, false where the getter does not
/// exist on this SDK.
bool _answers(Object context, Object? Function(dynamic context) ask) {
  try {
    return ask(context) == true;
  } on NoSuchMethodError {
    return false;
  }
}
