/// What lies on the bottom to be found, and the bags of air that bring it
/// up: open at the foot, so as a bag rises and the water's weight on it
/// lessens, the air in it swells — Boyle's law — until it is full and the
/// rest spills out under its rim.
library;

import 'dart:math' as math;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_effects/flutter3d_effects.dart';
import 'package:flutter3d_elements/flutter3d_elements.dart' show Solid;
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';

import 'diver.dart' show squeezeAt;
import 'looks.dart';
import 'terrain.dart';
import 'wreck.dart' show wreckFloor;

/// A thing on the bottom worth bringing up.
final class Find {
  /// A find called [name], held as [body] and drawn by [look].
  Find(this.name, this.body, this.look);

  /// What the panel calls it.
  final String name;

  /// The find as the world holds it.
  final NativeBody body;

  /// What draws the find, placed where [body] is each frame.
  final SceneNode look;

  /// Whether it has been lifted into the boat.
  bool aboard = false;

  /// How long it has hung at the surface under its bag, s, waiting for the
  /// boat to come round for it.
  double surfaced = 0.0;

  /// Whether it is aboard and how long it has hung at the surface, for a
  /// snapshot; [restore] reads it back.
  Map<String, Object?> save() => <String, Object?>{
    'aboard': aboard,
    'surfaced': surfaced,
  };

  /// Back to what [save] wrote; whether it is in the world and the scene
  /// is the dive's to put right.
  void restore(Object? saved) {
    if (saved case {'aboard': final bool aboard, 'surfaced': final num up}) {
      this.aboard = aboard;
      surfaced = up.toDouble();
    }
  }
}

/// What a find is made of: its [solid] — its shape, the material it is
/// cast, turned or built of, and the water its whole outside displaces —
/// and its [mass], the solid's own and whatever it holds.
typedef FindMakeup = ({Solid solid, double mass});

/// The bronze head: hollow-cast in tin bronze, its wall a centimetre and a
/// bit thick, as a lost-wax casting's is.
FindMakeup bronzeHead() {
  final solid = Solid.of(
    const NativeShape.sphere(0.2),
    Materials.phosphorBronze,
    wall: 0.012,
  );
  return (solid: solid, mass: solid.mass);
}

/// The ship's bell: tin bronze, its metal a centimetre thick.
FindMakeup shipsBell() {
  final solid = Solid.of(
    const NativeShape.cylinder(0.18, 0.17),
    Materials.phosphorBronze,
    wall: 0.01,
  );
  return (solid: solid, mass: solid.mass);
}

/// About three fifths of a heap of coins is metal, the rest the gaps
/// between them.
const double _coinsPacked = 0.6;

/// The chest: oak boards 25 mm thick, and silver coins a hand deep over the
/// floor of its hold.
FindMakeup coinChest() {
  const wall = 0.025, coinsDeep = 0.08;
  final half = Vector3(0.3, 0.2, 0.2);
  final solid = Solid.of(NativeShape.box(half), Materials.oak, wall: wall);
  final coins =
      4.0 *
      (half.x - wall) *
      (half.z - wall) *
      coinsDeep *
      _coinsPacked *
      Materials.silver.mechanical!.density!.value;
  return (solid: solid, mass: solid.mass + coins);
}

/// The amphora: fired clay a little over a centimetre thick, its hold full
/// of sand, so it is heavier than the water it displaces.
FindMakeup sandedAmphora() {
  const wall = 0.012, radius = 0.15, half = 0.3;
  final solid = Solid.of(
    const NativeShape.cylinder(radius, half),
    Materials.brick,
    wall: wall,
  );
  final hold =
      math.pi * (radius - wall) * (radius - wall) * 2.0 * (half - wall);
  final sand = hold * Materials.sand.mechanical!.density!.value;
  return (solid: solid, mass: solid.mass + sand);
}

/// The finds, laid where they lie.
final class Finds {
  /// The finds laid on the bottom of the world, drawn into [scene] with
  /// [looks]' models in [floor]'s light, their meshes uploaded to [device].
  Finds(
    this._world,
    GraphicsDevice device,
    Scene scene,
    SeabedLook floor,
    ReefLooks looks,
  ) {
    // Each as heavy as what it is made of and what it holds, and held up
    // by the water its whole outside displaces.
    void lay(
      String name,
      FindMakeup makeup,
      SceneNode drawn,
      Vector3 at, {
      Quaternion? turn,
    }) {
      final body = _world.addBody(position: at, mass: makeup.mass);
      _world
        ..setShape(body, makeup.solid.shape)
        ..setMaterial(body, makeup.solid.material);
      if (turn != null) _world.setOrientation(body, turn);
      final node = SceneNode(name: name)..add(drawn);
      scene.add(node);
      finds.add(Find(name, body, node));
    }

    SceneNode turned(MeshData mesh, String name, Vector4 color) =>
        SceneNode(name: name)..add(
          MeshNode(
            DeviceMesh.upload(device, mesh),
            floor.under(
              name,
              LinearColor.fromSrgb(color.x, color.y, color.z, color.w),
              roughness: 0.6,
            ),
          ),
        );

    // A bronze head, hollow-cast, fallen down the reef's wall: a bust
    // modelled in marble, its picture's veins under a bronze gone green.
    lay(
      'bronze head',
      bronzeHead(),
      looks.bust.dress(
          floor,
          name: 'bronze head',
          recolour: (_) => Vector4(0.30, 0.40, 0.30, 1.0),
          roughness: 0.5,
        )
        ..setPosition(0, -0.2, 0)
        ..setScale(0.85, 0.85, 0.85),
      _onFloor(23.5, 21.0, 0.2),
    );
    // The ship's bell, by its stern: turned bronze, a crown to hang it by.
    lay(
      'ship\'s bell',
      shipsBell(),
      turned(_bell(), 'ship\'s bell', Vector4(0.38, 0.40, 0.26, 1.0)),
      _onFloor(37.0, 30.5, 0.17),
    );
    // A chest of coins in the hold, its wood darkened by the sea.
    lay(
      'chest',
      coinChest(),
      looks.chest.dress(
          floor,
          name: 'chest',
          recolour: (_) => Vector4(0.62, 0.62, 0.52, 1.0),
        )
        ..setPosition(0, -0.2, 0)
        ..setScale(0.64, 0.9, 0.77),
      Vector3(44.5, wreckFloor + 0.5, 34.8),
    );
    // An amphora on the plain, half in the sand.
    lay(
      'amphora',
      sandedAmphora(),
      turned(_amphora(), 'amphora', Vector4(0.55, 0.32, 0.20, 1.0)),
      _onFloor(50.0, 24.0, 0.15),
      turn: _turn(Vector3(0, 0, 1), 1.3),
    );
  }

  /// A surface turned from [profile], (radius, height) pairs.
  static MeshData _lathe(List<(double, double)> profile) => LatheShape(
    profile: <Vector2>[for (final (r, y) in profile) Vector2(r, y)],
    segments: 24,
  ).build();

  /// A ship's bell, its mouth down, 0.36 m across and 0.34 m high about its
  /// middle: the inside of its mouth up to the crown, then its outside down
  /// to the lip and back up its waist and shoulder to the crown.
  static MeshData _bell() => MeshData.merge(<MeshData>[
    _lathe(<(double, double)>[
      (0.0, 0.10),
      (0.09, 0.09),
      (0.13, -0.04),
      (0.16, -0.15),
      (0.18, -0.17),
      (0.182, -0.155),
      (0.16, -0.10),
      (0.135, -0.02),
      (0.122, 0.06),
      (0.115, 0.12),
      (0.095, 0.155),
      (0.05, 0.17),
      (0.0, 0.172),
    ]),
    const TorusShape(
      radius: 0.035,
      tubeRadius: 0.012,
      segments: 16,
      tubeSegments: 8,
    ).build().transformed(
      Matrix4.compose(
        Vector3(0, 0.2, 0),
        _turn(Vector3(1, 0, 0), math.pi / 2),
        Vector3(1, 1, 1),
      ),
    ),
  ]);

  /// An amphora: a pointed toe, a body swelling to the shoulder, a long
  /// neck with a rolled rim, and a handle each side from neck to shoulder.
  static MeshData _amphora() => MeshData.merge(<MeshData>[
    _lathe(<(double, double)>[
      (0.0, -0.33),
      (0.025, -0.33),
      (0.035, -0.29),
      (0.08, -0.22),
      (0.13, -0.10),
      (0.15, 0.02),
      (0.14, 0.12),
      (0.10, 0.18),
      (0.05, 0.21),
      (0.042, 0.28),
      (0.055, 0.30),
      (0.05, 0.32),
      (0.0, 0.32),
    ]),
    for (final side in <double>[-1.0, 1.0])
      const TorusShape(
        radius: 0.05,
        tubeRadius: 0.013,
        segments: 16,
        tubeSegments: 8,
      ).build().transformed(
        Matrix4.compose(
          Vector3(side * 0.075, 0.215, 0),
          _turn(Vector3(1, 0, 0), math.pi / 2),
          Vector3(1.0, 1.0, 1.4),
        ),
      ),
  ]);

  final NativeWorld _world;

  /// Every find, in the order it was laid.
  final List<Find> finds = <Find>[];

  /// [lift] metres over the floor at (x, z).
  static Vector3 _onFloor(double x, double z, double lift) =>
      Vector3(x, floorAt(x, z) + lift, z);

  /// The find nearest [at] within [reach] that is not yet aboard.
  Find? nearest(Vector3 at, {double reach = 2.0}) {
    Find? best;
    var bestDistance = reach;
    for (final f in finds) {
      if (f.aboard) continue;
      final d = (_world.localPositionOf(f.body) - at).length;
      if (d < bestDistance) {
        bestDistance = d;
        best = f;
      }
    }
    return best;
  }
}

/// A lift bag: a body as big as the air in it, on a rope to what it lifts.
final class LiftBag {
  /// A folded bag in the world, drawn by its node.
  LiftBag(this._world, this._node);

  /// What it holds at most, litres, and how long its rope is, m.
  static const double most = 120.0, rope = 1.6;

  /// Smallest it is drawn and solid, m: a folded bag.
  static const double _folded = 0.08;

  final NativeWorld _world;
  final SceneNode _node;

  NativeBody? _body;
  NativeJoint? _rope;

  /// The find the bag is tied to, or null while it is folded.
  Find? lifting;

  /// The air in it, litres as at the surface.
  double air = 0.0;
  double _radius = _folded;

  /// Whether the bag is tied to a find.
  bool get inUse => lifting != null;

  /// Where the bag is in the world, or null while it is folded.
  Vector3? get position =>
      _body == null ? null : _world.localPositionOf(_body!);

  /// The bag's body while it is tied, for the pose record.
  NativeBody? get body => _body;

  /// The bag, its rope and what it lifts — as an index into [finds] — by
  /// their handles, with its air and how big it is.
  Map<String, Object?> save(List<Find> finds) => <String, Object?>{
    'body': _body?.raw,
    'rope': _rope?.raw,
    'lifting': lifting == null ? null : finds.indexOf(lifting!),
    'air': air,
    'radius': _radius,
  };

  /// Back to what [save] wrote, the world already restored under it.
  void restore(Object? saved, List<Find> finds) {
    if (saved is! Map) return;
    final body = saved['body'], rope = saved['rope'], find = saved['lifting'];
    _body = body is num ? NativeBody(body.toInt()) : null;
    _rope = rope is num ? NativeJoint(rope.toInt()) : null;
    lifting = find is num && find >= 0 && find < finds.length
        ? finds[find.toInt()]
        : null;
    air = (saved['air'] as num?)?.toDouble() ?? 0.0;
    _radius = (saved['radius'] as num?)?.toDouble() ?? _folded;
    _node.isVisible = lifting != null;
  }

  /// Tied to [find], its rope's length above it, folded and empty.
  void tie(Find find) {
    final at = _world.localPositionOf(find.body) + Vector3(0, rope, 0);
    final body = _world.addBody(position: at, mass: 2.0);
    _world
      ..setShape(body, const NativeShape.sphere(_folded))
      ..lockRotation(body);
    final joint = _world.createDistanceJoint(
      find.body,
      body,
      anchorA: _world.localPositionOf(find.body),
      anchorB: at,
    );
    _world
      ..setJointSpring(joint, JointSpring(hertz: 0.0, damping: 0.0))
      ..setJointLength(joint, length: rope, least: 0.0, most: rope);
    _body = body;
    _rope = joint;
    lifting = find;
    air = 0.0;
    _radius = _folded;
    _node.isVisible = true;
  }

  /// [litres] of surface air blown in.
  void fill(double litres) => air += litres;

  /// Cut loose, its air let go: it is folded and back with the diver.
  void untie() {
    if (_rope != null) _world.removeJoint(_rope!);
    if (_body != null) _world.removeBody(_body!);
    _rope = null;
    _body = null;
    lifting = null;
    air = 0.0;
    _node.isVisible = false;
  }

  /// The air in it at the depth it is under [level]: squeezed or swollen by
  /// the water's weight there, and past [most] spilled. The body is made
  /// as big as the air, so the sea lifts it by the water it displaces.
  void update(double level) {
    final body = _body;
    if (body == null) return;
    final p = _world.localPositionOf(body);
    final pressure = squeezeAt(_world, level - p.y);
    air = math.min(air, most * pressure);
    final litres = air / pressure;
    final radius = math.max(
      _folded,
      Portable.pow(3.0 * litres / 1000.0 / (4.0 * math.pi), 1.0 / 3.0),
    );
    if ((radius - _radius).abs() > 0.004) {
      _radius = radius;
      // A new shape does not wake a body the sea had let settle: the bag
      // and what it holds are woken to feel the lift they now have.
      _world
        ..setShape(body, NativeShape.sphere(radius))
        ..wake(body)
        ..wake(lifting!.body);
    }
    _node
      ..setPosition(p.x, p.y, p.z)
      ..setScale(radius, radius * 1.15, radius);
  }
}

/// A turn of [angle] about the unit [axis], with `Portable`'s sine and
/// cosine: `Quaternion.axisAngle` asks `dart:math`, whose last bits differ
/// between the VM and a browser.
Quaternion _turn(Vector3 axis, double angle) {
  final SinCos(:sin, :cos) = Portable.sinCos(angle * 0.5);
  return Quaternion(axis.x * sin, axis.y * sin, axis.z * sin, cos);
}
