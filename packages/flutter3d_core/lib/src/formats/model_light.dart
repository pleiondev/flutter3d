// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;

import 'package:flutter3d_foundation/flutter3d_foundation.dart' show LightType;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show LinearColor;
import 'package:vector_math/vector_math.dart' show Quaternion;

/// A punctual light, decoded from `KHR_lights_punctual` or held for a
/// writer to encode into it — `fmt-28`'s own row.
///
/// **Values, not watts.** `intensity` is exactly the number the extension
/// carries — lux for [LightType.directional], candela for
/// [LightType.point]/[LightType.spot] — and this class does no
/// unit conversion of its own; a caller feeding it to a renderer with a
/// different convention does that conversion at the seam, not here.
final class ModelLight {
  /// A light of [type]; every other field defaults to the extension's own
  /// default, the outer cone to a quarter of a half turn.
  ModelLight({
    required this.type,
    this.color = LinearColor.white,
    this.intensity = 1.0,
    this.range,
    this.innerConeAngle = 0.0,
    double? outerConeAngle,
    this.name,
  }) : outerConeAngle = outerConeAngle ?? math.pi / 4;

  /// The light's shape: directional, point or spot.
  final LightType type;

  /// Linear RGB, the same convention every other colour in the engine uses.
  /// Alpha is not read.
  final LinearColor color;

  /// Lux for [LightType.directional], candela otherwise. The
  /// specification's own default when a file omits the key.
  final double intensity;

  /// Distance at which a point or spot light stops contributing, or null
  /// for unbounded — the specification's own default when the key is
  /// absent, kept as `null` rather than folded into a number so a writer
  /// can tell "the file said no limit" from "the file said a very large
  /// number" and omit the key again rather than inventing one.
  /// In metres.
  final double? range;

  /// Spot-only: the angle, in radians, inside which a spot is at full
  /// intensity. Meaningless for the other two [type]s and kept anyway,
  /// since [LightType.point]/[LightType.directional] never read
  /// it and a writer only emits it for a spot.
  final double innerConeAngle;

  /// Spot-only: the angle, in radians, past which a spot contributes
  /// nothing. Defaults to the specification's own quarter turn over four —
  /// 45 degrees.
  final double outerConeAngle;

  /// The light's `name` in the file; null when it has none.
  final String? name;

  @override
  String toString() =>
      'ModelLight(${name ?? type.name}, ${type.name}, '
      'intensity: $intensity)';
}

/// An image-based light, decoded from `EXT_lights_image_based`: the
/// environment a file says its model is lit by.
///
/// **References, not pixels.** [specularImages] holds, for each level of a
/// prefiltered cube from mirror to rough, the indices of its six faces into
/// the document's `images`, in the extension's order (+X, −X, +Y, −Y, +Z,
/// −Z) — the order a cube upload takes. `EnvironmentMap.fromImageLight`
/// decodes and uploads them; a document reader does not touch a device.
///
/// [rotation] and [intensity] are the extension's own: a turn of the
/// environment and a scale of its light. [irradianceCoefficients] are its
/// nine spherical-harmonic coefficients, red, green and blue each, kept for
/// a writer; the engine reads the diffuse term from the cube's roughest
/// level, as it does for every environment.
final class ModelImageLight {
  /// A light whose levels are [specularImages], [specularImageSize] texels
  /// a side at the sharpest; unturned and at full strength unless said.
  ModelImageLight({
    required this.specularImages,
    required this.specularImageSize,
    this.name,
    Quaternion? rotation,
    this.intensity = 1.0,
    this.irradianceCoefficients = const <List<double>>[],
  }) : rotation = rotation ?? Quaternion.identity();

  /// The light's name, as the file gives it.
  final String? name;

  /// For each level, sharpest first, its six faces' indices into the
  /// document's images.
  final List<List<int>> specularImages;

  /// The edge of the sharpest level, in texels.
  final int specularImageSize;

  /// How the environment is turned, as a unit quaternion.
  final Quaternion rotation;

  /// A unitless scale of the light it gives.
  final double intensity;

  /// Nine coefficients of three, or none where the file gave none.
  final List<List<double>> irradianceCoefficients;

  /// [rotation]'s turn about +Y, in radians: what `Scene.environmentRotation`
  /// takes, since a photographed environment is turned about its own up
  /// axis. A tilt the quaternion also holds is dropped.
  double get yaw {
    // Where the rotation carries +Z, from the quaternion's own matrix (its
    // third column), projected onto the ground plane.
    final Quaternion(:x, :y, :z, :w) = rotation;
    final forwardX = 2.0 * (x * z + w * y);
    final forwardZ = 1.0 - 2.0 * (x * x + y * y);
    return math.atan2(forwardX, forwardZ);
  }
}
