// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show Issue, IssueSink, LinearColor;
import 'package:vector_math/vector_math.dart' as vm;

import '../scene/instanced_mesh_node.dart' show InstanceRef;
import '../scene/occlusion/occlusion_test.dart';
import '../scene/scene_node.dart';
import 'auto_exposure.dart';
import 'clipping.dart';
import 'debug_draw.dart';
import 'debug_view.dart';
import 'frame_graph.dart' show PassSkip;
import 'frame_plan.dart' show FramePassNames;
import 'physical_camera.dart';
import 'point_cloud_pass.dart' show EyeDomeLighting;
import 'render_step.dart';
import 'render_view.dart' show RenderLayers;
import 'shadow_settings.dart';
import 'sky_settings.dart';
import 'tables/kdop_axes.dart';
import 'telemetry.dart';

// Re-exported so that `render_settings.dart` stays the one import an
// application needs: what moved out is still part of the same vocabulary.
export 'auto_exposure.dart';
// The renderer's packing of the cut stays behind it: a caller writes
// `ClippingSettings`, never the block.
export 'clipping.dart' hide ClipUniforms;
export 'debug_view.dart';
export 'frame_result.dart';
export 'render_step.dart';
export 'shadow_settings.dart';
export 'telemetry.dart';

part 'settings_slots.dart';

/// Screen-space reflections.
///
/// Off by default: it costs a full-screen pass and the surface buffer that
/// feeds it, and a level lit by torches in a stone corridor gains less from it
/// than a wet floor would.
///
/// **Two things were wrong with the march for as long as nothing recorded a
/// frame of it**, which is what the front page advertising a feature no picture
/// covers buys. It turned clip space into a texture coordinate the opposite way
/// from every other lookup in the engine and against an unadjusted matrix, so
/// on the two backends whose row zero is at the top it read the surface buffer
/// mirrored about the middle of the frame and found nothing to do with the ray.
/// And it compared [thickness] in window depth, which is not a distance. Both
/// are covered now by `flutter3d/test/reflections_test.dart` and by the
/// `screen-space-reflections` golden.
///
/// **0.7.4 took the ghost copies out.** A floor of roughness 0.3 under an
/// object showed shifted, smeared copies of it, and four things added up to
/// them: the march started every pixel on the same step, so neighbours crossed
/// the object with the same overshoot (now jittered, and refined by halving the
/// last stride); a roughness of 0.3 still reflected like a mirror at 58%
/// (now gone by 0.25, since this pass has no blur); a hit at the far end of
/// the march weighed as much as one beside the surface (now faded with the
/// length of the ray); and the Fresnel term floored at 15% where a dielectric
/// reflects 4% head-on (now Schlick with F0 = 0.04). The defaults are a
/// ten-centimetre stride over about three metres.
///
/// **Every surface is a dielectric here.** The surface buffer carries a
/// normal, a roughness and a depth, not a metalness, so the pass cannot tell
/// chrome from plastic: a polished metal floor seen head-on reflects the same
/// 4% a plastic one does, where a real one would reflect most of the light.
final class ReflectionSettings {
  /// Reflections off, 32 steps of 0.1 m with a 0.12 m thickness, at 0.7
  /// intensity.
  const ReflectionSettings({
    this.enabled = false,
    this.steps = 32,
    this.stride = 0.1,
    this.thickness = 0.12,
    this.intensity = 0.7,
    this.debugOnly = false,
    this.fadeStart = 0.0,
    this.fadeEnd = 0.0,
    this.glossyRoughness = 0.0,
    this.debugView = ReflectionDebugView.none,
    this.resolutionScale = 1.0,
  });

  /// Whether the screen-space reflection pass runs. Off by default.
  final bool enabled;

  /// March steps. The shader's loop is bounded at 256 whatever this says
  /// (64 before 1.0.0-rc.3), because a loop a uniform can lengthen without
  /// limit is a hang. A long march is for a long stride's worth of reach on a
  /// desktop; [QualitySetting] takes it down a share per tier.
  final int steps;

  /// World metres between samples. Longer reaches further and steps over thin
  /// geometry; shorter is accurate and stops sooner.
  final double stride;

  /// How thick a surface is assumed to be, in world metres. Without an upper
  /// bound on how far behind a surface a ray may pass and still count as
  /// hitting it, every distant wall a ray crosses in front of is a hit.
  ///
  /// **In metres, and it used to be in window depth.** That was the bug that
  /// kept the whole effect off: window depth is not a distance, so 0.006 of it
  /// was a few centimetres up against the near plane and several metres a room
  /// away, and one value could not be both a surface a stride could land in
  /// and a wall a ray could pass. It reads as "the reflection does not work",
  /// which is what it was called for as long as it stood.
  ///
  /// A little over [stride] on purpose: a ray whose step is longer than the
  /// surface is thick straddles it and finds nothing.
  final double thickness;

  /// A unitless multiplier on the reflected colour mixed in: nought draws none,
  /// one all of it.
  final double intensity;

  /// Shows only what the march found, on black.
  ///
  /// Added because a reflection added to a lit scene is indistinguishable from
  /// a specular highlight, and I mistook one for the other: a streak on a wet
  /// floor turned out to be the point light, and the reflection was
  /// contributing nothing at all.
  final bool debugOnly;

  /// The depth, in metres along the view axis, at which reflections start
  /// to fade out. Read only when [fadeEnd] is beyond it.
  final double fadeStart;

  /// The depth by which reflections are gone, in metres along the view axis.
  /// Nought, the default, or anything not beyond [fadeStart], is no fade.
  ///
  /// A floor running away to the horizon spends the whole march on the
  /// pixels furthest off, where a reflection is a few texels nobody reads,
  /// and its far end is where a miss shows as a hard line. A fade over the
  /// last few metres trades both for the environment's own reflection.
  final double fadeEnd;

  /// The roughness (nought to one) by which a glossy reflection is gone, or
  /// nought (the default) for the sharp reflection, which is gone by 0.25.
  ///
  /// Given, the hit is read through a disc as wide as the GGX lobe is where
  /// the ray lands, so a satin floor shows a soft reflection that widens with
  /// distance from what it reflects, as a real one does, rather than the
  /// ghost of a mirror. Half is a polished stone floor; past 0.6 the lobe is
  /// wider than eight taps can fill and the reflection turns to grain.
  final double glossyRoughness;

  /// What the pass draws instead of the picture, for finding out why a
  /// reflection is or is not there. [ReflectionDebugView.none], the default,
  /// is the picture; [debugOnly] is [ReflectionDebugView.reflection].
  final ReflectionDebugView debugView;

  /// [debugView], or [ReflectionDebugView.reflection] when [debugOnly] says
  /// so.
  ReflectionDebugView get resolvedDebugView =>
      debugOnly && debugView == ReflectionDebugView.none
      ? ReflectionDebugView.reflection
      : debugView;

  /// The share of the picture's size the march runs at, a quarter to one —
  /// since 1.0.0-rc.3. One, the default, is the single draw this pass has
  /// always been.
  ///
  /// Below one the march, which is nearly all of the pass's cost, runs on
  /// a target that much smaller on each side, and only the change the
  /// reflection makes is written there; a second draw at the picture's
  /// size adds it, filtered up. Half costs about a quarter of the march, the
  /// trade a phone or a browser drawing a showroom floor wants: the
  /// reflection softens a little and the picture under it does not. The
  /// change is filtered without regard to depth, so at a quarter a
  /// reflection may bleed a pixel or two past a silhouette.
  final double resolutionScale;

  /// [resolutionScale] held between a quarter and one, a fraction of the
  /// picture's size.
  double get resolvedResolutionScale => resolutionScale.isNaN
      ? 1.0
      : resolutionScale.clamp(minResolutionScale, 1.0);

  /// The smallest [resolutionScale] the pass runs at, a fraction of the
  /// picture's size.
  static const double minResolutionScale = 0.25;

  /// Returns a copy with the given fields replaced; null leaves a field as
  /// it is.
  ReflectionSettings copyWith({
    bool? enabled,
    int? steps,
    double? stride,
    double? thickness,
    double? intensity,
    bool? debugOnly,
    double? fadeStart,
    double? fadeEnd,
    double? glossyRoughness,
    ReflectionDebugView? debugView,
    double? resolutionScale,
  }) => ReflectionSettings(
    enabled: enabled ?? this.enabled,
    steps: steps ?? this.steps,
    stride: stride ?? this.stride,
    thickness: thickness ?? this.thickness,
    intensity: intensity ?? this.intensity,
    debugOnly: debugOnly ?? this.debugOnly,
    fadeStart: fadeStart ?? this.fadeStart,
    fadeEnd: fadeEnd ?? this.fadeEnd,
    glossyRoughness: glossyRoughness ?? this.glossyRoughness,
    debugView: debugView ?? this.debugView,
    resolutionScale: resolutionScale ?? this.resolutionScale,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReflectionSettings &&
          other.enabled == enabled &&
          other.steps == steps &&
          other.stride == stride &&
          other.thickness == thickness &&
          other.intensity == intensity &&
          other.debugOnly == debugOnly &&
          other.fadeStart == fadeStart &&
          other.fadeEnd == fadeEnd &&
          other.glossyRoughness == glossyRoughness &&
          other.debugView == debugView &&
          other.resolutionScale == resolutionScale;

  @override
  int get hashCode => Object.hash(
    enabled,
    steps,
    stride,
    thickness,
    intensity,
    debugOnly,
    fadeStart,
    fadeEnd,
    glossyRoughness,
    debugView,
    resolutionScale,
  );
}

/// What the screen-space reflection pass shows instead of the picture.
///
/// A final class with const instances, like [AmbientOcclusionMethod]: the
/// [code] goes into a uniform four backends read, and a view a later release
/// adds is a new constant rather than a new case in a closed set.
final class ReflectionDebugView {
  const ReflectionDebugView._(this.name, this.code);

  /// The picture, no debug view.
  static const ReflectionDebugView none = ReflectionDebugView._('none', 0);

  /// Only what the march found, on black, weighted as it is in the picture.
  static const ReflectionDebugView reflection = ReflectionDebugView._(
    'reflection',
    1,
  );

  /// How much of a hit is trusted, nought to one in grey: the fade at the
  /// edge of the frame, with the ray's length, with roughness and with
  /// depth, times the intensity.
  static const ReflectionDebugView confidence = ReflectionDebugView._(
    'confidence',
    2,
  );

  /// How far each ray went before it hit, as a share of the march's reach
  /// in grey; black where it found nothing.
  static const ReflectionDebugView distance = ReflectionDebugView._(
    'distance',
    3,
  );

  /// Where in the picture each hit was read, as a colour: red is the
  /// horizontal coordinate and green the vertical, black where the march
  /// found nothing. Green counts rows from the framebuffer's own first row, so
  /// it runs the other way in a browser's WebGL, whose first row is the bottom.
  /// A reflection that lands in the wrong place shows here
  /// as a gradient that runs the wrong way.
  static const ReflectionDebugView hitPoint = ReflectionDebugView._(
    'hitPoint',
    4,
  );

  /// How many of the march's steps each ray took, in grey, as a share of
  /// [ReflectionSettings.steps]: white where a ray ran out of them, dark
  /// where it hit early. The view that says whether a longer march is
  /// worth its cost.
  static const ReflectionDebugView steps = ReflectionDebugView._('steps', 5);

  /// How polished each surface is, nought to one in grey: the window the
  /// roughness leaves open, before the march. Black is a surface that never
  /// reflects whatever else is set.
  static const ReflectionDebugView polish = ReflectionDebugView._(
    'polish',
    6,
  );

  /// Every value this version names, in declaration order; a later
  /// version appends.
  static const List<ReflectionDebugView> values = <ReflectionDebugView>[
    none,
    reflection,
    confidence,
    distance,
    hitPoint,
    steps,
    polish,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static ReflectionDebugView? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The view's lower-case name.
  final String name;

  /// What the shader is handed for it.
  final int code;

  @override
  String toString() => 'ReflectionDebugView.$name';
}

/// Contact shadows: a short march toward the light, in screen space —
/// `gfx-76n`.
///
/// **What a shadow map cannot do at any resolution.** A box resting on a plane
/// meets it along a line, and the shadow that belongs there is a texel wide or
/// less. Raising the map's resolution moves the line closer to right without
/// arriving; raising the bias enough to stop the acne a tight contact produces
/// detaches the shadow from the object, which is the familiar look of a prop
/// floating a centimetre above the floor.
///
/// **Not contact *hardening*.** `shadow.glsl` already sizes its penumbra from
/// the blockers it finds, so a shadow is sharp where its caster is close. That
/// is a different thing with a confusingly similar name.
///
/// Off by default, and [strength] at nought multiplies by exactly one — the
/// same construction the occlusion above uses, and what lets this ship without
/// moving a recorded frame.
final class ContactShadowSettings {
  /// Contact shadows off, a 0.25 m march in 8 steps, at full [strength].
  const ContactShadowSettings({
    this.enabled = false,
    this.length = 0.25,
    this.steps = 8,
    this.thickness = 0.15,
    this.bias = 0.01,
    this.strength = 1.0,
  });

  /// Whether the contact-shadow march runs. Off by default.
  final bool enabled;

  /// How far the march reaches, in world metres.
  ///
  /// A quarter of a metre: the gap a shadow map leaves is the first few
  /// centimetres, and a march long enough to replace the map would be a march
  /// whose cost is the map's without its coverage.
  final double length;

  /// How many steps, one to sixteen — `kContactSteps` in the shader bounds the
  /// loop, and this is the count it breaks at.
  final int steps;

  /// How thick an occluder is assumed to be, in metres.
  ///
  /// A surface nearer to the eye than the ray by more than this is something
  /// else standing in front rather than the thing casting. Without it a wall
  /// four metres nearer than the floor shadows everything the ray crosses,
  /// which is the halo the occlusion's own range check exists to stop.
  final double thickness;

  /// How far the ray is lifted along the surface normal, in metres, so a flat
  /// surface does not shadow itself. Metres and not window depth, for
  /// `ssao.frag`'s reason: a bias in window depth is a different number of
  /// millimetres at every distance from the camera.
  final double bias;

  /// How much of the result reaches the picture, nought to one.
  ///
  /// Applied in the composite and nowhere else, so "off" is a multiplier of
  /// exactly one rather than nearly one.
  final double strength;

  /// Returns a copy with the given fields replaced; null leaves a field as
  /// it is.
  ContactShadowSettings copyWith({
    bool? enabled,
    double? length,
    int? steps,
    double? thickness,
    double? bias,
    double? strength,
  }) => ContactShadowSettings(
    enabled: enabled ?? this.enabled,
    length: length ?? this.length,
    steps: steps ?? this.steps,
    thickness: thickness ?? this.thickness,
    bias: bias ?? this.bias,
    strength: strength ?? this.strength,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ContactShadowSettings &&
          other.enabled == enabled &&
          other.length == length &&
          other.steps == steps &&
          other.thickness == thickness &&
          other.bias == bias &&
          other.strength == strength;

  @override
  int get hashCode =>
      Object.hash(enabled, length, steps, thickness, bias, strength);
}

/// Screen-space ambient occlusion.
///
/// What it darkens is the ambient term, and that is why it arrived *after* the
/// hemispheric ambient rather than before: with one grey scalar at 0.06, a
/// correctly applied occlusion took six per cent off the corners of the frame
/// and was invisible. The temptation then is to apply it to everything, which
/// is no longer occlusion but dirt in the corners, and it reads as a mistake
/// under direct light.
///
/// **Off by default, and switching it on changes more than the corners.**
/// Reading the surface buffer turns MSAA off for the whole scene pass — the
/// average of two octahedral normals encodes no normal — so the antialiasing of
/// the entire frame changes with it. That is measured and written down here
/// rather than discovered by a reviewer who blames the occlusion for the edges,
/// and it is why the one frame that turns this on is a scene of its own rather
/// than a flag added to an existing one.
///
/// **One backend drew it in a check; the other two only proved it links, and
/// that lasted long enough to hide a real defect.** The software rasteriser's
/// `flutter3d/test/ssao_test.dart` was the only place in the tree where the
/// occlusion was compared against a picture, and even there the two rows it
/// compared had been read off a frame the pass was drawing upside down: it
/// turned clip space into a texture coordinate the opposite way from every
/// other lookup in the engine, so each pixel's occlusion was computed for the
/// pixel mirrored about the middle of the frame. What Impeller and WebGL had
/// was that the shader compiles into the bundle and that
/// `('FullscreenVertex', 'Ssao')` links, which says nothing about what it
/// darkens.
///
/// The `ambient-occlusion-corner` golden closes that: one frame, recorded on
/// three backends, of a corner this pass has something to darken.
final class AmbientOcclusionSettings {
  /// Occlusion off, the hemisphere kernel of 12 samples over 0.5 m, unblurred.
  const AmbientOcclusionSettings({
    this.enabled = false,
    this.radius = 0.5,
    this.samples = 12,
    this.strength = 0.8,
    this.bias = 0.02,
    this.blurTaps = 0,
    this.blurDepthFalloff = 0.02,
    this.method = AmbientOcclusionMethod.ssao,
    this.thickness = 0.3,
    this.specularOcclusion = false,
    this.depthMips = false,
  });

  /// Whether the occlusion pass runs. Off by default.
  final bool enabled;

  /// How the occlusion is found — `L5`. [AmbientOcclusionMethod.ssao], the
  /// hemisphere kernel, stays the default.
  final AmbientOcclusionMethod method;

  /// How deep, in metres, the indirect method takes each thing it sees to
  /// be — `L5`. Read only by [AmbientOcclusionMethod.ssil].
  ///
  /// The horizon methods treat the depth buffer as a height field: whatever
  /// rises above a point hides everything behind it. A slab this thick hides
  /// only what is behind it, so a pole a few centimetres across shades the
  /// wall behind it and lets the light past on either side.
  final double thickness;

  /// Whether the occlusion also takes the reflection's share of the light
  /// by how much of it the open sky lets through — since 1.0.0-rc.3. Off by
  /// default. Read by [AmbientOcclusionMethod.ssao] and
  /// [AmbientOcclusionMethod.gtao]; the indirect method keeps its light in
  /// the colour and leaves it.
  ///
  /// **The bent normal is what makes it more than the occlusion again.**
  /// The pass finds the mean open direction above each point — the bent
  /// normal: half way between each slice's horizons for the horizon
  /// method, the open taps' mean for the kernel — and takes the open sky
  /// as a cone round it as wide as the visibility. The reflection is a cone
  /// round the mirror direction as wide as the roughness spreads it, and
  /// the share of it the open cone covers is how much reflection reaches
  /// the eye (Jimenez et al. 2016). So a glossy floor beside a wall keeps
  /// its reflection where it looks away from the wall and loses it where
  /// it looks into it, which one number for the whole hemisphere cannot
  /// say.
  ///
  /// The composite multiplies the whole of the light by one number, so the
  /// two visibilities are mixed into it by the share the reflection is of
  /// the light at that angle: a dielectric's environment reflectance against
  /// the diffuse its albedo gives back (the albedo buffer's, or a neutral
  /// grey on a device without one).
  final bool specularOcclusion;

  /// Whether the horizon method reads its far taps from a chain of the
  /// surface buffer's depths halved again and again, rather than every tap
  /// from the full buffer — since 1.0.0-rc.3. Off by default; read by
  /// [AmbientOcclusionMethod.gtao]. The indirect method reads each tap's
  /// normal as well as its depth, which a chain of depths cannot give it,
  /// and the kernel's taps all fall within its radius of the point.
  ///
  /// A tap half the radius out stands for a patch of the depth buffer as
  /// wide as the gap to the next one, and reading one texel of the full
  /// buffer for it lets a single thin thing — a railing, a leaf — decide a
  /// whole patch, so the occlusion flickers as the thing moves a pixel. The
  /// chain holds each patch's nearest depth (XeGTAO's prefiltered depths),
  /// so a far tap reads the level whose texel is about the step it stands
  /// for: the same answer for the same patch, frame after frame. A tap
  /// within four of the occlusion's pixels still reads the full buffer.
  /// Three small passes before the occlusion's, each half the last: the
  /// first the occlusion's own size, the last an eighth of the scene's.
  final bool depthMips;

  /// How far, in world metres, a surface looks for things blocking its sky.
  ///
  /// The one setting that has to suit the scene rather than the renderer: half
  /// a metre is a room, and on a level built in centimetres it is the whole
  /// level.
  final double radius;

  /// Taps per pixel. The shader's loop is bounded at twelve whatever this
  /// says, for the reason `ReflectionSettings.steps` is bounded — a loop a
  /// uniform can lengthen without limit is a hang.
  final int samples;

  /// How dark a fully enclosed corner goes, where 1 is black.
  /// A 0..1 fraction.
  final double strength;

  /// Taps to each side in the depth-aware blur over the occlusion buffer,
  /// 0 for no blur — `gfx-32n`. Bounded at eight whatever this says.
  ///
  /// **The composite's own 2x2 is not this, and widening it would not do.**
  /// That average exists to cancel the kernel rotation this pass applies by
  /// the parity of the pixel, and it is sized to that artefact rather than
  /// tuned for quality — widen it and the contact shadows smear. So the
  /// smoothing has to be a pass of its own, and this is how many taps it
  /// takes. Twelve is where a flat wall stops showing the sampling pattern.
  ///
  /// Off by default. A blur is a second full-screen pass over a signal that
  /// is already off by default, so nothing pays for it until two things are
  /// switched on.
  final int blurTaps;

  /// How much difference in depth takes a tap's weight in that blur down to
  /// 1/e, **as a fraction of the centre pixel's own depth**.
  ///
  /// The number that decides whether occlusion bleeds past a silhouette. Too
  /// large and the dark of a corner spreads out over whatever is in front of
  /// it, which is the halo that makes people switch ambient occlusion off;
  /// too small and a curved surface loses the smoothing the blur is for,
  /// because its own depth changes faster than the falloff allows.
  ///
  /// Relative since 0.7.4, as XeGTAO's denoiser takes it. In metres it was
  /// right at one distance only: ten centimetres smeared small edges a metre
  /// from the camera and switched the blur off on a floor seen at twenty,
  /// whose depth changes by more than that from one pixel to the next. 0.02
  /// is the old ten centimetres at five metres.
  final double blurDepthFalloff;

  /// How far, in metres, the sample origin is lifted off its own surface.
  ///
  /// In metres rather than in window depth on purpose: a bias in depth units is
  /// a different physical distance at every range, so one tuned against a near
  /// wall leaves acne on a far one.
  final double bias;

  /// Returns a copy with the given fields replaced; null leaves a field as
  /// it is.
  AmbientOcclusionSettings copyWith({
    bool? enabled,
    double? radius,
    int? samples,
    double? strength,
    double? bias,
    int? blurTaps,
    double? blurDepthFalloff,
    AmbientOcclusionMethod? method,
    double? thickness,
    bool? specularOcclusion,
    bool? depthMips,
  }) => AmbientOcclusionSettings(
    enabled: enabled ?? this.enabled,
    radius: radius ?? this.radius,
    samples: samples ?? this.samples,
    strength: strength ?? this.strength,
    bias: bias ?? this.bias,
    blurTaps: blurTaps ?? this.blurTaps,
    blurDepthFalloff: blurDepthFalloff ?? this.blurDepthFalloff,
    method: method ?? this.method,
    thickness: thickness ?? this.thickness,
    specularOcclusion: specularOcclusion ?? this.specularOcclusion,
    depthMips: depthMips ?? this.depthMips,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AmbientOcclusionSettings &&
          other.enabled == enabled &&
          other.method == method &&
          other.thickness == thickness &&
          other.radius == radius &&
          other.samples == samples &&
          other.strength == strength &&
          other.blurTaps == blurTaps &&
          other.blurDepthFalloff == blurDepthFalloff &&
          other.bias == bias &&
          other.specularOcclusion == specularOcclusion &&
          other.depthMips == depthMips;

  @override
  int get hashCode => Object.hash(
    enabled,
    method,
    thickness,
    radius,
    samples,
    strength,
    blurTaps,
    blurDepthFalloff,
    bias,
    specularOcclusion,
    depthMips,
  );
}

/// How the occlusion pass finds what hides a point — `L5`.
///
/// A final class with const instances, like [TonemapCurve], because [code]
/// goes into a uniform four backends read.
final class AmbientOcclusionMethod {
  const AmbientOcclusionMethod._(this.name, this.code);

  /// The method's lower-case name: `ssao`, `gtao` or `ssil`.
  final String name;

  /// What goes into `SsaoInfo.screen.z`. Part of the shader contract.
  final double code;

  /// Twelve taps into the hemisphere, rotated by the pixel — what the
  /// engine has always drawn.
  static const AmbientOcclusionMethod ssao = AmbientOcclusionMethod._(
    'ssao',
    0.0,
  );

  /// Ground-truth ambient occlusion: the horizon on either side of two
  /// slices, integrated against the projected normal in closed form. The
  /// sample count is spread over the slices' steps.
  static const AmbientOcclusionMethod gtao = AmbientOcclusionMethod._(
    'gtao',
    1.0,
  );

  /// Screen-space indirect light: the slices of [gtao], each sample a slab
  /// of [AmbientOcclusionSettings.thickness] covering a run of sixteen
  /// sectors, and each sample's light bounced onto the point for the sectors
  /// it is the first to cover, tinted by the receiver's albedo. Occlusion
  /// and one bounce from one march; the composite adds the light by the same
  /// strength it darkens by.
  static const AmbientOcclusionMethod ssil = AmbientOcclusionMethod._(
    'ssil',
    2.0,
  );

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static AmbientOcclusionMethod? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// Every method, in the order of their [code]s.
  static const List<AmbientOcclusionMethod> values = <AmbientOcclusionMethod>[
    ssao,
    gtao,
    ssil,
  ];

  @override
  String toString() => 'AmbientOcclusionMethod.$name';
}

/// Volumetric light shafts, marched through the directional shadow map —
/// `gfx-33n`.
///
/// **Not the radial smear, and the difference is what it can draw.** The
/// cheap version takes bright pixels and streaks them away from the sun's
/// position on screen: it needs the sun in frame, it brightens anything else
/// that happens to be bright, and it knows nothing about what is casting.
/// This marches the view ray and asks the shadow map whether each point in
/// the air is lit, so a beam through a doorway is the doorway's shape — and
/// with the caster's shadow switched off there is nothing to draw at all,
/// which is the check the row is held to.
///
/// **It needs a shadow-casting directional light**, because the shadow map is
/// where the shape comes from. A scene with no caster gets nothing, silently:
/// that is the honest answer rather than an error, since a light being added
/// later is the ordinary case.
///
/// **Single scattering since 0.7.4, and that is what took the white veil
/// away.** It used to add `strength × color` to every pixel in proportion to
/// how much of its ray was lit — the same for a wall two metres off as for
/// forty metres of air, the same looking at the sun as with it behind you,
/// and white whatever colour the sun was. In an open daylight scene nearly
/// all the air is lit, so the whole frame rose by a flat 0.15 and lost its
/// saturation. Now the air in-scatters the caster's own light: in proportion
/// to how much air there is (`1 − e^(−σd)` over the ray), weighted by a
/// Henyey–Greenstein phase that puts it towards the sun and almost none away
/// from it, as Pestana's shadow-map march does. The scene behind is not dimmed; [FogSettings] does that.
/// What the composite encodes the finished frame for — `R9`.
final class OutputTransform {
  const OutputTransform._(this.index, this.name);

  /// Tone-mapped, graded and dithered into eight bits: a standard display.
  static const OutputTransform sdr = OutputTransform._(0, 'sdr');

  /// Scene-referred, exposed but not tone-mapped, in the sRGB transfer
  /// extended past one, into the device's first HDR output format. Reference
  /// white is one; a highlight above it is brighter than white on a display
  /// that can show it. No colour table and no dither: a table is authored
  /// for the SDR range, and a float target does not band.
  static const OutputTransform extendedSrgb = OutputTransform._(
    1,
    'extendedSrgb',
  );

  /// Every value this version names, in the order of [index].
  static const List<OutputTransform> values = <OutputTransform>[
    sdr,
    extendedSrgb,
  ];

  /// The value whose [name] is [wireName], or null when this version names
  /// none (absent) — how a file that names a value is read.
  static OutputTransform? byName(String wireName) {
    for (final value in values) {
      if (value.name == wireName) return value;
    }
    return null;
  }

  /// The position in [values]: stable within a major, appended only.
  final int index;

  /// The stable name, and the wire name: what a file, a report or a
  /// snapshot writes for this value. Never renamed within a major.
  final String name;

  @override
  String toString() => 'OutputTransform.$name';
}

/// Local exposure by exposure fusion — `R7`.
///
/// **What one exposure cannot do.** A dark room with a bright window has two
/// right exposures, and auto exposure has to pick one: the room black or the
/// window white. This takes the scene three times over — [shadowStops] up,
/// as it is, [highlightStops] down — weighs at each place how near mid-grey
/// each would come out, blurs the weights wide, and gives each place the
/// exposure its weights choose, before the tone curve. The blur ignores
/// edges, so the exposure changes gradually rather than cutting a seam at
/// every edge, at the price of a soft glow round a bright window.
/// [strength] is how much of that shift applies: nought is the one global
/// exposure, one the full local answer.
///
/// Measured at an eighth of the frame and applied bilinearly: the blur is
/// wide enough that nothing finer survives it.
final class LocalExposureSettings {
  /// Local exposure off, at 0.7 strength with two stops either way.
  const LocalExposureSettings({
    this.enabled = false,
    this.strength = 0.7,
    this.shadowStops = 2.0,
    this.highlightStops = 2.0,
  });

  /// A copy with the given fields replaced.
  LocalExposureSettings copyWith({
    bool? enabled,
    double? strength,
    double? shadowStops,
    double? highlightStops,
  }) => LocalExposureSettings(
    enabled: enabled ?? this.enabled,
    strength: strength ?? this.strength,
    shadowStops: shadowStops ?? this.shadowStops,
    highlightStops: highlightStops ?? this.highlightStops,
  );

  /// Whether the local exposure shift is applied. Off by default.
  final bool enabled;

  /// How much of the local shift applies, a 0..1 fraction: nought is the one
  /// global exposure, one the full local answer.
  final double strength;

  /// How far the shadow exposure is raised, in stops (EV).
  final double shadowStops;

  /// How far the highlight exposure is lowered, in stops (EV).
  final double highlightStops;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LocalExposureSettings &&
          other.enabled == enabled &&
          other.strength == strength &&
          other.shadowStops == shadowStops &&
          other.highlightStops == highlightStops;

  @override
  int get hashCode =>
      Object.hash(enabled, strength, shadowStops, highlightStops);
}

/// Bringing a frame drawn below full size up to it without a temporal
/// resolve — `R5`.
///
/// **For the path that has no history to reconstruct from.** With the
/// resolve on, the frame is rebuilt at full size from jittered frames; with
/// it off, [RenderSettings.renderScale] used to hand back the smaller texture
/// for the presenter to stretch. Enabled, the finished picture is brought up
/// to the asked-for size by an edge-adaptive twelve-tap filter, which keeps
/// an edge an edge where a stretch blurs it, and then sharpened. After the
/// tone map, because in HDR a highlight rings around any lobed filter.
final class SpatialUpscaleSettings {
  /// The upscale off, with a sharpening of 0.2 when it is switched on.
  const SpatialUpscaleSettings({this.enabled = false, this.sharpen = 0.2});

  /// A copy with the given fields replaced.
  SpatialUpscaleSettings copyWith({bool? enabled, double? sharpen}) =>
      SpatialUpscaleSettings(
        enabled: enabled ?? this.enabled,
        sharpen: sharpen ?? this.sharpen,
      );

  /// Whether a frame rendered below full size is upscaled by the edge-adaptive
  /// filter. Off by default; see [runsFor] for when it actually runs.
  final bool enabled;

  /// How much the sharpening pass that follows adds back, nought to one.
  /// The same robust kernel a temporal resolve is followed by; nought skips
  /// it.
  final double sharpen;

  /// Whether a frame with [settings] is upscaled.
  static bool runsFor(RenderSettings settings) =>
      settings.spatialUpscale.enabled &&
      settings.renderScale < 1.0 &&
      !settings.antiAlias.temporal.enabled;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SpatialUpscaleSettings &&
          other.enabled == enabled &&
          other.sharpen == sharpen;

  @override
  int get hashCode => Object.hash(enabled, sharpen);
}

/// Shafts of sunlight through the air, marched through the directional
/// shadow map: the sun's in-scatter added over the scene, which is left
/// untouched behind it.
///
/// Off by default. [VolumetricFogSettings] is the alternative that also
/// dims the scene and is lit by the torches; with both on the sun is
/// scattered twice.
final class LightShaftSettings {
  /// Shafts off, 16 steps over 40 m of a clear day's haze, scattering
  /// forward with g 0.6.
  const LightShaftSettings({
    this.enabled = false,
    this.steps = 16,
    this.distance = 40.0,
    this.strength = 0.005,
    this.color,
    this.anisotropy = 0.6,
  });

  /// Off by default. It is a full-screen pass with sixteen shadow lookups a
  /// pixel, which is a real cost for an effect a scene either wants badly or
  /// not at all.
  final bool enabled;

  /// Samples along each view ray. Bounded at sixty-four in the shader, the
  /// same rule every marching loop in this engine keeps — a loop a uniform
  /// can lengthen without limit is a hang rather than a slow frame.
  ///
  /// Sixteen reads as a beam because each pixel starts a fraction of a step
  /// further along, from an ordered cell; without that offset sixteen steps
  /// read as sixteen bands.
  final int steps;

  /// How far along the ray to march, in world metres. Shorter spends the
  /// samples where the air is closest and gives up the far end of a long
  /// shaft; longer spreads them and softens it.
  final double distance;

  /// How thick the air is: its scattering coefficient σ, per metre.
  ///
  /// **A density since 0.7.4, where it was a brightness.** 0.005 is a clear
  /// day's haze — forty metres of it in-scatter `1 − e^(−0.2)`, about a fifth
  /// of the light passing through; 0.02 to 0.05 is a dusty interior. The old
  /// default of 0.15 read as a density is thick fog. Zero is off.
  final double strength;

  /// The air's albedo, or null for white — a tint on the light it scatters.
  /// The light's own colour and intensity come from the sun that casts the
  /// shadow, so a sunset's shafts are orange without being told.
  final LinearColor? color;

  /// Which way the air scatters: Henyey–Greenstein's g, from −1 (back
  /// towards the light) through 0 (every direction alike) to 1 (straight on).
  ///
  /// 0.6, the default, is forward scattering of the kind haze does: looking
  /// towards the sun the shafts are bright, and with it behind you they are
  /// about a sixtieth as bright, which is why a frame no longer washes out
  /// when the sun is at your back.
  final double anisotropy;

  /// A copy with the given fields replaced. A `clear…` flag resets that
  /// nullable field to null, which passing null cannot say.
  LightShaftSettings copyWith({
    bool? enabled,
    int? steps,
    double? distance,
    double? strength,
    LinearColor? color,
    double? anisotropy,
    bool clearColor = false,
  }) => LightShaftSettings(
    enabled: enabled ?? this.enabled,
    steps: steps ?? this.steps,
    distance: distance ?? this.distance,
    strength: strength ?? this.strength,
    color: clearColor ? null : (color ?? this.color),
    anisotropy: anisotropy ?? this.anisotropy,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LightShaftSettings &&
          other.enabled == enabled &&
          other.steps == steps &&
          other.distance == distance &&
          other.strength == strength &&
          other.color == color &&
          other.anisotropy == anisotropy;

  @override
  int get hashCode =>
      Object.hash(enabled, steps, distance, strength, color, anisotropy);
}

/// Air with a thickness, lit by the sun and by the torches in it — `S4`.
///
/// **What [LightShaftSettings] does not.** The shafts add the sun's
/// in-scatter and leave the scene behind untouched; [FogSettings] dims the
/// scene towards one colour and knows about no light at all. This marches
/// each view ray through a medium whose density falls off with height, and at
/// every step asks the shadow map whether the sun reaches that point and the
/// view's light clusters which torches do. What comes out is the light the air
/// sends towards the eye *and* the share of the scene it lets through, so a
/// corridor of torches fills with a glow around each flame and the far wall
/// fades behind it.
///
/// **Marched at half resolution and brought up with the depth.** The four fog
/// texels nearest a pixel are weighed by how close the depth their rays
/// stopped at is to the pixel's own, so a halo behind a pillar stops at the
/// pillar's edge rather than bleeding a texel over it.
///
/// **The torches come from `L6`'s cells**, and only while
/// [RenderSettings.clusteredLights] is on and the scene has more lights than
/// a draw's eight slots — the case the cells are built for. Otherwise the fog
/// is lit by the sun and [ambient] alone. A point or spot light that holds a
/// row of the cube atlas is shadowed in the air through it, one tap a step,
/// so a torch's glow stops at the wall beside it; a light without a row —
/// `castsShadow` off, or past the atlas's six — still reaches through.
///
/// **The sun is the shadow caster when there is one**, shadowed through the
/// cascades, and otherwise the first directional light, unshadowed. With
/// [LightShaftSettings] on as well the sun is scattered twice; the two are
/// alternatives rather than layers.
///
/// The step offset comes from the engine's noise: the fixed pattern without a
/// temporal resolve, a new slice of blue noise every frame with one, which the
/// history averages away.
///
/// **Local fog is marched with it** (since 1.0.0-rc.3): each `FogVolumeNode`
/// in the scene adds its own density and colour inside its box or sphere,
/// and with one placed the march runs even at a [density] of nought, so a
/// scene can have fog only where it puts some. None is drawn while this is
/// off.
final class VolumetricFogSettings {
  /// Fog off, 0.02 per metre thick at every height, marched in 24 steps over
  /// 40 m.
  const VolumetricFogSettings({
    this.enabled = false,
    this.density = 0.02,
    this.heightFalloff = 0.0,
    this.baseHeight = 0.0,
    this.anisotropy = 0.3,
    this.steps = 24,
    this.distance = 40.0,
    this.color,
    this.ambient,
  });

  /// Off by default: two full-screen passes, one of them a march with a
  /// shadow lookup and a cell's lights at every step.
  final bool enabled;

  /// The air's extinction σ at [baseHeight], per metre. 0.02 keeps about a
  /// third of a wall fifty metres off; 0.2 is a smoky crypt. Zero is off.
  final double density;

  /// How fast the air thins with height, per metre: the density is
  /// `density · e^(−heightFalloff · (y − baseHeight))`. Nought is uniform
  /// air; 0.5 halves it about every metre and a half, the ground fog of a
  /// marsh.
  final double heightFalloff;

  /// The height at which the air is [density] thick, in world metres.
  final double baseHeight;

  /// Which way the air scatters: Henyey–Greenstein's g, from −1 through 0
  /// (every direction alike) to 1. 0.3 is a mild forward lobe, which makes a
  /// torch glow more when looked past than when looked away from.
  /// Unitless.
  final double anisotropy;

  /// Samples along each view ray, at most sixty-four in the shader.
  final int steps;

  /// How far along the ray to march, in world metres. Past it the air stops,
  /// and the sky beyond keeps what the marched part let through.
  final double distance;

  /// The air's albedo, or null for white — a tint on every light it scatters.
  final LinearColor? color;

  /// Light reaching the air from every direction, in the units a light's
  /// colour times intensity has, or null for none. Without it fog in shadow
  /// only dims the scene; with a little, it reads as air.
  final LinearColor? ambient;

  /// A copy with the given fields replaced. A `clear…` flag resets that
  /// nullable field to null, which passing null cannot say.
  VolumetricFogSettings copyWith({
    bool? enabled,
    double? density,
    double? heightFalloff,
    double? baseHeight,
    double? anisotropy,
    int? steps,
    double? distance,
    LinearColor? color,
    LinearColor? ambient,
    bool clearColor = false,
    bool clearAmbient = false,
  }) => VolumetricFogSettings(
    enabled: enabled ?? this.enabled,
    density: density ?? this.density,
    heightFalloff: heightFalloff ?? this.heightFalloff,
    baseHeight: baseHeight ?? this.baseHeight,
    anisotropy: anisotropy ?? this.anisotropy,
    steps: steps ?? this.steps,
    distance: distance ?? this.distance,
    color: clearColor ? null : (color ?? this.color),
    ambient: clearAmbient ? null : (ambient ?? this.ambient),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VolumetricFogSettings &&
          other.enabled == enabled &&
          other.density == density &&
          other.heightFalloff == heightFalloff &&
          other.baseHeight == baseHeight &&
          other.anisotropy == anisotropy &&
          other.steps == steps &&
          other.distance == distance &&
          other.color == color &&
          other.ambient == ambient;

  @override
  int get hashCode => Object.hash(
    enabled,
    density,
    heightFalloff,
    baseHeight,
    anisotropy,
    steps,
    distance,
    color,
    ambient,
  );
}

/// A thin lens as [DepthOfFieldSettings.lensFor] works it out: its focal
/// length and the width of sensor the picture spans, both in metres.
final class ThinLens {
  /// A lens of [focalLength] over a sensor [sensorWidth] wide, both in metres.
  const ThinLens({required this.focalLength, required this.sensorWidth});

  /// The focal length, in metres.
  final double focalLength;

  /// The width of sensor the picture spans, in metres.
  final double sensorWidth;

  @override
  bool operator ==(Object other) =>
      other is ThinLens &&
      other.focalLength == focalLength &&
      other.sensorWidth == sensorWidth;

  @override
  int get hashCode => Object.hash(focalLength, sensorWidth);

  @override
  String toString() =>
      'ThinLens(focalLength: $focalLength, sensorWidth: $sensorWidth)';
}

/// Depth of field, from a lens rather than from a ramp — `gfx-34n`.
///
/// **Every number here is one a photographer already knows.** A focus
/// distance, a focal length and an f-number are what a lens is described by,
/// and the circle of confusion that follows from them is the thin-lens
/// formula rather than a curve chosen because it looked right. Open
/// [aperture] and the background softens by an amount somebody can predict
/// from the three numbers, which a strength slider between zero and one
/// cannot offer.
///
/// **The depth comes from the surface buffer's alpha**, which carries
/// distance along the view axis in metres. That is the same channel the
/// shafts read, and the reason the engine keeps it rather than depending on a
/// sampleable depth attachment: the formula wants a real distance, and a
/// window depth would make the same blur mean different things near and far.
///
/// Off by default, with defaults that are a no-op if it is switched on
/// blind — [focusDistance] is far enough and [aperture] narrow enough that
/// nothing in an ordinary scene leaves focus until somebody says so.
final class DepthOfFieldSettings {
  /// Depth of field off, focused at 10 m at f/8 over a full-frame sensor,
  /// the focal length taken from the camera.
  const DepthOfFieldSettings({
    this.enabled = false,
    this.focusDistance = 10.0,
    this.focalLength,
    this.aperture = 8.0,
    this.samples = 24,
    this.maxRadius = 16.0,
    this.sensorWidth = 0.036,
    this.blades = 0,
    this.bladeRotation = 0.0,
    this.bladeCurvature = 0.0,
  });

  /// Off by default: it is a full-screen gather of two dozen taps, and a scene
  /// either wants a lens or wants everything sharp.
  final bool enabled;

  /// How many blades the iris has, three to sixteen, or nought (the default)
  /// for a round aperture.
  ///
  /// **The shape of an out-of-focus highlight is the shape of the iris.** A
  /// lens stopped down from wide open closes its blades into a polygon, and
  /// every point of light behind the subject images to that polygon: six
  /// blades turn the lights of a street into hexagons, which is what a
  /// product shot against a window is recognised by. The gather reads its
  /// taps inside the polygon and asks whether the polygon around each tap
  /// reaches here, so the shape comes out right way round for an odd count
  /// as well as an even one.
  ///
  /// Nought, one and two are the round aperture, and so is anything the
  /// shader cannot draw as a polygon: the same arithmetic to the bit as
  /// before blades existed, which is what keeps every recorded frame.
  final int blades;

  /// How far the iris is turned, in radians. Nought puts a corner of the
  /// polygon on the picture's positive x axis, to the right of the centre.
  final double bladeRotation;

  /// How round the blades are, nought to one: nought draws a polygon with
  /// straight sides, one a circle, and between them the curved blades of a
  /// modern lens, whose corners soften as they are stopped down less.
  final double bladeCurvature;

  /// A copy taking [quality]'s taps and largest circle, the rest as it is.
  ///
  /// The tier says how much the gather may spend, not what the lens is: the
  /// circle of confusion is the same at every tier until it reaches the
  /// tier's bound, and only the grain of the disc and how far it may spread
  /// change.
  DepthOfFieldSettings withQuality(DepthOfFieldQuality quality) =>
      copyWith(samples: quality.samples, maxRadius: quality.maxRadius);

  /// What the lens is focused on, in world metres. Things at this distance
  /// image to a point; everything either side of it spreads.
  final double focusDistance;

  /// The focal length in metres — 0.05 is a fifty-millimetre lens — or null,
  /// the default, for the lens that frames the camera's picture on a sensor
  /// [sensorWidth] wide.
  ///
  /// **The camera's field of view has already chosen a lens.** A square
  /// picture 45° tall is what a 43mm lens sees on a full frame, and a fifty
  /// set here used to blur it as though it were a fifty's picture, which it
  /// is not. So null takes the focal length from the projection, and zooming
  /// the camera in lengthens the lens the way a zoom does. Given, the number
  /// is kept and the sensor is taken to be the one this lens fills with the
  /// camera's picture: [sensorWidth] is then not read, because the angle and
  /// the lens have decided it between them. Either way the circle is drawn
  /// at the scale the picture was. An orthographic camera has no angle to
  /// derive from and uses both numbers as given, fifty millimetres when this
  /// is null. See [lensFor].
  ///
  /// It enters the formula squared, so it is the strongest of the three: a
  /// long lens throws a background out of focus at an aperture where a wide
  /// one keeps it sharp, which is why a portrait is shot long.
  final double? focalLength;

  /// The f-number. Eight is a landscape, 1.4 is a portrait wide open.
  ///
  /// Larger means a smaller circle, because it is a divisor — the direction
  /// is the one a photographer expects and the opposite of what a "blur
  /// amount" slider would do.
  /// A unitless ratio, the focal length over the diameter of the pupil.
  final double aperture;

  /// Taps in the gather, on a spiral. Bounded at sixty-four in the shader, the
  /// rule every loop in this engine keeps.
  ///
  /// The spiral is why this is a number of taps rather than a kernel width: a
  /// square kernel makes a square bokeh, and the shape of an out-of-focus
  /// highlight is the one thing anybody looks at in this effect.
  final int samples;

  /// The largest circle the gather will draw, in pixels at the render
  /// resolution.
  ///
  /// A bound on the cost rather than on the optics: the formula is happy to
  /// ask for a circle a hundred pixels across at f/1.4 with a near focus, and
  /// the taps that would need are not there. Clamping shows as a background
  /// that stops getting softer, which is the failure worth having.
  final double maxRadius;

  /// How wide the sensor is, in metres. 0.036 is full-frame 35mm.
  ///
  /// **Without it a focal length in millimetres means nothing.** "Fifty
  /// millimetres" is only a normal lens beside a 36mm frame; on a phone
  /// sensor it is a telephoto. The circle of confusion comes out in metres on
  /// the sensor, and this is what turns those metres into pixels together
  /// with the frame's width — which is also why the blur does not change when
  /// the resolution does: a scene rendered twice as wide is the same
  /// photograph, larger.
  final double sensorWidth;

  /// The focal length, and the width of sensor the picture spans, for a
  /// camera [verticalFieldOfView] radians tall at [aspect]: the lens
  /// [focalLength] describes, made to agree with the projection.
  ///
  /// A thin lens of focal length f spans `2 f tan(hfov / 2)` of sensor
  /// across the picture, and `tan(hfov / 2)` is `aspect * tan(vfov / 2)`, so
  /// either number follows from the other. A null [verticalFieldOfView] is
  /// an orthographic camera and gets the numbers as given.
  ThinLens lensFor({
    required double? verticalFieldOfView,
    required double aspect,
  }) {
    final given = focalLength;
    final fieldOfView = verticalFieldOfView;
    if (fieldOfView == null || fieldOfView <= 0.0 || aspect <= 0.0) {
      return ThinLens(focalLength: given ?? 0.05, sensorWidth: sensorWidth);
    }
    final across = 2.0 * aspect * math.tan(fieldOfView / 2.0);
    return given == null
        ? ThinLens(focalLength: sensorWidth / across, sensorWidth: sensorWidth)
        : ThinLens(focalLength: given, sensorWidth: given * across);
  }

  /// A copy with the given fields replaced. A `clear…` flag resets that
  /// nullable field to null, which passing null cannot say.
  DepthOfFieldSettings copyWith({
    bool? enabled,
    double? focusDistance,
    double? focalLength,
    double? aperture,
    int? samples,
    double? maxRadius,
    double? sensorWidth,
    int? blades,
    double? bladeRotation,
    double? bladeCurvature,
    bool clearFocalLength = false,
  }) => DepthOfFieldSettings(
    enabled: enabled ?? this.enabled,
    focusDistance: focusDistance ?? this.focusDistance,
    focalLength: clearFocalLength ? null : (focalLength ?? this.focalLength),
    aperture: aperture ?? this.aperture,
    samples: samples ?? this.samples,
    maxRadius: maxRadius ?? this.maxRadius,
    sensorWidth: sensorWidth ?? this.sensorWidth,
    blades: blades ?? this.blades,
    bladeRotation: bladeRotation ?? this.bladeRotation,
    bladeCurvature: bladeCurvature ?? this.bladeCurvature,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DepthOfFieldSettings &&
          other.enabled == enabled &&
          other.focusDistance == focusDistance &&
          other.focalLength == focalLength &&
          other.aperture == aperture &&
          other.samples == samples &&
          other.maxRadius == maxRadius &&
          other.sensorWidth == sensorWidth &&
          other.blades == blades &&
          other.bladeRotation == bladeRotation &&
          other.bladeCurvature == bladeCurvature;

  @override
  int get hashCode => Object.hash(
    enabled,
    focusDistance,
    focalLength,
    aperture,
    samples,
    maxRadius,
    sensorWidth,
    blades,
    bladeRotation,
    bladeCurvature,
  );
}

/// How much a depth-of-field gather may spend: its taps and the largest
/// circle it draws. [DepthOfFieldSettings.withQuality] takes one.
///
/// A final class with const instances, like [AmbientOcclusionMethod], so a
/// tier a later release adds is a new constant rather than a new case in a
/// closed set.
final class DepthOfFieldQuality {
  /// A tier of [samples] taps reaching at most [maxRadius] texels.
  const DepthOfFieldQuality({
    required this.name,
    required this.samples,
    required this.maxRadius,
  });

  /// Twelve taps to eight texels: a phone's background softened, grainy
  /// where it is wide.
  static const DepthOfFieldQuality low = DepthOfFieldQuality(
    name: 'low',
    samples: 12,
    maxRadius: 8.0,
  );

  /// Twenty-four taps to sixteen texels, what [DepthOfFieldSettings] is by
  /// default.
  static const DepthOfFieldQuality medium = DepthOfFieldQuality(
    name: 'medium',
    samples: 24,
    maxRadius: 16.0,
  );

  /// Forty-eight taps to twenty-four texels: a highlight's polygon reads with
  /// its sides straight.
  static const DepthOfFieldQuality high = DepthOfFieldQuality(
    name: 'high',
    samples: 48,
    maxRadius: 24.0,
  );

  /// Every tap the shader has, sixty-four, to thirty-two texels: a still.
  static const DepthOfFieldQuality ultra = DepthOfFieldQuality(
    name: 'ultra',
    samples: 64,
    maxRadius: 32.0,
  );

  /// Every value this version names, in declaration order; a later
  /// version appends.
  static const List<DepthOfFieldQuality> values = <DepthOfFieldQuality>[
    low,
    medium,
    high,
    ultra,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static DepthOfFieldQuality? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The tier's lower-case name.
  final String name;

  /// Taps in the gather, as [DepthOfFieldSettings.samples].
  final int samples;

  /// The largest circle, in texels, as [DepthOfFieldSettings.maxRadius].
  final double maxRadius;

  @override
  bool operator ==(Object other) =>
      other is DepthOfFieldQuality &&
      other.name == name &&
      other.samples == samples &&
      other.maxRadius == maxRadius;

  @override
  int get hashCode => Object.hash(name, samples, maxRadius);

  @override
  String toString() => 'DepthOfFieldQuality.$name';
}

/// `R6`'s motion blur: what moved during the exposure, smeared along the way
/// it moved.
///
/// **Built on the velocity buffer temporal anti-aliasing already fills**, and
/// switching this on fills it whether or not the resolve runs: the camera's
/// motion reconstructed from the surface buffer, and every node that moved
/// drawn over it. A frame with no past — the first, or the first after the
/// camera appears — has no motion to blur and is drawn sharp.
///
/// **Two numbers a camera has rather than a strength.** [shutterFraction] is
/// the share of the frame the shutter stays open, a 180° shutter at the
/// default half; [maxRadius] bounds the streak in pixels, which is also the
/// width of the tiles the pass finds each neighbourhood's motion in.
///
/// Off by default: a scene in motion comes out softer, and every recorded
/// frame is sharp.
final class MotionBlurSettings {
  /// Motion blur off, a 180° shutter, streaks bounded at 20 pixels.
  const MotionBlurSettings({
    this.enabled = false,
    this.shutterFraction = 0.5,
    this.maxRadius = 20.0,
  });

  /// Whether the motion-blur pass runs. Off by default.
  final bool enabled;

  /// How much of a frame's motion the exposure sees, from nought (a still)
  /// to one (the shutter open for the whole frame). Half, the default, is
  /// film's 180° shutter.
  final double shutterFraction;

  /// The longest streak either side of a pixel, in pixels at the render
  /// resolution; clamped to sixty-four, the bound every loop in this engine
  /// keeps.
  ///
  /// A bound on the cost as much as on the look: it is the width of a tile,
  /// and the gather reaches one tile in every direction. Something moving
  /// faster than this is blurred as though it moved exactly this far.
  final double maxRadius;

  /// Returns a copy with the given fields replaced; null leaves a field as
  /// it is.
  MotionBlurSettings copyWith({
    bool? enabled,
    double? shutterFraction,
    double? maxRadius,
  }) => MotionBlurSettings(
    enabled: enabled ?? this.enabled,
    shutterFraction: shutterFraction ?? this.shutterFraction,
    maxRadius: maxRadius ?? this.maxRadius,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MotionBlurSettings &&
          other.enabled == enabled &&
          other.shutterFraction == shutterFraction &&
          other.maxRadius == maxRadius;

  @override
  int get hashCode => Object.hash(enabled, shutterFraction, maxRadius);
}

/// `P3`'s projected decals: every visible `DecalNode` in the scene painted
/// onto the geometry inside its box.
///
/// **Off by default, and not because a scene without decals would pay.** A
/// frame with no visible decal registers the pass, finds it inactive and culls
/// it, whatever this says. It is off because a frame with one reads the
/// scene's surface and albedo buffers, and that turns multisampling off and
/// splits the scene pass around the decals so glass in front of one is drawn
/// over it rather than painted. Those are costs a caller turns on, the way
/// they turn on every other effect that reads the buffers.
final class DecalSettings {
  /// Decals off, sixteen decals and four pictures a draw.
  const DecalSettings({
    this.enabled = false,
    this.decalsPerDraw = 16,
    this.picturesPerDraw = 4,
  });

  /// Whether a frame with visible decals paints them. Off by default.
  final bool enabled;

  /// How many decals one draw paints, at most — every one the stage holds
  /// by default: the pass cuts the scene's decals into draws this size
  /// (D22). Clamped to one and
  /// [maxDecalsPerDraw]. Fewer is more draws and an exact order across more
  /// of them (see `renderer_decal_pass.dart` for why the order across two
  /// draws is approximate).
  final int decalsPerDraw;

  /// How many pictures one draw samples, at most; a decal whose picture is
  /// not among them starts the next draw. Clamped to one and
  /// [maxPicturesPerDraw].
  final int picturesPerDraw;

  /// What the decal stage's `DecalInfo` block holds a draw of — the
  /// engine's `Decal` and any stage of a plugin's own with its interface:
  /// sixteen decals. A getter, as every limit of the shader ABI is, so a
  /// later minor may raise it.
  static int get maxDecalsPerDraw => 16;

  /// The decal stage's picture slots, `decal_texture_0` to `_3`.
  static int get maxPicturesPerDraw => 4;

  /// Returns a copy with the given fields replaced; null leaves a field as
  /// it is.
  DecalSettings copyWith({
    bool? enabled,
    int? decalsPerDraw,
    int? picturesPerDraw,
  }) => DecalSettings(
    enabled: enabled ?? this.enabled,
    decalsPerDraw: decalsPerDraw ?? this.decalsPerDraw,
    picturesPerDraw: picturesPerDraw ?? this.picturesPerDraw,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DecalSettings &&
          other.enabled == enabled &&
          other.decalsPerDraw == decalsPerDraw &&
          other.picturesPerDraw == picturesPerDraw;

  @override
  int get hashCode => Object.hash(enabled, decalsPerDraw, picturesPerDraw);
}

/// `P4`'s planar reflections: every visible `PlanarReflectorNode` gets the
/// world drawn again through a mirrored camera, and its surfaces show it.
///
/// **Off by default, and not because a frame without a reflector would
/// pay.** With none in the scene the pass is inactive and culled whatever
/// this says. It is off because one reflector is the scene drawn a second
/// time per view, which is a cost a caller turns on, the way they turn on
/// every other effect that doubles a pass.
final class PlanarReflectionSettings {
  /// Planar reflections off unless [enabled] says otherwise.
  const PlanarReflectionSettings({this.enabled = false});

  /// Whether a frame with a reflector in it draws the mirrored scene. Off by
  /// default.
  final bool enabled;

  /// Returns a copy with [enabled] replaced; null leaves it as it is.
  PlanarReflectionSettings copyWith({bool? enabled}) =>
      PlanarReflectionSettings(enabled: enabled ?? this.enabled);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlanarReflectionSettings && other.enabled == enabled;

  @override
  int get hashCode => enabled.hashCode;
}

/// Which viewport shading a frame is drawn with — `gfx-43n`, `44n`, `45n`.
///
/// **A final class with const instances rather than an enum**, the shape
/// `TonemapCurve` and `PassSkip` have and the one `tool/structure.dart`'s "an
/// enum in a published package is machinery or is not an enum" rule asks for:
/// the [code] is part of a uniform layout four backends read, so it is a
/// number this type owns rather than an ordinal the language happens to
/// assign.
final class ViewportShading {
  const ViewportShading._(this.name, this.code);

  /// The name it is written down as.
  final String name;

  /// What goes into `ShadeInfo.params.x`. Part of the shader contract.
  final double code;

  /// The lit picture, untouched — the default, and an exact no-op.
  static const ViewportShading off = ViewportShading._('off', 0.0);

  /// The world normal as colour, which is the mode the material swap in
  /// `apps/flutter3d_modeler` existed for.
  static const ViewportShading normals = ViewportShading._('normals', 1.0);

  /// One studio light over a neutral surface: a form with its albedo taken
  /// away, which is what a sculptor turns on to read shape.
  static const ViewportShading clay = ViewportShading._('clay', 2.0);

  /// A dark line where depth or normal steps — `gfx-44n`.
  static const ViewportShading outline = ViewportShading._('outline', 3.0);

  /// Ridges lit and creases darkened, from how fast the normal field turns —
  /// `gfx-45n`.
  static const ViewportShading curvature = ViewportShading._('curvature', 4.0);

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static ViewportShading? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// All of them, off first.
  static const List<ViewportShading> values = <ViewportShading>[
    off,
    normals,
    clay,
    outline,
    curvature,
  ];

  @override
  String toString() => 'ViewportShading.$name';
}

/// Shading read out of the surface buffer instead of out of the materials —
/// `gfx-43n`, `gfx-44n` and `gfx-45n`.
///
/// **What this replaces is a traversal, and that is the point.** A normals
/// view built by walking the subject and swapping every material has to
/// remember what it swapped and put it back; the modeller's own docstring
/// documents what happens when the remembering fails. The scene pass already
/// wrote a world normal and a view-axis depth into its second attachment, so
/// every mode here is arithmetic on a buffer that exists — nothing is
/// modified and there is nothing to restore.
///
/// **It costs the frame its multisampling**, and that is said here rather
/// than found later: reading the surface buffer attaches the second colour
/// attachment, attachments in one target must agree on sample count, so a
/// frame with a mode on is a frame the scene pass did not multisample.
/// `FrameResult.antiAliasing.msaaDeclined` reports it.
final class ViewportShadingSettings {
  /// Viewport shading off; the other defaults are what a mode switched on
  /// starts from.
  const ViewportShadingSettings({
    this.mode = ViewportShading.off,
    this.amount = 1.0,
    this.ambient = 0.25,
    this.depthEdge = 0.05,
    this.normalEdge = 0.15,
    this.outlineWidth = 1.0,
    this.curvatureGain = 4.0,
    this.cavity = 1.0,
    this.lightDirection,
  });

  /// Which mode. [ViewportShading.off] is the default and an exact no-op.
  final ViewportShading mode;

  /// How much of the shaded result is mixed over the lit picture.
  ///
  /// One is the mode alone. Below one is the mode *over* the render, which is
  /// what an outline is usually wanted as — the shading a modeller was
  /// already looking at, with the edges drawn on top.
  final double amount;

  /// How much ambient sits under the studio light in [ViewportShading.clay].
  ///
  /// Not zero by default: clay with no ambient puts everything facing away
  /// from the light at black, and a sculptor reading a form needs the far
  /// side to have a shape too.
  /// A 0..1 fraction of the clay's white that the side facing away from the
  /// light keeps.
  final double ambient;

  /// How far apart in metres two depths must be to count as an edge.
  final double depthEdge;

  /// How far apart two normals must be, as one minus their dot product: 0.15
  /// is about thirty-two degrees.
  ///
  /// **Both thresholds, because either alone misses half the edges.** A depth
  /// step finds a silhouette and misses a crease in a flat wall; a normal
  /// step finds the crease and misses two surfaces at the same angle one
  /// behind the other.
  final double normalEdge;

  /// How wide the outline's neighbour taps reach, in pixels.
  final double outlineWidth;

  /// The gain on the curvature estimate, which is a screen-space divergence
  /// and therefore a small number before it is scaled.
  final double curvatureGain;

  /// How much of the concave half is darkened, 0 to 1 — the cavity in a
  /// cavity map.
  final double cavity;

  /// Which way the clay light points, or null for over the camera's shoulder.
  ///
  /// A direction rather than a position: clay is a studio light at infinity,
  /// so a distance would be a number with nothing to do.
  final vm.Vector3? lightDirection;

  /// A copy with the given fields replaced. A `clear…` flag resets that
  /// nullable field to null, which passing null cannot say.
  ViewportShadingSettings copyWith({
    ViewportShading? mode,
    double? amount,
    double? ambient,
    double? depthEdge,
    double? normalEdge,
    double? outlineWidth,
    double? curvatureGain,
    double? cavity,
    vm.Vector3? lightDirection,
    bool clearLightDirection = false,
  }) => ViewportShadingSettings(
    mode: mode ?? this.mode,
    amount: amount ?? this.amount,
    ambient: ambient ?? this.ambient,
    depthEdge: depthEdge ?? this.depthEdge,
    normalEdge: normalEdge ?? this.normalEdge,
    outlineWidth: outlineWidth ?? this.outlineWidth,
    curvatureGain: curvatureGain ?? this.curvatureGain,
    cavity: cavity ?? this.cavity,
    lightDirection: clearLightDirection
        ? null
        : (lightDirection ?? this.lightDirection),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ViewportShadingSettings &&
          other.mode == mode &&
          other.amount == amount &&
          other.ambient == ambient &&
          other.depthEdge == depthEdge &&
          other.normalEdge == normalEdge &&
          other.outlineWidth == outlineWidth &&
          other.curvatureGain == curvatureGain &&
          other.cavity == cavity &&
          other.lightDirection == lightDirection;

  @override
  int get hashCode => Object.hash(
    mode,
    amount,
    ambient,
    depthEdge,
    normalEdge,
    outlineWidth,
    curvatureGain,
    cavity,
    lightDirection,
  );
}

/// A high-contrast look with outlines, for players who see little contrast
/// or little detail — `N9`.
///
/// **Three changes to the finished picture, and one to what a game marks.**
/// The texture detail inside each surface is flattened to the surface's mean;
/// the result is drained toward grey and pushed apart in tone; every edge the
/// geometry has is drawn as a line; and every node with a
/// `MeshNode.outlineColor` is ringed in that colour, with a share of it laid
/// over the node itself. The grey world is what makes the rings mean
/// something: colour is left on exactly the things a game said matter.
///
/// **The flattening is guided by the geometry, not the picture**, which is
/// the choice that makes it remove texture rather than shape. An
/// edge-preserving filter on colour — bilateral, Kuwahara — has to call the
/// mortar between two stones an edge, because in colour it is one, so the
/// detail it was meant to remove is exactly what it keeps. Asking the surface
/// buffer instead, a neighbour is averaged in when it is on the same surface —
/// near the same depth, facing the same way — and left out when it is not.
/// Texture lives within a surface and shape between surfaces, so a cross
/// bilateral filter guided this way keeps the second and drops the first, for
/// twenty-five taps of two textures and no threshold on colour at all.
///
/// **Off by default**, and switched on by a game rather than by this engine:
/// it is an accommodation a player asks for, and `flutter3d_game`'s
/// `highContrastOf` is where the asking is read — the platform's own
/// high-contrast flag as the fallback, the player's switch over it.
///
/// **It costs the frame its multisampling**, for [ViewportShadingSettings]'
/// reason: the look reads the surface buffer, and attaching that takes the
/// sample count off the scene pass. On a device that cannot attach the buffer
/// at all the look still drains and pushes the tone, and has no edges to draw.
final class HighContrastSettings {
  /// The look off; the other defaults are what it starts from when
  /// [enabled] is switched on.
  const HighContrastSettings({
    this.enabled = false,
    this.flatten = 1.0,
    this.flattenSpacing = 1.0,
    this.contrast = 1.5,
    this.saturation = 0.25,
    this.depthEdge = 0.04,
    this.normalEdge = 0.2,
    this.outlineWidth = 1.0,
    this.outlineColor,
    this.roleWidth = 3.0,
    this.roleFill = 0.3,
  });

  /// Whether the look is drawn. False is the default and an exact no-op:
  /// neither pass runs, and nothing reads a node's outline colour.
  final bool enabled;

  /// How much of each surface's mean replaces each pixel, nought to one.
  final double flatten;

  /// How far apart the flattening's five-by-five taps are, in pixels.
  ///
  /// **One by default, a dense five-pixel square**, and wider is not simply
  /// stronger. A sparse grid samples the texture rather than averaging it: at
  /// two, a pattern that repeats every two pixels lands every tap on the same
  /// phase of it and comes back as a moiré instead of a grey. Widen it for a
  /// screen where the detail is coarse — a high resolution, a texture seen
  /// close — and look at what it does.
  final double flattenSpacing;

  /// The gain on tone about mid grey: one leaves it, above one pushes light
  /// and dark apart.
  final double contrast;

  /// How much of each pixel's colour is kept, nought to one, after it is
  /// drained toward its own luma. Low by default, so the colour left in the
  /// frame is the colour a game marked.
  final double saturation;

  /// How far depth may bend before it is another surface, as a share of the
  /// depth per tap.
  ///
  /// **A share, and of the second difference, not the step** — the one place
  /// this outline differs from [ViewportShadingSettings.depthEdge]. A floor
  /// receding from a game's camera steps further between neighbours the
  /// further away it is, so a step in metres draws its far half solid; a
  /// plane's depth is linear across the screen, so its *bend* is near nought
  /// however steep it is, and a silhouette is where that stops. The same
  /// number tells the flattening which taps are still the same surface.
  final double depthEdge;

  /// How far apart two normals must be to count as an edge, as one minus
  /// their cosine: 0.2 is about thirty-seven degrees.
  final double normalEdge;

  /// How far the outline's taps reach, in pixels; nought draws no outline.
  final double outlineWidth;

  /// The outline's colour, or null for black. Linear, like every colour the
  /// engine takes; the line is drawn on the finished picture, so it is
  /// encoded to the display there and comes out the colour picked.
  final LinearColor? outlineColor;

  /// How wide the ring round a marked node is, in pixels, up to four; nought
  /// draws none.
  final double roleWidth;

  /// How much of a marked node's colour is laid over the node itself, nought
  /// to one. Not nought by default: a ring alone around a small thing far
  /// away is a few pixels, and the fill is what makes it findable.
  final double roleFill;

  /// A copy with the given fields replaced. A `clear…` flag resets that
  /// nullable field to null, which passing null cannot say.
  HighContrastSettings copyWith({
    bool? enabled,
    double? flatten,
    double? flattenSpacing,
    double? contrast,
    double? saturation,
    double? depthEdge,
    double? normalEdge,
    double? outlineWidth,
    LinearColor? outlineColor,
    double? roleWidth,
    double? roleFill,
    bool clearOutlineColor = false,
  }) => HighContrastSettings(
    enabled: enabled ?? this.enabled,
    flatten: flatten ?? this.flatten,
    flattenSpacing: flattenSpacing ?? this.flattenSpacing,
    contrast: contrast ?? this.contrast,
    saturation: saturation ?? this.saturation,
    depthEdge: depthEdge ?? this.depthEdge,
    normalEdge: normalEdge ?? this.normalEdge,
    outlineWidth: outlineWidth ?? this.outlineWidth,
    outlineColor: clearOutlineColor
        ? null
        : (outlineColor ?? this.outlineColor),
    roleWidth: roleWidth ?? this.roleWidth,
    roleFill: roleFill ?? this.roleFill,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HighContrastSettings &&
          other.enabled == enabled &&
          other.flatten == flatten &&
          other.flattenSpacing == flattenSpacing &&
          other.contrast == contrast &&
          other.saturation == saturation &&
          other.depthEdge == depthEdge &&
          other.normalEdge == normalEdge &&
          other.outlineWidth == outlineWidth &&
          other.outlineColor == outlineColor &&
          other.roleWidth == roleWidth &&
          other.roleFill == roleFill;

  @override
  int get hashCode => Object.hash(
    enabled,
    flatten,
    flattenSpacing,
    contrast,
    saturation,
    depthEdge,
    normalEdge,
    outlineWidth,
    outlineColor,
    roleWidth,
    roleFill,
  );
}

/// Lines along the meshes' feature edges — creases sharper than
/// [creaseAngle] and the rims of open surfaces — drawn over the shaded
/// scene, whatever look it has. Since 1.0.0-rc.3.
///
/// **Edges from the geometry, not from the picture.** The edges
/// [HighContrastSettings] and `ViewportShadingSettings.outline` draw are
/// found in the surface buffer, so they belong to those looks and come with
/// their cost. These are found once per mesh by `findFeatureEdges` and drawn
/// as a line set over it, a band [width] pixels across in [color]: a CAD
/// part with its edges inked, a product shot with its silhouette lines, on a
/// frame lit and graded however the application chose.
///
/// **Which meshes.** Every opaque mesh on one of [layerMask]'s layers whose
/// geometry keeps its source data (`DeviceMesh.upload`'s default): its
/// edges are found the first time it is drawn with these settings and kept
/// while it goes on being drawn. Skinned, morphed and instanced meshes, line
/// sets and the cards of billboards and impostors are left out — their
/// drawn shape is not the source's.
///
/// **Off by default**, and nothing is built or drawn until it is switched
/// on.
final class EdgeSettings {
  /// The edges off; the other defaults are what they start from when
  /// [enabled] is switched on.
  const EdgeSettings({
    this.enabled = false,
    this.creaseAngle = math.pi / 4,
    this.boundaries = true,
    this.color = LinearColor.black,
    this.width = 1.0,
    this.layerMask = RenderLayers.all,
  }) : assert(width > 0, 'an edge is some pixels across');

  /// A copy with the given fields replaced.
  EdgeSettings copyWith({
    bool? enabled,
    double? creaseAngle,
    bool? boundaries,
    LinearColor? color,
    double? width,
    int? layerMask,
  }) => EdgeSettings(
    enabled: enabled ?? this.enabled,
    creaseAngle: creaseAngle ?? this.creaseAngle,
    boundaries: boundaries ?? this.boundaries,
    color: color ?? this.color,
    width: width ?? this.width,
    layerMask: layerMask ?? this.layerMask,
  );

  /// Whether the edges are drawn. Off by default.
  final bool enabled;

  /// How far, in radians, the faces either side of an edge must turn for it
  /// to be drawn: 45 degrees by default, which inks a box and leaves a
  /// sphere of more than eight segments around smooth.
  final double creaseAngle;

  /// Whether the rim of an open surface — a sheet, a cut, a hole — is drawn
  /// as well. On by default.
  final bool boundaries;

  /// The lines' colour, linear. Black by default.
  final LinearColor color;

  /// How many pixels across a line is, at any distance. One by default.
  final double width;

  /// Which meshes have their edges drawn: those whose `SceneNode.layerMask`
  /// shares a bit with this. Every layer by default.
  final int layerMask;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EdgeSettings &&
          other.enabled == enabled &&
          other.creaseAngle == creaseAngle &&
          other.boundaries == boundaries &&
          other.color == color &&
          other.width == width &&
          other.layerMask == layerMask;

  @override
  int get hashCode =>
      Object.hash(enabled, creaseAngle, boundaries, color, width, layerMask);
}

/// Distance fog, and fog that lies on the ground.
///
/// Exponential per metre, which is what the level format already stores. A
/// linear fog has a visible plane where it begins, and a dungeon corridor is
/// exactly where that shows.
///
/// **Height fog — `P5`.** With [heightFalloff] above nought the air thins
/// upwards, `density · e^(−heightFalloff · (y − baseHeight))`, the same law
/// `VolumetricFogSettings` marches; here it is integrated along the ray in
/// closed form instead, so it costs an exponential more than the flat fog and
/// no pass. A valley fills, a hilltop stands out of it, and a camera looking
/// up sees less fog than one looking along the ground, which a flat fog cannot
/// say. **On by default**: [heightFalloff] is [defaultHeightFalloff] unless a
/// caller says otherwise, and the fog is [density] thick at height nought.
/// Nought, asked for, is the flat fog and the same numbers to the bit.
///
/// **Linear fog, and the sky under it — since 1.0.0-rc.3.** With
/// [linearEnd] past [linearStart] the fog is a ramp instead: none nearer
/// than the start, all of it past the end, straight between, which is what
/// a level ported from an older engine was tuned against and what hides a
/// far clip plane exactly where it is. [skyBlend] lays the fog's colour
/// over the sky towards the horizon, so the far end of the ground and the
/// sky behind it meet in one colour rather than at a line. Both off by
/// default.
final class FogSettings {
  /// Fog of [density] per metre at [baseHeight], thinning upwards by
  /// [heightFalloff]. The default density of nought is no fog.
  const FogSettings({
    this.color,
    this.density = 0.0,
    this.heightFalloff = defaultHeightFalloff,
    this.baseHeight = 0.0,
    this.linearStart = 0.0,
    this.linearEnd = 0.0,
    this.skyBlend = 0.0,
    this.skyColorInfluence = 0.0,
    this.sunInScatter = 0.0,
  });

  /// A linear fog from [start] to [end] metres from the eye, with
  /// [skyBlend] of its colour over the sky at the horizon. [density] and the
  /// height falloff are not read under a ramp.
  const FogSettings.linear({
    this.color,
    required double start,
    required double end,
    this.skyBlend = 0.0,
    this.skyColorInfluence = 0.0,
    this.sunInScatter = 0.0,
  }) : density = 0.0,
       heightFalloff = 0.0,
       baseHeight = 0.0,
       linearStart = start,
       linearEnd = end;

  /// Where a linear fog begins, in metres from the eye (along the view axis
  /// through an orthographic camera, as the exponential fog measures).
  /// Read only while [isLinear].
  final double linearStart;

  /// Where a linear fog has taken everything, in metres. Nought, the
  /// default, is the exponential fog; past [linearStart] is the ramp.
  final double linearEnd;

  /// Whether the fog is the linear ramp: [linearEnd] past [linearStart] and
  /// past nought. [density], [heightFalloff] and [baseHeight] are then not
  /// read.
  bool get isLinear => linearEnd > linearStart && linearEnd > 0.0;

  /// How much of the fog's colour lies over the sky at the horizon, nought
  /// to one, thinning as `(1 − elevation)²` to none at the zenith and
  /// whole below the horizon. Nought by default, which leaves the sky as it
  /// is drawn. Under a frame with no fog at all it lays nothing.
  ///
  /// A pass of its own over the sky's pixels, which reads the surface
  /// buffer to tell sky from surface, so on a frame that otherwise asked
  /// for no screen-space effect it costs that buffer, and multisampling
  /// with it, as every reader of the buffer does.
  final double skyBlend;

  /// How much the fog laid over the sky takes the sky's own colour in place
  /// of its own, nought to one — since 1.0.0-rc.3. Nought, the default, is
  /// the fog's colour as it is. Read where [skyBlend] is.
  ///
  /// A grey fog across a sunset is a grey stripe; with this at one the
  /// stripe is the sunset's colour, thinned by the same blend.
  final double skyColorInfluence;

  /// How much brighter the fog over the sky is looking towards the sun,
  /// nought for none — since 1.0.0-rc.3. At one the fog is five times its
  /// colour looking straight at the sun, falling to its own colour by the
  /// time the angle to the sun is past about forty degrees (the eighth
  /// power of the cosine). The sun is the first directional light. Read
  /// where [skyBlend] is.
  final double sunInScatter;

  /// The density, per metre, at which the fog leaves [fraction] of what is
  /// [visibility] metres away — since 1.0.0-rc.3. A fog is easier to set by how
  /// far a person can see in it than by a number per metre: at the usual
  /// two percent the density is `ln(1 / 0.02) / visibility`, about
  /// `3.912 / visibility`.
  ///
  /// A [visibility] at or below nought gives nought, no fog, rather than an
  /// infinite density. [fraction] is held between a millionth and one.
  static double visibilityDensity(
    double visibility, {
    double fraction = 0.02,
  }) {
    if (!(visibility > 0.0)) return 0.0;
    final kept = fraction.clamp(1e-6, 1.0);
    return -math.log(kept) / visibility;
  }

  /// Linear, not sRGB: it is mixed with scene light before the display
  /// transform, and an sRGB value here reads as a fog too bright at the near
  /// end and too dark at the far one.
  ///
  /// Null takes the default, which is a neutral dark grey. Neutral on
  /// purpose: fog replaces the surface colour entirely at distance, so any
  /// tint in it becomes the colour of everything far away — and a tint that
  /// looks subtle in a swatch does not look subtle when it is the whole far
  /// end of a corridor.
  final LinearColor? color;

  /// [color], or the neutral dark grey default when it is null.
  LinearColor get resolvedColor => color ?? _defaultColor;

  /// Per metre. Zero is no fog, and costs a compare in the shader.
  final double density;

  /// Whether any fog is drawn: true when [density] is above nought, or the
  /// fog is [isLinear].
  bool get enabled => density > 0.0 || isLinear;

  /// How fast the fog thins with height, per metre. Nought is the same fog at
  /// every height; 0.1 halves it every seven metres, a mist in a valley; 0.01
  /// every seventy, the haze over a landscape. Negative is held at nought.
  /// [defaultHeightFalloff] unless given.
  final double heightFalloff;

  /// What [heightFalloff] is when nobody sets it: 0.05 per metre, which halves
  /// the fog every fourteen metres.
  ///
  /// Chosen for the size of a game level rather than of a landscape. Over the
  /// first two metres, where a player's eye and everything they walk past
  /// stand, the fog is within a tenth of [density], so a fog tuned before
  /// height fog existed still reads as tuned at eye level; a roof ten metres
  /// up is in six tenths of it and a hilltop thirty metres up in a fifth, so
  /// what a level raises out of the fog stands out of it. The haze over a
  /// landscape wants less, a mist in a hollow more — say so with a number.
  static const double defaultHeightFalloff = 0.05;

  /// The height at which the fog is [density] thick, in world metres.
  final double baseHeight;

  /// How thick the fog is at height [y], per metre.
  ///
  /// What the shader is handed at the eye: the fog block has one spare lane,
  /// which carries the falloff, so the base height is folded into the
  /// density here rather than sent. Particles and splats take the same
  /// number and the same falloff, and integrate the height fog along the ray
  /// as the lit stages do.
  double densityAt(double y) {
    final falloff = resolvedHeightFalloff;
    if (falloff == 0.0) return density;
    // Held where single precision keeps it: past e^±80 the shader's float
    // is nought or infinite, and either is a frame of nothing but fog.
    final exponent = (-falloff * (y - baseHeight)).clamp(-80.0, 80.0);
    return density * math.exp(exponent);
  }

  /// [heightFalloff] held at nought or above, per metre.
  double get resolvedHeightFalloff => heightFalloff > 0.0 ? heightFalloff : 0.0;

  /// Writes the fog as the `FogInfo` block carries it into [fog], [eye]'s
  /// w and [projection]'s y and z, for an eye at height [eyeY]: the
  /// colour and the density there, the falloff, and the linear range. A
  /// linear fog writes a density of one, which every stage reads as "fog
  /// here", and its range, which tells them it is a ramp; the exponential
  /// fog writes nought for the range, the numbers it always wrote.
  ///
  /// What every stage that binds the block calls, so the lit draws, the
  /// particles, the splats and the points fog alike.
  void writeFogInfo({
    required Float32List fog,
    required Float32List eye,
    required Float32List projection,
    required double eyeY,
  }) {
    final colour = resolvedColor;
    fog
      ..[0] = colour.r
      ..[1] = colour.g
      ..[2] = colour.b;
    if (isLinear) {
      fog[3] = 1.0;
      eye[3] = 0.0;
      projection
        ..[1] = math.max(linearStart, 0.0)
        ..[2] = linearEnd;
    } else {
      fog[3] = densityAt(eyeY);
      eye[3] = resolvedHeightFalloff;
      projection
        ..[1] = 0.0
        ..[2] = 0.0;
    }
  }

  /// A copy with the given fields replaced. A `clear…` flag resets that
  /// nullable field to null, which passing null cannot say.
  FogSettings copyWith({
    LinearColor? color,
    double? density,
    double? heightFalloff,
    double? baseHeight,
    double? linearStart,
    double? linearEnd,
    double? skyBlend,
    double? skyColorInfluence,
    double? sunInScatter,
    bool clearColor = false,
  }) => FogSettings(
    color: clearColor ? null : (color ?? this.color),
    density: density ?? this.density,
    heightFalloff: heightFalloff ?? this.heightFalloff,
    baseHeight: baseHeight ?? this.baseHeight,
    linearStart: linearStart ?? this.linearStart,
    linearEnd: linearEnd ?? this.linearEnd,
    skyBlend: skyBlend ?? this.skyBlend,
    skyColorInfluence: skyColorInfluence ?? this.skyColorInfluence,
    sunInScatter: sunInScatter ?? this.sunInScatter,
  );

  static const LinearColor _defaultColor = LinearColor(0.05, 0.05, 0.05);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FogSettings &&
          other.color == color &&
          other.density == density &&
          other.heightFalloff == heightFalloff &&
          other.baseHeight == baseHeight &&
          other.linearStart == linearStart &&
          other.linearEnd == linearEnd &&
          other.skyBlend == skyBlend &&
          other.skyColorInfluence == skyColorInfluence &&
          other.sunInScatter == sunInScatter;

  @override
  int get hashCode => Object.hash(
    color,
    density,
    heightFalloff,
    baseHeight,
    linearStart,
    linearEnd,
    skyBlend,
    skyColorInfluence,
    sunInScatter,
  );
}

/// Silhouettes of what the walls hide.
///
/// A node whose `layerMask` meets [layerMask] is drawn twice more at the end
/// of the scene pass: once to mark the stencil wherever it is *visible*, and
/// once as a flat colour wherever it fails the depth test and the stencil
/// says no visible part of a marked node is there. The stencil is what keeps
/// the lit half of a half-hidden monster lit — without it, a far limb behind
/// a near one would paint its silhouette over the part the player can see —
/// and it is what the second draw of a second monster is masked by.
///
/// Off by default, because [layerMask] is zero and a mask that meets nothing
/// draws nothing; the dungeon switches it on for the seconds a sensor
/// power-up lasts. The stage draws nothing at all on a device whose
/// `supportsStencil` is false, which is a picture without silhouettes rather
/// than a frame with something wrong in it.
final class XraySettings {
  /// X-ray off: a [layerMask] of nought meets no node.
  const XraySettings({this.color, this.layerMask = 0});

  /// A copy with the given fields replaced. A `clear…` flag resets that
  /// nullable field to null, which passing null cannot say.
  XraySettings copyWith({
    LinearColor? color,
    int? layerMask,
    bool clearColor = false,
  }) => XraySettings(
    color: clearColor ? null : (color ?? this.color),
    layerMask: layerMask ?? this.layerMask,
  );

  /// Which nodes get a silhouette: those whose `SceneNode.layerMask` shares
  /// a bit with this. Zero is off.
  final int layerMask;

  /// Linear light, before exposure and the tone curve, as every colour in
  /// the HDR target is. Null takes the default, an orange bright enough to
  /// read through a dark corridor without blooming.
  final LinearColor? color;

  /// [color], or the default orange when it is null.
  LinearColor get resolvedColor => color ?? _defaultColor;

  /// Whether the stage draws: true when [layerMask] names any layer.
  bool get enabled => layerMask != 0;

  static const LinearColor _defaultColor = LinearColor(1.0, 0.32, 0.08);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is XraySettings &&
          other.layerMask == layerMask &&
          other.color == color;

  @override
  int get hashCode => Object.hash(layerMask, color);
}

/// How the transparent half of a view is composited — `R8`.
final class TransparencyMode {
  const TransparencyMode._(this.index, this.name);

  /// Back to front, each draw blended over the last: exact where the list
  /// sorts, and wrong where it cannot — two panes through each other, a
  /// mesh whose own triangles overlap, a draw whose centre is nearer than
  /// the part of it that matters. The default.
  static const TransparencyMode sorted = TransparencyMode._(0, 'sorted');

  /// Weighted blended order-independent transparency, after McGuire and
  /// Bavoil. Every transparent draw adds its colour, weighted by its depth
  /// and alpha, into an accumulation target and multiplies a revealage target
  /// by what it lets through, in any order; a resolve then lays the weighted
  /// average over the scene. Order never matters, so intersecting glass is
  /// drawn the same from every side — at the price of an approximation: the
  /// nearer of two layers wins by its weight rather than by covering the
  /// other, so a stack of strongly coloured glass reads more mixed than it
  /// would sorted.
  ///
  /// Costs two targets the size of the scene, a depth buffer kept across
  /// passes, and multisampling in the scene pass. A device whose
  /// `supportsIndependentBlend` is false draws the transparent list twice,
  /// once per target. Transparent draws write nothing to the surface buffer,
  /// and a material with a fragment stage of its own that does not go
  /// through `WriteSurface` is added into the targets as it wrote itself.
  static const TransparencyMode weightedBlended = TransparencyMode._(
    1,
    'weightedBlended',
  );

  /// Every value this version names, in the order of [index].
  static const List<TransparencyMode> values = <TransparencyMode>[
    sorted,
    weightedBlended,
  ];

  /// The value whose [name] is [wireName], or null when this version names
  /// none (absent) — how a file that names a value is read.
  static TransparencyMode? byName(String wireName) {
    for (final value in values) {
      if (value.name == wireName) return value;
    }
    return null;
  }

  /// The position in [values]: stable within a major, appended only.
  final int index;

  /// The stable name, and the wire name: what a file, a report or a
  /// snapshot writes for this value. Never renamed within a major.
  final String name;

  @override
  String toString() => 'TransparencyMode.$name';
}

/// The diffuse lobe of the metal-rough models, `pbr` and `pbrLayered` — `L8`.
///
/// A `final class` with const instances rather than an enum, so a lobe added
/// later does not break a `switch` outside. [name] is its wire name.
final class DiffuseModel {
  const DiffuseModel._(this.name);

  /// The stable name, as a file or a tool writes it.
  final String name;

  /// A constant `albedo / π`, the same in every direction. The default, and
  /// every frame the metal-rough models drew before the other existed.
  static const DiffuseModel lambert = DiffuseModel._('lambert');

  /// The energy-preserving Oren-Nayar lobe of Portsmouth, Kutz and Hill
  /// (EON, JCGT 2025, preprint 2024), rough by the material's own roughness.
  ///
  /// A rough dielectric is a surface of tiny facets, and Lambert treats it as
  /// a flat one: its shading falls off with the angle to the light to a dark
  /// rim, where real clay, plaster and concrete stay brighter towards the rim
  /// and scatter back towards the light, so Lambert reads as plastic. EON
  /// flattens the falloff and lifts the side facing the light, as Oren-Nayar
  /// does, and then adds back the light that bounces between the facets, so
  /// a white surface under a white sky still reflects all of it. The colour saturates a little as it roughens,
  /// which is that interreflection too. A smooth surface is Lambert.
  ///
  /// Arithmetic only: no table and no sampler. Direct light gets the whole
  /// lobe; the ambient, the environment's irradiance and a lightmap get its
  /// directional albedo at the view.
  static const DiffuseModel eon = DiffuseModel._('eon');

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static DiffuseModel? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// Every lobe.
  static const List<DiffuseModel> values = <DiffuseModel>[lambert, eon];

  @override
  String toString() => 'DiffuseModel.$name';
}

/// Scene-wide shading knobs that are not per-material.
///
/// **One value passed to `Renderer.render`, and nothing here is state.** A
/// caller builds the settings for a frame and hands them over; the renderer
/// keeps no copy of them, which is what lets a debug view be switched on for
/// one frame and off for the next without anything having to be switched back.
/// What does cross a frame boundary is measured rather than remembered from
/// here — the exposure meter, and what it answers is [autoExposure]'s to
/// explain. [copyWith] is how a frame is derived
/// from the last one — and every field belongs in it, which
/// `test/render_settings_test.dart` is there to insist on, having caught seven
/// that did not.
///
/// That first line used to sit at the top of the file, above
/// [ReflectionSettings] and separated from this class by four others — so the
/// most-used type in the public API had no doc comment at all, and the summary
/// written for it introduced something else.
final class RenderSettings {
  /// Settings for one frame; every default is the plain frame, with each
  /// effect that costs a pass off.
  ///
  /// Asserts that [anisotropy] is one or more and [lightFadeBand] is not
  /// negative.
  const RenderSettings({
    this.specular = 1.0,
    this.exposure = defaultExposure,
    this.wireframe = false,
    this.backfaceCulling = true,
    this.batchIdenticalDraws = false,
    this.multiview = false,
    this.debug = const DebugDrawSettings(),
    this.highlighted = const <SceneNode>[],
    this.highlightedInstances = const <InstanceRef>[],
    this.tonemap = true,
    this.tonemapCurve = TonemapCurve.neutral,
    this.antiAlias = const AntiAliasSettings(),
    this.bloom = const BloomSettings(),
    this.look = const LookSettings(),
    this.shadows = const ShadowSettings(),
    this.surfaceBuffer = false,
    this.showSurfaceBuffer = false,
    this.showShadowMap = false,
    this.showStaticShadowMap = false,
    this.showVelocity = false,
    this.showPointShadowDebug = false,
    this.reflections = const ReflectionSettings(),
    this.ambientOcclusion = const AmbientOcclusionSettings(),
    this.contactShadows = const ContactShadowSettings(),
    this.fog = const FogSettings(),
    this.sky = const SkySettings(),
    this.anisotropy = 1,
    this.lightFadeBand = 0.0,
    this.autoExposure = const AutoExposureSettings(),
    this.xray = const XraySettings(),
    this.renderScale = 1.0,
    this.spatialUpscale = const SpatialUpscaleSettings(),
    this.localExposure = const LocalExposureSettings(),
    this.outputTransform = OutputTransform.sdr,
    this.frameWorkBudget = Duration.zero,
    this.energyCompensation = false,
    this.specularAntiAliasing = true,
    this.diffuseModel = DiffuseModel.lambert,
    this.clusteredLights = true,
    this.aliasTargets = false,
    this.occlusion = OcclusionMode.none,
    this.lightShafts = const LightShaftSettings(),
    this.volumetricFog = const VolumetricFogSettings(),
    this.depthOfField = const DepthOfFieldSettings(),
    this.motionBlur = const MotionBlurSettings(),
    this.planarReflections = const PlanarReflectionSettings(),
    this.decals = const DecalSettings(),
    this.viewportShading = const ViewportShadingSettings(),
    this.highContrast = const HighContrastSettings(),
    this.edges = const EdgeSettings(),
    this.debugView = const DebugViewSettings(),
    this.transparency = TransparencyMode.sorted,
    this.reflectionProbes = true,
    this.renderTextures = true,
    this.irradianceUpdates = true,
    this.reversedDepth = true,
    this.stepsOff = const <RenderStep>{},
    this.camera,
    this.physicalCamera = true,
    this.extensions = const SettingsExtensions(),
    this.telemetry = TelemetryLevel.timings,
    this.clipping = const ClippingSettings(),
    this.eyeDome,
  }) : assert(anisotropy >= 1, 'anisotropy is a count of taps, one or more'),
       assert(lightFadeBand >= 0.0, 'a fade band is a width, not a direction');

  /// A unitless multiplier on every material's specular term; one leaves it as
  /// the material made it.
  final double specular;

  /// Taps a model's texture samplers may take along a foreshortened axis.
  ///
  /// Applied at bind time to every material sampler that is trilinear and
  /// asks for no anisotropy of its own; one — the default — leaves every
  /// sampler as the asset loaded it. Clamped to `GraphicsDevice.maxAnisotropy`
  /// on the way, so sixteen is a safe thing to ask for and a device that
  /// filters isotropically draws the picture it always drew.
  ///
  /// **A setting rather than a property of the asset**, because glTF has no
  /// way to say it: a `sampler` in the file names filters and wrap modes and
  /// nothing about taps, so a model's textures arrive at one and this is
  /// where a game turns them up. A level's brush materials do not come
  /// through here — the bridge hands them `min(8, maxAnisotropy)` when it
  /// builds them, since it knows the device and a brush floor at a grazing
  /// angle is the surface the filter exists for.
  ///
  /// Bilinear samplers are left alone whatever this says: the taps are taken
  /// across the mip chain, and a sampler that blends no levels has nothing
  /// to spread them over. That is also flutter_gpu's rule, which refuses
  /// anisotropy on a nearest filter.
  final int anisotropy;

  /// How wide a ramp sits at the edge of a draw's own light list — `gfx-05n`.
  ///
  /// A scene with more lights than the shader's eight slots picks the eight
  /// that reach each object, and that choice changes as the camera walks: the
  /// light leaving the list was contributing whatever the ranking said it was,
  /// and the next frame it contributes nothing. That is a pop, and it belongs
  /// to the hard cut-off rather than to any fault in the ranking.
  ///
  /// This is the width of the ramp that replaces the cut-off, as a fraction of
  /// the strongest score the selection rejected: `0.5` fades a light in over
  /// the range where it is between one and one and a half times as relevant as
  /// the best light left out. A light about to be swapped out is then already
  /// near nothing, and the swap has nothing to show.
  ///
  /// **Nought, the default, is the hard edge this engine has always had.**
  /// Not approximately — a band of nought scales nothing and packs the same
  /// bytes, which is what lets the feature ship without moving a recorded
  /// frame on the three backends that cannot be re-recorded here. A wider band
  /// costs brightness: every light near the water line is dimmer than the
  /// shader would have made it, so this trades a little light for no jump.
  ///
  /// A scene whose lights all fit ignores this entirely: with nothing
  /// rejected there is no water line and nothing to fade.
  final double lightFadeBand;

  /// The linear factor the frame's light is multiplied by before tone
  /// mapping. **A factor, not an EV100:** `exposure: 12` is twelve times the
  /// light, not an overcast EV 12, and draws white.
  ///
  /// The photographic exposure is [PhysicalCamera]'s: its `ev100` is in
  /// stops and its `exposure` is the factor it makes, so a frame exposed
  /// for a camera is `copyWith(exposure: someCamera.exposure)`, and
  /// `PhysicalCamera.ev100ForExposure` names the EV100 a factor stands for.
  /// The default, [defaultExposure], is the reference camera's factor (f/4,
  /// 1/60 s, ISO 100, about EV 9.9), the one the engine's photometric scale
  /// is fixed against (docs/CONTRACTS.md, "Light"). A [camera], while
  /// [physicalCamera] is on, replaces this: the frame is exposed at the
  /// camera's own factor ([cameraExposure]), never at both. [autoExposure]
  /// derives the exposure from the frame instead, and while that is on this
  /// is only where the meter starts from.
  final double exposure;

  /// What [exposure] is when nothing says otherwise — named, because the
  /// renderer reports this as the exposure of a frame it has not drawn yet.
  static const double defaultExposure = 1.6;

  /// Exposure decided by the frame's own brightness — see
  /// [AutoExposureSettings].
  ///
  /// Off by default, and the goldens are why: every one of them is recorded at
  /// [exposure], and a meter that ran unasked would move all of them. On, the
  /// frame gains a small pass that writes the scene's log luminance and a
  /// readback of it, and the composite exposes with what the meter answered a
  /// frame or two ago, adapted at the settings' rate.
  final AutoExposureSettings autoExposure;

  /// Draws the scene's triangles as lines.
  ///
  /// **Two of the three backends decline it**, which is the one thing a caller
  /// has to know before reaching for it. It is a polygon
  /// mode, and OpenGL ES has no `glPolygonMode` — so the WebGL backend and the
  /// software rasteriser both answer false to
  /// `GraphicsDevice.supportsWireframe`, and the engine declines the setting on
  /// their behalf rather than sending a request they would refuse mid-frame.
  /// Only Impeller draws it.
  ///
  /// A declined frame is a solid model and no exception, so the frame says so
  /// instead: [FrameResult.wireframeDeclined] is true exactly when this was
  /// asked for and could not be given. Ask that rather than the picture.
  ///
  /// Making it work everywhere is not a backend's to invent: lines from a
  /// triangle list need an index buffer built for them, which is geometry work
  /// in this package rather than a translation in a backend.
  final bool wireframe;

  /// Whether back faces are culled, on by default. A double-sided material is
  /// drawn from both sides either way.
  final bool backfaceCulling;

  /// Whether a run of identical opaque draws is merged into one instanced call
  /// — `gfx-67n`.
  ///
  /// A hundred `MeshNode`s sharing one geometry and one material are a hundred
  /// pipeline binds, six hundred uniform writes and a hundred draws. The sort
  /// already groups by material, so the run is there to be found: the scene
  /// pass walks the sorted opaque half, collects each run whose members share a
  /// mesh, a material, a mirroring and a reflection probe and carry no skeleton,
  /// no morph and no lightmap, and draws it through the instanced stage with
  /// each member's world transform as an instance.
  ///
  /// **Off by default, and the reason is what cannot be measured here rather
  /// than what was.** The two vertex stages compute different expressions: a
  /// plain mesh clips with `(viewProjection * model) * position` and a batch
  /// with `viewProjection * (instance * position)`, because the instance
  /// transform is where the node's own matrix went, and the normal takes a
  /// `normalize` on the instanced side that the plain side does not. On the
  /// software rasteriser, which computes in Dart doubles, both carry to the same
  /// eight-bit answer — `auto_batch_test.dart` holds a hundred cubes, turned and
  /// scaled, to byte equality. Impeller, WebGL and WebGPU compute in 32-bit
  /// floats, where those expressions have far less room before they part, and
  /// nothing headless can run them. So the 126 goldens keep the frame
  /// they have, and an application that wants the draw calls back asks.
  ///
  /// Shadows and picking are unaffected: both walk the scene themselves and
  /// still draw a node at a time.
  final bool batchIdenticalDraws;

  /// How many identical draws it takes before merging them is worth a pipeline
  /// switch on either side of the batch.
  ///
  /// Four rather than two, because a batch costs the instanced pipeline coming
  /// in and the plain one going out, and two draws do not pay for that.
  static const int batchRunMinimum = 4;

  /// Whether a frame of several views draws them in one scene pass where it
  /// can — since 1.0.0-rc.3. Off by default.
  ///
  /// **One pass, every view, each draw recorded once.** A headset's eyes are
  /// drawn side by side in one target, a viewport each, so every draw is
  /// encoded and submitted once per eye. With this on, on a device with
  /// `DeviceFeature.multiview` (WebGL2 with `OVR_multiview2`), the scene
  /// pass draws the views into the layers of one target in a single pass:
  /// each draw is recorded once, through the first view's matrices, and
  /// `RenderPassDescriptor.viewTransforms` carries it to every other view.
  /// The layers are then copied to the views' rectangles, and the rest of
  /// the frame runs as it always does.
  ///
  /// **Where it cannot, the frame draws as it would with this off**, and
  /// `FrameResult.multiviewDeclined` says why: a device without multiview
  /// or with fewer views than the frame; views of different sizes, or one
  /// drawn as a window of a larger frame; a pass that multisamples (a
  /// multiview pass resolves nothing on WebGL2) or attaches the surface
  /// buffer, or keeps its depth for a pass after it; more lights than the
  /// list holds, whose cells are cut per view; billboards, which turn to
  /// each eye; and planar reflections, drawn per view. What a stage
  /// computes from the camera beside the position (the direction to the
  /// eye, a level of detail) is the first view's for every view, so a
  /// highlight sits where the first eye sees it: a few centimetres apart,
  /// which is why this is asked for rather than given.
  final bool multiview;

  /// Which debug overlays to draw on top of the scene.
  final DebugDrawSettings debug;

  /// Nodes to outline, typically whatever picking last selected.
  final List<SceneNode> highlighted;

  /// Instances to outline, one copy of a batch each — what a pick that
  /// answered `PickResult.instanceIndex` selected, where [highlighted] would
  /// outline the whole batch. Each is drawn as [highlighted] draws a node,
  /// a box round it in the selection colour; one past its batch's drawn
  /// instances is skipped. Empty by default.
  final List<InstanceRef> highlightedInstances;

  /// Whether the composite pass applies the tone curve.
  ///
  /// On for anything that renders light. Off for a debug view, where the colour
  /// is not a light value at all and a tone curve would corrupt it — a normal
  /// encoded as RGB has no business being rolled off.
  final bool tonemap;

  /// Which curve [tonemap] applies — `gfx-17n`'s own row.
  ///
  /// [TonemapCurve.neutral] by default, which is what every golden in this
  /// repository was recorded with and what a glTF asset's author saw in a
  /// reference viewer. The other three are a look a game asks for, not a
  /// default anybody inherits.
  final TonemapCurve tonemapCurve;

  /// Edges smoothed after the composite — see [AntiAliasSettings].
  final AntiAliasSettings antiAlias;

  /// The glow bright light spills into — see [BloomSettings]. On by default.
  final BloomSettings bloom;

  /// Grading, vignette, grain and dispersion, applied inside the composite.
  /// Neutral by default — see [LookSettings].
  final LookSettings look;

  /// How the lights cast shadows — see [ShadowSettings].
  final ShadowSettings shadows;

  /// Whether the scene pass writes its second attachment: world-space normal
  /// and depth, for a screen-space effect to read.
  ///
  /// Off by default because it costs a store per pixel and nothing reads it
  /// unless asked. The shaders write it either way — a pipeline may declare
  /// more outputs than its target has attachments — so this is purely whether
  /// anybody is listening.
  final bool surfaceBuffer;

  /// Composites the surface buffer instead of the scene.
  ///
  /// The only way to find out whether the normals in it are right side up
  /// before something starts reflecting off them. Tone mapping and exposure
  /// are skipped for it: a normal encoded as a colour is not a light value,
  /// and a tone curve applied to one turns a wrong answer into a plausible
  /// picture.
  ///
  /// Implies [surfaceBuffer]; asking to see a buffer nobody filled would show
  /// whatever was in the texture last.
  final bool showSurfaceBuffer;

  /// Screen-space reflections, read from the surface buffer — see
  /// [ReflectionSettings]. Off by default.
  final ReflectionSettings reflections;

  /// Darkens the ambient term where a surface cannot see the sky.
  final AmbientOcclusionSettings ambientOcclusion;

  /// The short march toward the light — `gfx-76n`.
  final ContactShadowSettings contactShadows;

  /// `gfx-33n`'s volumetric shafts through the directional shadow map.
  final LightShaftSettings lightShafts;

  /// `S4`'s fog: a medium with a height, lit by the sun and the clustered
  /// lights, marched at half resolution.
  final VolumetricFogSettings volumetricFog;

  /// `gfx-34n`'s lens, which decides what is sharp and by how much the rest
  /// is not.
  final DepthOfFieldSettings depthOfField;

  /// `R6`'s motion blur along the velocity buffer.
  final MotionBlurSettings motionBlur;

  /// `P4`'s planar reflections, each a picture taken through a mirrored
  /// camera before the scene.
  final PlanarReflectionSettings planarReflections;

  /// `P3`'s projected decals, painted onto the scene before its glass.
  final DecalSettings decals;

  /// `gfx-43n`/`44n`/`45n`'s shading read out of the surface buffer rather
  /// than out of the materials.
  final ViewportShadingSettings viewportShading;

  /// `N9`'s high-contrast look: surfaces flattened, tone pushed apart, edges
  /// drawn, and the nodes a game marked ringed in their role colours.
  final HighContrastSettings highContrast;

  /// Lines along the meshes' creases and open rims, drawn over whatever look
  /// the frame has — see [EdgeSettings]. Off by default; since 1.0.0-rc.3.
  final EdgeSettings edges;

  /// `P6`'s material channels in place of the light, over all or part of the
  /// frame.
  final DebugViewSettings debugView;

  /// Distance and height fog, applied in the scene pass — see [FogSettings].
  final FogSettings fog;

  /// What is behind everything, when there is anything.
  ///
  /// Off by default: a sky changes every pixel a frame did not otherwise draw,
  /// and sixty golden images are recorded against there being none.
  final SkySettings sky;

  /// Silhouettes of the nodes on a layer, drawn where something hides them.
  final XraySettings xray;

  /// How much of the asked-for resolution the frame is actually drawn at —
  /// `gfx-35n`. 1 is all of it, and is the default.
  ///
  /// **The one missing capability class that is not an effect.** Every other
  /// knob in this class trades a look for time; this trades resolution for
  /// it, which is the lever an application reaches for when a frame will not
  /// fit in its budget and everything else is already off — the lever most
  /// engines reach for before they start switching effects off, and this
  /// engine had no way to.
  ///
  /// Applied at the top of `Renderer.render`, so it reaches everything: the
  /// scene target, the surface buffer, the occlusion, the bloom chain and the
  /// composite are all sized from it. At 0.75 a frame costs 0.5625 of the
  /// pixels, because both axes shrink.
  ///
  /// **What comes back is the smaller texture, not an upscaled one.**
  /// `FrameResult.frame` is what a presenter stretches over its widget, and
  /// it already stretches — so an upscale pass here would be a full-screen
  /// draw to do again what the presenter does for nothing. A caller reading
  /// pixels back gets the size it was drawn at, which is the honest answer
  /// and the one a measurement wants.
  final double renderScale;

  /// An edge-adaptive upscale of the finished picture to the asked-for size
  /// — `R5`. Off by default, which is [renderScale]'s smaller texture as
  /// before; takes effect only below a scale of one with the temporal resolve
  /// off, since the resolve already reconstructs the full size.
  final SpatialUpscaleSettings spatialUpscale;

  /// Each place of the frame at the exposure that shows it best — `R7`. Off
  /// by default.
  final LocalExposureSettings localExposure;

  /// What the finished frame is encoded for — `R9`. [OutputTransform.sdr],
  /// the default, is the tone-mapped 8-bit frame every earlier version drew.
  /// [OutputTransform.extendedSrgb] takes effect only on a device whose
  /// `GraphicsDevice.hdrOutputFormats` is not empty, and elsewhere draws the
  /// SDR frame.
  final OutputTransform outputTransform;

  /// How long a frame may spend, against the wall clock, on work that can
  /// wait — `N3`: irradiance probe updates and point-shadow faces share it,
  /// and what does not fit waits for the next frame. [Duration.zero], the
  /// default, is no limit, which is every frame before this existed. See
  /// `FrameWorkBudget`.
  final Duration frameWorkBudget;

  /// Puts back the light single-scattering GGX loses on rough surfaces —
  /// `L1`. Off by default.
  ///
  /// A microfacet model counts one bounce off the facets and nothing after
  /// it, so the rougher a metal, the more of its reflection is simply
  /// missing: a rough gold sphere comes out darker than a polished one,
  /// which no real gold does. On, the metal-rough model scales its direct
  /// specular by `1 + f0·(1/E − 1)` (Turquin 2019), with E the albedo the split sum already
  /// computes, and adds Fdez-Agüera's multiple-scattering term to the
  /// environment's. Dielectrics barely move; rough metals brighten.
  final bool energyCompensation;

  /// Widens the specular lobe where the normal turns faster than a pixel
  /// can show — `A6`, geometric specular anti-aliasing. **On by default**,
  /// since rc.3.
  ///
  /// A polished surface whose normal swings within a pixel — fine ridges on
  /// machined metal, a tessellated grille, a knurled knob seen from across
  /// the room — reflects a highlight narrower than the pixel. Which pixels
  /// it lands on changes with every sub-pixel move, so the surface sparkles
  /// and crawls as the camera or the model turns. On, the metal-rough model
  /// adds the screen-space variance of the interpolated normal to the
  /// squared roughness (Tokuyoshi and Kaplanyan 2019, as Filament takes
  /// it), so the lobe is as wide as the normals a pixel covers. A surface
  /// whose normal does not turn across the pixel — a flat panel, a large
  /// smooth sphere — is unchanged.
  ///
  /// Off draws the highlights rc.2 drew.
  final bool specularAntiAliasing;

  /// The diffuse lobe of `pbr` and `pbrLayered` — `L8`.
  /// [DiffuseModel.lambert] by default; see [DiffuseModel.eon] for what the
  /// other changes. The other lighting models keep their own diffuse.
  final DiffuseModel diffuseModel;

  /// Lights each fragment by the lights that reach its part of the view
  /// rather than by the ones ranked against its whole draw — `L6`. On by
  /// default since 1.0 (`A6.28`); `false` is the per-draw ranking every
  /// earlier version drew with, and the flag back to it.
  ///
  /// **Why on.** The per-draw ranking is right for a small object and wrong
  /// for a large one, and the large ones — floors, walls, terrain — are the
  /// ones a player looks at: a lamp that lights the corridor floor near it
  /// flickers in and out as the ranking against the whole floor changes. A
  /// scene inside the eight slots never reaches the clusters and draws the
  /// same frame either way, which is every scene that does not need them.
  ///
  /// A draw is handed eight slots and a tail of twenty-four, ranked against
  /// its bounding sphere, so a floor that spans the map is lit by the
  /// thirty-two brightest lights anywhere on it. On, the view is cut into
  /// 16 × 9 × 24 cells each frame with the lights whose range reaches each,
  /// and the tail comes from the fragment's own cell. The eight slots stay,
  /// and with them the only shadowed lights. Takes effect only when a scene
  /// has more lights than the slots and no light channels are in use.
  final bool clusteredLights;

  /// How the transparent half is composited — `R8`. [TransparencyMode.sorted]
  /// by default, which is every frame this engine drew before the other
  /// existed; see [TransparencyMode.weightedBlended] for what it costs.
  final TransparencyMode transparency;

  /// Lends a pooled target whose last pass has run to a later pass of the
  /// same frame — `H7`. Off by default.
  ///
  /// Off, every resource and every pass's scratch in a frame is its own
  /// texture, and the pool holds that many per frame in flight. On, two
  /// targets of one size and format whose lifetimes in the frame do not
  /// overlap share one: occlusion's blur and the bloom chain, the contact
  /// shadow and the depth of field's working buffers. The picture does not
  /// change — every built-in pass clears or wholly overwrites what it draws
  /// into — and `RenderTargetPool.createdCount` falls with the number of
  /// effects that are on. See `FrameResources.alias` for why reuse within a
  /// frame is safe when reuse across frames needs the ring.
  ///
  /// Off by default all the same, because a pass of the application's own
  /// that loads a target it did not write would now load another pass's
  /// pixels rather than an older frame's.
  final bool aliasTargets;

  /// Leaves out meshes hidden behind others before they are drawn — `C2`,
  /// `C3`. [OcclusionMode.none] by default.
  ///
  /// [OcclusionMode.software] rasterises the nodes marked
  /// `MeshNode.occluder` into a 256 × 128 depth buffer on the CPU each view
  /// and tests every mesh's box against it; nothing is marked by default, so
  /// switching it on alone changes nothing. [OcclusionMode.hiZ] needs no
  /// marking: it reads last frame's surface buffer back at the same size and
  /// reprojects it, answering "visible" until a reading has arrived, after a
  /// camera cut, with more than one view and wherever there is no surface
  /// buffer. Reading the surface buffer turns multisampling off, so on a
  /// device that multisamples the picture's edges change with it.
  ///
  /// Neither changes what is drawn, only what is asked to be:
  /// `FrameResult.culled` counts what either left out. Ignored in wireframe,
  /// where nothing is solid.
  final OcclusionMode occlusion;

  /// Whether the scene's reflection probes are recaptured this frame.
  ///
  /// The switch [RenderStep.reflectionProbes] throws, added with it: a
  /// probe's capture used to run whenever the probe was visible, and the
  /// only way to stop it was to hide the probe, which a level author owns
  /// and a settings screen does not. Off, each probe keeps the picture it
  /// last took and the scene goes on reflecting it — the same thing a probe
  /// on a device that cannot draw into a mip level does.
  final bool reflectionProbes;

  /// Whether the scene's `RenderTexture`s are drawn this frame — the switch
  /// [RenderStep.renderTextures] throws. Off, each keeps its last picture,
  /// and a material showing one shows that.
  final bool renderTextures;

  /// Whether the irradiance field's probes are updated on the GPU this frame
  /// — the switch [RenderStep.irradianceUpdate] throws. Off, the field keeps
  /// the light it has gathered so far; a field that never ran on the GPU
  /// shows its bake.
  final bool irradianceUpdates;

  /// Whether the view's depth runs the other way round — near at one, far at
  /// nought — on a device where that gains precision, with the near plane
  /// moved out to what is drawn. On by default since 1.0; false is the
  /// picture every earlier release drew.
  ///
  /// **What it changes, all at once, because they are one decision:**
  ///
  ///  * The scene's draws go through `toReversedDepth`'s matrix, into a
  ///    depth buffer cleared to nought and tested with `greater`, wherever
  ///    `DeviceFeature.reversedDepth` says the device stores a float in
  ///    `[0, 1]`. Elsewhere — WebGL2 without `EXT_clip_control` — depth runs
  ///    the ordinary way.
  ///  * The near plane those draws use is moved out each frame to just in
  ///    front of the nearest thing in the view, and never nearer than the
  ///    camera's own — on every device, since a 24-bit depth buffer the
  ///    ordinary way round is where it helps most. A contributor that cannot
  ///    say where it draws keeps the camera's plane for that view
  ///    (`PassContributor.boundsFor`).
  ///  * The sun's shadow map keeps its depth the other way round too, and
  ///    32-bit where the device renders, filters and blends 32-bit floats;
  ///    with half floats the bias's floor is then taken at each fragment's
  ///    own depth rather than at the coarsest step the map has, which is
  ///    what took the near cascades to 0.18 m. See `ShadowSettings.bias`.
  ///
  /// **What it does not change** is any projection a caller can see.
  /// `CameraNode.viewProjection`, picking, `projectPoint` and every post
  /// pass that turns a pixel back into a point keep the camera's own
  /// matrix, near plane and all. Effects read depth from the surface
  /// buffer, in metres along the view axis, which no convention touches.
  final bool reversedDepth;

  /// The steps [without] or [only] switched off, recorded so the frame can
  /// report them.
  ///
  /// **A record, not a switch, for every step with a setting of its own.**
  /// [without] has already turned that setting off, and the setting is what
  /// the frame obeys. The steps with none — `RenderStep.transparent`,
  /// `RenderStep.sceneColorCopy`, and a plugin's step added without a
  /// switch — are switched by this set alone, so for them it is the switch. What this decides is what
  /// `FrameResult.skipped` calls the result — [PassSkip.switchedOff] rather
  /// than [PassSkip.settings], and an entry under the step's own name for a
  /// step with no pass of its own. A step listed here whose setting a later
  /// [copyWith] turned back on is drawn and not reported: ask
  /// [RenderStep.isOn] whether a step is on now.
  final Set<RenderStep> stepsOff;

  /// The camera's aperture, shutter and sensitivity — `B6.22`. See
  /// [PhysicalCamera] for the units and the numbers.
  ///
  /// Null, the default, exposes the frame at [exposure]. Given, while
  /// [physicalCamera] is on, it replaces [exposure]: the frame is exposed at
  /// the camera's `exposure`, which for the reference camera — f/4, 1/60 s,
  /// ISO 100 — is [defaultExposure]. One stop more on the camera (f/2.8, or
  /// 1/30 s, or ISO 200) is twice the light. While [autoExposure] is on, the
  /// meter decides the exposure, as a camera on automatic does, and
  /// `FrameResult.ev100` reads what it chose.
  final PhysicalCamera? camera;

  /// Whether [camera], when there is one, decides the exposure. On by
  /// default; `false` exposes at [exposure] whatever [camera] says.
  final bool physicalCamera;

  /// The exposure the composite uses while [autoExposure] is off: [camera]'s
  /// while there is one and [physicalCamera] is on, and [exposure]
  /// otherwise. A linear multiplier, as [exposure] is.
  double get cameraExposure => switch (camera) {
    final PhysicalCamera camera when physicalCamera => camera.exposure,
    _ => exposure,
  };

  /// The settings of slots that are not fields of this class — an addon's
  /// own, by [SettingsSlot.id]. Read one with [extension], write one with
  /// [withExtension]; [SettingsExtensions.toJson] is what a level's
  /// `renderSettings` section holds.
  ///
  /// Empty by default, and nothing in the kernel reads it: what is here is
  /// read by the render steps and nodes of whoever defined the slot.
  final SettingsExtensions extensions;

  /// How much of the frame the renderer measures: [TelemetryLevel.off] keeps
  /// the frame's totals only, [TelemetryLevel.counters] a record per node
  /// and per resource, [TelemetryLevel.timings] those with each node's CPU
  /// and GPU time and a timeline span per node. Timings by default; see
  /// [TelemetryLevel] for what each costs.
  final TelemetryLevel telemetry;

  /// The section cuts: planes and a box that take away part of every node
  /// whose `MeshNode.clippable` is true. None by default, which binds
  /// nothing and draws every frame as it was; see [ClippingSettings].
  final ClippingSettings clipping;

  /// Eye-dome lighting over the whole picture, or null — the default — for
  /// none: every pixel darkened by how far, in powers of two of its
  /// distance, it sits behind what is drawn [EyeDomeLighting.radius] pixels
  /// round it, as `PointCloudContributor.eyeDome` shades a point by its own
  /// cloud. Read off the surface buffer's depth, so every surface takes
  /// part: a mesh in front of a cloud shades the points behind its edge, and
  /// a cloud with no normals shows its shape beside a lit model. A frame
  /// with it on attaches the surface buffer, and a device that cannot
  /// attach one draws the picture unshaded and says so in
  /// `FrameResult.skipped`.
  final EyeDomeLighting? eyeDome;

  /// The value of [slot]: its field for a built-in slot, what
  /// [withExtension] wrote for any other, and [SettingsSlot.defaults] when
  /// nothing was.
  ///
  /// ```dart
  /// final glow = settings.extension(SettingsSlot.bloom); // settings.bloom
  /// final frost = settings.extension(frostSlot);         // an addon's
  /// ```
  T extension<T extends Object>(SettingsSlot<T> slot) => slot.isBuiltIn
      ? slot._readFrom(this)
      : extensions.valueOf(slot) ?? slot.defaults;

  /// These settings with [value] in [slot] — the field, for a built-in slot,
  /// so `withExtension(SettingsSlot.fog, f)` is `copyWith(fog: f)`.
  RenderSettings withExtension<T extends Object>(
    SettingsSlot<T> slot,
    T value,
  ) => slot.isBuiltIn
      ? slot._writeInto(this, value)
      : copyWith(extensions: extensions.put(slot, value));

  /// These settings with every step in [steps] switched off — and every step
  /// that needs one of them, since it cannot run without it.
  ///
  /// The one call for "this frame without bloom, the fog and the shadows",
  /// for any set of steps in any combination. Each step is switched off by
  /// its own setting — a `copyWith` of the field
  /// that already gates it — so the frame is the one a caller would get by
  /// turning those settings off by hand, and every golden recorded against a
  /// setting describes it. The steps are also recorded in [stepsOff], so
  /// `FrameResult.skipped` names each one with [PassSkip.switchedOff].
  ///
  /// **Dependencies switch the dependant off, and say so.** The lens flare
  /// is drawn from the glow and the caustics into the shadow map, so
  /// `without({RenderStep.bloom})` also switches the flare off, and the
  /// flare is listed in [stepsOff] and reported as switched off beside the
  /// glow. Nothing is refused: every set of steps is a frame that can be
  /// drawn.
  ///
  /// Additive: a step already off stays off, and the record grows.
  ///
  /// **A plugin's step is switched the same way.** Name it in [steps] and it
  /// is switched off by its own switch and recorded; pass the steps a
  /// renderer has registered as [also] — `renderer.renderSteps.added` — and
  /// those that need one of [steps] are switched off and recorded with it.
  /// Left out, they are still off in the frame, which takes them down with
  /// what they need and reports them.
  RenderSettings without(
    Set<RenderStep> steps, {
    Iterable<RenderStep> also = const <RenderStep>[],
  }) {
    final off = RenderStepInternals.withDependants(steps, also: also);
    final switched =
        <RenderStep>[
          ...RenderStep.values.where(off.contains),
          for (final step in off)
            if (!step.isBuiltIn) step,
        ].fold<RenderSettings>(
          this,
          (s, step) => RenderStepInternals.switchOff(step, s),
        );
    return switched.copyWith(stepsOff: <RenderStep>{...stepsOff, ...off});
  }

  /// These settings with every step **except** [steps] switched off — and
  /// except whatever [steps] need, which stays as it was.
  ///
  /// `only({RenderStep.lensFlare})` keeps the bloom the flare is drawn from,
  /// because the alternative is a flare that cannot run. Keeping a step does
  /// not switch it on: a step that is off in these settings stays off, and
  /// is not reported as switched off by this call.
  ///
  /// "Every step" is the built-in ones and [also]: a plugin's step is
  /// switched off by `only` when it is passed here —
  /// `renderer.renderSteps.added` — and left as it was otherwise.
  RenderSettings only(
    Set<RenderStep> steps, {
    Iterable<RenderStep> also = const <RenderStep>[],
  }) {
    final keep = RenderStepInternals.withPrerequisites(steps);
    return without(<RenderStep>{
      for (final step in <RenderStep>[...RenderStep.values, ...also])
        if (!keep.contains(step)) step,
    }, also: also);
  }

  /// Composites the shadow map instead of the scene.
  ///
  /// A shadow map is the one buffer in the renderer that nothing has ever
  /// shown. It is about to hold a cube atlas, and an atlas whose contents
  /// nobody can look at is an atlas whose layout nobody can check.
  ///
  /// Shows the cube atlas the movers are drawn into, or the directional map
  /// when there is no cube. For the other cube atlas see [showStaticShadowMap].
  final bool showShadowMap;

  /// Composites the **static** cube atlas instead of the scene.
  ///
  /// A separate switch rather than a mode of [showShadowMap], because the whole
  /// value of these is that each answers one question. There are two cube
  /// atlases — the movers, redrawn every frame, and the things that never move,
  /// drawn once at load — and the lighting shader samples both and keeps the
  /// nearer occluder. Showing only the first is how "the atlas is right" got
  /// said about a backend whose second atlas nobody had looked at.
  final bool showStaticShadowMap;

  /// Shows the velocity buffer instead of the lit image — `R1`. Red and green
  /// are the motion in UV units, now minus then, through the output encoding
  /// the way every raw view goes: a still frame is black, and only motion
  /// down and to the right shows, since a negative channel has nothing to
  /// light. A test that needs both signs reads the resource itself. Only while
  /// temporal anti-aliasing or [motionBlur] is on, which is when there is a
  /// buffer; off, the lit image is shown.
  final bool showVelocity;

  /// Paints the point shadow's penumbra estimate into the surface buffer, and
  /// shows that instead of the lit image.
  ///
  /// Red: the penumbra width, against the widest allowed. Green: how far the
  /// blocker was, against the light's range. Blue: the search found nothing.
  ///
  /// It exists because two explanations for a broken contact-hardening estimate
  /// were argued from the finished picture and both turned out wrong. The
  /// quantity that settles it never leaves the shader, and nothing displayed
  /// it — so the debugging was five runs of guessing where it should have been
  /// one run of looking.
  final bool showPointShadowDebug;

  /// This one with some fields replaced.
  ///
  /// **Every field, and that is the whole point of the test beside it.** Seven
  /// were missing here — `surfaceBuffer`, `showSurfaceBuffer`, `showShadowMap`,
  /// `showStaticShadowMap`, `showPointShadowDebug`, `reflections` and `fog` —
  /// so calling `copyWith` to change the exposure silently switched reflections
  /// and fog back off and turned four debug views off with them. Six were
  /// found at once; the seventh went on being dropped for as long as this file
  /// watched the other six, and took an audit to find. A `copyWith` that drops
  /// a field is
  /// a peculiarly quiet bug: it does exactly what was asked *and* something
  /// else, and the something else looks like the feature never worked.
  ///
  /// `test/render_settings_test.dart` round-trips every field through an
  /// argument-less call, which is what catches the next one somebody adds.
  /// [camera] is reset to null, the frame exposed at [exposure] again, by
  /// passing [clearCamera]; [eyeDome] is turned off by [clearEyeDome].
  RenderSettings copyWith({
    double? specular,
    double? exposure,
    bool? wireframe,
    bool? backfaceCulling,
    bool? batchIdenticalDraws,
    bool? multiview,
    DebugDrawSettings? debug,
    List<SceneNode>? highlighted,
    List<InstanceRef>? highlightedInstances,
    bool? tonemap,
    TonemapCurve? tonemapCurve,
    AntiAliasSettings? antiAlias,
    BloomSettings? bloom,
    LookSettings? look,
    ShadowSettings? shadows,
    bool? surfaceBuffer,
    bool? showSurfaceBuffer,
    bool? showShadowMap,
    bool? showStaticShadowMap,
    bool? showVelocity,
    bool? showPointShadowDebug,
    ReflectionSettings? reflections,
    AmbientOcclusionSettings? ambientOcclusion,
    ContactShadowSettings? contactShadows,
    FogSettings? fog,
    SkySettings? sky,
    int? anisotropy,
    double? lightFadeBand,
    AutoExposureSettings? autoExposure,
    XraySettings? xray,
    double? renderScale,
    SpatialUpscaleSettings? spatialUpscale,
    LocalExposureSettings? localExposure,
    OutputTransform? outputTransform,
    Duration? frameWorkBudget,
    bool? energyCompensation,
    bool? specularAntiAliasing,
    DiffuseModel? diffuseModel,
    bool? clusteredLights,
    bool? aliasTargets,
    OcclusionMode? occlusion,
    LightShaftSettings? lightShafts,
    VolumetricFogSettings? volumetricFog,
    DepthOfFieldSettings? depthOfField,
    MotionBlurSettings? motionBlur,
    PlanarReflectionSettings? planarReflections,
    DecalSettings? decals,
    ViewportShadingSettings? viewportShading,
    HighContrastSettings? highContrast,
    EdgeSettings? edges,
    DebugViewSettings? debugView,
    TransparencyMode? transparency,
    bool? reflectionProbes,
    bool? renderTextures,
    bool? irradianceUpdates,
    bool? reversedDepth,
    Set<RenderStep>? stepsOff,
    PhysicalCamera? camera,
    bool? physicalCamera,
    SettingsExtensions? extensions,
    TelemetryLevel? telemetry,
    ClippingSettings? clipping,
    bool clearCamera = false,
    EyeDomeLighting? eyeDome,
    bool clearEyeDome = false,
  }) => RenderSettings(
    specular: specular ?? this.specular,
    exposure: exposure ?? this.exposure,
    wireframe: wireframe ?? this.wireframe,
    backfaceCulling: backfaceCulling ?? this.backfaceCulling,
    batchIdenticalDraws: batchIdenticalDraws ?? this.batchIdenticalDraws,
    multiview: multiview ?? this.multiview,
    debug: debug ?? this.debug,
    highlighted: highlighted ?? this.highlighted,
    highlightedInstances: highlightedInstances ?? this.highlightedInstances,
    tonemap: tonemap ?? this.tonemap,
    tonemapCurve: tonemapCurve ?? this.tonemapCurve,
    antiAlias: antiAlias ?? this.antiAlias,
    bloom: bloom ?? this.bloom,
    look: look ?? this.look,
    shadows: shadows ?? this.shadows,
    surfaceBuffer: surfaceBuffer ?? this.surfaceBuffer,
    showSurfaceBuffer: showSurfaceBuffer ?? this.showSurfaceBuffer,
    showShadowMap: showShadowMap ?? this.showShadowMap,
    showStaticShadowMap: showStaticShadowMap ?? this.showStaticShadowMap,
    showVelocity: showVelocity ?? this.showVelocity,
    showPointShadowDebug: showPointShadowDebug ?? this.showPointShadowDebug,
    reflections: reflections ?? this.reflections,
    ambientOcclusion: ambientOcclusion ?? this.ambientOcclusion,
    contactShadows: contactShadows ?? this.contactShadows,
    fog: fog ?? this.fog,
    sky: sky ?? this.sky,
    anisotropy: anisotropy ?? this.anisotropy,
    lightFadeBand: lightFadeBand ?? this.lightFadeBand,
    autoExposure: autoExposure ?? this.autoExposure,
    xray: xray ?? this.xray,
    renderScale: renderScale ?? this.renderScale,
    spatialUpscale: spatialUpscale ?? this.spatialUpscale,
    localExposure: localExposure ?? this.localExposure,
    outputTransform: outputTransform ?? this.outputTransform,
    frameWorkBudget: frameWorkBudget ?? this.frameWorkBudget,
    energyCompensation: energyCompensation ?? this.energyCompensation,
    specularAntiAliasing: specularAntiAliasing ?? this.specularAntiAliasing,
    diffuseModel: diffuseModel ?? this.diffuseModel,
    clusteredLights: clusteredLights ?? this.clusteredLights,
    aliasTargets: aliasTargets ?? this.aliasTargets,
    occlusion: occlusion ?? this.occlusion,
    lightShafts: lightShafts ?? this.lightShafts,
    volumetricFog: volumetricFog ?? this.volumetricFog,
    depthOfField: depthOfField ?? this.depthOfField,
    motionBlur: motionBlur ?? this.motionBlur,
    planarReflections: planarReflections ?? this.planarReflections,
    decals: decals ?? this.decals,
    viewportShading: viewportShading ?? this.viewportShading,
    highContrast: highContrast ?? this.highContrast,
    edges: edges ?? this.edges,
    debugView: debugView ?? this.debugView,
    transparency: transparency ?? this.transparency,
    reflectionProbes: reflectionProbes ?? this.reflectionProbes,
    renderTextures: renderTextures ?? this.renderTextures,
    irradianceUpdates: irradianceUpdates ?? this.irradianceUpdates,
    reversedDepth: reversedDepth ?? this.reversedDepth,
    stepsOff: stepsOff ?? this.stepsOff,
    camera: clearCamera ? null : camera ?? this.camera,
    physicalCamera: physicalCamera ?? this.physicalCamera,
    extensions: extensions ?? this.extensions,
    telemetry: telemetry ?? this.telemetry,
    clipping: clipping ?? this.clipping,
    eyeDome: clearEyeDome ? null : eyeDome ?? this.eyeDome,
  );

  /// These settings with the effects a stereo pair cannot have taken out.
  ///
  /// **Three of them are wrong on a stereo frame rather than merely slow**, and
  /// the reason is one line in the renderer: the frame graph is compiled for
  /// `views.first`. Ambient occlusion and reflections then read the surface
  /// buffer of the *whole* frame and reconstruct world positions from the first
  /// view's matrix, so on a pair drawn side by side the right eye is
  /// reconstructed with the left eye's camera — occlusion in the wrong places
  /// and reflections marching along the wrong ray, on half the picture. The
  /// aspect they derive is the whole target's too, which is twice what either
  /// eye has.
  ///
  /// Bloom is here for a nearer reason: it blurs across the seam, so the sun in
  /// one eye glows into the edge of the other, which is exactly where a
  /// difference between the eyes is least forgivable.
  ///
  /// What is *not* here is as deliberate. Fog is applied per draw, in the scene
  /// pass, with the view's own camera, so a pair gets it right. Auto exposure
  /// meters the whole frame, which is what a pair wants: one exposure for two
  /// eyes rather than two that disagree while the head turns. Shadows are drawn
  /// once for the frame and sampled per view.
  ///
  /// **`gfx-22n` gave the meter a per-view mode and this method leaves it
  /// off**, which is a decision rather than an omission: per-view metering
  /// exists for split screen, where two players in two rooms metered together
  /// means the darker room is the one nobody can see. A stereo pair is the
  /// case it is wrong for, and it is off by default, so a pair that never asks
  /// gets the right answer without this method having to take it away.
  ///
  /// Effects are turned off by replacing their settings with the defaults,
  /// which are already off, rather than by clearing one flag: a tuned radius
  /// kept beside a disabled effect is a value that lies about what the frame
  /// did.
  RenderSettings forStereo() => copyWith(
    bloom: bloom.copyWith(enabled: false),
    reflections: const ReflectionSettings(),
    ambientOcclusion: const AmbientOcclusionSettings(),
  );

  /// Every pass the engine registers, in the order it registers them —
  /// `gfx-19n`.
  ///
  /// **The names `FrameResult.passes` and `FrameResult.skipped` report,
  /// published as data rather than described in prose.** A name here is the
  /// node's own, character for character: `'point shadows (static)'` carries
  /// spaces and parentheses, and `'antialias'` is not spelled `fxaa`. Prose
  /// cannot be compared with a frame's report, and a document that drifted
  /// from the strings would be worse than no document — which is why
  /// `pass_order_test.dart` compiles a frame and compares. A pass is switched
  /// off by the [RenderStep] that owns it ([RenderStep.ownsPass]), through
  /// [without].
  ///
  /// The order is the *version chain*: each pass reads what the ones before
  /// it left. That is why it is a list rather than a set, and why reading it
  /// answers questions the names alone cannot — occlusion is registered
  /// before bloom, so a glow is taken from a picture that is already
  /// occluded.
  ///
  /// **Not every registered pass is here, and the exception is stated rather
  /// than hidden.** A reflection probe's name carries its index —
  /// `'reflection probe 0'` — so the set of them is a property of the scene
  /// and not of the engine. [probePassName] builds one. Everything else is a
  /// fixed string.
  static const List<String> passOrder = <String>[
    'point shadows (static)',
    'point shadows',
    'directional shadows',
    // `S2`: the directional map as blurred moments, for the `evsm` filter.
    'shadow moments',
    // `L4`: the irradiance field's probes, a few a frame.
    'irradiance update',
    // `P4`: what the scene's cameras into textures and its planar reflectors
    // see, drawn before the scene that shows them.
    'render textures',
    'planar reflections',
    // Reflection probes are registered here, one per probe in the scene, and
    // are named by index rather than by a constant — see [probePassName].
    'scene',
    // `P3`: painted onto the opaque half, before the glass is drawn over it.
    FramePassNames.decals,
    // `M3`: on a frame with glass, the scene as the opaque half left it, and
    // the glass and the transparent half drawn over it. Culled on any other.
    'scene color copy',
    'transparent',
    'object ids',
    // `N9`: the colours the high-contrast look rings marked nodes in.
    'outline mask',
    // Eye-dome lighting, over everything the scene drew, before anything
    // reads the light it shaded.
    'eye dome',
    'reflections',
    'luminance',
    // `C3`: the surface buffer reduced for the occlusion readback.
    'depth pyramid',
    'ssao',
    'ssao blur',
    // Beside the occlusion because it reads the same buffer and its result is
    // applied in the same place — `gfx-76n`.
    'contact shadows',
    // The march's dither averaged within the frame, on a frame with no
    // temporal resolve to average it across frames.
    'contact shadow resolve',
    // `R1`: the motion of every pixel, and then of what moved over it.
    FramePassNames.cameraVelocity,
    FramePassNames.objectVelocity,
    // `R4`: what blends marked over it, for the resolve to trust less.
    'reactive mask',
    // `R3`: the two noisy effects carried into their own histories.
    'ssao history',
    'contact shadow history',
    // `S4`: before the shafts, so the air the fog dims is not the shafts'
    // own light a second time.
    'volumetric fog',
    'light shafts',
    'depth of field',
    // `R6`: after the lens and before the resolve, which blends the blurred
    // frames as it would the sharp ones.
    'motion blur',
    // `R2`: the frames blended into one, before the glow is taken from it.
    'temporal resolve',
    // `R7`: measured on the resolved picture, applied in the composite.
    'local exposure',
    'bloom',
    // `P2`: drawn from the glow and added to it, before the composite reads
    // it.
    'lens flare',
    'composite',
    // `R5`: the finished picture brought up to the asked-for size, before
    // the sharpening that follows it.
    'spatial upscale',
    'antialias',
    // `N9`: the high-contrast look, on the finished picture for the
    // viewport shading's reason — its lines must not be smoothed.
    'high contrast',
    // `gfx-43n`/`44n`/`45n`, last: a mode here is about the finished picture,
    // so it runs after the tone map and after the edges are smoothed.
    'viewport shading',
  ];

  /// What a reflection probe's pass is called, for probe [index].
  ///
  /// A function rather than a list entry because the count belongs to the
  /// scene: a level with nine probes registers nine of these, and an engine
  /// that published a fixed set of names would be publishing a guess about
  /// somebody else's world.
  static String probePassName(int index) => 'reflection probe $index';

  /// The steps a measurement frame switches off — see [forMeasurement].
  ///
  /// Published rather than inlined so a caller building their own variant is
  /// not guessing, and so a new post step has one obvious list to join. Each
  /// is a step that changes a pixel away from the number the material wrote;
  /// the scene and the composite are deliberately absent, because a
  /// measurement frame still needs a picture and the composite is where
  /// `tonemap: false` is honoured.
  ///
  /// The contact shadow is multiplied into the ambient term beside the
  /// occlusion, so it moves a measured pixel exactly as the occlusion does.
  /// The shafts, the volumetric fog, the depth of field and the motion blur
  /// are off by default, so a measurement taken from stock settings never had
  /// them; they are named all the same, because a caller who switched a lens
  /// on and then asked for a measurement would otherwise be handed a
  /// photograph of the numbers: a shaft adds light the material never wrote,
  /// and a lens or a streak averages a neighbourhood of values that each
  /// meant something on their own.
  static const Set<RenderStep> pixelAlteringSteps = <RenderStep>{
    RenderStep.bloom,
    RenderStep.lensFlare,
    RenderStep.ambientOcclusion,
    RenderStep.contactShadows,
    RenderStep.reflections,
    RenderStep.spatialUpscale,
    RenderStep.localExposure,
    RenderStep.autoExposure,
    RenderStep.edgeSmoothing,
    RenderStep.sharpening,
    RenderStep.lightShafts,
    RenderStep.volumetricFog,
    RenderStep.depthOfField,
    RenderStep.motionBlur,
  };

  /// These settings, arranged so the frame's bytes are the numbers the
  /// material wrote rather than a photograph of them — `gfx-40n`.
  ///
  /// **This existed four times before it existed once.** `render_project.dart`
  /// built `tonemap: false, exposure: 1.0` for the agent's weights and
  /// wireframe modes; `display_modes.dart`'s `settingsFor` built the same pair
  /// for the viewport's normals chip; `weight_gradient.dart` built it a third
  /// time; and `CompositeMix` built a fourth inside the engine, forcing
  /// exposure, tone mapping **and** bloom off because — in its own words — a
  /// debug buffer is data rather than light and any of the three would
  /// misreport it.
  ///
  /// **The four did not agree, and that was a bug rather than four styles.**
  /// `CompositeMix` was right and the other three were incomplete: they
  /// touched neither bloom nor the occlusion, so a normals view over a
  /// viewport with bloom switched on returned a glowing debug buffer and
  /// nothing caught it. The number a caller read back was not the number the
  /// material wrote, which is the one promise the mode makes.
  ///
  /// Auto exposure is turned off rather than left to [exposure], because with
  /// the meter running it is the meter and not this setting that decides what
  /// the composite uses, and a pinned exposure beside a running meter is a
  /// value that lies about what the frame did — the argument [forStereo]
  /// makes about a tuned radius beside a disabled effect.
  ///
  /// The passes go through [without] over [pixelAlteringSteps] rather than
  /// through six flags set by hand: each step is switched off by its own
  /// setting, and `FrameResult.skipped` afterwards reports
  /// `PassSkip.switchedOff` for each — so a caller who gets an unexpected
  /// picture can see that this method is why, rather than wondering which of
  /// six flags did it. Since 1.0 the effects' own settings read off in the
  /// result, where the frame used to leave them on and suppress their nodes;
  /// the frame drawn is the same.
  RenderSettings forMeasurement() => copyWith(
    tonemap: false,
    exposure: 1.0,
    autoExposure: const AutoExposureSettings(),
  ).without(pixelAlteringSteps);

  /// These settings, arranged so a colour a material wrote reaches the frame
  /// as that colour — a scale a reader matches a surface against, a heat
  /// map, a category's swatch — **with the edges still smoothed**.
  ///
  /// [forMeasurement] gives the exact colour too, and switches edge smoothing
  /// off with everything else that moves a pixel, because a frame read back
  /// as numbers wants no blend of two of them. A picture a person reads a
  /// colour scale off wants the opposite trade: the colour inside a surface
  /// exact, and its edge a blend rather than a staircase. So this is
  /// [forMeasurement] with [RenderStep.edgeSmoothing] left as it was, and the
  /// look — grade, lens distortion, vignette and grain — switched off as
  /// well, since each of those moves a colour inside a surface.
  ///
  /// Exposure one, no tone curve, the meter off; bloom and the rest of
  /// [pixelAlteringSteps] off. Edge smoothing is kept, not switched on: a
  /// frame that had none still has none.
  RenderSettings dataColors() =>
      copyWith(
        tonemap: false,
        exposure: 1.0,
        autoExposure: const AutoExposureSettings(),
      ).without(<RenderStep>{
        for (final step in pixelAlteringSteps)
          if (step != RenderStep.edgeSmoothing) step,
        RenderStep.colorGrade,
        RenderStep.lensDistortion,
        RenderStep.vignetteAndGrain,
      });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RenderSettings &&
          other.specular == specular &&
          other.anisotropy == anisotropy &&
          other.lightFadeBand == lightFadeBand &&
          other.exposure == exposure &&
          other.autoExposure == autoExposure &&
          other.wireframe == wireframe &&
          other.backfaceCulling == backfaceCulling &&
          other.batchIdenticalDraws == batchIdenticalDraws &&
          other.multiview == multiview &&
          other.debug == debug &&
          _sameList(other.highlighted, highlighted) &&
          _sameList(other.highlightedInstances, highlightedInstances) &&
          other.tonemap == tonemap &&
          other.tonemapCurve == tonemapCurve &&
          other.antiAlias == antiAlias &&
          other.bloom == bloom &&
          other.look == look &&
          other.shadows == shadows &&
          other.surfaceBuffer == surfaceBuffer &&
          other.showSurfaceBuffer == showSurfaceBuffer &&
          other.reflections == reflections &&
          other.ambientOcclusion == ambientOcclusion &&
          other.contactShadows == contactShadows &&
          other.lightShafts == lightShafts &&
          other.volumetricFog == volumetricFog &&
          other.depthOfField == depthOfField &&
          other.motionBlur == motionBlur &&
          other.planarReflections == planarReflections &&
          other.decals == decals &&
          other.viewportShading == viewportShading &&
          other.highContrast == highContrast &&
          other.debugView == debugView &&
          other.fog == fog &&
          other.sky == sky &&
          other.xray == xray &&
          other.renderScale == renderScale &&
          other.spatialUpscale == spatialUpscale &&
          other.localExposure == localExposure &&
          other.outputTransform == outputTransform &&
          other.frameWorkBudget == frameWorkBudget &&
          other.energyCompensation == energyCompensation &&
          other.specularAntiAliasing == specularAntiAliasing &&
          other.diffuseModel == diffuseModel &&
          other.clusteredLights == clusteredLights &&
          other.transparency == transparency &&
          other.aliasTargets == aliasTargets &&
          other.occlusion == occlusion &&
          other.reflectionProbes == reflectionProbes &&
          other.renderTextures == renderTextures &&
          other.irradianceUpdates == irradianceUpdates &&
          other.reversedDepth == reversedDepth &&
          _sameSet(other.stepsOff, stepsOff) &&
          other.camera == camera &&
          other.physicalCamera == physicalCamera &&
          other.extensions == extensions &&
          other.telemetry == telemetry &&
          other.clipping == clipping &&
          other.eyeDome == eyeDome &&
          other.edges == edges &&
          other.showShadowMap == showShadowMap &&
          other.showStaticShadowMap == showStaticShadowMap &&
          other.showVelocity == showVelocity &&
          other.showPointShadowDebug == showPointShadowDebug;

  @override
  int get hashCode => Object.hashAll(<Object?>[
    specular,
    anisotropy,
    lightFadeBand,
    exposure,
    autoExposure,
    wireframe,
    backfaceCulling,
    batchIdenticalDraws,
    multiview,
    debug,
    Object.hashAll(highlighted),
    Object.hashAll(highlightedInstances),
    tonemap,
    tonemapCurve,
    antiAlias,
    bloom,
    look,
    shadows,
    surfaceBuffer,
    showSurfaceBuffer,
    reflections,
    ambientOcclusion,
    contactShadows,
    lightShafts,
    volumetricFog,
    depthOfField,
    motionBlur,
    planarReflections,
    decals,
    viewportShading,
    highContrast,
    debugView,
    fog,
    sky,
    xray,
    renderScale,
    spatialUpscale,
    localExposure,
    outputTransform,
    frameWorkBudget,
    energyCompensation,
    specularAntiAliasing,
    diffuseModel,
    clusteredLights,
    transparency,
    aliasTargets,
    occlusion,
    reflectionProbes,
    renderTextures,
    irradianceUpdates,
    reversedDepth,
    Object.hashAllUnordered(stepsOff),
    camera,
    physicalCamera,
    extensions,
    telemetry,
    clipping,
    eyeDome,
    edges,
    showShadowMap,
    showStaticShadowMap,
    showVelocity,
    showPointShadowDebug,
  ]);
}

/// Which curve the composite rolls highlights off with — `gfx-17n`.
///
/// **A final class with const instances rather than an enum**, the shape
/// `LightingModel` already has and the one `tool/structure.dart`'s "an enum in
/// a published package is machinery or is not an enum" rule asks for: the
/// [code] is part of a uniform layout four backends read, so it is a number
/// this type owns rather than an ordinal the language happens to assign.
///
/// None of these is better than the others and the default is not a verdict:
/// [neutral] leaves midtones where the asset's author put them, [aces] trades
/// midtones for a filmic shoulder, [agx] keeps a gradient inside bright
/// saturated light at the cost of desaturating as it climbs, and [reinhard]
/// touches nothing but the highlights. `composite.frag` carries the argument
/// for each one beside its arithmetic.
final class TonemapCurve {
  const TonemapCurve._(this.name, this.code);

  /// The name it is written down as.
  final String name;

  /// What goes into `CompositeInfo.params.z`. Part of the shader contract.
  final double code;

  /// Khronos PBR Neutral — the default, and what every golden here holds.
  static const TonemapCurve neutral = TonemapCurve._('neutral', 1.0);

  /// ACES, the Narkowicz fit.
  static const TonemapCurve aces = TonemapCurve._('aces', 2.0);

  /// AgX: the gamut rotation, the log sigmoid, and back to linear — see
  /// `composite.frag`.
  ///
  /// Until 0.7.4 this was the bare sigmoid, and its display-encoded output
  /// went through the sRGB encode a second time: 18% grey landed at 187/255
  /// rather than 128/255, and saturated colours came out pastel.
  static const TonemapCurve agx = TonemapCurve._('agx', 3.0);

  /// Reinhard, extended so white reaches white.
  static const TonemapCurve reinhard = TonemapCurve._('reinhard', 4.0);

  /// The ACES 2.0 tonescale through the engine's display transform table —
  /// `L2`. See `EngineTables.aces2Display` for what the table holds and does
  /// not: the SDR tonescale applied with the hue held, not the reference
  /// transform's appearance-model gamut work.
  ///
  /// Code 6 is "read a display transform", and this curve is the table the
  /// engine ships; [LookSettings.displayTransform] puts another in its place.
  static const TonemapCurve aces2 = TonemapCurve._('aces2', 6.0);

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static TonemapCurve? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// All of them, in the order their codes run.
  static const List<TonemapCurve> values = <TonemapCurve>[
    neutral,
    aces,
    agx,
    reinhard,
    aces2,
  ];

  @override
  String toString() => 'TonemapCurve.$name';
}

/// A display transform read in place of the tone curve — `L2`.
///
/// **Scene-referred in, display-linear out**, in the colour table's strip
/// shape (N slices of N × N, blue picking the slice) but float, and indexed
/// through a log2 shaper: entry `i` of N holds the output for the input
/// `0.18 · 2^(−10 + 20 · i / (N − 1))`. So −10 stops below mid grey to +10
/// above it are covered, which is where a real output transform does all of
/// its work: an SDR transform reaches the display's peak around 128, 9.5
/// stops over grey, and whatever lies past the last entry clamps to it.
///
/// Whatever a tool can bake into that shape goes here: the ACES 2.0
/// reference output transform through OCIO, a studio's own, a filmic curve.
/// Applied after exposure and before the grade, exactly where a tone curve
/// is.
final class DisplayTransform {
  /// A transform baked into [texture], a strip of [size] slices.
  const DisplayTransform({required this.texture, required this.size});

  /// The strip, `size²` × `size`, in a float format the device samples
  /// filtered.
  final TextureHandle texture;

  /// Entries per axis, N.
  final int size;
}

/// The look put on the frame after it has been tone mapped.
///
/// **Everything here defaults to doing nothing, exactly.** Not nearly nothing:
/// a vignette of zero multiplies by one and grain of zero adds zero, so a scene
/// that asks for none of it composites to the same bytes it did before this
/// existed. 126 goldens depend on that being exact, and the composite
/// pass already keeps the same promise for ambient occlusion.
///
/// Applied in the composite rather than as passes of their own, which is the
/// trade this makes against a chain of full-screen effects: one pass, one read
/// of the scene, and no intermediate target — at the cost that the order is
/// fixed. The order is the one a camera imposes and is not arbitrary: the lens
/// disperses colour *before* the sensor sees it, so chromatic aberration reads
/// the scene at offset coordinates; grading is a decision about a displayable
/// image and so follows the tone map; grain and vignette are the film and the
/// barrel, and come last.
final class LookSettings {
  /// A neutral look: every adjustment at the value that leaves the picture as
  /// the tone map made it, apart from the default dither of one 8-bit step.
  const LookSettings({
    this.contrast = 1.0,
    this.saturation = 1.0,
    this.temperature = 0.0,
    this.vignette = 0.0,
    this.vignetteRoundness = 1.0,
    this.grain = 0.0,
    this.chromaticAberration = 0.0,
    this.distortion = 0.0,
    this.dither = 1.0 / 255.0,
    this.lift,
    this.gamma,
    this.gain,
    this.whiteBalance = 0.0,
    this.tint = 0.0,
    this.lut,
    this.lutStrength = 1.0,
    this.displayTransform,
    this.animatedGrain = false,
  });

  /// Pivoted about mid grey, so raising it does not also raise exposure.
  ///
  /// A power about 0.18, linear light's mid grey, since 0.7.4: it pivoted on
  /// 0.5, which in linear light is a bright highlight, so a contrast of 1.2
  /// also took about a stop off the picture.
  final double contrast;

  /// Zero is luminance alone; above one pushes past the original chroma.
  /// A unitless multiplier on chroma.
  final double saturation;

  /// Warm above zero, cool below, in the range −1 to 1. A gain on red against
  /// blue rather than a true white-balance conversion: this is a look control,
  /// and a scene lit at the wrong colour temperature should be fixed at the
  /// light rather than here.
  final double temperature;

  /// How far the corners are pulled down, 0 to 1.
  final double vignette;

  /// 1 keeps the falloff circular whatever the aspect; 0 lets it follow the
  /// frame and reach the short edges sooner.
  final double vignetteRoundness;

  /// Amplitude of per-pixel noise, 0 to about 0.1.
  ///
  /// **Static unless [animatedGrain] says otherwise**, and that is a
  /// decision rather than an omission: grain that moves needs the frame
  /// number in the uniform, and a shader that reads a frame counter is a
  /// shader whose golden differs every run unless the counter is pinned.
  final double grain;

  /// Whether the [grain] moves from frame to frame, as film grain does.
  /// Off by default.
  ///
  /// **Pinned by the renderer's frame number**, which is how a test holds
  /// it still: the pattern is a function of `Renderer.frameIndex` and the
  /// pixel, the same on every run for the same frame, and it repeats every
  /// sixty-one frames. Static grain over a moving picture reads as dirt on
  /// the screen; moving grain over a still one reads as film.
  final bool animatedGrain;

  /// Radial colour dispersion, in screen widths at the corner. 0.005 is
  /// visible without reading as a fault.
  /// A fraction of the screen's width.
  final double chromaticAberration;

  /// Radial lens distortion — `P2`: barrel above nought, pincushion below,
  /// nought off exactly. The frame is bent by `1 + k·r²` about its middle on
  /// its own aspect and scaled so its border stays on the frame: a barrel
  /// holds the corners, a pincushion the edge nearest the middle. 0.1 is a
  /// wide lens's gentle bow; past 0.5 it reads as a fisheye.
  ///
  /// **Everything laid over the scene bends with it** — the glow, the
  /// occlusion, the contact shadow, the local exposure — because the
  /// composite bends the coordinate once, before anything is read. The
  /// vignette, the grain and the dither stay put: they are the film, and the
  /// film does not move with the glass.
  final double distortion;

  /// Where black is **lifted to**, per channel, so the shadows move and white
  /// stays — `gfx-27n`. Null is neutral, the same as zero. Applied as
  /// `c * (1 - lift) + lift`; until 0.7.4 it was a plain add, which moved
  /// white to one plus the lift and clipped it.
  ///
  /// **Lift, gamma and gain are three ranges rather than three strengths.**
  /// [contrast] and [saturation] move the whole picture at once; these move
  /// one end of it, which is what a grade is for. Lift raises the shadows and
  /// leaves white alone, [gain] moves the highlights and leaves black alone,
  /// and [gamma] is the exponent between them. Each is a colour rather than a
  /// number, because the whole reason to reach for them is a warm highlight
  /// over a cool shadow, and one scalar per stage cannot say that: so each is
  /// a [LinearColor], its red, green and blue the per-channel value and its
  /// alpha unread.
  final LinearColor? lift;

  /// The **exponent**, per channel, so the midtones move and both ends stay.
  /// Null is neutral, the same as one. See [lift].
  final LinearColor? gamma;

  /// What is **multiplied**, per channel, so the highlights move and black
  /// stays. Null is neutral, the same as one. See [lift].
  final LinearColor? gain;

  /// Warm above zero, cool below, in the range −1 to 1 — `gfx-27n`.
  ///
  /// **Not [temperature], and the two are deliberately both here.**
  /// [temperature] is a gain on red against blue: a look, and documented as
  /// one. This is the correction a camera and a grading panel offer, and it
  /// comes with [tint] across it because a white balance without a
  /// green-magenta axis can only fix half of what is wrong with a white.
  ///
  /// Approximated in display space rather than converted through a chromatic
  /// adaptation matrix: the exact transform wants the scene's own white
  /// point, and the composite has the picture rather than the light that made
  /// it.
  final double whiteBalance;

  /// Green above zero, magenta below, in the range −1 to 1. The other axis of
  /// [whiteBalance], and takes its green out of red and blue rather than
  /// adding light, so a tint alone changes the hue and not the level.
  final double tint;

  /// Ordered noise added after the sRGB encode, in output steps — `gfx-24n`.
  ///
  /// `1 / 255` is one 8-bit step, and the default since 0.7.4; 0 is off,
  /// exactly. It was off by default so the goldens would not move, and every
  /// bloom around a small bright light came out in coloured rings — one per
  /// 8-bit code, and at a different radius for each channel. The goldens were
  /// recorded again with it on.
  ///
  /// **Centred**, so a flat colour stays the colour it was: only where a
  /// gradient's bands fall changes. That is also why [isNeutral] does not ask
  /// about it.
  ///
  /// **What it is for: a dark gradient that arrives in six flat bands.** The
  /// frame is computed in floating point and written to an 8-bit target, and
  /// near black the sRGB curve is at its steepest, so a long shallow ramp —
  /// a shadowed corridor wall, a vignette, a soft key light falling off —
  /// quantises to a handful of distinct values with visible edges between
  /// them. Adding less than one step of ordered noise before the value is
  /// rounded turns each edge into a dither pattern the eye integrates back
  /// into a gradient.
  ///
  /// Ordered rather than random: a hash gives the same result numerically and
  /// reads as noise on a flat surface, where a 4x4 Bayer cell reads as a
  /// gradient. Both are fixed to screen position and neither moves with time,
  /// which is what keeps a golden stable — the same constraint [grain]
  /// documents from the other side.
  final double dither;

  /// A colour table, as a strip of N slices of N×N — `gfx-18n`'s own row.
  ///
  /// **The shape every grading tool exports**, and the shape three of this
  /// engine's four backends can sample without a capability check: N² wide
  /// and N tall, blue selecting the slice, red running across it and green
  /// down. [buildIdentityLut] makes the one that changes nothing, which is
  /// what a test compares against and what somebody starts from.
  /// `CubeLut.parse(...).upload(device)` makes one from a `.cube` file, the
  /// format the grading tools write — `P2`.
  ///
  /// Null is not "a neutral table": nothing is sampled at all, and that is
  /// the difference [lutStrength] of zero also makes.
  final TextureHandle? lut;

  /// How much of [lut] to apply, 0 to 1.
  ///
  /// Zero means the composite never samples the table — a branch on a
  /// uniform, so the whole draw takes one side of it. Anything above zero
  /// mixes towards the graded colour.
  final double lutStrength;

  /// A display transform read instead of the tone curve — `L2`. Null uses
  /// the curve, as always; set, it wins over whichever curve is chosen, and
  /// `RenderSettings.tonemap` off still turns it off with the rest.
  final DisplayTransform? displayTransform;

  /// Whether [lut] will actually be sampled this frame.
  bool get gradesThroughLut => lut != null && lutStrength > 0.0;

  /// Whether any of this changes the picture at all.
  ///
  /// For a caller or a test to say what "off" means in one place rather than
  /// fifteen. Every field that changes a colour is asked, including the grade
  /// `gfx-27n` added: a look with only a lift in it used to report itself
  /// neutral. [vignetteRoundness] is not asked, because it shapes a vignette
  /// and does nothing while [vignette] is zero, and neither is [dither],
  /// which is centred and moves where a gradient's bands fall rather than
  /// what colour anything is — and which is on by default.
  bool get isNeutral =>
      contrast == 1.0 &&
      saturation == 1.0 &&
      temperature == 0.0 &&
      vignette == 0.0 &&
      grain == 0.0 &&
      chromaticAberration == 0.0 &&
      distortion == 0.0 &&
      whiteBalance == 0.0 &&
      tint == 0.0 &&
      _isNeutralTriple(lift, 0.0) &&
      _isNeutralTriple(gamma, 1.0) &&
      _isNeutralTriple(gain, 1.0) &&
      !gradesThroughLut;

  /// Null, or all three components at [neutral].
  static bool _isNeutralTriple(LinearColor? value, double neutral) =>
      value == null ||
      (value.r == neutral && value.g == neutral && value.b == neutral);

  /// A copy with the given fields replaced. A `clear…` flag resets that
  /// nullable field to null, which passing null cannot say.
  LookSettings copyWith({
    double? contrast,
    double? saturation,
    double? temperature,
    double? vignette,
    double? vignetteRoundness,
    double? grain,
    double? chromaticAberration,
    double? distortion,
    double? dither,
    LinearColor? lift,
    LinearColor? gamma,
    LinearColor? gain,
    double? whiteBalance,
    double? tint,
    TextureHandle? lut,
    double? lutStrength,
    DisplayTransform? displayTransform,
    bool? animatedGrain,
    bool clearLift = false,
    bool clearGamma = false,
    bool clearGain = false,
    bool clearLut = false,
    bool clearDisplayTransform = false,
  }) => LookSettings(
    contrast: contrast ?? this.contrast,
    saturation: saturation ?? this.saturation,
    temperature: temperature ?? this.temperature,
    vignette: vignette ?? this.vignette,
    vignetteRoundness: vignetteRoundness ?? this.vignetteRoundness,
    grain: grain ?? this.grain,
    chromaticAberration: chromaticAberration ?? this.chromaticAberration,
    distortion: distortion ?? this.distortion,
    dither: dither ?? this.dither,
    lift: clearLift ? null : (lift ?? this.lift),
    gamma: clearGamma ? null : (gamma ?? this.gamma),
    gain: clearGain ? null : (gain ?? this.gain),
    whiteBalance: whiteBalance ?? this.whiteBalance,
    tint: tint ?? this.tint,
    lut: clearLut ? null : (lut ?? this.lut),
    lutStrength: lutStrength ?? this.lutStrength,
    displayTransform: clearDisplayTransform
        ? null
        : (displayTransform ?? this.displayTransform),
    animatedGrain: animatedGrain ?? this.animatedGrain,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LookSettings &&
          other.contrast == contrast &&
          other.saturation == saturation &&
          other.temperature == temperature &&
          other.vignette == vignette &&
          other.vignetteRoundness == vignetteRoundness &&
          other.grain == grain &&
          other.chromaticAberration == chromaticAberration &&
          other.distortion == distortion &&
          other.lift == lift &&
          other.gamma == gamma &&
          other.gain == gain &&
          other.whiteBalance == whiteBalance &&
          other.tint == tint &&
          other.dither == dither &&
          other.lut == lut &&
          other.lutStrength == lutStrength &&
          other.displayTransform == displayTransform &&
          other.animatedGrain == animatedGrain;

  @override
  int get hashCode => Object.hash(
    contrast,
    saturation,
    temperature,
    vignette,
    vignetteRoundness,
    grain,
    chromaticAberration,
    distortion,
    lift,
    gamma,
    gain,
    whiteBalance,
    tint,
    dither,
    lut,
    lutStrength,
    displayTransform,
    animatedGrain,
  );
}

/// How many halvings the bloom chain does on a frame [frameHeight] tall —
/// `gfx-31n`.
///
/// **A function rather than a method, so it can be checked without a frame.**
/// The arithmetic is where the row's whole claim lives — that identical
/// settings cover the same fraction of the picture at two resolutions — and a
/// claim about arithmetic should be testable as arithmetic rather than by
/// rendering two frames and comparing glows.
///
/// With [BloomSettings.referenceHeight] at zero this is
/// [BloomSettings.levels] unchanged. Otherwise it is that count plus the
/// doublings between the reference height and the real one, rounded to the
/// nearest whole halving: the chain can only be lengthened by whole levels,
/// so a frame 1.5x taller gets one more rather than half of one.
int bloomLevelsFor(BloomSettings settings, {required int frameHeight}) {
  final reference = settings.referenceHeight;
  if (reference <= 0 || frameHeight <= 0) return settings.levels;
  // log2 of the ratio: each doubling of the frame wants one more halving for
  // the glow to reach the same share of it.
  final doublings = math.log(frameHeight / reference) / math.ln2;
  return settings.levels + doublings.round();
}

/// Edges smoothed on the finished picture — `gfx-04n`'s own row.
///
/// **It exists to end a choice nobody should have to make.** The scene pass
/// turns MSAA off whenever anything consumes the surface buffer, because a
/// multisampled attachment and a buffer a later pass reads are the same
/// decision made twice — so switching ambient occlusion on cost every edge in
/// the frame its smoothing, and a game got shadows in its corners or clean
/// silhouettes and not both.
///
/// Off by default, because it is a pass and a texture, and because MSAA is
/// the better answer wherever it is still available: it sees edges this
/// cannot, a thin wire that fell between two pixel centres among them. On by
/// default *with* the surface buffer would be a reasonable policy and is
/// deliberately not taken here — the renderer does not turn passes on behind
/// a caller's back.
final class AntiAliasSettings {
  /// Edge smoothing off, FXAA when it is switched on, with no temporal
  /// resolve.
  const AntiAliasSettings({
    this.enabled = false,
    this.method = EdgeSmoothing.fxaa,
    this.contrastThreshold = 0.125,
    this.blend = 0.75,
    this.sharpen = 0.0,
    this.temporal = const TemporalSettings(),
    this.smaa = const SmaaSettings(),
  });

  /// Whether the edge-smoothing pass runs. Off by default.
  final bool enabled;

  /// How the edges are found and smoothed when [enabled] — `P1`.
  /// [EdgeSmoothing.fxaa], the one pass this setting has always run, is the
  /// default.
  final EdgeSmoothing method;

  /// Anti-aliasing across frames — `R1`, `R2`. Independent of [enabled]: the
  /// temporal resolve and the edge pass can run together, and the resolve is
  /// the one that replaces multisampling.
  final TemporalSettings temporal;

  /// How much local contrast a pixel needs before it is worth touching, as a
  /// fraction of the local maximum.
  ///
  /// Relative and not absolute: a step of 0.02 across a dark surface is an
  /// edge somebody can see and the same step across a white wall is
  /// dithering. 0.125 is where an edge starts reading as an edge; lower
  /// scrubs texture detail, higher leaves staircases on shallow slopes.
  final double contrastThreshold;

  /// The sub-pixel amount, FXAA's `subpix`: the most a pixel moves towards
  /// its neighbour on local contrast alone, as a fraction of a texel. The
  /// search along an edge moves pixels on a long edge whatever this is; this
  /// is what softens a lone pixel or a one-pixel jag. One is the whole
  /// neighbour, which over-blurs; 0.75 keeps a silhouette crisp.
  final double blend;

  /// Contrast-adaptive sharpening on the finished picture — `gfx-29n`. 0 is
  /// off exactly, and is the default.
  ///
  /// **It lives on the anti-aliasing settings because it lives in that pass**,
  /// and it lives in that pass because the four neighbours it needs are the
  /// four the smoothing already fetches. A pass of its own would be a second
  /// full-screen draw for the same answer.
  ///
  /// **Sharpening is what normally follows a smoothed image**, and this
  /// engine had neither it nor any unsharp path, while `fxaa.frag` documents
  /// that it is the only anti-aliasing left once the surface buffer is in use
  /// — so a frame with ambient occlusion on was softened with nothing to put
  /// the edge back.
  ///
  /// Adaptive rather than a plain unsharp mask: the amplitude comes from how
  /// much headroom the neighbourhood leaves, so a pixel already against the
  /// ceiling is not pushed past it. That is what separates sharpening from
  /// the bright halo along every hard edge that reads as a cheap filter.
  /// 0.5 is visible without announcing itself; 1 is the most the kernel
  /// offers.
  final double sharpen;

  /// How [EdgeSmoothing.smaa] finds and follows its edges, read only when
  /// [method] is SMAA. Its default is the ultra preset the pass always ran.
  final SmaaSettings smaa;

  /// Returns a copy with the given fields replaced; null leaves a field as
  /// it is.
  AntiAliasSettings copyWith({
    bool? enabled,
    EdgeSmoothing? method,
    double? contrastThreshold,
    double? blend,
    double? sharpen,
    TemporalSettings? temporal,
    SmaaSettings? smaa,
  }) => AntiAliasSettings(
    enabled: enabled ?? this.enabled,
    method: method ?? this.method,
    contrastThreshold: contrastThreshold ?? this.contrastThreshold,
    blend: blend ?? this.blend,
    sharpen: sharpen ?? this.sharpen,
    temporal: temporal ?? this.temporal,
    smaa: smaa ?? this.smaa,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AntiAliasSettings &&
          other.enabled == enabled &&
          other.method == method &&
          other.temporal == temporal &&
          other.contrastThreshold == contrastThreshold &&
          other.blend == blend &&
          other.sharpen == sharpen &&
          other.smaa == smaa;

  @override
  int get hashCode => Object.hash(
    enabled,
    method,
    temporal,
    contrastThreshold,
    blend,
    sharpen,
    smaa,
  );
}

/// SMAA's thresholds and reach, tuned at run time — [AntiAliasSettings.smaa].
///
/// The presets are the method's own: [low], [medium], [high] and [ultra],
/// the last the default and what the pass ran before these were settings. A
/// lower threshold finds fainter edges and smooths more texture with them; a
/// shorter search reaches the end of fewer long shallow edges, which then
/// stay a little stepped in the middle.
final class SmaaSettings {
  /// The ultra preset unless given otherwise: a luma step of a tenth, a step
  /// half the largest beside it, and thirty-two pixels of search each way.
  const SmaaSettings({
    this.threshold = 0.1,
    this.localContrast = 2.0,
    this.searchSteps = 32,
    this.diagonalSteps = 0,
    this.cornerRounding = 100.0,
  });

  /// A luma step of 0.15, searched four pixels each way.
  static const SmaaSettings low = SmaaSettings(threshold: 0.15, searchSteps: 4);

  /// A luma step of 0.1, searched eight pixels each way.
  static const SmaaSettings medium = SmaaSettings(searchSteps: 8);

  /// A luma step of 0.1, searched sixteen pixels each way.
  static const SmaaSettings high = SmaaSettings(searchSteps: 16);

  /// A luma step of 0.1, searched thirty-two pixels each way: the default.
  static const SmaaSettings ultra = SmaaSettings();

  /// The smallest step in luma, nought to one on the encoded picture, that
  /// is an edge.
  final double threshold;

  /// How many times smaller than the largest step beside it a step may be
  /// and still count: what keeps the pass off the inside of a high-contrast
  /// texture. Two is the method's own; higher lets more of a texture's inner
  /// steps through.
  final double localContrast;

  /// The most pixels the search along an edge walks either way, one to
  /// sixty-four. An edge longer than twice this is smoothed as though it
  /// ended there.
  final int searchSteps;

  /// How many steps of a 45° staircase the diagonal search walks either
  /// way, one to sixteen; nought, the default and every preset's, for no
  /// diagonal search — since 1.0.0-rc.3.
  ///
  /// The orthogonal search reads an edge near 45° as a row of runs one
  /// pixel long between crossings, so it cannot tell where along the
  /// steps the true line lies, and the edge stays stepped. With this on,
  /// an edge in a run of two or more one-pixel steps takes the share of
  /// each pixel the line through that run covers — drifting across the
  /// steps from one end to the other, as the double step at each end says
  /// — and the diagonal comes out as one: about a third of the error the
  /// orthogonal search leaves at 40° to 48°. Eight is the method's own for
  /// its high preset, sixteen for ultra. A slope far from 45° has longer
  /// runs and is the orthogonal search's, as before.
  final int diagonalSteps;

  /// How much of a corner is kept sharp, nought to a hundred — since
  /// 1.0.0-rc.3, on the reference's own scale. A hundred, the default and
  /// every preset's, leaves the blend a run's area table gives, which is
  /// what every picture before it had; less takes the blend away where an
  /// edge turns a corner, so a box's corners and a letter's stay square
  /// instead of being rounded off with the line. The reference's own
  /// default is twenty-five.
  ///
  /// Read at the two ends of a run: the nearer one takes the reduction, by
  /// whether the edge goes on past the corner in the row beside it, and a
  /// pixel in the middle of a long line is left as it was.
  final double cornerRounding;

  /// Returns a copy with the given fields replaced; null leaves a field as
  /// it is.
  SmaaSettings copyWith({
    double? threshold,
    double? localContrast,
    int? searchSteps,
    int? diagonalSteps,
    double? cornerRounding,
  }) => SmaaSettings(
    threshold: threshold ?? this.threshold,
    localContrast: localContrast ?? this.localContrast,
    searchSteps: searchSteps ?? this.searchSteps,
    diagonalSteps: diagonalSteps ?? this.diagonalSteps,
    cornerRounding: cornerRounding ?? this.cornerRounding,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SmaaSettings &&
          other.threshold == threshold &&
          other.localContrast == localContrast &&
          other.searchSteps == searchSteps &&
          other.diagonalSteps == diagonalSteps &&
          other.cornerRounding == cornerRounding;

  @override
  int get hashCode => Object.hash(
    threshold,
    localContrast,
    searchSteps,
    diagonalSteps,
    cornerRounding,
  );
}

/// How [AntiAliasSettings] finds and smooths an edge — `P1`.
///
/// **A class with constants rather than an enum**, because the set grows:
/// SMAA's 2x and 4x modes, or its diagonal search, would each be one more
/// value, and an enum would break every `switch` written against it the day
/// one arrived.
final class EdgeSmoothing {
  const EdgeSmoothing._(this.name);

  /// FXAA 3.11 Quality: one pass, which walks along an edge from every pixel
  /// with enough local contrast and moves it towards the side the edge leans
  /// to. Uses [AntiAliasSettings.contrastThreshold] and
  /// [AntiAliasSettings.blend].
  static const EdgeSmoothing fxaa = EdgeSmoothing._('fxaa');

  /// SMAA 1x: three passes — the edges marked, the line behind each
  /// staircase reconstructed from where its run ends and which sides those
  /// ends are crossed on, and each pixel blended by the area that line
  /// covers of it. Sharper than FXAA on text and fine texture, which it
  /// leaves alone, and truer on long shallow edges; a little more work.
  /// Corner rounding is `SmaaSettings.cornerRounding`; the diagonal search is
  /// `SmaaSettings.diagonalSteps`,
  /// off by default.
  static const EdgeSmoothing smaa = EdgeSmoothing._('smaa');

  /// Every value this version names, in declaration order. A later
  /// version appends; nothing is removed or renamed within a major.
  static const List<EdgeSmoothing> values = <EdgeSmoothing>[fxaa, smaa];

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static EdgeSmoothing? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The method's lower-case name, `fxaa` or `smaa`.
  final String name;

  @override
  String toString() => 'EdgeSmoothing.$name';
}

/// Edges smoothed across frames — `R1`, `R2`.
///
/// **The scene is drawn a fraction of a pixel off each frame**, along a
/// Halton(2, 3) sequence of [sequenceLength] offsets, and a resolve pass
/// blends each frame into the history of the ones before it, reprojected
/// through the motion the velocity passes measured. Sixteen frames of a still
/// picture are sixteen samples of every pixel, which is what multisampling
/// buys with memory and this buys with time.
///
/// **It turns multisampling off**, because the velocity pass reads the
/// surface buffer and the surface buffer cannot be multisampled; the frame
/// result says so through `EffectiveAntiAliasing.temporal`.
///
/// Off by default: a still frame on its own is as sharp as without it, but a
/// frame one draws once — a golden, a thumbnail — would come out a fraction
/// of a pixel off and never be resolved.
final class TemporalSettings {
  /// The temporal resolve off, over a 16-frame jitter sequence with 0.9 of
  /// the history kept.
  const TemporalSettings({
    this.enabled = false,
    this.sequenceLength = 16,
    this.historyWeight = 0.9,
    this.sharpen = 0.25,
    this.reactive = 0.0,
    this.clip = TemporalClip.aabb,
  });

  /// Whether frames are jittered and resolved against their history. Off by
  /// default.
  final bool enabled;

  /// What the history is held to — `N4`. [TemporalClip.aabb], the box the
  /// resolve has always used, is the default.
  final TemporalClip clip;

  /// How many offsets the jitter cycles through before it repeats. Sixteen
  /// covers a pixel evenly enough that a still frame converges to within a
  /// grey level of its 16× supersampled self.
  final int sequenceLength;

  /// How much of each resolved pixel is history, from nought to one. Higher
  /// is smoother and slower to follow change.
  final double historyWeight;

  /// Robust contrast-adaptive sharpening after the resolve, from nought to
  /// one, to put back the softness a history always adds.
  /// A 0..1 fraction.
  final double sharpen;

  /// How far particles, splats and blended surfaces cut the history under
  /// them, from nought to one — `R4`. Nought, the default, is off exactly:
  /// the pass that marks them is not run.
  ///
  /// **What it is for.** Nothing that blends writes a velocity, so an ember
  /// crossing a wall is reprojected as the wall, and the resolve keeps
  /// [historyWeight] of a past in which the ember was not there: it shows
  /// dimmed and trails. Glass is the same with what moves across it. Each of
  /// these marks the pixels it covers, by how much it covers them, in the
  /// velocity target's blue; the resolve keeps `1 − reactive × coverage` of
  /// its usual share of history there. One takes such a pixel almost wholly
  /// from this frame, which is sharp and follows the ember, and gives up the
  /// smoothing there — the trade every temporal resolve makes for what it
  /// cannot track.
  ///
  /// A contributor takes part by overriding `PassContributor.encodeReactive`;
  /// the engine's particles and splats do. Of the blended meshes, the
  /// material's own alpha is the coverage — a texture's alpha is not read.
  final double reactive;

  /// Returns a copy with the given fields replaced; null leaves a field as
  /// it is.
  TemporalSettings copyWith({
    bool? enabled,
    int? sequenceLength,
    double? historyWeight,
    double? sharpen,
    double? reactive,
    TemporalClip? clip,
  }) => TemporalSettings(
    enabled: enabled ?? this.enabled,
    sequenceLength: sequenceLength ?? this.sequenceLength,
    historyWeight: historyWeight ?? this.historyWeight,
    sharpen: sharpen ?? this.sharpen,
    reactive: reactive ?? this.reactive,
    clip: clip ?? this.clip,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TemporalSettings &&
          other.enabled == enabled &&
          other.clip == clip &&
          other.sequenceLength == sequenceLength &&
          other.historyWeight == historyWeight &&
          other.sharpen == sharpen &&
          other.reactive == reactive;

  @override
  int get hashCode => Object.hash(
    enabled,
    clip,
    sequenceLength,
    historyWeight,
    sharpen,
    reactive,
  );
}

/// How the temporal resolve decides which of the history is still true —
/// `N4`.
///
/// **The history is pulled into the colours this frame's neighbourhood
/// could make.** A pixel that was a crate's edge and is now open floor must
/// not remember the crate; the resolve limits the remembered colour to a
/// hull around the nine colours about the pixel this frame, and whatever
/// lies outside is what ghosts.
///
/// [aabb] is a box in YCoCg, tightened to the neighbourhood's mean ± 1.25σ
/// and clipped towards its centre: cheap, and loose along every diagonal of
/// colour space, so a history colour that is the right brightness and the
/// wrong hue can sit inside it — the trail a red object leaves on green. A
/// k-DOP adds slabs along more axes until the hull hugs the nine colours
/// (Ikkala et al., SIGGRAPH Asia 2024: about 0.2 ms at 1080p for the 32-DOP),
/// and the history is moved along the line to this frame's own colour until
/// it is inside every slab. The axes are in `tables/kdop_axes.dart`; each set
/// contains the box's three, so a k-DOP never keeps more than the plain
/// min–max box would.
///
/// A set of sizes and not a count, because the axes of each size are an
/// optimised set rather than any k directions.
///
/// A class with constants rather than an enum, so a value added in a minor
/// release does not break a `switch` written against it: [name] is what a
/// file or a snapshot writes, and [byName] reads it back.
final class TemporalClip {
  const TemporalClip._(this.name, this.axisCount);

  /// The variance-tightened YCoCg box, the resolve's own since `R2`.
  static const TemporalClip aabb = TemporalClip._('aabb', 0);

  /// Four axes: the box and one diagonal.
  static const TemporalClip kdop8 = TemporalClip._('kdop8', 4);

  /// Eight axes.
  static const TemporalClip kdop16 = TemporalClip._('kdop16', 8);

  /// Sixteen axes, the paper's recommendation where the budget allows.
  static const TemporalClip kdop32 = TemporalClip._('kdop32', 16);

  /// Every value this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<TemporalClip> values = <TemporalClip>[
    aabb,
    kdop8,
    kdop16,
    kdop32,
  ];

  /// The value called [name], or null for a name this version does not know,
  /// which is what a file written by a later version can carry.
  static TemporalClip? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name, and the wire name: what a file, a report or a snapshot
  /// writes for this value. Never renamed within a major.
  final String name;

  /// The position in [values]: stable within a major, appended only.
  int get index => values.indexOf(this);

  /// How many slabs bound the neighbourhood; nought for the box, which the
  /// shader takes as its signal to clip the old way.
  final int axisCount;

  /// The slabs' axes, in weighted YCoCg; empty for the box.
  List<ClipAxis> get axes => switch (this) {
    aabb => const <ClipAxis>[],
    kdop8 => kdop8Axes,
    kdop16 => kdop16Axes,
    kdop32 => kdop32Axes,
    _ => throw UnsupportedError('no slab axes for $this'),
  };

  @override
  String toString() => 'TemporalClip.$name';
}

/// One axis of a [TemporalClip]'s slabs: a unit direction in the weighted
/// YCoCg colour space the temporal resolve clips in.
final class ClipAxis {
  /// The direction ([x], [y], [z]).
  const ClipAxis({required this.x, required this.y, required this.z});

  /// The luma component, in no unit.
  final double x;

  /// The orange-blue chroma component, in no unit.
  final double y;

  /// The green-purple chroma component, in no unit.
  final double z;

  @override
  bool operator ==(Object other) =>
      other is ClipAxis && other.x == x && other.y == y && other.z == z;

  @override
  int get hashCode => Object.hash(x, y, z);

  @override
  String toString() => 'ClipAxis($x, $y, $z)';
}

/// The colour table that changes nothing, [size] slices wide — `gfx-18n`.
///
/// **What every other table is a departure from.** A grading tool exports one
/// of these, somebody paints over it, and the difference between the two is
/// the look. It is also what a test compares against: a table whose entries
/// are exactly the colours they stand for should leave a frame where it was,
/// and whether it *exactly* does is a question about the texture's own
/// precision rather than about the arithmetic.
///
/// The strip is `size²` wide and `size` tall: blue picks the slice, red runs
/// across it, green down. 33 is what most tools export and is the default;
/// 17 is the other common one and is cheap enough to test with.
///
/// Eight bits a channel, because that is what a table read off disk will be
/// and a neutral one that is secretly more precise than a real one would be
/// testing the wrong thing.
Uint8List buildIdentityLut({int size = 33}) {
  if (size < 2) {
    throw ArgumentError.value(size, 'size', 'a table needs at least two ends');
  }
  final width = size * size;
  final pixels = Uint8List(width * size * 4);
  final last = size - 1;
  for (var blue = 0; blue < size; blue++) {
    for (var green = 0; green < size; green++) {
      for (var red = 0; red < size; red++) {
        final at = ((green * width) + blue * size + red) * 4;
        pixels[at] = (red * 255 / last).round();
        pixels[at + 1] = (green * 255 / last).round();
        pixels[at + 2] = (blue * 255 / last).round();
        pixels[at + 3] = 255;
      }
    }
  }
  return pixels;
}

/// How much of the frame's light spills into a glow.
final class BloomSettings {
  /// Bloom on, starting at a luminance of one over five levels at 0.06
  /// intensity, with no flare.
  const BloomSettings({
    this.enabled = true,
    this.threshold = 1.0,
    this.knee = 0.5,
    this.intensity = 0.06,
    this.levels = 5,
    this.filterRadius = 1.0,
    this.referenceHeight = 0,
    this.halation = 0.0,
    this.scatter = 1.0,
    this.lensFlare = const LensFlareSettings(),
    this.fireflySuppression = false,
    this.highlight = 0.0,
  });

  /// Whether the bloom chain runs. On by default.
  final bool enabled;

  /// Ghosts and a halo thrown from what blooms — `P2`. Off by default, and
  /// off whenever the bloom is: it is drawn from the glow.
  final LensFlareSettings lensFlare;

  /// Luminance above which a pixel starts to bloom. One is display white, which
  /// is the only value with a physical meaning: below it nothing is clipping,
  /// above it the display cannot show the difference and a lens would scatter.
  final double threshold;

  /// Width of the soft ramp below the threshold. A hard cut makes the glow
  /// appear along a visible contour as a highlight brightens through it.
  final double knee;

  /// A unitless multiplier on the glow added to the frame.
  final double intensity;

  /// How many halvings the chain does. Each one doubles the glow's reach, so
  /// this is the radius control; there is no mip pyramid to lean on because
  /// this engine builds no mip levels at all.
  final int levels;

  /// Tent-filter radius, in source texels, used on the way back up.
  final double filterRadius;

  /// How red the broad part of the glow goes — `gfx-30n`. 0 is off exactly,
  /// and is the default.
  ///
  /// **What it is, and why it is not a tint on the whole bloom.** On film the
  /// halo around a highlight is warm: light that gets through the emulsion
  /// scatters off the backing and comes back, and the red layer sits deepest
  /// so it catches the most of it. What makes that read as light rather than
  /// as a colour cast is that only the *wide* part is warm — the tight core
  /// around the highlight stays the colour of the highlight.
  ///
  /// So this is applied per level of the chain, on the way back up, where the
  /// levels still exist as separate pictures. The composite sees one glow and
  /// could not tell the core from the skirt.
  ///
  /// It costs nothing new: the pyramid is the expensive half and bloom has
  /// already paid for it. 0.5 is visible as warmth without reading as a
  /// filter.
  ///
  /// **Each level warmed once, since 0.7.4.** On the way up a level already
  /// holds every level below it, so warming each one compounded: at 0.5 over
  /// five levels the widest came out with red at 1.78 and blue at 0.63 rather
  /// than the 1.25 and 0.83 promised, and the core was not neutral. Each step
  /// now carries only the ratio between its warmth and the one above.
  ///
  /// Read as between 0 and 2.5: past that the blue weight of the widest level
  /// would reach zero and then go negative.
  final double halation;

  /// How much each level of the chain weighs against the one above it —
  /// `scatter` to the power of the level, level zero at one.
  ///
  /// **One, the default, is every level at full weight**, which is what this
  /// bloom has always been: five levels sum to five times the energy that
  /// passed the threshold, and the widest level, a thirty-second of the frame,
  /// throws a skirt a hundred and fifty pixels round a small lamp. Below one
  /// the wide levels fade and the glow tightens; 0.6 to 0.7 gives a glow that
  /// stays close to its source. The default stays one so every frame recorded before this is where it was.
  /// A negative value is read as zero.
  final double scatter;

  /// The frame height [levels] was chosen at, or 0 to leave it alone —
  /// `gfx-31n`.
  ///
  /// **What it fixes: the same settings glowing differently at two
  /// resolutions.** [levels] is a count of halvings, and each halving doubles
  /// the glow's reach *in pixels* — so a chain of five reaches a fixed number
  /// of pixels, which is a different fraction of the picture at 512 than it
  /// is at 1024. Export the frame at twice the size and the bloom covers half
  /// as much of it, from settings nobody touched.
  ///
  /// Given a height, the chain is lengthened or shortened by the doublings
  /// between that height and the real one, so the reach stays a fraction of
  /// the frame rather than a number of pixels. At 0 — the default — nothing
  /// is recomputed and [levels] means exactly what it always did, which is
  /// what keeps every recorded frame where it was.
  ///
  /// The count is still clamped to the chain the frame can actually hold: a
  /// level whose target is one pixel has nothing left to halve.
  final int referenceHeight;

  /// Whether a bright speck glows the same wherever it lands — `A1`. Off
  /// by default.
  ///
  /// **What it fixes: a speck that flashes as it moves.** The first step
  /// of the chain halves the frame by averaging each quad of four pixels,
  /// weighted by Karis's `1 / (1 + luma)` so one blazing pixel cannot own
  /// the quad, and only then asks what passes the threshold. The weight is
  /// what makes a speck's glow depend on where it falls: a two-pixel
  /// glint filling one quad passes whole, the same glint straddling four
  /// is weighted down in each to below the threshold, and as it crosses
  /// the frame the glow switches on and off — a highlight sliding along a
  /// car's chrome, a star field turning.
  ///
  /// On, each of the four pixels passes the threshold, and [highlight],
  /// on its own, and the quad averages what passed without a weight. A
  /// pixel then adds the same light to the glow whichever quad it lands
  /// in, so a speck's glow is constant as it moves. What the Karis weight
  /// was for — one pixel a thousand times brighter than its neighbours
  /// blooming a thousand times as much — is what [highlight] holds down,
  /// and the two are meant together.
  ///
  /// Off keeps the weighted quad every frame was drawn with.
  final bool fireflySuppression;

  /// The luminance the glow's input rolls off towards, or 0 to leave it
  /// alone — `A1`, highlight compression. 0 by default.
  ///
  /// What passes the threshold is scaled by `h / (h + luma)` — a soft
  /// curve, not a clamp, so a pixel well below `h` glows as before and
  /// one far above it adds about `h` and no more. A sun glint, a
  /// specular fleck on wet tarmac, a pixel of a lamp a thousand times
  /// brighter than the room: each blooms like a bright light rather than
  /// a flare that whites out a quarter of the frame. Applied per pixel
  /// under [fireflySuppression] and to the quad's average without it. 4
  /// to 16 keeps strong highlights strong.
  ///
  /// A negative value is read as 0.
  final double highlight;

  /// Returns a copy with the given fields replaced; null leaves a field as
  /// it is.
  BloomSettings copyWith({
    bool? enabled,
    double? threshold,
    double? knee,
    double? intensity,
    int? levels,
    double? filterRadius,
    int? referenceHeight,
    double? halation,
    double? scatter,
    LensFlareSettings? lensFlare,
    bool? fireflySuppression,
    double? highlight,
  }) => BloomSettings(
    enabled: enabled ?? this.enabled,
    threshold: threshold ?? this.threshold,
    knee: knee ?? this.knee,
    intensity: intensity ?? this.intensity,
    levels: levels ?? this.levels,
    filterRadius: filterRadius ?? this.filterRadius,
    referenceHeight: referenceHeight ?? this.referenceHeight,
    halation: halation ?? this.halation,
    scatter: scatter ?? this.scatter,
    lensFlare: lensFlare ?? this.lensFlare,
    fireflySuppression: fireflySuppression ?? this.fireflySuppression,
    highlight: highlight ?? this.highlight,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BloomSettings &&
          other.enabled == enabled &&
          other.lensFlare == lensFlare &&
          other.threshold == threshold &&
          other.knee == knee &&
          other.intensity == intensity &&
          other.levels == levels &&
          other.filterRadius == filterRadius &&
          other.halation == halation &&
          other.scatter == scatter &&
          other.referenceHeight == referenceHeight &&
          other.fireflySuppression == fireflySuppression &&
          other.highlight == highlight;

  @override
  int get hashCode => Object.hash(
    enabled,
    lensFlare,
    threshold,
    knee,
    intensity,
    levels,
    filterRadius,
    halation,
    scatter,
    referenceHeight,
    fireflySuppression,
    highlight,
  );
}

/// The reflections a lens throws from a bright light — `P2`.
///
/// **Drawn from the glow, and so only where something blooms.** The bloom
/// chain has already found what is bright and spread it; reading it again at
/// positions mirrored through the middle of the frame is what puts each ghost
/// where the light's reflection between two lens elements would land. A
/// frame with nothing over the bloom threshold has no flare, which is the
/// right answer, and a frame with the bloom off has none at all.
///
/// The ghosts thin out towards the edges and none is drawn past the frame,
/// and each one's three channels are taken a little apart along its line,
/// the fringe a coated lens leaves on its reflections. The ring is every
/// light at [haloRadius] from the middle landing on the far side of it.
///
/// Added into the glow, so the composite scales it by the bloom's own
/// intensity and tone maps it with the rest of the light.
///
/// **A ghost is as soft as the glow it is drawn from.** Five levels at full
/// weight — the bloom's defaults — throw a small lamp's skirt half the frame
/// wide, and its reflections are as wide as that: a wash rather than a row
/// of discs. Fewer [BloomSettings.levels] or a [BloomSettings.scatter] below
/// one tighten the glow, and the ghosts with it.
final class LensFlareSettings {
  /// The flare off; when switched on, four ghosts at full intensity and a
  /// halo at half.
  const LensFlareSettings({
    this.enabled = false,
    this.intensity = 1.0,
    this.ghosts = 4,
    this.ghostSpacing = 0.35,
    this.haloRadius = 0.45,
    this.halo = 0.5,
    this.fringe = 0.004,
  });

  /// Whether a flare is drawn from the glow. Off by default, and off
  /// whenever the bloom is.
  final bool enabled;

  /// How much flare, against the glow it is drawn from.
  /// A unitless multiplier on the flare added to the frame.
  final double intensity;

  /// How many ghosts, up to eight.
  final int ghosts;

  /// How far apart the ghosts fall, as a fraction of the way from the light
  /// to the middle of the frame.
  final double ghostSpacing;

  /// The halo's radius, as a fraction of the frame's height.
  final double haloRadius;

  /// The halo's strength against the ghosts'. Nought draws no ring.
  /// A unitless multiplier against the ghosts.
  final double halo;

  /// How far apart a ghost's channels are taken, in screen widths.
  /// A fraction of the screen's width.
  final double fringe;

  /// Whether a flare is drawn at all.
  bool get isActive => enabled && intensity > 0.0 && ghosts > 0;

  /// Returns a copy with the given fields replaced; null leaves a field as
  /// it is.
  LensFlareSettings copyWith({
    bool? enabled,
    double? intensity,
    int? ghosts,
    double? ghostSpacing,
    double? haloRadius,
    double? halo,
    double? fringe,
  }) => LensFlareSettings(
    enabled: enabled ?? this.enabled,
    intensity: intensity ?? this.intensity,
    ghosts: ghosts ?? this.ghosts,
    ghostSpacing: ghostSpacing ?? this.ghostSpacing,
    haloRadius: haloRadius ?? this.haloRadius,
    halo: halo ?? this.halo,
    fringe: fringe ?? this.fringe,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LensFlareSettings &&
          other.enabled == enabled &&
          other.intensity == intensity &&
          other.ghosts == ghosts &&
          other.ghostSpacing == ghostSpacing &&
          other.haloRadius == haloRadius &&
          other.halo == halo &&
          other.fringe == fringe;

  @override
  int get hashCode => Object.hash(
    enabled,
    intensity,
    ghosts,
    ghostSpacing,
    haloRadius,
    halo,
    fringe,
  );
}

/// Whether [a] and [b] hold equal elements in the same order.
bool _sameList<T>(Iterable<T>? a, Iterable<T>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  final ib = b.iterator;
  for (final x in a) {
    ib.moveNext();
    if (x != ib.current) return false;
  }
  return true;
}

/// Whether [a] and [b] hold the same elements, in any order.
bool _sameSet<T>(Set<T>? a, Set<T>? b) =>
    identical(a, b) ||
    (a != null && b != null && a.length == b.length && a.containsAll(b));
