/// The table of physics backends a build or a recording names: bare names
/// are the engine's, a package's backend is `<package>.<name>`, and a name
/// nobody registered is looked up as nothing, with a sentence saying so.
///
///     dart test test/physics_backends_test.dart
library;

import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:test/test.dart';

final class _Vendor extends PhysicsBackend {
  const _Vendor();

  @override
  String get name => 'acme.solver';
}

PhysicsBackend _makeVendor(PhysicsBackendStart start) => const _Vendor();

const PhysicsBackendEntry _vendor = PhysicsBackendEntry(
  name: 'acme.solver',
  aliases: <String>{'acme.fast'},
  make: _makeVendor,
);

void main() {
  test('a table holds the reference from the start', () {
    final backends = PhysicsBackends();
    expect(backends.names, <String>['dart']);
    final entry = backends.lookup('dart')!;
    expect(
      entry.make(const PhysicsBackendStart(asked: 'dart')),
      isA<DartPhysics>(),
    );
    expect(entry.isLoaded(const PhysicsBackendStart(asked: 'dart')), isTrue);
  });

  test('a package\'s backend is found by its name and its aliases until '
      'the registration is cancelled', () {
    final backends = PhysicsBackends();
    final registration = backends.register(_vendor);
    expect(backends.lookup('acme.solver'), same(_vendor));
    expect(backends.lookup('acme.fast'), same(_vendor));
    // A recording writes the name, never the alias.
    expect(backends.names, <String>['acme.solver', 'dart']);
    expect(backends.same('acme.fast', 'acme.solver'), isTrue);
    expect(backends.same('acme.solver', 'dart'), isFalse);
    registration.cancel();
    expect(backends.lookup('acme.solver'), isNull);
    expect(backends.lookup('acme.fast'), isNull);
  });

  test('a bare name from outside the engine is refused', () {
    // Mutation: letting any name in, so a 1.x engine backend called `fast`
    // would take a game's recordings over.
    expect(
      () => PhysicsBackends().register(
        const PhysicsBackendEntry(name: 'fast', make: _makeVendor),
      ),
      throwsA(
        isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          contains('<package>.<name>'),
        ),
      ),
    );
    expect(
      () => PhysicsBackends().register(
        const PhysicsBackendEntry(name: 'Acme.Solver', make: _makeVendor),
      ),
      throwsArgumentError,
    );
  });

  test('a name or alias another entry has is refused', () {
    final backends = PhysicsBackends()..register(_vendor);
    expect(
      () => backends.register(
        const PhysicsBackendEntry(
          name: 'other.solver',
          aliases: <String>{'acme.fast'},
          make: _makeVendor,
        ),
      ),
      throwsA(
        isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          contains('acme.solver'),
        ),
      ),
    );
    // Nothing of the refused entry stayed behind.
    expect(backends.lookup('other.solver'), isNull);
    expect(() => backends.register(PhysicsBackends.dart), throwsArgumentError);
  });

  test('an unknown name is a sentence naming what is registered', () {
    final backends = PhysicsBackends()..register(_vendor);
    expect(backends.lookup('rapier'), isNull);
    final said = backends.unknown('rapier');
    expect(said, contains('"rapier"'));
    expect(said, contains('acme.solver, dart'));
    expect(said, contains('RapierPhysics.entry'));
    expect(backends.unknown('acme.slow'), isNot(contains('Rapier')));
  });
}
