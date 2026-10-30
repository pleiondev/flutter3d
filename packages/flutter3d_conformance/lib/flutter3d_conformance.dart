/// The behaviour `flutter3d_hardware` requires, as tests a backend runs against
/// itself.
///
/// The interface says what a backend must *have*. Half of what it must *do* is
/// not in any signature: that a clear covers the whole attachment whatever the
/// scissor says, that a rectangle is stated from the top left, that pixels come
/// back rows-from-the-top. Those were prose in `ARCHITECTURE.md` §7, which is to
/// say they were unenforced — and three of them were broken in the second
/// backend, each producing a correct-looking frame with the wrong content and
/// no error anywhere.
///
/// So they are executable now. A backend calls [runDeviceConformance] from its
/// own test suite and finds out.
///
/// **Two tiers, and the split is a correction.** This file used to say it was
/// shader-free as a whole, and that stopped being true the day a check needed a
/// pipeline: 70 of the 117 link stages and draw. A new
/// backend following the old promise would have met 70 shader checks
/// it could do nothing about, so the lists say which is which — [coreChecks]
/// needs clears, uploads and readback alone, [shaderChecks] needs the bundle.
/// The tiers answer "can this be asked yet", not "does this matter": the
/// buffer-usage check sat in the first list for as long as it asserted
/// nothing, and asking it properly is what moved it to the second. What still
/// needs a shader and is not here (an unbound sampler) stays in
/// `ARCHITECTURE.md` §7, and is named there as such. A uniform block's members
/// used to be on that list and are checked now — see
/// [checkUniformMemberMismatchIsRefused], which asks a backend whether it
/// reflects its shaders before holding it to a rule only reflection can keep.
///
/// **The counts in this file are held to the lists by `tool/structure.dart`.**
/// They were three different wrong answers at once — "five of the twelve", "the
/// seven checks", "two of the nine rules" — because a number in a doc comment
/// is a number nobody recounts, and these are a reader's only map of how much
/// of §7 the suite covers.
///
/// **The checks themselves live under `src/`, grouped by what they are testing**
/// — capability queries and readback, shader-bundle and link checks, a pass's
/// own coverage of its attachment, a pipeline switch's binding isolation,
/// instancing and cube-texture draws, the blend constant, a multisample
/// resolve, and the id stage picking reads back — so that finding "the
/// row-order check" or "the scissor-inheritance check" does not mean scrolling
/// past eleven others.
///
/// **A check may decline**, and [ConformanceDeclinedException] is how: a backend that
/// answers false to the capability a check is about is not asked, and the
/// harness prints which backend declined and why rather than a green line for
/// something it never ran.
library;

import 'dart:async';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show CapabilityException;
import 'package:test/test.dart' show markTestSkipped, test;

import 'src/attachment_checks.dart';
import 'src/blend_checks.dart';
import 'src/capability_checks.dart';
import 'src/compressed_checks.dart';
import 'src/compute_checks.dart';
import 'src/core_checks.dart';
import 'src/draw_checks.dart';
import 'src/field_checks.dart';
import 'src/field_residence_checks.dart';
import 'src/fog_volume_checks.dart';
import 'src/frame_checks.dart';
import 'src/geometry_overwrite_checks.dart';
import 'src/loaded_bundle_checks.dart';
import 'src/multisample_checks.dart';
import 'src/multiview_checks.dart';
import 'src/nan_guard_checks.dart';
import 'src/output_checks.dart';
import 'src/pass_coverage_checks.dart';
import 'src/picking_checks.dart';
import 'src/pipeline_checks.dart';
import 'src/polyline_checks.dart';
import 'src/post_parity_checks.dart';
import 'src/refusal_checks.dart';
import 'src/render_target_checks.dart';
import 'src/sampling_checks.dart';
import 'src/semantics_checks.dart';
import 'src/shader_link_checks.dart';
import 'src/sharing_checks.dart';
import 'src/stencil_checks.dart';
import 'src/vertex_texture_checks.dart';
import 'src/video_plane_checks.dart';
import 'src/xr_checks.dart';

export 'src/capability_checks.dart' show capabilityChecks, unprobedFeatures;
export 'src/compute_checks.dart' show computeChecks;
export 'src/field_residence_checks.dart' show fieldResidenceChecks;
export 'src/frame_checks.dart' show frameChecks;
export 'src/fuzz/fuzz.dart'
    show
        FoldPowerOfTwo,
        FuzzDraw,
        FuzzFinding,
        FuzzProgram,
        FuzzRandom,
        FuzzTransform,
        FuzzVertex,
        SplitDraw,
        SwapDisjointDraws,
        drawFuzzProgram,
        fuzzDifference,
        fuzzSeed,
        generateFuzzProgram,
        shrinkFinding,
        transformsFor;
export 'src/kernel_checks.dart' show conformanceKernels, kernelChecks;
export 'src/kernel_tolerance_checks.dart'
    show kernelToleranceChecks, toleranceKernels;
export 'src/loaded_bundle_checks.dart'
    show OwnShaderSection, loadedBundleChecks;
export 'src/multiview_checks.dart' show multiviewChecks;
export 'src/output_checks.dart'
    show
        drawnOutputChecks,
        featureOutputChecks,
        outputChecks,
        unmeasuredFeatures;
export 'src/sharing_checks.dart' show sharingChecks;
export 'src/xr_checks.dart' show xrChecks;

/// Builds a device to test. Called fresh for each check, because a backend that
/// leaves state behind should fail on its own account rather than on the
/// previous test's.
///
/// **The return is a `FutureOr` because the fourth backend's device cannot be
/// built by a constructor.** `navigator.gpu.requestAdapter()` and
/// `adapter.requestDevice()` are both promises, so WebGPU is opened with an
/// `await` where Impeller, WebGL2 and the software rasteriser are opened with a
/// call. Nothing in `flutter3d_hardware` says how a device is made — the
/// contract starts once one exists — so the widening costs the three backends
/// that were here first exactly nothing: a factory that returns a device is
/// still a factory that returns a `FutureOr` of one, and none of their call
/// sites changed.
typedef DeviceFactory =
    FutureOr<GraphicsDevice> Function({
      required int width,
      required int height,
    });

/// Raised by a check the backend did not satisfy.
final class ConformanceFailureException extends CapabilityException {
  /// A failure saying, in [message], what the backend did wrong.
  const ConformanceFailureException(this.message);
  @override
  final String message;
  @override
  String toString() => message;
}

/// Raised by a check the backend is not in a position to answer at all.
///
/// **Not a failure, and — this is the point — not a silent pass either.** A
/// check that cannot run on a backend used to `return`, which the harnesses
/// reported as PASS: the multisample check would have said the software
/// rasteriser resolves correctly, which it does not do at all. Both harnesses —
/// [runDeviceConformance] and the application the Impeller backend runs from —
/// report it as a skip instead, and both print [reason], because the person
/// running a device harness is usually not the person who wrote the check.
///
/// [decline] builds one, and stamps the backend's name (`backendName`) on the
/// front so the line says who declined as well as why.
final class ConformanceDeclinedException extends CapabilityException {
  /// A skip for [reason]; [decline] builds one with the backend's name in
  /// front.
  const ConformanceDeclinedException(this.reason);

  /// Why the check could not be asked, as a sentence naming the backend and the
  /// capability it lacks.
  final String reason;
  @override
  String get message => reason;
  @override
  String toString() => reason;
}

/// Ends the check with no verdict: [device] cannot be asked this, and [why]
/// says what it answered.
///
/// **The one way a check refuses to answer**, since 1.0. A check that
/// returned early on a missing feature was counted as a pass, and one that
/// built a [ConformanceDeclinedException] by hand left out which backend
/// declined; every check here declines through this, and the package's own
/// test holds every check file to it.
///
/// [why] is a sentence about the capability, not about the check — "has no
/// offscreenMultisample, and multisamples nothing" — because it is read on
/// its own, beside a check name, by somebody holding a phone.
Never decline(GraphicsDevice device, String why) =>
    throw ConformanceDeclinedException('${device.backendName} $why');

/// Fails the check unless [condition].
///
/// **Not `expect`.** `flutter_test`'s matchers throw `OutsideTestException`
/// when there is no test running, and one of the two backends here cannot run
/// tests at all — Flutter GPU needs Impeller, which a headless `flutter test`
/// does not enable, so its harness is an application. Written with `expect`,
/// three of these checks reported a failure that was the harness rather than
/// the backend, and reported it only on the backend that could not use the
/// harness in the first place.
void require(bool condition, String message) {
  if (!condition) throw ConformanceFailureException(message);
}

/// Whether [call] is refused the way the contract refuses a request the
/// device cannot honour: with a [DeviceResourceException]. Anything else
/// thrown is the backend falling over, and goes on up.
bool refusesResource(Object? Function() call) {
  try {
    call();
  } on DeviceResourceException {
    return true;
  }
  return false;
}

/// One check: a name and something that throws if the backend is wrong.
///
/// **A class, so a check can grow** (the features it needs, a tier) in a
/// minor, which a record could not. Two checks are equal when they have the
/// same [name] and the same [run], so a list of checks can be filtered by
/// another (`shaderChecks.contains`).
final class ConformanceCheck {
  /// A check called [name] that [run] performs.
  const ConformanceCheck({required this.name, required this.run});

  /// What the check holds, as a sentence: the test's description.
  final String name;

  /// Throws if the backend is wrong; declines through `decline` when it
  /// cannot be asked.
  final Future<void> Function(GraphicsDevice device) run;

  @override
  bool operator ==(Object other) =>
      other is ConformanceCheck && other.name == name && other.run == run;

  @override
  int get hashCode => Object.hash(name, run);

  @override
  String toString() => 'ConformanceCheck($name)';
}

/// Runs every check against [makeDevice] as ordinary tests.
///
/// [backend] names the implementation in the descriptions, so a suite running
/// two of them says which failed.
///
/// **Not available to every backend.** Flutter GPU needs Impeller enabled,
/// which a headless `flutter test` does not provide — the same reason the
/// golden suite drives an application. That backend runs [conformanceChecks]
/// from an app instead; the checks are the same list either way, which is the
/// point of it being a list.
///
/// [ownShaders] is the backend's own shaders as the section of a loadable
/// bundle — see [OwnShaderSection] — and adds the loaded-library check when
/// given. Optional, so a backend can pass the rest before it can pack one;
/// every backend in this repository passes it.
///
/// **[makeDevice] may decline as well as a check.** A machine with no device
/// for this backend at all — headless Chrome on a CI runner has
/// `navigator.gpu` and hands out no adapter — is the same kind of answer a
/// check gives when the capability behind it is false: nothing was asked, so
/// nothing may be reported green. A [ConformanceDeclinedException] thrown while the
/// device is being made skips the check with the sentence it carries, and
/// every other exception is still a failure.
///
/// **[checks] is the tier a backend has reached**, [conformanceChecks] when
/// left out. A backend from outside this repository passes the checks that
/// need no shader first — clears, uploads, readback, the capability report
/// and every refusal — and adds [shaderChecks] once it draws; the null
/// backend in `examples/flutter3d_backend_null` runs
/// `conformanceChecks.where((c) => !shaderChecks.contains(c))`. The loaded
/// bundle's check is added to [checks] when [ownShaders] is given.
void runDeviceConformance({
  required String backend,
  required DeviceFactory makeDevice,
  Future<OwnShaderSection?> Function()? ownShaders,
  List<ConformanceCheck>? checks,
}) {
  final run = <ConformanceCheck>[
    ...?checks,
    if (checks == null) ...conformanceChecks,
    if (ownShaders != null) ...loadedBundleChecks(ownShaders),
  ];
  for (final check in run) {
    test('$backend: ${check.name}', () async {
      final GraphicsDevice device;
      try {
        device = await makeDevice(width: 64, height: 64);
      } on ConformanceDeclinedException catch (declined) {
        markTestSkipped('$backend: ${declined.reason}');
        return;
      }
      try {
        await check.run(device);
      } on ConformanceDeclinedException catch (declined) {
        // Skipped, not passed. A runner that prints a green line for a check
        // the backend never ran is the same lie as the `return` this replaced,
        // only louder.
        markTestSkipped('$backend: ${declined.reason}');
      } finally {
        // **A device per check and none of them disposed**, which on the one
        // backend where dispose actually frees anything meant a suite that
        // leaked every texture it made. In a `finally` so a failing check
        // still lets go — a check that fails is exactly when the next one
        // wants a clean device.
        device.dispose();
      }
    });
  }
}

/// The checks a backend can run before it has compiled a single shader.
///
/// **This list is why the two exist separately.** The library used to say it
/// was shader-free as a whole, and it stopped being true the day the third
/// check needed a pipeline — so a new backend, following the promise, would
/// have hit 70 shader checks it had no way to act on yet. Clears,
/// uploads and readback only: the answers here are the cheapest ones to get,
/// and they are the ones worth having first.
List<ConformanceCheck> get coreChecks => <ConformanceCheck>[
  ConformanceCheck(
    name: 'answers every capability query',
    run: checkCapabilities,
  ),
  ConformanceCheck(
    name: 'the HDR format it names is renderable',
    run: checkHdrRenderable,
  ),
  ConformanceCheck(
    name: 'a clear covers the whole attachment',
    run: checkClearCoversAll,
  ),
  ConformanceCheck(
    name: 'uploaded pixels keep their row order',
    run: checkRowOrder,
  ),
  ConformanceCheck(
    name: 'a cube takes the mip chain it is handed',
    run: checkCubeMipLevels,
  ),
  ConformanceCheck(
    name: 'a pixel buffer of the wrong size is refused',
    run: checkPixelBufferSize,
  ),
  ConformanceCheck(
    name: 'a readback returns the frame before',
    run: checkReadbackReturnsTheFrameBefore,
  ),
  ConformanceCheck(
    name: 'a texture region overwrite lands only where it was aimed',
    run: checkTextureOverwriteRegion,
  ),
];

/// The checks that need the shader bundle and a pipeline.
///
/// Run these once [coreChecks] pass and the bundle loads. What they cover is
/// what no signature states: that a pass starts covering its own attachment and
/// nothing else, that it inherits no clipping from the pass before it, and that
/// a binding made for one pipeline does not follow the next.
List<ConformanceCheck> get shaderChecks => <ConformanceCheck>[
  ConformanceCheck(
    name: 'the bundle answers to every name the engine asks for',
    run: checkShaderNames,
  ),
  ConformanceCheck(
    name: 'a stage pair the engine links does link',
    run: checkLinking,
  ),
  ConformanceCheck(
    name: 'a pass covers the whole of its attachment',
    run: checkPassCoversItsAttachment,
  ),
  ConformanceCheck(
    name: 'a pass does not inherit the previous pass\'s scissor',
    run: checkPassDoesNotInheritScissor,
  ),
  ConformanceCheck(
    name: 'a readback of a region reads that region',
    run: checkReadbackOfRegion,
  ),
  ConformanceCheck(
    name: 'an instanced draw draws every instance',
    run: checkInstancedDraw,
  ),
  ConformanceCheck(
    name: 'a window of the index buffer draws that window',
    run: checkIndexWindowDraw,
  ),
  ConformanceCheck(
    name: 'a pipeline the backend refuses skips its draws and is told once',
    run: checkRefusedPipelineSkipsDraws,
  ),
  ConformanceCheck(
    name: 'a vertex stage can sample a texture',
    run: checkVertexTextureSampling,
  ),
  ConformanceCheck(
    name: 'a float texture uploads as floats',
    run: checkFloatTextureUpload,
  ),
  // `S2`: what the evsm shadow filter needs, asked of a device that says it
  // has it.
  ConformanceCheck(
    name: 'a device that filters 32-bit floats filters and renders them',
    run: checkFloat32Filtering,
  ),
  ConformanceCheck(
    name: 'a field steps in a float target and reads back through a vertex',
    run: checkFloatFieldSteps,
  ),
  ConformanceCheck(
    name: 'a buffer is uploaded for its declared use, and draws as it',
    run: checkGeometryUsage,
  ),
  ConformanceCheck(
    name: 'a pipeline switch leaves no stale bindings',
    run: checkPipelineSwitchKeepsBindingsApart,
  ),
  ConformanceCheck(
    name: 'a cube map answers the face a direction points at',
    run: checkCubeFaces,
  ),
  ConformanceCheck(
    name: 'a compressed format it supports samples its colour back',
    run: checkCompressedTextureSamples,
  ),
  ConformanceCheck(
    name: 'a pass renders into a cube face and a mip',
    run: checkRenderToCubeFaceAndMip,
  ),
  // The other half of that rule, which the clears above cannot ask about
  // because a clear covers the whole attachment however the viewport is set.
  ConformanceCheck(
    name: 'a pass\'s initial viewport covers the level',
    run: checkPassViewportCoversTheLevel,
  ),
  // Two of the 15 rules ARCHITECTURE.md §7.2 states and that no
  // signature can. Both are decisions a new backend has to make deliberately,
  // and neither produces an error when made the other way round.
  ConformanceCheck(
    name: 'a null sampler means linear and repeat',
    run: checkNullSamplerRepeats,
  ),
  ConformanceCheck(
    name: 'setDepthWrite(false) stops depth writes',
    run: checkDepthWriteIsHonoured,
  ),
  // The half of `bindUniformBlock` that was named as outside this suite for as
  // long as it existed, and under which the two hardware backends drifted
  // apart: a block missing a member the caller wrote.
  ConformanceCheck(
    name: 'a block missing a member the caller named is refused',
    run: checkUniformMemberMismatchIsRefused,
  ),
  // `bindTexture`'s own answer since 0.8.0: false for a slot the stage does
  // not declare, on every backend that can tell.
  ConformanceCheck(
    name: 'a texture bound to a slot the stage lacks is false',
    run: checkUndeclaredSamplerIsFalse,
  ),
  // The clamp the HAL promises for `SamplerDescriptor.anisotropy`: a request
  // above `maxAnisotropy` is lowered, never refused, on every backend.
  ConformanceCheck(
    name: 'a sampler asking for more anisotropy than there is is accepted',
    run: checkAnisotropicSamplerAccepted,
  ),
  // The stencil in the shape the x-ray stage uses it: a mark that leaves the
  // picture alone, then `equal` and `notEqual` reading it back.
  ConformanceCheck(
    name: 'a stencil test keeps what it should',
    run: checkStencilKeepsWhatItShould,
  ),
  // The half of the stencil rule that every other pass hides by tidying up
  // after itself. This one deliberately does not.
  ConformanceCheck(
    name: 'a pass starts with the stencil test off',
    run: checkPassStartsWithStencilOff,
  ),
  // The two capabilities that differ across the three backends, asked in the
  // direction that matters: what a backend that answers no must do instead.
  ConformanceCheck(
    name: 'wireframe is drawn as edges or refused, never filled',
    run: checkWireframeIsDrawnOrRefused,
  ),
  ConformanceCheck(
    name: 'every primitive type is assembled as itself or refused',
    run: checkPrimitiveTypesAreDrawnOrRefused,
  ),
  // The four BlendFactor values that read a constant, which for as long as
  // nothing could set one were the enum's dead corner: two backends drew the
  // term as zero and said nothing.
  ConformanceCheck(
    name: 'a blend constant reaches the blend, or is refused',
    run: checkBlendColorReachesTheBlend,
  ),
  // The alpha pair of the state particles and glows draw with, which summed
  // the coverage into a transparent target's alpha on every backend.
  ConformanceCheck(
    name: 'an additive draw keeps the alpha it lands on',
    run: checkAdditiveKeepsTheAlpha,
  ),
  // The three multisampling fields of the HAL, which nothing held. The one
  // check here a backend may decline — see `decline`, and the software
  // rasteriser, which multisamples nothing and says so.
  ConformanceCheck(
    name: 'a multisample resolve resolves',
    run: checkMultisampleResolveResolves,
  ),
  // `gfx-21n`. The number `gfx-50n` made the engine gate on, held to both of
  // its obligations: a second attachment that receives its own output, and a
  // pass past the limit that is refused rather than opened.
  ConformanceCheck(
    name: 'the colour attachment limit is honoured in both directions',
    run: checkColorAttachmentLimitIsHonoured,
  ),
  // Picking, drawn and decoded on the software backend alone until now — and
  // the only draw in this suite through the standard five-attribute layout.
  ConformanceCheck(
    name: 'an object id survives the draw and the readback',
    run: checkObjectIdDrawsAndDecodes,
  ),
  // A patterned line cut by the distance the polyline stage passes along it,
  // through the one fragment stage sharing that stage's block.
  ConformanceCheck(
    name: 'a patterned line leaves its gaps and runs on with the time',
    run: checkPolylinePatternedCutsGaps,
  ),
  // A batch's copies numbered in the id target, through the instanced
  // layout no other check draws: what a tap naming one instance rests on.
  ConformanceCheck(
    name: 'a batch\'s copies each write their own object id',
    run: checkObjectIdNumbersInstances,
  ),
  // The depth beside the id, in a second RGBA8 attachment: what a pick's
  // depth and position are read from.
  ConformanceCheck(
    name: 'the depth stage writes the id and the surface\'s depth',
    run: checkObjectIdDepthEncodes,
  ),
  // `view-14`'s own row: a partial overwrite of a vertex buffer has to draw
  // what a fresh upload of the same bytes would, not merely reach the
  // device somehow.
  ConformanceCheck(
    name: 'a geometry overwrite draws what a fresh upload draws',
    run: checkGeometryOverwriteMatchesFreshUpload,
  ),
  // `qa-11`'s own follow-on: an overwrite at a non-zero, non-final offset
  // touches only the bytes it named, leaving what sits before and after it
  // in the buffer alone, and a write past the end is refused rather than
  // accepted.
  ConformanceCheck(
    name: 'a geometry overwrite leaves its neighbours untouched',
    run: checkGeometryOverwriteLeavesNeighboursUntouched,
  ),
  // Since 1.0: every feature the HAL gained that changes a picture, held by
  // the pixels it leaves rather than by whether its call returns.
  ...drawnOutputChecks,
  // Since 1.0.0-rc.3: a video frame's two planes into its picture.
  ConformanceCheck(
    name: 'two video planes convert by the colour equation, NV12 and NV21',
    run: checkVideoPlanesConvert,
  ),
  // Since 1.0.0-rc.3: a fog volume thickens and tints the air it stands in,
  // and none placed leaves the air clear.
  ConformanceCheck(
    name: 'a fog volume is marched where it stands and nowhere else',
    run: checkFogVolumeMarches,
  ),
  // Since 1.0.0-rc.3: a NaN or an infinity in the HDR frame stays in its
  // pixel through the bloom's first step and the depth of field's gather.
  ConformanceCheck(
    name: 'the bloom leaves a NaN or an infinite pixel out',
    run: checkBloomLeavesNonFiniteOut,
  ),
  ConformanceCheck(
    name: 'the depth of field leaves a NaN or an infinite pixel out',
    run: checkDepthOfFieldLeavesNonFiniteOut,
  ),
  // Since 1.0.0-rc.3: the post stages brought back from 1.1, each alone.
  ConformanceCheck(
    name: 'the occlusion depth chain keeps the nearest drawn depth',
    run: checkAoDepthMipKeepsNearest,
  ),
  ConformanceCheck(
    name: 'the fog over the sky leaves every surface alone',
    run: checkFogSkyTakesOnlyTheSky,
  ),
  ConformanceCheck(
    name: 'the SMAA diagonal search gives a stair edge its share',
    run: checkSmaaDiagonalTakesTheStair,
  ),
];

/// Every check, as plain functions, for a harness that is not a test runner.
List<ConformanceCheck> get conformanceChecks => <ConformanceCheck>[
  ...coreChecks,
  ...shaderChecks,
  ...computeChecks,
  // Since 1.0: the capability report, held true in both directions.
  ...capabilityChecks,
  // Since 1.0: several views of one frame, and textures shared between
  // devices — the refusal where a device lacks the feature, and the
  // fallback every device has.
  ...multiviewChecks,
  ...sharingChecks,
  // Since 1.0: a field held on a device, in a 3D texture or a storage
  // buffer, or refused by the feature that is missing.
  ...fieldResidenceChecks,
  // Since 1.0: a headset's two views reach their own layers of the
  // runtime's image, a pass each, copied, or in one multiview pass.
  ...xrChecks,
  // Since 1.0: every feature the HAL gained that needs no stage, held by
  // the bytes it hands back, and the lifetime every device owes — its
  // dispose told on lost, a second one harmless.
  ...featureOutputChecks,
  // Since 1.0.0-rc.3: the frame's two ends, error scopes, and readback of
  // a level or a layer, each passing or declining by feature.
  ...frameChecks,
];

/// [conformanceChecks] and the check that needs the backend's own shaders
/// as bytes — see [loadedBundleChecks] for why that one is a function.
List<ConformanceCheck> conformanceChecksWith(
  Future<OwnShaderSection?> Function() ownShaders,
) => <ConformanceCheck>[
  ...conformanceChecks,
  ...loadedBundleChecks(ownShaders),
];
