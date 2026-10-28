/// Fireworks written as data: a rocket that leaves embers as it climbs and
/// ends in sparks, sparks that bounce off whatever the camera saw and strike
/// a glint where they land, and a ribbon behind every one of them.
///
/// Quoted by `sub_emitters_and_ribbons.md` and shown whole in the Source tab.
library;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_particles/flutter3d_particles.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

// #region document
/// Four effects in one `.f3dfx` file. The rocket names the other effects it
/// sets off: embers on its way up, sparks where it burns out. The sparks
/// collide with the depth the camera saw, and each landing sets off a glint.
/// A file with `subEmitters` in it is version 3.
const String fireworksDocument = '''
{
  "format": "f3d.effect",
  "version": 3,
  "effects": [
    {
      "name": "rocket",
      "count": 3,
      "lifetime": [0.9, 1.1],
      "size": 0.09,
      "color": [3.0, 2.2, 1.2, 1.0],
      "emitter": {"shape": "cone", "speed": [5.5, 6.5], "halfAngleDegrees": 14},
      "affectors": [{"type": "gravity"}],
      "subEmitters": [
        {"trigger": "trail", "effect": "embers", "perSecond": 14},
        {"trigger": "death", "effect": "sparks", "inheritVelocity": 0.3}
      ]
    },
    {
      "name": "embers",
      "count": 1,
      "lifetime": [0.3, 0.6],
      "size": 0.04,
      "color": [1.6, 0.6, 0.15, 1.0],
      "emitter": {"shape": "drift", "speed": [0.1, 0.3]},
      "affectors": [{"type": "fade"}]
    },
    {
      "name": "sparks",
      "count": 24,
      "lifetime": [1.6, 2.2],
      "size": 0.05,
      "color": [3.2, 1.4, 0.4, 1.0],
      "emitter": {"shape": "sphere", "speed": [1.5, 3.0]},
      "affectors": [
        {"type": "gravity"},
        {"type": "collide", "against": "depth", "bounce": 0.35,
         "friction": 0.3, "thickness": 0.4},
        {"type": "fade", "startsAt": 0.6}
      ],
      "subEmitters": [{"trigger": "collision", "effect": "glint"}]
    },
    {
      "name": "glint",
      "count": 3,
      "lifetime": [0.15, 0.3],
      "size": 0.035,
      "color": [3.0, 3.0, 2.4, 1.0],
      "emitter": {"shape": "cone", "speed": [0.6, 1.4], "halfAngleDegrees": 50},
      "affectors": [{"type": "fade"}]
    }
  ]
}
''';
// #endregion document

/// The `sub-emitters-and-ribbons` page: three rockets launched from the floor
/// beside a crate, over and over. Its check is the document read at version
/// 3 with its chain resolved, the rockets in the air and a ribbon following
/// each.
final class SubEmittersAndRibbonsDemo extends ShowcaseDemo {
  late final EffectDocument _document;
  late final ParticleEffect _rocket;
  late final ParticleSystem _particles;
  late final ParticleContributor _contributor;
  late final ParticleTrails _trails;
  late final ParticleTrailsNode _ribbons;
  late final SceneDepthReading _depth;
  late final CameraNode _eye;

  /// Whether the sparks collide with what the camera saw. Off, they fall
  /// through the crate and the floor, and nothing lands to strike a glint.
  bool collide = true;

  /// Glints struck since the page was built: each is a spark's landing.
  @visibleForTesting
  int get glints => _glints;
  int _glints = 0;

  double _cooldown = 0.0;

  /// The rockets go up from here, beside the crate.
  Vector3 get _pad => Vector3(-0.4, 0.05, 0.0);

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 7.0
      ..pitch = 0.3
      ..yaw = 0.4;
    context.orbit.target.setValues(0.0, 1.0, 0.0);
  }

  @override
  void dispose() => _depth.close();

  @override
  Scene build(DemoContext context) {
    _eye = context.camera;
    // #region read
    // Children are built before the effects that set them off, so the
    // rocket's sub-emitters hold the sparks, and the sparks hold the glint.
    _document = EffectDocument.parse(
      fireworksDocument,
      from: 'fireworks.f3dfx',
    );
    _rocket = _document['rocket']!.effect;
    // #endregion read

    // #region depth
    // The renderer reads back the depth of each frame it draws through
    // this view, and the sparks' collision reads it a frame or two later.
    _depth = context.renderer.createSceneDepthReading();
    _particles = ParticleSystem(capacity: 512, seed: 2026)..sceneDepth = _depth;
    // #endregion depth
    _contributor = ParticleContributor(_particles);
    context.renderer.renderSteps.addContributor(_contributor);

    // #region ribbons
    // A ribbon behind every live particle, tinted by its colour. When a
    // particle dies, its ribbon stays where it was laid and fades out.
    _trails = ParticleTrails(
      system: _particles,
      maxTrails: 160,
      trail: () => RibbonTrail(
        capacity: 24,
        lifetimeSeconds: 0.35,
        width: 0.03,
        spacing: 0.06,
      ),
    );
    _ribbons = ParticleTrailsNode(
      device: context.device,
      trails: _trails,
      name: 'ribbons',
    );
    // #endregion ribbons

    _particles.burst(_rocket, _pad);
    return Scene()
      ..ambientIntensity = 0.25 * LightNode.legacyUnit
      ..add(_ribbons)
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            CuboidShape(size: Vector3(8.0, 0.2, 8.0)).build(),
          ),
          RenderMaterial(
            name: 'floor',
            baseColor: LinearColor.fromSrgb(0.3, 0.32, 0.36, 1.0),
          ),
          name: 'floor',
        )..setPosition(0.0, -0.1, 0.0),
      )
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            CuboidShape(size: Vector3(1.2, 1.0, 1.2)).build(),
          ),
          RenderMaterial(
            name: 'crate',
            baseColor: LinearColor.fromSrgb(0.55, 0.4, 0.25, 1.0),
          ),
          name: 'crate',
        )..setPosition(0.7, 0.5, 0.0),
      )
      ..add(
        LightNode(name: 'sun', intensity: 2.0 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.3, -0.7, -0.4)),
      );
  }

  @override
  void update(DemoContext context, double dt) {
    // #region step
    // A system with no depth reading lets a depth collision pass through,
    // which is what the switch does.
    _particles
      ..sceneDepth = collide ? _depth : null
      ..update(dt);
    _ribbons.update(dt, _eye.readScenePosition());
    // #endregion step
    _countGlints();

    if (_particles.aliveCount == 0) {
      _cooldown -= dt;
      if (_cooldown <= 0.0) {
        _particles.burst(_rocket, _pad);
        _cooldown = 0.6;
      }
    }
  }

  // The rocket is generation 0, its embers and sparks 1, and only a spark's
  // landing makes a generation 2.
  final Set<Particle> _counted = Set<Particle>.identity();
  void _countGlints() {
    final Set<Particle> alive = Set<Particle>.identity();
    for (var i = 0; i < _particles.aliveCount; i++) {
      final Particle p = _particles.aliveAt(i);
      if (p.generation != 2) continue;
      alive.add(p);
      if (_counted.add(p)) _glints++;
    }
    _counted.retainAll(alive);
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ToggleControl(
      'Sparks collide with what the camera saw',
      value: () => collide,
      onChanged: (bool v) => collide = v,
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (!_contributor.isActive || frame.drawCalls < 1) {
      throw StateError('the fireworks did not reach the frame');
    }
    // #region check
    // A file that sets effects off is written at 3, so a version-2 reader
    // refuses it instead of drawing rockets that never burst.
    if (_document.writtenVersion != EffectDocument.formatVersion) {
      throw StateError('a document with sub-emitters is not written at 3');
    }
    final List<SubEmitter> rocket = _rocket.subEmitters;
    final ParticleEffect sparks = _document['sparks']!.effect;
    if (rocket.length != 2 ||
        rocket[0].trigger != SubEmitterTrigger.trail ||
        rocket[1].trigger != SubEmitterTrigger.death ||
        !identical(rocket[1].effect, sparks)) {
      throw StateError('the rocket does not set off its embers and sparks');
    }
    if (sparks.subEmitters.single.trigger != SubEmitterTrigger.collision ||
        !sparks.affectors.any((a) => a is ParticleDepthCollision)) {
      throw StateError('the sparks do not land on the depth and glint');
    }
    // One frame in, the rockets are climbing and each drags a ribbon.
    if (_particles.aliveCount < 3 || _trails.following < 3) {
      throw StateError(
        '${_particles.aliveCount} particles, ${_trails.following} ribbons',
      );
    }
    // #endregion check
  }
}
