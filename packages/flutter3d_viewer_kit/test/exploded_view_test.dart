import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support.dart';

void main() {
  test('parts move away from the centre in proportion to their offset', () {
    final scene = Scene();
    final left = cube('left', x: -1);
    final right = cube('right', x: 2);
    final middle = cube('middle', x: 0.5);
    final assembly = scene.add(
      assemblyOf('assembly', <SceneNode>[left, right, middle]),
    );
    final view = ExplodedView(assembly);
    // Bounds run from -1.5 to 2.5: the centre is 0.5.
    expect(view.center.x, closeTo(0.5, 1e-6));

    view.factor = 1.0;
    expect(left.readPosition().x, closeTo(-2.5, 1e-6));
    expect(right.readPosition().x, closeTo(3.5, 1e-6));
    // On the centre: nowhere to go.
    expect(middle.readPosition().x, closeTo(0.5, 1e-6));
    expect(view.offsetOf(right).x, closeTo(1.5, 1e-6));
  });

  test('a slider dragged back and forth ends where it began', () {
    final scene = Scene();
    final part = cube('part', x: 0.3, y: 0.7);
    final assembly = scene.add(
      assemblyOf('assembly', <SceneNode>[part, cube('other', x: -1)]),
    );
    final start = part.readPosition();
    final view = ExplodedView(assembly);
    for (var i = 0; i < 500; i++) {
      view.factor = (i % 7) / 3.0;
    }
    view.restore();
    // Mutation: add each factor's offset to where the last one left the part
    // and the position drifts.
    expect(part.readPosition(), start);
  });

  test('a scaled parent gets an offset in its own units', () {
    final scene = Scene();
    final inner = cube('inner', x: 2);
    final holder = SceneNode(name: 'holder')
      ..setUniformScale(0.5)
      ..add(inner);
    final assembly = scene.add(
      assemblyOf('assembly', <SceneNode>[holder, cube('anchor', x: -1)]),
    );
    final view = ExplodedView(
      assembly,
      parts: <SceneNode>[inner],
      center: Vector3.zero(),
    );
    view.factor = 1.0;
    // In the scene the inner cube sat at 1 and moves 1 further, which is two
    // of its parent's half-size units.
    expect(inner.readScenePosition().x, closeTo(2.0, 1e-5));
    expect(inner.readPosition().x, closeTo(4.0, 1e-5));
  });

  test('a negative factor is refused', () {
    final view = ExplodedView(
      Scene().add(assemblyOf('a', <SceneNode>[cube('b')])),
    );
    expect(() => view.factor = -0.1, throwsArgumentError);
  });
}
