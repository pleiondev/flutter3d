/// Cloth from the run's backend: the reference's own is `stepCloth` on the
/// mesh and nothing else, and a backend with a cloth of its own is asked
/// for it.
library;

import 'package:flutter3d_matter/flutter3d_matter.dart' show WorldProperties;
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A backend with a cloth of its own, which only counts the meshes it was
/// given.
final class _Counting extends PhysicsBackend {
  final List<ClothMesh> given = <ClothMesh>[];

  @override
  String get name => 'counting';

  @override
  ClothSimulation cloth(ClothMesh mesh) {
    given.add(mesh);
    return DartCloth(mesh);
  }
}

void main() {
  test('the reference steps the mesh exactly as stepCloth does', () {
    ClothMesh sheet() => ClothMesh.grid(cols: 8, rows: 8, height: 1.0);
    final ball = <ClothObstacle>[
      ClothObstacle(CollisionSphere(0.2), Vector3(0.35, 0.6, 0.35)),
    ];
    final settings = ClothSettings.of(WorldProperties.standard).copyWith(
      wind: WindSettings(
        velocityZ: 2.0,
        airDensity: WorldProperties.standard.airDensity,
      ),
    );
    final stepped = sheet();
    final cloth = const DartPhysics().cloth(sheet());
    expect(cloth, isA<DartCloth>());
    for (var i = 0; i < 20; i++) {
      stepCloth(stepped, settings, 1 / 60, obstacles: ball);
      cloth.step(ClothStep(settings: settings, dt: 1 / 60, obstacles: ball));
    }
    expect(cloth.mesh.positions, stepped.positions);
    expect(cloth.mesh.velocities, stepped.velocities);
    cloth.dispose();
  });

  test('a backend with a cloth of its own is asked for it', () {
    final backend = _Counting();
    final mesh = ClothMesh.grid(cols: 4, rows: 4);
    backend.cloth(mesh);
    // Through the base type too, as code that holds only a PhysicsBackend
    // asks. Mutation: the base answering the reference.
    final PhysicsBackend current = backend;
    current.cloth(mesh);
    expect(backend.given, <ClothMesh>[mesh, mesh]);
  });
}
