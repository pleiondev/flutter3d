import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter3d/flutter3d.dart';

/// The light a `ModelViewer3D` lights its model with: what its surfaces
/// reflect, and so what a metal or a varnish looks like.
///
/// **A preset or a sky of the application's own.** [neutral], the default,
/// is a soft grey room that shows a product's colour as it is; [studio] is a
/// bright ceiling and a dark floor, for gloss and edges; [outdoor] is a blue
/// sky over warm ground; [none] leaves the scene's flat ambient light. A
/// [sky] gradient of one's own is built the same way.
///
/// **Built on the device as a small prefiltered cube**
/// (`EnvironmentMap.fromSky`), thirty-two pixels a face, once per viewer and
/// again when the environment or the device changes; a device without cube
/// textures keeps the flat ambient light. Not drawn behind the model: what
/// shows there is the viewer's `background`.
///
/// **An open set**, a final class with const instances, so a preset added in
/// a minor breaks nobody's `switch`.
@immutable
final class ViewerEnvironment {
  /// The light of [sky], a gradient from zenith through horizon to nadir,
  /// scaled by [intensity] when it is given (the scene's ambient
  /// illuminance, in lux).
  const ViewerEnvironment.sky(SkySettings this.sky, {this.intensity})
    : name = 'sky';

  const ViewerEnvironment._(this.name, this.sky) : intensity = null;

  /// No environment: the scene's flat ambient light, as a bare `Scene3D`
  /// has it.
  static const ViewerEnvironment none = ViewerEnvironment._('none', null);

  /// A soft grey room, lighter above than below: a product's own colour,
  /// with no tint of the light's.
  static const ViewerEnvironment neutral = ViewerEnvironment._(
    'neutral',
    SkySettings(
      enabled: true,
      zenith: LinearColor(0.85, 0.85, 0.85),
      horizon: LinearColor(0.55, 0.55, 0.55),
      nadir: LinearColor(0.22, 0.22, 0.22),
      glowStrength: 0.0,
    ),
  );

  /// A bright ceiling over a dark floor: strong highlights along a
  /// product's edges and on a glossy finish.
  static const ViewerEnvironment studio = ViewerEnvironment._(
    'studio',
    SkySettings(
      enabled: true,
      zenith: LinearColor(1.0, 1.0, 1.0),
      horizon: LinearColor(0.3, 0.3, 0.3),
      nadir: LinearColor(0.04, 0.04, 0.04),
      glowStrength: 0.0,
    ),
  );

  /// A blue sky over warm ground: a car, a bicycle, a garden chair as they
  /// look outside.
  static const ViewerEnvironment outdoor = ViewerEnvironment._(
    'outdoor',
    SkySettings(
      enabled: true,
      zenith: LinearColor(0.22, 0.42, 0.85),
      horizon: LinearColor(0.75, 0.8, 0.86),
      nadir: LinearColor(0.28, 0.24, 0.2),
      glowStrength: 0.0,
    ),
  );

  /// The presets, in the order a picker lists them.
  static const List<ViewerEnvironment> presets = <ViewerEnvironment>[
    neutral,
    studio,
    outdoor,
    none,
  ];

  /// What it is called: a preset's name, or `sky` for one of the
  /// application's own.
  final String name;

  /// The gradient the light is built from; null for [none].
  final SkySettings? sky;

  /// The scene's ambient illuminance with this environment, in lux, which
  /// scales the environment's light; null leaves the scene's own.
  final double? intensity;

  @override
  bool operator ==(Object other) =>
      other is ViewerEnvironment &&
      other.name == name &&
      other.sky == sky &&
      other.intensity == intensity;

  @override
  int get hashCode => Object.hash(name, sky, intensity);

  @override
  String toString() => 'ViewerEnvironment.$name';
}
