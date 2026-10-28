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
    backends.add(RapierPhysics.entry);
    final entry = backends.lookup('rapier')!;
    const start = PhysicsBackendRequest(asked: 'rapier');
    expect(entry.isLoaded(start), RapierPhysics.isAvailable);
    if (!RapierPhysics.isAvailable) {
      expect(() => entry.create(start), throwsStateError);
      return;
    }
    final backend = entry.create(start);
    expect(backend, isA<RapierPhysics>());
    // A recording names the backend by the entry's name.
    expect(backend.name, entry.name);
  });
}
