import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter3d/flutter3d.dart';

import '../declarative/scene_widgets.dart' show EnvironmentSource;

/// The light a `ModelViewer3D` lights its model with: what its surfaces
/// reflect, and so what a metal or a varnish looks like.
///
/// **A preset or a sky of the application's own.** [neutral], the default,
/// is a soft grey room that shows a product's colour as it is; [studio] is a
/// bright ceiling and a dark floor, for gloss and edges; [outdoor] is a blue
/// sky over warm ground; [none] leaves the scene's flat ambient light. A
/// [sky] gradient of one's own is built the same way, and
/// [ViewerEnvironment.source] lights the model with a photograph: a studio
/// `.hdr`, a panorama, a model file's own light.
///
/// **Built on the device as a prefiltered cube**, once per viewer and again
/// when the environment or the device changes; a device without cube
/// textures keeps the flat ambient light. A gradient is a small cube
/// (`EnvironmentMap.fromSky`), thirty-two pixels a face, since it has no
/// detail to reflect; a [source] is built through `Environment3D` at
/// [sourceSize] a face, sharp enough to see the softboxes in a varnish. Not
/// drawn behind the model unless the viewer's `showsEnvironment` asks.
///
/// **An open set**, a final class with const instances, so a preset added in
/// a minor breaks nobody's `switch`.
@immutable
final class ViewerEnvironment {
  /// The light of [sky], a gradient from zenith through horizon to nadir,
  /// scaled by [intensity] when it is given (the scene's ambient
  /// illuminance, in lux).
  const ViewerEnvironment.sky(SkySettings this.sky, {this.intensity})
    : name = 'sky',
      source = null,
      rotation = 0.0;

  /// The light of [source] (an `.hdr` asset, a panorama's bytes, a model
  /// file's own image-based light), turned [rotation] radians about +Y and
  /// with the scene's ambient illuminance [intensity] in lux when it is
  /// given, as [ViewerEnvironment.sky]'s.
  const ViewerEnvironment.source(
    EnvironmentSource this.source, {
    this.intensity,
    this.rotation = 0.0,
  }) : name = 'source',
       sky = null;

  const ViewerEnvironment._(this.name, this.sky)
    : intensity = null,
      source = null,
      rotation = 0.0;

  /// The edge of a [source]'s cube, in pixels: large enough for a sharp
  /// reflection on a glossy product.
  static const int sourceSize = 256;

  /// No environment: the scene's flat ambient light, as a bare `Scene3D`
  /// has it. Told apart by its name ([isNone]), not by an empty [sky]: a
  /// [source] has no sky either.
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

  /// What it is called: a preset's name, `sky` for a gradient of the
  /// application's own, `source` for a [ViewerEnvironment.source].
  final String name;

  /// The gradient the light is built from; null for [none] and for a
  /// [source].
  final SkySettings? sky;

  /// The image the light is built from; null for a gradient and for
  /// [none].
  final EnvironmentSource? source;

  /// How far a [source]'s light is turned about +Y, in radians
  /// (`Scene.environmentRotation`); nought for a gradient.
  final double rotation;

  /// Whether this is [none], the flat ambient light with no environment.
  bool get isNone => name == 'none';

  /// The scene's ambient illuminance with this environment, in lux, which
  /// scales the environment's light; null leaves the scene's own.
  final double? intensity;

  @override
  bool operator ==(Object other) =>
      other is ViewerEnvironment &&
      other.name == name &&
      other.sky == sky &&
      other.source == source &&
      other.rotation == rotation &&
      other.intensity == intensity;

  @override
  int get hashCode => Object.hash(name, sky, source, rotation, intensity);

  @override
  String toString() => 'ViewerEnvironment.$name';
}
