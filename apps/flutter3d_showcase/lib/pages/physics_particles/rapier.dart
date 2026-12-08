// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// The same bodies, rays and switches on another physics engine: crates
/// stepped by rapier3d, one of them held kinematic and let go, and a ray
/// whose filter passes a pane of glass.
///
/// Quoted by `rapier.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_physics_rapier/flutter3d_physics_rapier.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// Which bit means what is the game's to say. Bodies are on bit zero, the
/// default; the glass is on bit two.
const int _kBodies = 1 << 0;
const int _kGlass = 1 << 2;

/// The `rapier` page: a stack of crates beside a red crate carried round in
/// a circle, and a ray fired across both through a pane of glass. Its check
/// is the ray's filter and the held crate's height.
final class RapierDemo extends ShowcaseDemo {
  late final PhysicsBackend _backend;
  late final CollisionWorld _world;
  late final RigidDynamics _dynamics;
  late final RigidBody _held;
  late final Collider _glass;
  final List<RigidBody> _bodies = <RigidBody>[];
  final List<MeshNode> _meshes = <MeshNode>[];
  late final MeshNode _beam;
  late final MeshNode _spot;

  /// Whether the red crate is held: kinematic, carried by the page. Let
  /// go, it flies on at the speed it was carried and falls.
  bool holding = true;

  /// Whether the ray stops at the glass. Off, its filter leaves the glass's
  /// layer out and the ray goes on to the crates behind it.
  bool seesGlass = false;

  /// The backend the page runs on: `rapier` where the library is built for
  /// this platform, the Dart reference where it is not.
  @visibleForTesting
  String get backendName => _backend.name;

  /// The red crate, for a test.
  @visibleForTesting
  RigidBody get held => _held;

  final RayHit _hit = RayHit();
  double _clock = 0.0;

  static const double _step = 1 / 60;
  static const double _heldHeight = 1.4;

  /// Where the ray starts and which way it goes: across the scene from the
  /// left, knee high, through the glass and into the stack.
  Vector3 get _rayFrom => Vector3(-3.5, 0.3, 0.0);
  Vector3 get _rayAlong => Vector3(1.0, 0.0, 0.0);

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 8.0
      ..pitch = 0.35
      ..yaw = 0.35;
    context.orbit.target.setValues(0.0, 0.8, 0.0);
  }

  @override
  Future<void> prepare(DemoContext context) async {
    // #region load
    // In a browser the crate is a WebAssembly module the package carries,
    // loaded once; natively the build hook made the library, and this
    // returns at once. Where neither is there, the page runs on the Dart
    // reference instead.
    try {
      await RapierPhysics.load();
    } on Object {
      // Not loaded: `isAvailable` stays false.
    }
    _backend = RapierPhysics.isAvailable
        ? const RapierPhysics()
        : const DartPhysics();
    // #endregion load
  }

  @override
  void dispose() {
    if (_dynamics case final RapierDynamics rapier) rapier.dispose();
  }

  @override
  Scene build(DemoContext context) {
    // #region world
    // The world says which backend steps it. Everything below is the same
    // code on Rapier and on the reference.
    _world = CollisionWorld(backend: _backend);
    _world.addBox(Vector3(0.0, -0.5, 0.0), Vector3(10.0, 1.0, 10.0));
    _dynamics = _backend.dynamics(DynamicsRequest(_world));
    // #endregion world

    final Scene scene = Scene()
      ..ambientIntensity = 0.3 * LightNode.legacyUnit
      ..add(
        _box(context, 'floor', Vector3(10.0, 1.0, 10.0), _floorColour)
          ..setPosition(0.0, -0.5, 0.0),
      )
      ..add(
        LightNode(name: 'sun', intensity: 2.5 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.3, -0.7, -0.4)),
      );

    // #region bodies
    // A stack of four crates, and a red one the page carries. A kinematic
    // body moves only as it is driven, and pushes what it meets as if it
    // had no end of mass.
    for (var i = 0; i < 4; i++) {
      _addBody(context, scene, Vector3(1.2, 0.3 + i * 0.62, 0.0), _crate);
    }
    _held = _addBody(
      context,
      scene,
      Vector3(0.0, _heldHeight, 1.2),
      _red,
      kinematic: true,
    );
    // #endregion bodies

    // #region glass
    // A pane standing between the ray and the crates, on a layer of its own.
    _glass = _world.add(
      Collider(
        shape: CollisionBox(Vector3(0.05, 1.0, 1.0)),
        position: Vector3(-1.5, 1.0, 0.0),
        layer: _kGlass,
      ),
    );
    // #endregion glass
    _world.update();

    scene
      ..add(
        _box(
          context,
          'glass',
          Vector3(0.1, 2.0, 2.0),
          LinearColor.fromSrgb(0.6, 0.8, 0.95, 0.35),
        )..setPosition(-1.5, 1.0, 0.0),
      )
      ..add(
        _beam = _box(
          context,
          'ray',
          Vector3(1.0, 0.03, 0.03),
          LinearColor.fromSrgb(1.0, 0.85, 0.2, 1.0),
        ),
      )
      ..add(
        _spot = _box(
          context,
          'hit',
          Vector3.all(0.12),
          LinearColor.fromSrgb(1.0, 0.3, 0.2, 1.0),
        ),
      );
    _cast();
    return scene;
  }

  static LinearColor get _floorColour =>
      LinearColor.fromSrgb(0.38, 0.42, 0.4, 1.0);
  static LinearColor get _crate => LinearColor.fromSrgb(0.6, 0.45, 0.28, 1.0);
  static LinearColor get _red => LinearColor.fromSrgb(0.85, 0.2, 0.15, 1.0);

  MeshNode _box(
    DemoContext context,
    String name,
    Vector3 size,
    LinearColor colour,
  ) => MeshNode(
    DeviceMesh.upload(context.device, CuboidShape(size: size).build()),
    RenderMaterial(name: name, baseColor: colour),
    name: name,
  );

  RigidBody _addBody(
    DemoContext context,
    Scene scene,
    Vector3 at,
    LinearColor colour, {
    bool kinematic = false,
  }) {
    final RigidBody body = _dynamics.add(
      RigidBody(
        world: _world,
        shape: CollisionBox(Vector3.all(0.3)),
        position: at,
        mass: 2.0,
        friction: 0.7,
        kinematic: kinematic,
        layer: _kBodies,
      ),
    );
    final MeshNode mesh = _box(
      context,
      'crate ${_bodies.length}',
      Vector3.all(0.6),
      colour,
    )..setPositionFrom(at);
    scene.add(mesh);
    _bodies.add(body);
    _meshes.add(mesh);
    return body;
  }

  @override
  void update(DemoContext context, double dt) {
    _clock += _step;
    // #region drive
    // The switch can be thrown at any time. Made kinematic, the crate stops
    // where it is; released, it keeps the speed it was carried at.
    if (_held.isKinematic != holding) _held.isKinematic = holding;
    if (holding) {
      // Carried round a circle at its own height: the page sets the
      // velocity, and the backend moves it there.
      final double a = _clock * 1.2;
      final Vector3 centre = Vector3(0.0, _heldHeight, 0.0);
      final Vector3 at = centre + Vector3(math.sin(a), 0.0, math.cos(a)) * 1.2;
      final Vector3 next =
          centre +
          Vector3(math.sin(a + 1.2 * _step), 0.0, math.cos(a + 1.2 * _step)) *
              1.2;
      _held.velocity.setFrom((next - at) / _step);
    }
    _dynamics.step(_step);
    _world.update();
    // #endregion drive
    for (var i = 0; i < _bodies.length; i++) {
      _meshes[i].setPositionFrom(_bodies[i].position);
    }
    _cast();
  }

  /// The ray's filter: every layer, or every layer but the glass.
  QueryFilter get _filter => seesGlass
      ? const QueryFilter()
      : const QueryFilter(mask: Layers.all & ~_kGlass);

  void _cast() {
    // #region ray
    // The filter's layers go to Rapier with the ray; a layer left out of
    // the mask is passed by, so the glass is not there for this ray.
    _hit.reset();
    _world.rayCast(_rayFrom, _rayAlong, 10.0, _hit, filter: _filter);
    // #endregion ray
    final double length = _hit.didHit ? _hit.distance : 10.0;
    _beam
      ..setScale(length, 1.0, 1.0)
      ..setPositionFrom(_rayFrom + _rayAlong * (length / 2));
    _spot.setPositionFrom(_hit.didHit ? _hit.point : _rayFrom);
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ChoiceControl(
      'Backend',
      options: <String>[
        if (_backend is RapierPhysics) 'Rapier' else 'Dart (no Rapier here)',
      ],
      index: () => 0,
      onChanged: (int _) {},
    ),
    ToggleControl(
      'Hold the red crate (kinematic)',
      value: () => holding,
      onChanged: (bool v) => holding = v,
    ),
    ToggleControl(
      'The ray stops at the glass',
      value: () => seesGlass,
      onChanged: (bool v) => seesGlass = v,
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) throw StateError('nothing reached the frame');
    // #region check
    // Rapier where it is built: a page that quietly fell back would show
    // the reference and call it Rapier.
    if (RapierPhysics.isAvailable && _backend.name != 'rapier') {
      throw StateError(
        'Rapier is built here but the page runs on '
        '${_backend.name}',
      );
    }
    // The filter that leaves the glass out meets a crate behind it; the one
    // that keeps every layer stops at the glass.
    final RayHit past = RayHit();
    final RayHit stopped = RayHit();
    _world
      ..rayCast(
        _rayFrom,
        _rayAlong,
        10.0,
        past,
        filter: const QueryFilter(mask: Layers.all & ~_kGlass),
      )
      ..rayCast(_rayFrom, _rayAlong, 10.0, stopped);
    if (!identical(stopped.collider, _glass) ||
        !past.didHit ||
        !_bodies.any((RigidBody b) => identical(b.collider, past.collider))) {
      throw StateError('the filter did not pass the glass');
    }
    // Held, the crate keeps its height with gravity on.
    if (!_held.isKinematic || (_held.position.y - _heldHeight).abs() > 1e-3) {
      throw StateError('the held crate is at ${_held.position}');
    }
    // #endregion check
  }
}
