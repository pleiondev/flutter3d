/// `SubEmitter` — `F2`: a particle that sets off effects of its own at its
/// birth, through its life, at its death and when it lands.
///
///     dart test test/sub_emitter_test.dart
///
/// **A firework.** One spark is fired up and lives a second; it lays a trail
/// at sixty particles a second as it climbs and ends in a burst of thirty.
library;

import 'dart:typed_data';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor;
import 'package:flutter3d_particles/flutter3d_particles.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const ParticleEffect _ember = ParticleEffect(
  count: 1,
  emitter: SphereEmitter(speed: Range.exact(0.0)),
  lifetime: Range.exact(0.4),
  size: Range.exact(0.02),
  color: LinearColor(1.0, 0.6, 0.2),
);

const ParticleEffect _star = ParticleEffect(
  count: 30,
  emitter: SphereEmitter(speed: Range(4.0, 6.0)),
  lifetime: Range.exact(5.0),
  size: Range.exact(0.05),
  color: LinearColor(0.2, 0.6, 1.0),
);

const ParticleEffect _spark = ParticleEffect(
  count: 1,
  emitter: ConeEmitter(speed: Range.exact(20.0), halfAngle: 0.0),
  lifetime: Range.exact(1.0),
  size: Range.exact(0.1),
  color: LinearColor(1.0, 1.0, 1.0),
  subEmitters: <SubEmitter>[
    SubEmitter.trail(_ember, perSecond: 60.0),
    SubEmitter.death(_star, inheritVelocity: 1.0),
  ],
);

int _count(ParticleSystem system, bool Function(double r, double g) of) {
  final instances = Float32List(
    system.capacity * ParticleSystem.floatsPerInstance,
  );
  final n = system.writeInstances(instances);
  var count = 0;
  for (var i = 0; i < n; i++) {
    final base = i * ParticleSystem.floatsPerInstance;
    if (of(instances[base + 3], instances[base + 4])) count++;
  }
  return count;
}

bool _isEmber(double r, double g) => r == 1.0 && (g - 0.6).abs() < 1e-6;
bool _isStar(double r, double g) => (r - 0.2).abs() < 1e-6;

void main() {
  test('a spark lays its trail as it climbs', () {
    final system = ParticleSystem(seed: 7)
      ..burst(_spark, Vector3.zero(), direction: Vector3(0.0, 1.0, 0.0));
    for (var i = 0; i < 31; i++) {
      system.step(1.0 / 120.0);
    }
    // A quarter of a second and a step at sixty a second, each ember living
    // 0.4 s: fifteen laid and none gone yet. Mutation: drop the trail from
    // `step`.
    expect(_count(system, _isEmber), 15);
    expect(_count(system, _isStar), 0);
  });

  test('and ends in its burst, where it ended, moving as it moved', () {
    final system = ParticleSystem(seed: 7)
      ..burst(_spark, Vector3.zero(), direction: Vector3(0.0, 1.0, 0.0));
    for (var i = 0; i < 125; i++) {
      system.step(1.0 / 120.0);
    }
    // Mutation: drop the death sub-emitter from `step`; no stars.
    expect(_count(system, _isStar), 30);

    // The burst is centred on where the spark died, a second up at twenty
    // metres a second, and carries the spark's climb: its mean velocity is
    // the spark's, since a sphere's own speeds cancel out.
    final instances = Float32List(
      system.capacity * ParticleSystem.floatsPerInstance,
    );
    final n = system.writeInstances(instances);
    var sumY = 0.0;
    var stars = 0;
    for (var i = 0; i < n; i++) {
      final base = i * ParticleSystem.floatsPerInstance;
      if (!_isStar(instances[base + 3], instances[base + 4])) continue;
      sumY += instances[base + 1];
      stars++;
    }
    expect(sumY / stars, greaterThan(19.5));
  });

  test('a drop that lands splashes where it lands', () {
    const splash = ParticleEffect(
      count: 5,
      emitter: ConeEmitter(speed: Range(1.0, 2.0)),
      lifetime: Range.exact(3.0),
      size: Range.exact(0.02),
      color: LinearColor(0.2, 0.3, 0.9),
    );
    const drop = ParticleEffect(
      count: 1,
      emitter: SphereEmitter(speed: Range.exact(0.0)),
      lifetime: Range.exact(3.0),
      size: Range.exact(0.05),
      color: LinearColor(0.5, 0.5, 0.5),
      affectors: <ParticleAffector>[
        ParticleGravity.world(),
        ParticlePlaneCollision(),
      ],
      subEmitters: <SubEmitter>[SubEmitter.collision(splash)],
    );
    final system = ParticleSystem(seed: 3)..burst(drop, Vector3(0, 1, 0));
    // A metre's fall takes under half a second; a dead landing reports once.
    for (var i = 0; i < 90; i++) {
      system.step(1.0 / 120.0);
    }
    // Mutation: drop `step.collide` from `ParticlePlaneCollision`.
    expect(system.aliveCount, 6);
  });

  test('a birth sub-emitter fires as the burst is made', () {
    const flash = ParticleEffect(
      count: 2,
      emitter: SphereEmitter(speed: Range.exact(0.0)),
      lifetime: Range.exact(0.1),
      size: Range.exact(0.3),
      color: LinearColor(1.0, 1.0, 0.8),
    );
    const shell = ParticleEffect(
      count: 3,
      emitter: SphereEmitter(),
      lifetime: Range.exact(1.0),
      size: Range.exact(0.1),
      color: LinearColor(1.0, 0.2, 0.2),
      subEmitters: <SubEmitter>[SubEmitter.birth(flash)],
    );
    final system = ParticleSystem(seed: 1);
    expect(system.burst(shell, Vector3.zero()), 3);
    expect(system.aliveCount, 3 + 3 * 2);
  });

  test('an effect that sets itself off stops at the depth limit', () {
    final system = ParticleSystem(seed: 1)..burst(_echo, Vector3.zero());
    // The burst's own and one per generation below it, to `maxDepth`.
    expect(system.aliveCount, 1 + SubEmitter.maxDepth);
  });

  test('the same seed gives the same children', () {
    Float32List run() {
      final system = ParticleSystem(seed: 11)
        ..burst(_spark, Vector3.zero(), direction: Vector3(0.0, 1.0, 0.0));
      for (var i = 0; i < 130; i++) {
        system.step(1.0 / 120.0);
      }
      final out = Float32List(
        system.capacity * ParticleSystem.floatsPerInstance,
      );
      system.writeInstances(out);
      return out;
    }

    expect(run(), run());
  });

  test('an effect with no sub-emitters is untouched', () {
    expect(_ember.subEmitters, isEmpty);
    expect(SubEmitterTrigger.values, hasLength(4));
  });

  test('a trigger is found by its name, and an unknown one is not', () {
    // Mutation: compare names case-blind, or answer birth for anything — a
    // document naming a later version's trigger would fire the wrong one.
    for (final trigger in SubEmitterTrigger.values) {
      expect(SubEmitterTrigger.byName(trigger.name), same(trigger));
    }
    expect(SubEmitterTrigger.byName('ricochet'), isNull);
  });
}

ParticleEffect _echoOf(List<SubEmitter> subs) => ParticleEffect(
  count: 1,
  emitter: const SphereEmitter(speed: Range.exact(0.0)),
  lifetime: const Range.exact(1.0),
  size: const Range.exact(0.1),
  color: const LinearColor(1.0, 1.0, 1.0),
  subEmitters: subs,
);

/// Five generations deep, each setting off the next at its birth: more than
/// [SubEmitter.maxDepth] lets through.
final ParticleEffect _echo = () {
  var effect = _echoOf(const <SubEmitter>[]);
  for (var i = 0; i < 5; i++) {
    effect = _echoOf(<SubEmitter>[SubEmitter.birth(effect)]);
  }
  return effect;
}();
