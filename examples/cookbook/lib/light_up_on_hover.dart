/// A part that lights up under the mouse, and goes dark when it leaves.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: LightUpOnHover()));

/// Three boxes in a row; the one under the mouse glows. Each box hears its
/// own `onHover`: an enter as the pointer comes onto its surface, moves
/// while it stays, and an exit when it leaves. A hover never reaches `onTap`,
/// so a part can light up under the mouse and still wait for a click.
class LightUpOnHover extends StatefulWidget {
  /// Takes nothing: no box is under the mouse to begin with.
  const LightUpOnHover({super.key});

  @override
  State<LightUpOnHover> createState() => _LightUpOnHoverState();
}

class _LightUpOnHoverState extends State<LightUpOnHover> {
  int? lit;

  @override
  Widget build(BuildContext context) => Scene3D(
    children: <Widget>[
      Camera3D(position: Vector3(0.0, 2.0, 6.0), target: Vector3.zero()),
      const Light3D.sun(),
      for (var i = 0; i < 3; i++)
        Material3D(
          key: ValueKey<int>(i),
          baseColor: LinearColor.fromSrgb(0.5, 0.55, 0.6),
          emissive: lit == i
              ? LinearColor.fromSrgb(0.9, 0.6, 0.2)
              : LinearColor.black,
          children: <Widget>[
            Mesh3D(
              shape: CuboidShape(),
              position: Vector3((i - 1) * 1.6, 0.0, 0.0),
              onHover: (hover) => setState(
                () => lit = hover.phase == Hover3DPhase.exit ? null : i,
              ),
            ),
          ],
        ),
    ],
  );
}
