/// A decal on a wall: a mark stamped where the wall was tapped, lying flat
/// on whatever surface is inside its box.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: DecalOnAWall()));

/// A grey wall with one red mark on it to begin with; every tap adds another
/// where the finger hit. A decal stamps down its own y axis, so each is
/// turned a quarter about x to face the wall rather than the floor.
class DecalOnAWall extends StatefulWidget {
  /// Takes nothing: the first mark is at the wall's middle.
  const DecalOnAWall({super.key});

  @override
  State<DecalOnAWall> createState() => _DecalOnAWallState();
}

class _DecalOnAWallState extends State<DecalOnAWall> {
  final List<Vector3> marks = <Vector3>[Vector3(0.0, 1.0, 0.0)];

  @override
  Widget build(BuildContext context) => Scene3D(
    // Decals are off unless a frame asks for them.
    view: const ViewSettings(
      settings: RenderSettings(decals: DecalSettings(enabled: true)),
    ),
    children: <Widget>[
      Camera3D(position: Vector3(1.0, 1.5, 4.0), target: Vector3(0, 1, 0)),
      const Light3D.sun(),
      Material3D(
        baseColor: LinearColor.fromSrgb(0.7, 0.7, 0.68),
        children: <Widget>[
          Mesh3D(
            shape: CuboidShape(size: Vector3(4.0, 2.0, 0.2)),
            position: Vector3(0.0, 1.0, -0.1),
            onTap: (tap) => setState(() => marks.add(tap.hit.point.clone())),
          ),
        ],
      ),
      // Marks are only ever added, so each keeps its place in the list.
      for (final at in marks)
        Decal3D(
          position: at,
          rotation: Quaternion.axisAngle(Vector3(1, 0, 0), 1.5708),
          scale: Vector3(0.6, 0.3, 0.6),
          color: LinearColor.fromSrgb(0.8, 0.1, 0.1),
        ),
    ],
  );
}
