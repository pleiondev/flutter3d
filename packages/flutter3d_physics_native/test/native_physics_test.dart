/// One backend for a whole run: the core where it loads, the Dart reference
/// where it does not or where the build asked for it.
///
///     flutter test test/native_physics_test.dart
library;

import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

final class _Acme extends PhysicsBackend {
  const _Acme();

  @override
  String get name => 'acme.solver';
}

PhysicsBackend _makeAcme(PhysicsBackendStart start) => const _Acme();

PhysicsBackend _makeBroken(PhysicsBackendStart start) =>
    throw StateError('no licence for this machine');

void main() {
  test(
    'by default the run is on the core, and a world made is on it',
    () async {
      // The build's default, which `--dart-define=FLUTTER3D_PHYSICS=dart`
      // turns round: that run checks the other half below.
      if (askedPhysics == 'dart') {
        expect((await startPhysics()).backend, isA<DartPhysics>());
        return;
      }
      final start = await startPhysics();
      expect(start.fallbackBecause, isNull);
      expect(start.backend.name, 'native');
      final world = CollisionWorld(backend: start.backend);
      expect(
        world.backend.dynamics(DynamicsRequest(world)),
        isA<NativeDynamics>(),
      );
      // Its characters and rays as well as its bodies.
      expect(world.characterMover, isA<NativeCharacterMover>());
      expect(world.rays, isA<NativeWorldRays>());
    },
  );

  test('asked for the reference, the run is on Dart', () async {
    final start = await startPhysics(asked: 'dart');
    expect(start.backend, isA<DartPhysics>());
    final world = CollisionWorld(backend: start.backend);
    expect(world.backend.dynamics(DynamicsRequest(world)), isA<Dynamics>());
    expect(world.characterMover, isNull);
  });

  test('a core that will not start is a fallback, with the reason', () async {
    // Mutation: letting the first world's error out of startPhysics.
    final start = await startPhysics(
      asked: 'native',
      probe: () => throw StateError('the core is ABI 1 and these are 2'),
    );
    expect(start.backend, isA<DartPhysics>());
    expect(start.fallbackBecause, contains('ABI 1'));
  });

  test('a world attached casts its rays on the core, and released, on its '
      'own again', () async {
    final backend = (await startPhysics(asked: 'native')).backend;
    final world = CollisionWorld(backend: backend)
      ..addBox(Vector3(0.0, -0.5, 0.0), Vector3(10.0, 1.0, 10.0));
    world.backend.attach(world);
    expect(world.rays, isA<NativeWorldRays>());
    world.update();
    final hit = RayHit();
    expect(
      world.rayCast(Vector3(0.0, 3.0, 0.0), Vector3(0.0, -1.0, 0.0), 10.0, hit),
      isTrue,
    );
    expect(hit.distance, closeTo(3.0, 1e-4));
    world.backend.release(world);
    expect(world.rays, isNull);
    expect(world.characterMover, isNull);
    expect(world.mirrors, isEmpty);
  });

  test('chosen once, the backend stays for the run', () async {
    await startPhysics(asked: 'dart');
    // Mutation: choosing afresh on every ask, which would put a run's later
    // worlds on the core under the earlier ones on Dart.
    expect(usePhysics(asked: 'native'), isA<DartPhysics>());
    await startPhysics(asked: 'native');
    expect(usePhysics(asked: 'dart'), isA<NativePhysics>());
    expect(physicsFallbackReason, isNull);
  });

  test('a name nobody registered runs on the core, and says so', () async {
    // Mutation: taking any name but `dart` as the core silently, so a
    // Rapier recording was verified on the core without a word.
    final start = await startPhysics(asked: 'rapier');
    expect(start.backend, isA<NativePhysics>());
    expect(start.fallbackBecause, contains('"rapier"'));
    expect(start.fallbackBecause, contains('RapierPhysics.entry'));
    expect(physicsFallbackReason, start.fallbackBecause);
    expect(choosePhysics('acme.none'), isA<NativePhysics>());
    expect(physicsFallbackReason, contains('dart, native'));
  });

  test('the core is asked for as native or core', () async {
    final start = await startPhysics(asked: 'core');
    expect(start.backend.name, 'native');
    expect(start.fallbackBecause, isNull);
    expect(physicsBackends.same('core', 'native'), isTrue);
  });

  test('a registered backend is what its name starts', () async {
    final backends = PhysicsBackends()..register(nativePhysicsEntry);
    final registration = backends.register(
      const PhysicsBackendEntry(name: 'acme.solver', make: _makeAcme),
    );
    final start = await startPhysics(asked: 'acme.solver', backends: backends);
    expect(start.backend.name, 'acme.solver');
    expect(start.fallbackBecause, isNull);
    expect(usePhysics(), same(start.backend));
    expect(
      choosePhysics('acme.solver', backends: backends).name,
      'acme.solver',
    );
    registration.cancel();
    // Gone from the table, the name falls back like any unknown one.
    expect(choosePhysics('acme.solver', backends: backends).name, 'native');
    expect(physicsFallbackReason, contains('"acme.solver"'));
    await startPhysics(asked: 'native');
  });

  test('a registered backend that will not start is the reference, with '
      'the reason', () async {
    final backends = PhysicsBackends()
      ..register(
        const PhysicsBackendEntry(name: 'acme.broken', make: _makeBroken),
      );
    final start = await startPhysics(asked: 'acme.broken', backends: backends);
    expect(start.backend, isA<DartPhysics>());
    expect(start.fallbackBecause, contains('no licence'));
    // A table without the core sends an unknown name to the reference.
    final unknown = await startPhysics(asked: 'native', backends: backends);
    expect(unknown.backend, isA<DartPhysics>());
    expect(unknown.fallbackBecause, contains('"native"'));
    await startPhysics(asked: 'native');
  });

  test(
    'dynamics made for an attached world take it over: one core world',
    () async {
      final backend = (await startPhysics(asked: 'native')).backend;
      final world = CollisionWorld(backend: backend);
      backend.attach(world);
      final dynamics =
          backend.dynamics(DynamicsRequest(world)) as NativeDynamics;
      // Mutation: leaving the attached one in place, whose mirror would be
      // brought up to date every step for nobody.
      expect(world.mirrors, <Object>[dynamics]);
      expect(
        (world.characterMover! as NativeCharacterMover).dynamics,
        dynamics,
      );
    },
  );
}
