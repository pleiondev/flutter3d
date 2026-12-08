// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart'
    show Scene, SceneDepthReading;
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_matter/flutter3d_matter.dart'
    show WorldProperties, standardGravity;
import 'package:vector_math/vector_math.dart';

import 'emission.dart';
import 'flipbook.dart';
import 'light_emitter.dart';
import 'particle.dart';
import 'particle_affector.dart';
import 'particle_collision.dart' show ParticleDepthCollision;
import 'particle_effect.dart';
import 'particle_emitter.dart';
import 'particle_random.dart';

export 'emission.dart';
export 'particle_effect.dart';

/// Every particle in the world, and the one buffer they are drawn from.
///
/// ## One system, not one per effect
///
/// A system per effect means a draw call per effect, and on this engine a
/// pipeline change is the most expensive state change there is. Everything
/// additive can share a pool and a buffer, and then an explosion, its smoke and
/// the sparks off the wall behind it are one draw between them.
///
/// It also means the cap is global, which is the honest way to bound the cost:
/// a per-effect cap is a promise that no combination of effects can be
/// expensive, and no such promise is true.
///
/// ## No sorting
///
/// These are drawn additively, and addition does not care about order. That is
/// what makes a shared pool possible at all — a transparent pool would need
/// sorting by depth every frame, which for a few thousand particles is the
/// whole budget. It is also why smoke here is a dark additive haze rather than
/// a proper alpha-blended puff: the second needs sorting, and it is not worth a
/// second pipeline yet.
///
/// ## Where particles are
///
/// **In scene space**: float32 offsets from the drawn scene's origin
/// (`Scene.origin`), the space a node's transform is in and the GPU draws in
/// — see "Space" in `docs/CONTRACTS.md`. Every `Vector3` a burst or an
/// emission is placed at, and every particle's position, is there; a point
/// read off a node's `sceneMatrix` already is. A place in the world, a
/// [WorldPosition] in doubles, comes in through [burstInWorld],
/// [emitInWorld] and [emitTimedInWorld], which narrow it with
/// `Scene.toScene`. When the scene's origin moves, [shiftOrigin] moves the
/// particles with it; [followOrigin] calls it on every shift of a scene, once
/// however many owners ask.
final class ParticleSystem {
  /// [seed] makes the whole simulation reproducible: the same seed and the
  /// same sequence of `advance` calls give byte-identical particles, which is
  /// what a golden of a burning torch needs.
  ///
  /// [random] is still accepted and now only supplies that seed, because a
  /// `math.Random` cannot be re-seeded and per-particle streams need to be.
  /// Passing one is deprecated; pass a seed.
  ParticleSystem({this.capacity = 2048, math.Random? random, int? seed})
    : _random = ParticleRandom(
        seed ?? random?.nextInt(0x7FFFFFFF) ?? _defaultSeed,
      ),
      _pool = List<Particle>.generate(
        capacity,
        (_) => Particle(),
        growable: false,
      );

  /// The most particles that can be alive at once. Reached by dropping new
  /// ones, never by growing — a pool that grows under load allocates during
  /// exactly the frame that was already struggling.
  final int capacity;

  final List<Particle> _pool;
  final ParticleRandom _random;

  // What an emitter and an affector are handed, one of each per system and
  // set before every call, so a step allocates neither.
  late final ParticleBirth _birth = ParticleBirth(
    particle: _pool.isEmpty ? Particle() : _pool.first,
    origin: Vector3.zero(),
    direction: Vector3.zero(),
    random: _random,
  );
  late final ParticleStep _step = ParticleStep(
    particle: _pool.isEmpty ? Particle() : _pool.first,
    dt: 0.0,
  );

  /// The depth the camera last saw, which a [ParticleDepthCollision] among
  /// a particle's affectors collides with: `Renderer.createSceneDepthReading` of the
  /// renderer drawing the scene these particles are in, or null, the
  /// default, for none, which such a collision passes through — since
  /// 1.0.0-rc.3.
  ///
  /// The reading is the caller's to close. It holds the scene space the
  /// renderer drew, so a system that does not follow that scene's origin
  /// (`followOrigin`) collides in the wrong place once it moves.
  SceneDepthReading? sceneDepth;

  /// The world these particles are in: its gravity, which a
  /// [ParticleGravity] with no acceleration of its own falls by, and its
  /// wind, which a [ParticleDrag] slows them against.
  /// [WorldProperties.standard] until a game hands it its own —
  /// `CollisionWorld.properties`, a level's world.
  ///
  /// **The world's, and the particles only read it.** Each step hands its
  /// gravity and wind to every live particle, so a spark drops by the world
  /// it is in; an affector with an acceleration of its own keeps it, as a
  /// look rather than a law.
  WorldProperties get world => _world;
  WorldProperties _world = WorldProperties.standard;
  set world(WorldProperties value) {
    _world = value;
    _gravity = value.gravityMagnitude;
    _wind.setFrom(value.wind);
  }

  /// How hard [world] pulls the particles down, m/s².
  double get gravity => _gravity;
  double _gravity = standardGravity;

  /// Sets [world]'s gravity to [value] m/s² straight down, leaving the rest
  /// of it: for a game that has only a number — a `NativeWorld`'s
  /// `gravityMagnitude`.
  set gravity(double value) {
    if (value == _gravity) return;
    world = _world.copyWith(gravity: Vector3(0.0, -value, 0.0));
  }

  /// [world]'s wind, kept so the step does not copy it out of the world.
  final Vector3 _wind = Vector3.zero();

  /// Distinct per system when nobody says otherwise, so two systems in one
  /// application do not emit the same burst.
  static const int _defaultSeed = 0x5EED;

  /// How many particles this system has ever emitted.
  ///
  /// The key each particle's random stream is derived from, so a particle's
  /// values depend on *which emission it is* rather than on how many draws
  /// anything else has taken. That is what stops adding a property from
  /// shifting every particle born after it.
  int _ordinal = 0;

  /// How many emissions were refused because the pool was full.
  ///
  /// Reported rather than hidden: a number that climbs during ordinary play
  /// means the cap is wrong, and silence would make that invisible.
  int get dropped => _dropped;
  int _dropped = 0;

  /// Forgets the drop count.
  ///
  /// A number that climbs during ordinary play means the cap is wrong; a number
  /// that never resets means it climbed once, three levels ago, and nobody can
  /// tell whether it is still climbing.
  ///
  /// Which is who it is for: a game showing [dropped] on a debug overlay, that
  /// clears it when a level starts so the number on screen is about the level
  /// being played. Nothing here calls it, because nothing here plays twice.
  void resetDropped() => _dropped = 0;

  /// The place in the world the particles' scene-space positions are
  /// relative to: [WorldPosition.origin] until [shiftOrigin] moves it, and
  /// the scene's own while [followOrigin] follows one.
  WorldPosition get origin => _origin;
  WorldPosition _origin = WorldPosition.origin;

  /// Moves the origin to [to]: every live particle moves the other way in
  /// scene space by the difference, taken in doubles, so none moves in the
  /// world. The same call, with the same argument, as `Scene.shiftOrigin`
  /// and `CollisionWorld.shiftOrigin`.
  ///
  /// [followOrigin] calls it with every shift of a scene. Emitters placed in
  /// the local frame are the game's to move, as it moves everything else it
  /// placed.
  void shiftOrigin(WorldPosition to) {
    final offset = to.relativeTo(_origin);
    _origin = to;
    _shiftBy(offset.x, offset.y, offset.z);
  }

  void _shiftBy(double dx, double dy, double dz) {
    if (dx == 0.0 && dy == 0.0 && dz == 0.0) return;
    for (var i = 0; i < _alive; i++) {
      final p = _pool[i].position;
      p.setValues(p.x - dx, p.y - dy, p.z - dz);
    }
  }

  /// Moves the particles with every `Scene.shiftOrigin` of [scene], until
  /// the registration is cancelled: [shiftOrigin] to the shift's new origin,
  /// from the scene's origin when following begins.
  ///
  /// **The one way a system follows an origin.** A system can be wanted by
  /// two owners at once — the declarative `Particles3D` that draws it and a
  /// game that bursts into it and asks the engine to follow it too — and two
  /// handlers on one shift would move it twice. So the handler is this
  /// system's, one per scene: following a scene it already follows adds a
  /// holder, not a handler, and the handler goes when the last holder
  /// cancels.
  Registration followOrigin(Scene scene) {
    if (!_following.containsKey(scene)) _origin = scene.origin;
    final following = _following[scene] ??= _Following(
      scene.onOriginShift((shift) => shiftOrigin(shift.to)),
    );
    following.holders++;
    var cancelled = false;
    return Registration(() {
      if (cancelled) return;
      cancelled = true;
      if (--following.holders == 0) {
        following.handler.cancel();
        _following.remove(scene);
      }
    });
  }

  final Map<Scene, _Following> _following = Map<Scene, _Following>.identity();

  /// How many of [_pool] are alive. **The live ones are always `_pool[0.._alive)`.**
  ///
  /// A dense prefix rather than an `alive` flag scanned for. Death swaps the
  /// dying particle with the last live one, so the prefix stays packed at the
  /// cost of not preserving emission order — and nothing here depends on that
  /// order, because these draw additively and addition is commutative.
  ///
  /// What it buys, measured rather than assumed: `step`, `writeQuads` and
  /// `aliveCount` all walked the whole pool, so a big pool holding a small live
  /// set paid for every empty slot every frame. At the same ~220 live particles,
  /// raising the capacity from 256 to 3000 cost 9x in `step`, 17x in
  /// `writeQuads` and 13x in `aliveCount`. That is the scan, not the layout —
  /// which is why this is a dense prefix and not a rewrite into
  /// structure-of-arrays. See `tool/bench/particle_bench.dart`.
  int _alive = 0;

  /// How many are alive, in constant time.
  ///
  /// It used to be a scan of the whole pool, and it is called every frame from
  /// `ParticleContributor.isActive`. At the dungeon's capacity of 3000 with
  /// about 220 alive that was measured at 2.7us a frame to answer a question
  /// the system already knew — see `tool/bench/particle_bench.dart`.
  int get aliveCount => _alive;

  /// The [i]th live particle, below [aliveCount], in no lasting order: a
  /// death moves the last live one into the dead one's place.
  ///
  /// **The same object for the particle's whole life**, so a caller may key
  /// what it keeps per particle on it (`ParticleTrails` does); the pool
  /// hands it out again once the particle dies, born with an age of nought.
  /// Read it, and leave the writing to the affectors.
  Particle aliveAt(int i) {
    RangeError.checkValidIndex(i, null, 'i', _alive);
    return _pool[i];
  }

  /// Keeps [effect] emitting from [key] until told otherwise.
  ///
  /// What [update] drains. Nothing is emitted here: the rate is recorded for
  /// this frame and spent inside each sub-step, so a burst at 30 Hz is not one
  /// fat clump where 120 Hz gives four thin ones — what a frame-at-once
  /// emission (`emitFor`, removed in 1.0) could not deliver.
  ///
  /// [key] identifies the source — a torch, a smoking wreck — so each keeps
  /// its own fractional remainder: a rate below one particle per sub-step
  /// still lights.
  ///
  /// Re-stating a rate replaces the previous one, so calling this every frame —
  /// which is what a game does — is how a torch stays lit, and *not* calling it
  /// is how it goes out.
  ///
  /// For an emission that stops itself, see [emitTimed].
  void emit(
    Object key,
    ParticleEffect effect,
    Vector3 at, {
    required double perSecond,
    Vector3? direction,
  }) {
    if (perSecond <= 0.0) {
      _rates.remove(key);
      return;
    }
    if (key is LightEmitter) _emitters.add(key);
    _rates[key] = Emission(
      effect: effect,
      origin: at.clone(),
      perSecond: perSecond,
      direction: direction,
    );
  }

  /// [emit] from a place in the world: [at] narrowed to [scene]'s space with
  /// `Scene.toScene`, the difference taken in doubles first.
  void emitInWorld(
    Object key,
    ParticleEffect effect,
    WorldPosition at, {
    required Scene scene,
    required double perSecond,
    Vector3? direction,
  }) => emit(
    key,
    effect,
    scene.toScene(at),
    perSecond: perSecond,
    direction: direction,
  );

  /// Emits from [key] for [seconds] and then stops on its own.
  ///
  /// The plume of smoke an explosion leaves behind, or the sparks off a wall
  /// that has just been hit: something that runs for a known time and that
  /// nobody wants to have to remember to switch off.
  ///
  /// **Call this once, not every frame.** That is the whole reason it is a
  /// separate method from [emit] rather than a `duration` argument on it. The
  /// two are called in opposite ways — [emit] is re-stated every frame and goes
  /// out when the caller stops saying it, this one is stated once and goes out
  /// by itself — and a single method taking both would have to guess which the
  /// caller meant. It guesses wrong in a way nothing catches: re-stating a
  /// countdown every frame resets the very clock that was supposed to end it,
  /// so the emission never stops and the pool fills up. The symptom is every
  /// other effect in the game quietly losing its particles to the cap.
  ///
  /// Calling it again does restart it, which is what re-firing a rocket should
  /// do.
  void emitTimed(
    Object key,
    ParticleEffect effect,
    Vector3 at, {
    required double perSecond,
    required double seconds,
    Vector3? direction,
  }) {
    if (perSecond <= 0.0 || seconds <= 0.0) {
      _rates.remove(key);
      return;
    }
    if (key is LightEmitter) _emitters.add(key);
    _rates[key] = Emission(
      effect: effect,
      origin: at.clone(),
      perSecond: perSecond,
      direction: direction,
      remainingSeconds: seconds,
    );
  }

  /// [emitTimed] from a place in the world: [at] narrowed to [scene]'s space
  /// with `Scene.toScene`. For a game that keeps where things happened as
  /// `WorldPosition`s: the plume over a wreck it placed in the world.
  void emitTimedInWorld(
    Object key,
    ParticleEffect effect,
    WorldPosition at, {
    required Scene scene,
    required double perSecond,
    required double seconds,
    Vector3? direction,
  }) => emitTimed(
    key,
    effect,
    scene.toScene(at),
    perSecond: perSecond,
    seconds: seconds,
    direction: direction,
  );

  /// Advances the simulation by [dt] in fixed sub-steps.
  ///
  /// **A fixed step, because a variable one is not the same simulation.** Drag
  /// is exponential and gravity is integrated; run the same effect at 30 Hz and
  /// at 120 Hz with the frame's own delta and the two diverge visibly — the
  /// flame is a different shape on a faster machine. The goldens needed this
  /// before it existed, which is why `golden_extras.dart` hand-rolls its own
  /// fixed loop.
  ///
  /// Emission is drained *inside* the loop, so particles from one frame are
  /// spread across its sub-steps rather than all born at its first instant.
  ///
  /// The remainder below [_stepSize] is left unsimulated rather than scaled
  /// into the last sub-step: scaling would make the step variable again, which
  /// is the thing being removed. At eight milliseconds it is not visible, and
  /// interpolating for render would need a second position buffer to fix
  /// something nobody can see.
  void update(double dt) {
    if (dt <= 0.0) return;
    _accumulator += dt;

    // A ceiling on sub-steps, because a debugger pause or a stalled frame hands
    // this a delta of several seconds and the loop would try to catch up all of
    // it — which takes longer than the stall did, and never finishes.
    var steps = 0;
    while (_accumulator >= _stepSize && steps < _maxSubSteps) {
      _drainEmitters(_stepSize);
      step(_stepSize);
      _accumulator -= _stepSize;
      steps++;
    }
    if (steps >= _maxSubSteps) _accumulator = 0.0;
  }

  /// One sub-step's worth of every standing rate.
  void _drainEmitters(double h) {
    if (_rates.isEmpty) return;
    List<Object>? spent;
    for (final entry in _rates.entries) {
      final emission = entry.value;

      // A timed emission emits for the part of this sub-step it is still
      // alive for, not for all of it. Without that, a duration of a tenth of a
      // second at 120 Hz would round up to the whole sub-step it expires in,
      // and a very short emission would be measurably longer than it asked.
      //
      // An emission is never seen here with its time already gone: it is
      // dropped at the end of the sub-step that spends it, and this runs once
      // per sub-step. So there is no expired case to handle, and a branch for
      // one would be a branch nothing can reach.
      var slice = h;
      final left = emission.remainingSeconds;
      if (left != null) {
        if (left < slice) slice = left;
        emission.remainingSeconds = left - h;
        if (emission.isSpent) (spent ??= <Object>[]).add(entry.key);
      }

      final owed = (_owed[entry.key] ?? 0.0) + emission.perSecond * slice;
      final whole = owed.floor();
      _owed[entry.key] = owed - whole;
      for (var i = 0; i < whole; i++) {
        _emitOne(
          emission.effect,
          emission.origin,
          emission.direction,
          entry.key,
        );
      }
    }
    // Removed after the walk, not during it: mutating the map being iterated
    // throws, and the throw would land in whichever frame first ran an
    // emission out — a crash whose trigger is a duration nobody was thinking
    // about.
    if (spent != null) {
      for (final key in spent) {
        stopEmitting(key);
      }
    }
  }

  /// Forgets a source's remainder, so a torch that is put out and relit does
  /// not owe particles from before.
  void stopEmitting(Object key) {
    _owed.remove(key);
    _rates.remove(key);
    // The emitter stays in `_emitters`. Its particles are still alive and still
    // casting light, and `step` drops it once they are gone — see the note
    // there. Removing it here is what used to leave a snuffed torch shining.
  }

  /// Simulated seconds per sub-step.
  ///
  /// A hundred and twenty, which is twice the common display rate: fast enough
  /// that a 60 Hz frame is two whole sub-steps rather than one and a
  /// remainder, and slow enough that a 30 Hz frame is four rather than eight.
  static const double _stepSize = 1.0 / 120.0;

  /// Sub-steps one [update] may take before it gives up and drops the rest.
  static const int _maxSubSteps = 8;

  double _accumulator = 0.0;
  final Map<Object, Emission> _rates = <Object, Emission>{};

  final Set<LightEmitter> _emitters = <LightEmitter>{};

  final Map<Object, double> _owed = <Object, double>{};

  /// One particle of [effect] from [source], or none when the pool is full.
  int _emitOne(
    ParticleEffect effect,
    Vector3 origin,
    Vector3? direction,
    Object? source,
  ) {
    final axis = direction == null || direction.length2 < 1e-12
        ? Vector3(0.0, 1.0, 0.0)
        : direction.normalized();
    final taken = _take();
    if (taken == null) {
      _dropped++;
      return 0;
    }
    _initialise(taken, effect, origin, axis);
    taken.source = source;
    _queueBirth(taken);
    return 1;
  }

  /// Emits one burst of [effect] at [at], in scene space.
  ///
  /// [direction] matters only to emitters that use it; it is normalised here so
  /// callers can pass a surface normal or a velocity without thinking about it.
  ///
  /// [source] is who the burst belongs to, and it is how a muzzle flash lights
  /// the wall: pass a [LightEmitter] and its [ParticleGlow] is fed by these
  /// particles for as long as they live, then fades and drops out of the walk
  /// on its own, the way a torch that has been put out does. Without one the
  /// burst belongs to nobody and lights nothing, which is what a puff of dust
  /// wants. It was the only answer this method had, so every flash and every
  /// explosion in the three games was dark however bright it was painted.
  ///
  /// Returns how many particles were actually emitted.
  int burst(
    ParticleEffect effect,
    Vector3 at, {
    Vector3? direction,
    Object? source,
  }) {
    final axis = direction == null || direction.length2 < 1e-12
        ? Vector3(0.0, 1.0, 0.0)
        : direction.normalized();
    // Only what asked to be measured. See [LightEmitter].
    if (source is LightEmitter) _emitters.add(source);

    var emitted = 0;
    for (var i = 0; i < effect.count; i++) {
      final particle = _take();
      if (particle == null) {
        _dropped += effect.count - i;
        break;
      }
      _initialise(particle, effect, at, axis);
      particle.source = source;
      _queueBirth(particle);
      emitted++;
    }
    // `F2`: what the burst's particles set off at their birth.
    _flushSubEmissions();
    return emitted;
  }

  /// [burst] at a place in the world: [at] narrowed to [scene]'s space with
  /// `Scene.toScene`, so a burst ten kilometres out lands where it is.
  int burstInWorld(
    ParticleEffect effect,
    WorldPosition at, {
    required Scene scene,
    Vector3? direction,
    Object? source,
  }) => burst(effect, scene.toScene(at), direction: direction, source: source);

  /// The next free slot, or null when the pool is full.
  ///
  /// Constant time: the live set is a dense prefix, so the first free slot is
  /// always the one just past it. This replaced a linear scan carrying a cursor
  /// across a burst, which was the best that could be done without compaction.
  Particle? _take() => _alive < _pool.length ? _pool[_alive++] : null;

  void _initialise(
    Particle particle,
    ParticleEffect effect,
    Vector3 origin,
    Vector3 axis, {
    int generation = 0,
  }) {
    final ordinal = _ordinal++;
    _random.reseed(ordinal, ParticleSalt.emitter);
    effect.emitter.emit(
      _birth
        ..particle = particle
        ..origin = origin
        ..direction = axis
        ..random = _random,
    );
    _random.reseed(ordinal, ParticleSalt.birth);
    particle
      ..isAlive = true
      // Cleared, not left. A slot is reused, and [source] is the only field
      // here that a *previous* occupant sets and this method did not — so a
      // burst landing in a slot a torch's flame had just vacated inherited the
      // torch, and `step` fed the burst's particles into that torch's
      // [ParticleGlow]. A rocket going off near a wall brightened the torch on
      // it. [_emitOne] and [burst] assign the real source after this returns.
      ..source = null
      ..ageSeconds = 0.0
      ..lifetimeSeconds = effect.lifetime.sample(_random)
      ..birthSize = effect.size.sample(_random)
      ..seed = _random.nextDouble();
    particle.size = particle.birthSize;
    final color = effect.color;
    particle.linearRgba.setValues(color.r, color.g, color.b, color.a);
    particle
      ..affectors = effect.affectors
      ..generation = generation
      ..collided = false
      ..lastHitAgeSeconds = double.negativeInfinity
      ..subEmitters = generation < SubEmitter.maxDepth
          ? effect.subEmitters
          : const <SubEmitter>[];
  }

  /// Queues what [particle], just born and given its source, sets off at
  /// its birth.
  void _queueBirth(Particle particle) {
    for (final sub in particle.subEmitters) {
      if (sub.trigger == SubEmitterTrigger.birth) {
        _queueSubEmission(sub, particle, particle.velocity, sub.effect.count);
      }
    }
  }

  /// Sets off [sub] from [parent] — `F2`: [count] particles of its effect
  /// at the parent's place, along [direction], made once the step that set
  /// them off is over (see [_flushSubEmissions]). The parent's own fields
  /// are copied now: by then its slot may hold another particle.
  void _queueSubEmission(
    SubEmitter sub,
    Particle parent,
    Vector3 direction,
    int count,
  ) {
    if (count <= 0) return;
    if (_pendingCount == _pending.length) _pending.add(_SubEmission());
    _pending[_pendingCount++]
      ..effect = sub.effect
      ..count = count
      ..generation = parent.generation + 1
      ..source = parent.source
      ..inherit = sub.inheritVelocity
      ..at.setFrom(parent.position)
      ..direction.setFrom(direction)
      ..velocity.setFrom(parent.velocity);
  }

  /// Makes every queued sub-emission, children's own birth emissions
  /// included, in the order they were set off.
  void _flushSubEmissions() {
    // By index, not by iterator: a child born here with a birth sub-emitter
    // queues behind the rest, and the depth limit is what ends the walk.
    for (var i = 0; i < _pendingCount; i++) {
      final pending = _pending[i];
      final axis = pending.direction.length2 < 1e-12
          ? _upAxis
          : (pending.direction..normalize());
      for (var n = 0; n < pending.count; n++) {
        final child = _take();
        if (child == null) {
          _dropped += pending.count - n;
          break;
        }
        _initialise(
          child,
          pending.effect!,
          pending.at,
          axis,
          generation: pending.generation,
        );
        child.source = pending.source;
        if (pending.inherit > 0.0) {
          child.velocity.addScaled(pending.velocity, pending.inherit);
        }
        _queueBirth(child);
      }
      pending.source = null;
    }
    _pendingCount = 0;
  }

  final List<_SubEmission> _pending = <_SubEmission>[];
  int _pendingCount = 0;
  final Vector3 _upAxis = Vector3(0.0, 1.0, 0.0);

  /// Runs one step of [dt] seconds as it is, with no sub-stepping and no
  /// emission: ages every live particle, retires those past their lifetime,
  /// applies their affectors and moves them. Does nothing for a [dt] of
  /// nought or less. [update] calls it in fixed sub-steps.
  void step(double dt) {
    if (dt <= 0.0) return;

    for (final emitter in _emitters) {
      emitter.glow.beginStep();
    }

    // Not a for-in: a dying particle is swapped with the last live one, and
    // the one swapped into its slot has not been stepped yet, so the index
    // must not advance. Walking `_pool` directly would step it twice.
    var i = 0;
    while (i < _alive) {
      final particle = _pool[i];

      particle.ageSeconds += dt;
      if (particle.ageSeconds >= particle.lifetimeSeconds) {
        // `F2`: the burst a spark ends in, from where it ends.
        for (final sub in particle.subEmitters) {
          if (sub.trigger == SubEmitterTrigger.death) {
            _queueSubEmission(
              sub,
              particle,
              particle.velocity,
              sub.effect.count,
            );
          }
        }
        particle.isAlive = false;
        _alive--;
        _pool[i] = _pool[_alive];
        _pool[_alive] = particle;
        continue;
      }

      particle.gravity = _gravity;
      particle.wind.setFrom(_wind);
      final step = _step
        ..particle = particle
        ..dt = dt
        ..sceneDepth = sceneDepth;
      for (final affector in particle.affectors) {
        affector.apply(step);
      }

      particle.position
        ..x += particle.velocity.x * dt
        ..y += particle.velocity.y * dt
        ..z += particle.velocity.z * dt;

      // `F2`: a trail's particles, by how many of its rate's ticks this
      // step's slice of the parent's age crossed, so nothing is owed between
      // steps; and the collision an affector reported.
      if (particle.subEmitters.isNotEmpty) {
        final age = particle.ageSeconds;
        for (final sub in particle.subEmitters) {
          if (sub.trigger == SubEmitterTrigger.trail) {
            final count =
                (age * sub.perSecond).floor() -
                ((age - dt) * sub.perSecond).floor();
            _queueSubEmission(sub, particle, particle.velocity, count);
          } else if (sub.trigger == SubEmitterTrigger.collision &&
              particle.collided) {
            _queueSubEmission(
              sub,
              particle,
              particle.collisionNormal,
              sub.effect.count,
            );
          }
        }
      }
      particle.collided = false;

      final source = particle.source;
      if (source is LightEmitter) source.glow.accumulate(particle);
      i++;
    }

    // After the walk, so no child is stepped in the step that made it.
    _flushSubEmissions();

    List<LightEmitter>? finished;
    for (final emitter in _emitters) {
      emitter.glow.endStep(dt);
      // An emitter stops being measured when it has nothing left to measure:
      // no particles this step, no light still fading, and no standing rate
      // about to make more.
      //
      // **`stopEmitting` deliberately does not do this itself**, and that is
      // the bug this replaced. Removing the emitter there froze its glow at
      // whatever it last read, because nothing called `beginStep` on it again
      // — so a torch that was put out kept casting exactly as much light as it
      // had while burning, while its flame visibly died. The light has to
      // follow the particles down, and the particles outlive the rate that
      // made them.
      if (emitter.glow.count == 0 &&
          emitter.glow.power < _glowFloor &&
          !_rates.containsKey(emitter)) {
        (finished ??= <LightEmitter>[]).add(emitter);
      }
    }
    if (finished != null) {
      for (final emitter in finished) {
        _emitters.remove(emitter);
      }
    }
  }

  /// Below this a glow is out, and its emitter stops being walked every step.
  ///
  /// Needed because the smoothing is exponential and never reaches zero: an
  /// emitter dropped the instant its last particle died would freeze at a small
  /// but non-zero power, which is a torch that has gone out still lighting the
  /// wall behind it — dimly, and forever.
  static const double _glowFloor = 1e-4;

  /// Retires every live particle at once. Standing emissions are kept: a
  /// rate still stated makes new particles on the next step.
  void clear() {
    for (var i = 0; i < _alive; i++) {
      _pool[i].isAlive = false;
    }
    _alive = 0;
  }

  /// Floats one particle's quad occupies: four vertices of position, colour and
  /// texture coordinate.
  static const int floatsPerParticle = 4 * (3 + 4 + 2);

  /// Floats one mesh-particle instance occupies: a place, a colour, a size.
  ///
  /// Eight rather than the sixteen a full transform would take. A particle's
  /// size is one number everywhere else in this engine, and a uniform scale
  /// leaves a normal a normal — which is why the mesh stage needs no inverse
  /// transpose and why this is the cheap layout rather than the lazy one.
  static const int floatsPerInstance = 3 + 4 + 1;

  /// Writes one record per live particle for an instanced mesh draw, and
  /// returns how many were written.
  ///
  /// The counterpart to [writeQuads], and much smaller: a billboard costs four
  /// vertices of nine floats because the quad *is* the particle, while a mesh
  /// particle costs eight floats because the geometry is already on the device
  /// and only the placement changes.
  ///
  /// Stops when [out] is full rather than growing it, for the same reason
  /// [writeQuads] does: the buffer is sized from the pool's capacity once, and
  /// a frame that would overrun it is a frame with a bug in the caller.
  int writeInstances(Float32List out) {
    final room = out.length ~/ floatsPerInstance;
    final count = _alive < room ? _alive : room;
    for (var i = 0; i < count; i++) {
      final particle = _pool[i];
      final at = i * floatsPerInstance;
      out[at] = particle.position.x;
      out[at + 1] = particle.position.y;
      out[at + 2] = particle.position.z;
      out[at + 3] = particle.linearRgba.x;
      out[at + 4] = particle.linearRgba.y;
      out[at + 5] = particle.linearRgba.z;
      out[at + 6] = particle.linearRgba.w;
      out[at + 7] = particle.size;
    }
    return count;
  }

  /// Writes camera-facing quads into [vertices] and returns how many particles
  /// were written.
  ///
  /// Billboarding on the CPU: no backend here has a geometry stage, and the
  /// alternative — four vertices carrying the same centre plus a corner index,
  /// expanded in the vertex shader — moves the same bytes and reconstructs what
  /// is already known here.
  ///
  /// Pure arithmetic, so this file needs no GPU and can be tested without one.
  ///
  /// [farthestAlong], when given, writes them farthest first along that axis —
  /// the camera's forward, for particles that blend over what is behind them
  /// (`N6`'s smoke). Addition needs no order and the default keeps the pool's;
  /// "over" is not commutative, and a near puff drawn before a far one is
  /// covered by it.
  int writeQuads(
    Vector3 cameraRight,
    Vector3 cameraUp,
    Float32List vertices,
    Uint32List indices, {
    Flipbook? flipbook,
    Vector3? farthestAlong,
  }) {
    var written = 0;
    final maxParticles = math.min(
      vertices.length ~/ floatsPerParticle,
      indices.length ~/ 6,
    );
    final order = farthestAlong == null ? null : _farthestFirst(farthestAlong);

    for (var i = 0; i < _alive; i++) {
      final particle = _pool[order == null ? i : order[i]];
      if (written >= maxParticles) break;
      if (particle.size <= 0.0 || particle.linearRgba.w <= 0.0) continue;

      final half = particle.size * 0.5;

      // The quad's own axes, which are the camera's turned by the particle's
      // rotation. Turning the axes rather than the corners is what makes a
      // rotation cost two trigonometric calls per particle instead of eight
      // multiplies per corner — and it is exact, because rotating a basis and
      // rotating everything expressed in it are the same operation.
      var ax = cameraRight.x;
      var ay = cameraRight.y;
      var az = cameraRight.z;
      var bx = cameraUp.x;
      var by = cameraUp.y;
      var bz = cameraUp.z;
      if (particle.rotation != 0.0) {
        final c = math.cos(particle.rotation);
        final s = math.sin(particle.rotation);
        ax = cameraRight.x * c + cameraUp.x * s;
        ay = cameraRight.y * c + cameraUp.y * s;
        az = cameraRight.z * c + cameraUp.z * s;
        bx = cameraUp.x * c - cameraRight.x * s;
        by = cameraUp.y * c - cameraRight.y * s;
        bz = cameraUp.z * c - cameraRight.z * s;
      }
      final rx = ax * half;
      final ry = ay * half;
      final rz = az * half;
      final ux = bx * half;
      final uy = by * half;
      final uz = bz * half;

      // Which cell of the atlas this particle is showing, as a rectangle in
      // texture space. Null is the whole texture, which is the zero-to-one the
      // corners already carry.
      final cell = flipbook?.cellFor(particle);

      var out = written * floatsPerParticle;
      for (final _Corner(:sx, :sy, :u, :v) in _corners) {
        vertices[out] = particle.position.x + rx * sx + ux * sy;
        vertices[out + 1] = particle.position.y + ry * sx + uy * sy;
        vertices[out + 2] = particle.position.z + rz * sx + uz * sy;
        vertices[out + 3] = particle.linearRgba.x;
        vertices[out + 4] = particle.linearRgba.y;
        vertices[out + 5] = particle.linearRgba.z;
        vertices[out + 6] = particle.linearRgba.w;
        vertices[out + 7] = cell == null ? u : cell.left + u * cell.width;
        vertices[out + 8] = cell == null ? v : cell.top + v * cell.height;
        out += 9;
      }

      final base = written * 4;
      final index = written * 6;
      indices[index] = base;
      indices[index + 1] = base + 1;
      indices[index + 2] = base + 2;
      indices[index + 3] = base;
      indices[index + 4] = base + 2;
      indices[index + 5] = base + 3;

      written++;
    }
    return written;
  }

  /// Writes the middle of the live particles' box into [center] and returns
  /// the radius of a sphere around it holding every quad — `N6`.
  ///
  /// What a lit draw of them asks the renderer for its lights with, as a mesh
  /// is asked by its bounds. Nought, with [center] at the origin, when nothing
  /// is alive.
  double boundsInto(Vector3 center) {
    if (_alive == 0) {
      center.setZero();
      return 0.0;
    }
    final low = Vector3.all(double.infinity);
    final high = Vector3.all(double.negativeInfinity);
    var largest = 0.0;
    for (var i = 0; i < _alive; i++) {
      final particle = _pool[i];
      Vector3.min(low, particle.position, low);
      Vector3.max(high, particle.position, high);
      largest = math.max(largest, particle.size);
    }
    center
      ..setFrom(low)
      ..add(high)
      ..scale(0.5);
    // Half the largest quad's diagonal past the box, which holds every corner
    // whichever way the quad turns.
    return high.distanceTo(low) * 0.5 + largest * math.sqrt1_2;
  }

  /// The box every live particle draws in, in scene space: each one's
  /// [footprint] — the shape a particle of size one covers, about its
  /// centre — scaled by its size and put at its position. Empty, minimum
  /// past maximum, when none is alive.
  ///
  /// What a contributor answers `PassContributor.boundsFor` with, so a
  /// near plane fitted under reversed depth stops in front of the nearest
  /// particle: a billboard's footprint is a cube of half-side √½, which
  /// holds the quad's corners however it faces and turns; a mesh
  /// particle's is the mesh's own bounds.
  Aabb3 boundsOf(Aabb3 footprint) {
    final min = Vector3.all(double.infinity);
    final max = Vector3.all(double.negativeInfinity);
    final low = footprint.min;
    final high = footprint.max;
    for (var i = 0; i < _alive; i++) {
      final particle = _pool[i];
      final p = particle.position;
      final s = particle.size;
      // A negative size mirrors the footprint; the box is the same either way.
      final a = s >= 0.0 ? low : high;
      final b = s >= 0.0 ? high : low;
      min.setValues(
        math.min(min.x, p.x + a.x * s),
        math.min(min.y, p.y + a.y * s),
        math.min(min.z, p.z + a.z * s),
      );
      max.setValues(
        math.max(max.x, p.x + b.x * s),
        math.max(max.y, p.y + b.y * s),
        math.max(max.z, p.z + b.z * s),
      );
    }
    return Aabb3.minMax(min, max);
  }

  /// The live particles' pool indices, farthest along [axis] first.
  ///
  /// Kept between frames, and a tie goes to the lower index so the order is a
  /// function of the pool alone.
  List<int> _farthestFirst(Vector3 axis) {
    final depth = _depth ??= Float64List(capacity);
    for (var i = 0; i < _alive; i++) {
      depth[i] = _pool[i].position.dot(axis);
    }
    return _order
      ..clear()
      ..addAll(Iterable<int>.generate(_alive))
      ..sort((a, b) {
        final byDepth = depth[b].compareTo(depth[a]);
        return byDepth != 0 ? byDepth : a.compareTo(b);
      });
  }

  Float64List? _depth;
  final List<int> _order = <int>[];
}

/// A system's one handler on a scene's origin shifts, and how many
/// [ParticleSystem.followOrigin] registrations hold it.
/// One queued sub-emission — `F2`: everything [ParticleSystem._flushSubEmissions]
/// needs of the parent, copied when it was set off. Pooled and reused.
final class _SubEmission {
  ParticleEffect? effect;
  int count = 0;
  int generation = 0;
  Object? source;

  /// The share of the parent's velocity each child starts with, a fraction.
  double inherit = 0.0;
  final Vector3 at = Vector3.zero();
  final Vector3 direction = Vector3.zero();
  final Vector3 velocity = Vector3.zero();
}

final class _Following {
  _Following(this.handler);

  final Registration handler;
  int holders = 0;
}

/// A billboard corner: its sign along the quad's right and up axes, and its
/// texture coordinate.
final class _Corner {
  const _Corner(this.sx, this.sy, this.u, this.v);

  /// The sign along the right axis, −1 or 1; unitless.
  final double sx;

  /// The sign along the up axis, −1 or 1; unitless.
  final double sy;

  /// Across, in UV.
  final double u;

  /// Down, in UV.
  final double v;
}

const List<_Corner> _corners = <_Corner>[
  _Corner(-1.0, -1.0, 0.0, 0.0),
  _Corner(1.0, -1.0, 1.0, 0.0),
  _Corner(1.0, 1.0, 1.0, 1.0),
  _Corner(-1.0, 1.0, 0.0, 1.0),
];
