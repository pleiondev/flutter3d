// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;

import 'package:flutter3d_foundation/flutter3d_foundation.dart' show LightType;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show LinearColor;
import 'package:vector_math/vector_math.dart';

import 'light_buffer.dart';
import 'scene.dart';
import 'scene_node.dart';

/// What shape an area light ([LightType.area]) is — `F18`: the rectangle it
/// always was, a tube or a disc.
///
/// A set a later version may add to, so a `final class`
/// with const values rather than an enum: compare against the values, not
/// with a `switch` that names every case.
final class AreaLightShape {
  const AreaLightShape._(this.name);

  /// A panel [LightNode.width] by [LightNode.height], emitting from its
  /// −Z face: a window, a softbox.
  static const AreaLightShape rectangle = AreaLightShape._('rectangle');

  /// A tube [LightNode.width] long along the node's local +X and
  /// [LightNode.height] across, emitting all round: a strip light, a neon
  /// bar, a fluorescent tube.
  ///
  /// Lit as the rectangle it shows each point, its length by its diameter,
  /// turned about its axis to face that point, so its diffuse is the exact
  /// integral over that rectangle and its highlight the same streak a panel
  /// draws. What it leaves out is the tube's roundness seen end on, which
  /// a tube much longer than it is wide hardly shows.
  static const AreaLightShape tube = AreaLightShape._('tube');

  /// A disc [LightNode.width] across along the node's local +X and
  /// [LightNode.height] along +Y (an ellipse where they differ), emitting
  /// from its −Z face as a panel does: a round softbox, a ring light, a
  /// downlight.
  ///
  /// Integrated as the octagon of its own area, so its diffuse is within a
  /// fraction of a per cent of the disc's and its highlight is round where
  /// a panel's is square.
  static const AreaLightShape disc = AreaLightShape._('disc');

  /// Every shape, in the order they are listed above.
  static const List<AreaLightShape> values = <AreaLightShape>[
    rectangle,
    tube,
    disc,
  ];

  /// The shape called [name], or null for a name this version does not know.
  static AreaLightShape? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The shape's name, as its constant is called, and what a file writes.
  final String name;

  @override
  String toString() => 'AreaLightShape.$name';
}

/// The bit masks [LightNode.channels] and [SceneNode.lightChannels] meet on.
///
/// Plain integers rather than an enum, because the whole point is that a
/// caller invents their own meanings: this engine knows that a bit set on
/// both sides means the light applies, and nothing about what the bit is
/// called. [all] and [none] are the two a caller does not have to invent.
abstract final class LightChannels {
  /// Every channel — what both sides default to, so channels cost nothing
  /// until somebody uses them.
  static const int all = 0xFFFFFFFF;

  /// No channel at all. A light set to this shines on nothing and an object
  /// set to it is lit by nothing but the ambient term — which is a stranger
  /// thing to want than it looks, and is here so that "off" has a spelling.
  static const int none = 0;

  /// The nth channel, counting from zero to 31: channels are a 32-bit mask,
  /// as render layers are.
  static int only(int index) {
    assert(index >= 0 && index < 32, 'a channel is a bit from 0 to 31');
    return 1 << index;
  }
}

/// A light placed in the scene graph.
///
/// Direction comes from the node's local -Z, the same forward axis cameras use,
/// so [SceneNode.lookAt] aims a spot light exactly as it aims a camera.
final class LightNode extends SceneNode {
  /// How many lights one draw is lit by in the forward pass: 8. A light past
  /// this is carried by the extra slots, then dropped — see
  /// `Scene.overflowingLights`.
  ///
  /// **A getter, not a constant**, since 1.0: the number is the shaders'
  /// array length, which a later minor may raise, and a constant's value is
  /// copied into whoever read it at compile time.
  static int get maxLights => LightBuffer.maxLights;

  /// How many lights past [maxLights] a frame can still carry, in the slots
  /// the clustered path reads: 24. A getter for the reason [maxLights] is.
  static int get maxExtraLights => LightBuffer.maxExtraLights;

  /// Whether this light reaches a mesh on [lightChannels] (a mesh's
  /// `lightChannels` mask): the test every pass applies before lighting it.
  bool reaches(int lightChannels) => LightBuffer.reaches(this, lightChannels);

  /// A white light of [type]; it casts shadows by default only when it is
  /// directional.
  ///
  /// [intensity] left null is [defaultIntensityFor] the type: the sun through
  /// a thin haze for a directional light, an ordinary bulb for a point, spot
  /// or area light.
  LightNode({
    this.type = LightType.directional,
    this.color = LinearColor.white,
    double? intensity,
    this.range = 0.0,
    bool? castsShadow,
    this.innerConeAngle = 0.0,
    this.outerConeAngle = math.pi / 4.0,
    this.radius = 0.0,
    super.name,
  }) : intensity =
           intensity ??
           defaultIntensityFor(type, outerConeAngle: outerConeAngle),
       castsShadow = castsShadow ?? type.base == LightType.directional;

  /// A light of [type] rated at [lumens] of luminous flux, converted once to
  /// the candela [intensity] holds — [Photometric.fromLumens] over the light's
  /// own cone.
  LightNode.lumens(
    double lumens, {
    LightType type = LightType.point,
    LinearColor color = LinearColor.white,
    double range = 0.0,
    bool? castsShadow,
    double innerConeAngle = 0.0,
    double outerConeAngle = math.pi / 4.0,
    double radius = 0.0,
    String? name,
  }) : this(
         type: type,
         color: color,
         intensity: Photometric.fromLumens(
           lumens,
           type: type,
           outerConeAngle: outerConeAngle,
         ),
         range: range,
         castsShadow: castsShadow,
         innerConeAngle: innerConeAngle,
         outerConeAngle: outerConeAngle,
         radius: radius,
         name: name,
       );

  /// What kind of light this is: directional, point, spot, area or a custom
  /// kind built on one of them.
  LightType type;

  /// The light's colour, in linear light — `LinearColor` since 1.0 (it was a
  /// mutable `Vector3`). Its alpha is ignored. Replaced whole:
  /// `light.color = const LinearColor(1.0, 0.8, 0.6)`.
  LinearColor color;

  /// Whether this light wants a shadow map.
  ///
  /// A request, not a promise: the renderer shadows a limited number of lights
  /// and asking does not put a light at the front of that queue. Clearing it
  /// is a promise, and on a directional light that used to be the half that
  /// was missing: the sun cast whether or not the flag said so, because only
  /// the cube shadows read it.
  ///
  /// **Left out of the constructor, it depends on [type]**: true for a
  /// directional light, false for a point, spot or area light. That is what
  /// every scene already drew, since the sun cast regardless and a point light
  /// cast only when asked. It is decided once, when the node is made;
  /// changing [type] afterwards leaves it as it was.
  bool castsShadow;

  /// How this light's own shadow is drawn, or null for the frame's
  /// `ShadowSettings` — which is every light until somebody sets one, so no
  /// picture moves for a scene that never does.
  ///
  /// Read only while [castsShadow] is set and the light holds a shadow: the
  /// first casting directional light of the frame, or a point, spot or area
  /// light the renderer gave an atlas row. See [LightShadow] for what each
  /// field replaces for each kind of light.
  LightShadow? shadow;

  /// Which channels this light shines on — `gfx-12n`'s own row.
  ///
  /// A bit mask meeting [SceneNode.lightChannels]: a light reaches an object
  /// when `light.channels & node.lightChannels` is not zero. Both default to
  /// every bit, so a scene that has never heard of channels is lit exactly as
  /// it was — which is checkable rather than asserted, since a frame with no
  /// channels takes the same fast path through the light selection it always
  /// did and packs the identical bytes.
  ///
  /// **What it is for**: a hero's flashlight that does not light the sky, an
  /// interior lamp that does not leak through a wall the renderer has no way
  /// to know is there. Both are cases where the right answer is not more
  /// shadow work but a statement about what a light is *for*.
  ///
  /// It is applied when the eight lights of a draw are chosen, so a light
  /// that cannot reach an object does not take one of its slots either. That
  /// is the difference between a channel and a check in the shader.
  int channels = LightChannels.all;

  /// How bright this light is: **lux** for a directional light, **candela**
  /// for a point, spot or area light — see [Photometric] (since 1.0; the
  /// engine's own unit before it, one of which is [legacyUnit]).
  ///
  /// The default is [defaultIntensityFor] the light's type.
  double intensity;

  /// What a directional light shines with when it is given no intensity, in
  /// lux: 15 000, the sun through a thin haze, which the default camera
  /// (f/4, 1/60 s, ISO 100) exposes as daylight.
  static const double sunIlluminance = 15000.0;

  /// The flux a point, spot or area light puts out when it is given no
  /// intensity, in lumens: an ordinary household bulb's 800.
  static const double lampLumens = 800.0;

  /// The intensity a light of [type] is made with when none is given:
  /// [sunIlluminance] lux for a directional light, and [lampLumens] for any
  /// other, in candela over the solid angle it covers ([Photometric.fromLumens]
  /// with the spot's [outerConeAngle]): about 63.7 cd for a point lamp. A
  /// plugin's own type takes its base's.
  static double defaultIntensityFor(
    LightType type, {
    double outerConeAngle = math.pi / 4.0,
  }) => switch (type.base) {
    LightType.directional => sunIlluminance,
    LightType.spot || LightType.area => Photometric.fromLumens(
      lampLumens,
      type: type.base,
      outerConeAngle: outerConeAngle,
    ),
    // A point, and any base a later release adds: a bulb's candela, the
    // unit every light but a directional one is measured in.
    _ => lampLumens / (4.0 * math.pi),
  };

  /// What one unit of the engine's pre-1.0 intensity is worth in lux, or in
  /// candela for a lamp: 5 790.583578 (`π × 1.6 × 1.2 × 960`). A light, an
  /// ambient or a sun written before 1.0 with `x` is `x * LightNode.legacyUnit`
  /// now.
  ///
  /// A conversion factor, not a default: a light made with no intensity
  /// takes [defaultIntensityFor] its type.
  static const double legacyUnit = 5790.583578; // π × 1843.2

  /// Distance at which a point or spot light stops contributing. Zero means
  /// unbounded, matching glTF's default.
  /// In metres.
  double range;

  /// How big a point light's bulb is, as a sphere of this radius in metres —
  /// since 1.0.0-rc.3. Nought, the default, is a point.
  ///
  /// **What it changes is the highlight.** A glossy surface shows a sphere
  /// as a round patch rather than a pinprick, wider the larger and nearer the
  /// bulb, with the same light spread over it: the specular reads the light
  /// from the point of the sphere nearest the mirror direction and widens its
  /// lobe by the angle the sphere subtends (Karis 2013), and the diffuse and
  /// the falloff stay a point's. Read by the metal-rough models; the others
  /// light a point. A spot, a directional or an area light ignores it. The
  /// shadow's own softness is `LightShadow.softness`.
  double radius;

  /// Half-angle from the spot axis to where the falloff starts, in radians.
  double innerConeAngle;

  /// Half-angle from the spot axis to where the light ends, in radians.
  double outerConeAngle;

  /// How wide the rectangle is, in metres, along the node's local +X —
  /// `gfx-77n`. Ignored by every other kind.
  double width = 1.0;

  /// How tall it is, along the node's local +Y.
  ///
  /// The rectangle faces the node's local −Z, the same forward axis a spot
  /// light aims down and a camera looks along, so [SceneNode.lookAt] aims a
  /// window at what it should be lighting exactly as it aims everything else.
  /// In metres. A [AreaLightShape.tube]'s diameter.
  double height = 1.0;

  /// The shape of an area light: [AreaLightShape.rectangle], as it always
  /// was, [AreaLightShape.tube] or [AreaLightShape.disc] — `F18`. Ignored by
  /// every other kind.
  AreaLightShape areaShape = AreaLightShape.rectangle;

  /// The rectangle's half-width vector in scene space, i.e. local +X scaled by
  /// half of [width]. Mutates and returns [out].
  ///
  /// A vector rather than a scalar, because the shader needs the rectangle's
  /// *roll* around its own normal and a number cannot carry it. The pair of
  /// these plus the centre is the whole rectangle: its corners are the centre
  /// plus and minus each of them.
  Vector3 readHalfWidth([Vector3? out]) {
    final result = out ?? Vector3.zero();
    final m = sceneMatrix.storage;
    result.setValues(m[0], m[1], m[2]);
    // Normalised and then scaled, so a node scaled by its parent does not
    // multiply the panel twice: the size is the light's own property and the
    // matrix is only being asked which way its axes point.
    if (result.length2 > 0.0) result.normalize();
    return result..scale(width * 0.5);
  }

  /// The half-height vector, local +Y scaled by half of [height].
  Vector3 readHalfHeight([Vector3? out]) {
    final result = out ?? Vector3.zero();
    final m = sceneMatrix.storage;
    result.setValues(m[4], m[5], m[6]);
    if (result.length2 > 0.0) result.normalize();
    return result..scale(height * 0.5);
  }

  /// World-space direction the light points, i.e. the node's local -Z.
  ///
  /// Normalizes [out] in place and returns it. `normalized()` would return a new
  /// vector and leave [out] holding the un-normalized value — a caller that reads
  /// its own variable instead of the return value then gets silently wrong data.
  Vector3 readDirection([Vector3? out]) {
    final result = out ?? Vector3.zero();
    final m = sceneMatrix.storage;
    result.setValues(-m[8], -m[9], -m[10]);
    if (result.length2 > 0.0) result.normalize();
    return result;
  }

  /// Direction *towards* the light, which is what shading maths wants.
  ///
  /// Mutates [out] so the returned vector and [out] are the same object. Getting
  /// this wrong inverts the light: surfaces facing the camera fall to N.L <= 0 and
  /// the scene renders as pure ambient.
  Vector3 readDirectionToLight([Vector3? out]) => readDirection(out)..negate();

  @override
  void onAttachedToScene(Scene scene) => scene.registerLight(this);

  @override
  void onDetachedFromScene(Scene scene) => scene.unregisterLight(this);
}

/// One light's shadow, where it differs from the frame's `ShadowSettings`
/// (41 R4).
///
/// **Every field is optional, and null is the frame's value.** A light with
/// `LightShadow(resolution: 256)` draws its shadow at 256 texels and takes
/// its bias, offset, reach and softness from the settings, as before. Each
/// field replaces the setting that already governs that light's kind, in
/// that setting's unit:
///
/// | field | directional light | point, spot or area light |
/// |---|---|---|
/// | [bias] | `bias`, normalized depth | `pointBias`, metres |
/// | [normalOffset] | `normalOffset`, metres | `pointNormalOffset`, texels |
/// | [resolution] | `resolution`, one cascade's tile | the face's side, at most `cubeResolution` |
/// | [distance] | `viewDistance`, metres from the camera | how far the shadow reaches from the light, metres |
/// | [softness] | `directionalLightRadius`, radians | `pointLightRadius`, metres |
///
/// **[resolution] on a lamp asks for fewer texels, never more.** The cube
/// atlas has one tile size, `ShadowSettings.cubeResolution`, and a light
/// with a smaller [resolution] draws into the corner of its tiles; one
/// asking for more is held to the tile. A sharper hero lamp is a larger
/// `cubeResolution` with the other lamps lowered, because the atlas is six
/// tiles across and six down and raising its tile for one light raises it
/// thirty-six times.
///
/// **[distance] on a lamp is where its shadow ends**, the far plane its
/// faces are drawn to. Null is the light's own `range`, or twenty metres
/// for an unbounded light, as the atlas has always used.
///
/// **[softness] is the emitter's size**, which is what widens a penumbra
/// away from a contact: a sun of a larger apparent radius, a lamp with a
/// wider bulb. On the sun a value above nought draws `ShadowFilter.pcss`
/// when the settings name no filter, as `directionalLightRadius` does. An
/// area light left null takes the radius of a disc of its own rectangle's
/// area, so a wider panel throws a softer shadow without being told.
///
/// Immutable, compared by value; replace it whole on the node.
final class LightShadow {
  /// A shadow with the given fields replaced; the rest are the frame's.
  const LightShadow({
    this.bias,
    this.normalOffset,
    this.resolution,
    this.distance,
    this.softness,
  });

  /// Depth bias: normalized depth for a directional light, metres for the
  /// others. Null is the frame's.
  final double? bias;

  /// How far along the surface normal a lookup moves before it is
  /// projected: metres for a directional light, texels of the face it lands
  /// on for the others. Null is the frame's.
  final double? normalOffset;

  /// The edge of one tile in texels: a cascade's for a directional light,
  /// one face's for the others (held to the atlas's own tile). Null is the
  /// frame's.
  final int? resolution;

  /// How far the shadow reaches, in metres: from the camera for a
  /// directional light's cascades, from the light for the others. Null is
  /// the frame's, or the light's range.
  final double? distance;

  /// The emitter's size: radians for a directional light, metres for the
  /// others. Null is the frame's, or an area light's own size.
  final double? softness;

  /// A copy with the given fields replaced, and each `clear…` field back to
  /// null, the frame's.
  LightShadow copyWith({
    double? bias,
    double? normalOffset,
    int? resolution,
    double? distance,
    double? softness,
    bool clearBias = false,
    bool clearNormalOffset = false,
    bool clearResolution = false,
    bool clearDistance = false,
    bool clearSoftness = false,
  }) => LightShadow(
    bias: clearBias ? null : (bias ?? this.bias),
    normalOffset: clearNormalOffset
        ? null
        : (normalOffset ?? this.normalOffset),
    resolution: clearResolution ? null : (resolution ?? this.resolution),
    distance: clearDistance ? null : (distance ?? this.distance),
    softness: clearSoftness ? null : (softness ?? this.softness),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LightShadow &&
          other.bias == bias &&
          other.normalOffset == normalOffset &&
          other.resolution == resolution &&
          other.distance == distance &&
          other.softness == softness;

  @override
  int get hashCode =>
      Object.hash(bias, normalOffset, resolution, distance, softness);

  @override
  String toString() =>
      'LightShadow(bias: $bias, normalOffset: $normalOffset, '
      'resolution: $resolution, distance: $distance, softness: $softness)';
}

/// Lumens, candela and lux — the units [LightNode.intensity] is in since 1.0
/// (decision 8 of the API review, `docs/CONTRACTS.md` "Light").
///
/// **What a light is rated in.** A directional light in lux, the illuminance
/// on a surface facing it: about 100 000 for direct sun, 1 000 to 10 000 for
/// an overcast day, 500 for a bright office. A point, spot or area light in candela, its
/// luminous intensity along its axis: about 100 for a 1 200 lm bulb. A box's
/// lumens are converted once, by [fromLumens], into what the light holds.
/// The camera's exposure (`PhysicalCamera`, EV100) turns these absolute
/// values into a picture.
///
/// **The unit before 1.0, and why a picture does not change.** Until 1.0
/// [LightNode.intensity] was the engine's own number, and the physical
/// camera fixed what it was worth: one unit of illuminance was about
/// 5 790.6 lux (one unit of luminance 1 843.2 cd/m², and a white Lambertian
/// surface shows `E/π`). A light written before 1.0 with intensity `x` is
/// the same light at `x` times [LightNode.legacyUnit] now, which is
/// that number, and the renderer divides by it on the way to the shaders,
/// so the picture is the picture it was. An emissive strength of `x` is
/// `x` times `RenderMaterial.defaultEmissiveStrength` nits.
/// (`gfx-13n`'s own exchange rate, 800 lm to one unit, went with the old
/// unit: it was a matter of taste, and the physical camera's is a matter of
/// arithmetic.)
abstract final class Photometric {
  /// The illuminance an 800-lumen lamp — an ordinary bulb — gives a surface
  /// a metre away: `800 / 4π`, about 63.66 lux. A yardstick for scaling an
  /// emissive colour by a brightness someone stated in lux or nits; it was
  /// the engine's exchange rate for `Photometric.fromLux` before 1.0.
  static const double bulbAtOneMeter = 63.66197723675813;

  /// The luminous efficacy of monochromatic light at 540 THz (about
  /// 555 nm), lm/W: 683, exact, because the SI defines the candela by it
  /// (CGPM 1979, kept in the 2019 redefinition as K_cd). What a radiant
  /// watt is worth to the photopic eye at its most sensitive, and so what
  /// a spectrum weighted by the CIE luminosity function V(λ) is multiplied
  /// by to come out in lumens.
  static const double luminousEfficacy = 683.0;

  /// What [LightNode.intensity] holds for [lumens] of luminous flux, for a
  /// light of [type]: candela for a point, spot or area light, spread over
  /// the solid angle it covers — the whole sphere for a point lamp, the cone
  /// (of half-angle [outerConeAngle]) for a spot, `π` for a one-sided
  /// Lambertian panel — and, for a directional light, which has no flux worth
  /// rating, the number itself as lux.
  static double fromLumens(
    double lumens, {
    LightType type = LightType.point,
    double outerConeAngle = math.pi / 4.0,
  }) => switch (type.base) {
    LightType.directional => lumens,
    LightType.point => lumens / (4.0 * math.pi),
    LightType.spot => lumens / _coneSteradians(outerConeAngle),
    // A rectangle emits from one face, as a Lambertian surface: its
    // intensity falls off as `cos θ` from the axis, and the flux into the
    // hemisphere is `π` times the axial candela, not `2π`.
    LightType.area => lumens / math.pi,
    _ => throw ArgumentError.value(type, 'type', 'has no lumens rating here'),
  };

  /// The lumens a light of [type] at [intensity] (candela, or lux for a
  /// directional light) puts out: [fromLumens] the other way.
  static double toLumens(
    double intensity, {
    LightType type = LightType.point,
    double outerConeAngle = math.pi / 4.0,
  }) => switch (type.base) {
    LightType.directional => intensity,
    LightType.point => intensity * 4.0 * math.pi,
    LightType.spot => intensity * _coneSteradians(outerConeAngle),
    LightType.area => intensity * math.pi,
    _ => throw ArgumentError.value(type, 'type', 'has no lumens rating here'),
  };

  /// The solid angle of a cone of half-angle [outerConeAngle], in steradians.
  ///
  /// `2π(1 − cos θ)`, clamped away from nothing: a cone of no width has no
  /// solid angle, and dividing a flux by it would make one lumen infinitely
  /// bright. The floor is a cone about a tenth of a degree across, which is
  /// narrower than any spot anybody aims and wide enough that the arithmetic
  /// stays finite.
  static double _coneSteradians(double outerConeAngle) {
    final angle = outerConeAngle.clamp(0.001, math.pi);
    return 2.0 * math.pi * (1.0 - math.cos(angle));
  }
}
