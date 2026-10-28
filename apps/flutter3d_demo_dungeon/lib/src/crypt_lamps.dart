/// The crypt's lights given the shapes of what is burning: a torch's flame
/// as a short upright tube, a hanging lamp as a disc shining down, each
/// casting a shadow as soft as its own size.
///
/// **A point casts a shadow with an edge like a knife.** A flame is a hand
/// high and a lamp's globe a third of a metre across, and the shadow of a
/// pillar by either goes soft a little way from the pillar's foot. An area
/// light of the right size lights the room as the fire would, and its
/// `LightShadow.softness` is that size, so the penumbra is the fire's too.
library;

import 'package:flutter3d/flutter3d.dart'
    show AreaLightShape, LightNode, LightShadow, LightType, Scene;
import 'package:flutter3d_sim/flutter3d_sim.dart' show Level;
import 'package:vector_math/vector_math.dart';

/// What one kind of fixture's light is drawn as: its shape and size, and
/// how it is turned.
final class LampShape {
  /// A [shape] [width] by [height] metres, turned by [turn] in the light's
  /// own frame.
  const LampShape({
    required this.shape,
    required this.width,
    required this.height,
    required this.turn,
  });

  /// A tube, a disc or a panel.
  final AreaLightShape shape;

  /// Along the light's own +X, metres: a tube's length, a disc's diameter.
  final double width;

  /// Along its own +Y, metres: a tube's diameter.
  final double height;

  /// How the light is turned to stand the shape the right way: a tube
  /// along +X stood upright, a disc facing −Z turned to face the floor.
  final Quaternion turn;

  /// A torch's flame: a tube a hand and a half high and as thick as the
  /// cup, stood upright so it shines all round as a flame does.
  static final LampShape flame = LampShape(
    shape: AreaLightShape.tube,
    width: 0.16,
    height: 0.08,
    turn: Quaternion.axisAngle(Vector3(0.0, 0.0, 1.0), 1.5707963267948966),
  );

  /// A hanging lamp: its globe as a disc shining down on what is under it.
  static final LampShape globe = LampShape(
    shape: AreaLightShape.disc,
    width: 0.3,
    height: 0.3,
    turn: Quaternion.axisAngle(Vector3(1.0, 0.0, 0.0), 1.5707963267948966),
  );
}

/// The crypt's fixture lights as area lights, put on and taken off again.
///
/// **Only the drawing changes.** The fixture still drives each light's
/// brightness from its fire, which reads the intensity it was built with,
/// and the simulation never sees a light at all.
final class CryptLamps {
  /// The lamps of [scene], as [level]'s torches and lamps name them.
  CryptLamps(Level level, Scene scene)
    : _lights = <LightNode, LampShape>{
        for (final entity in level.entities)
          if (_shapeFor(entity.type) case final shape?)
            if (entity.string('light') case final name?)
              for (final light in scene.lights)
                if (light.name == name) light: shape,
      };

  final Map<LightNode, LampShape> _lights;
  final Map<LightNode, _AsBuilt> _asBuilt = <LightNode, _AsBuilt>{};

  /// The lights found and the shape each is drawn as.
  Map<LightNode, LampShape> get lights =>
      Map<LightNode, LampShape>.unmodifiable(_lights);

  /// Whether the shapes are on.
  bool get isOn => _asBuilt.isNotEmpty;

  static LampShape? _shapeFor(String type) => switch (type) {
    'torch' => LampShape.flame,
    'lamp' => LampShape.globe,
    _ => null,
  };

  /// Every light drawn as its shape, its shadow as soft as it is wide; with
  /// [on] false, every light as it was built.
  void dress({required bool on}) {
    if (on == isOn) return;
    if (!on) {
      for (final MapEntry(key: light, value: built) in _asBuilt.entries) {
        built.restore(light);
      }
      _asBuilt.clear();
      return;
    }
    for (final MapEntry(key: light, value: shape) in _lights.entries) {
      _asBuilt[light] = _AsBuilt(light);
      light
        ..type = LightType.area
        ..areaShape = shape.shape
        ..width = shape.width
        ..height = shape.height
        ..shadow = (light.shadow ?? const LightShadow()).copyWith(
          softness: shape.width * 0.5,
        )
        ..setRotation(_turned(light, shape));
    }
  }

  Quaternion _turned(LightNode light, LampShape shape) {
    final built = _asBuilt[light]!.rotation;
    return built * shape.turn;
  }
}

/// What a light was before it was dressed, to put back.
final class _AsBuilt {
  _AsBuilt(LightNode light)
    : type = light.type,
      shape = light.areaShape,
      width = light.width,
      height = light.height,
      shadow = light.shadow,
      rotation = light.readRotation();

  final LightType type;
  final AreaLightShape shape;
  final double width;
  final double height;
  final LightShadow? shadow;
  final Quaternion rotation;

  void restore(LightNode light) {
    light
      ..type = type
      ..areaShape = shape
      ..width = width
      ..height = height
      ..shadow = shadow
      ..setRotation(rotation);
  }
}
