/// `ElementsSimulation.adopt`: a world the game steps itself is followed
/// and its elements stepped, but never stepped a second time.
///
///     dart test test/adopt_test.dart
library;

import 'package:flutter3d_elements/flutter3d_elements.dart';
import 'package:flutter3d_matter/flutter3d_matter.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  test('an adopted world falls only when the game steps it', () {
    // Mutation: step the world in `step` whatever `steps` says — the ball
    // falls twice as far as the game's own steps take it.
    final world = NativeWorld()..applyProperties(WorldProperties.standard);
    addTearDown(world.dispose);
    final elements = ElementsSimulation.adopt(world);
    addTearDown(elements.dispose);
    expect(elements.steps, isFalse);
    final ball = elements.addBody(
      Solid.of(const NativeShape.sphere(0.1), Materials.basaltMelt),
      at: Vector3(0.0, 10.0, 0.0),
    );

    for (var i = 0; i < 30; i++) {
      elements.step(1 / 60);
    }
    expect(world.positionOf(ball).y, 10.0);

    for (var i = 0; i < 30; i++) {
      world.step(1 / 60);
      elements.step(1 / 60, events: world.readEvents());
    }
    // Half a second of free fall, less what the air takes: about 1.2 m.
    final fell = 10.0 - world.positionOf(ball).y;
    expect(fell, greaterThan(1.0));
    expect(fell, lessThan(1.3));
  });

  test('a world of its own is stepped by the elements', () {
    // Mutation: never step the world — the ball stays where it was put.
    final elements = ElementsSimulation();
    addTearDown(elements.dispose);
    elements.world.applyProperties(WorldProperties.standard);
    expect(elements.steps, isTrue);
    final ball = elements.addBody(
      Solid.of(const NativeShape.sphere(0.1), Materials.basaltMelt),
      at: Vector3(0.0, 10.0, 0.0),
    );
    for (var i = 0; i < 30; i++) {
      elements.step(1 / 60);
    }
    expect(10.0 - elements.world.positionOf(ball).y, greaterThan(1.0));
  });

  test('an adopted world does not outlive the game for the elements', () {
    // Mutation: dispose the world whatever `steps` says — the game's next
    // step is on a freed world.
    final world = NativeWorld()..applyProperties(WorldProperties.standard);
    addTearDown(world.dispose);
    ElementsSimulation.adopt(world).dispose();
    world.step(1 / 60);
  });
}
