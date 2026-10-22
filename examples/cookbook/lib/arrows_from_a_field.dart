/// Arrows from a field: a cone at every point of a grid, turned along the
/// field's vector there and coloured by its length, all in one draw.
library;

import 'package:flutter/material.dart' hide Matrix4;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: ArrowsFromAField()));

/// How many arrows a side of the grid has; an even number, so no arrow sits
/// on the whirl's centre, where the field has no direction.
const int side = 16;

/// The field at ([x], [z]): a whirl about the origin, fastest a metre out, at
/// half a metre a second, and slower further in and further out.
Vector3 flow(double x, double z) => Vector3(-z, 0, x) / (1 + x * x + z * z);

/// Where arrow [i] stands on the grid, half a metre apart.
Vector3 gridPoint(int i) =>
    Vector3((i % side - 7.5) * 0.5, 0, (i ~/ side - 7.5) * 0.5);

/// Points every arrow of [arrows] along the field where it stands: the cone's
/// tip, its +Y, turned onto the vector, the cone stretched by the speed, and
/// its colour from blue when still to red at the fastest. Fed from a
/// simulation instead, the same loop runs each frame on the new samples.
void aim(InstancedMeshNode arrows) {
  for (var i = 0; i < side * side; i++) {
    final at = gridPoint(i), v = flow(at.x, at.z), t = v.length / 0.5;
    final turn = Quaternion.fromTwoVectors(Vector3(0, 1, 0), v.normalized());
    final stretch = Vector3(1, 0.3 + t, 1);
    arrows
      ..setTransform(i, Matrix4.compose(at, turn, stretch))
      ..setColor(i, LinearColor(t, 0.15, 1 - t));
  }
}

/// The arrows seen from above and to the side, one instanced batch of cones.
class ArrowsFromAField extends StatelessWidget {
  /// Takes nothing: the field is fixed and the arrows are placed once.
  const ArrowsFromAField({super.key});

  @override
  Widget build(BuildContext context) => Scene3D(
    onCreated: (view) {
      final cone = const ConeShape(radius: 0.06, height: 0.4).build();
      final arrows = InstancedMeshNode(
        DeviceMesh.upload(view.device, cone),
        RenderMaterial(),
        capacity: side * side,
      )..count = side * side;
      aim(arrows);
      view.scene.add(arrows);
    },
    children: <Widget>[
      Camera3D(position: Vector3(0, 6, 5), target: Vector3.zero()),
      const Light3D.sun(),
    ],
  );
}
