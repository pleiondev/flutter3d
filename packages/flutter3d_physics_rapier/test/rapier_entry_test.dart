/// Rapier as a name a build or a recording can ask for: registered in a
/// table of physics backends, `rapier` starts Rapier.
@TestOn('vm')
library;

import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_physics_rapier/flutter3d_physics_rapier.dart';
import 'package:test/test.dart';

void main() {
  test('registered, rapier is found by its name and makes Rapier', () {
    final backends = PhysicsBackends();
    expect(backends.lookup('rapier'), isNull);
    // An engine name, so the bare spelling is let in.
    backends.register(RapierPhysics.entry);
    final entry = backends.lookup('rapier')!;
    const start = PhysicsBackendStart(asked: 'rapier');
    expect(entry.isLoaded(start), RapierPhysics.isAvailable);
    if (!RapierPhysics.isAvailable) {
      expect(() => entry.make(start), throwsStateError);
      return;
    }
    final backend = entry.make(start);
    expect(backend, isA<RapierPhysics>());
    // A recording names the backend by the entry's name.
    expect(backend.name, entry.name);
  });
}
