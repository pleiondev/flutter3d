/// A view you can see through: a model over a camera preview, a map or a
/// page, with the scene's clear colour transparent.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: SeeThroughView()));

/// What stands behind the view here: a coloured box in place of a camera
/// preview, which is what an AR-style page puts there.
const Color behind = Color(0xFF2E7D6B);

/// A box over [behind]. The clear colour's alpha is nought, so wherever the
/// scene draws nothing the widget below shows through, and an edge of the
/// box blends with it, premultiplied, as every presenter shows a frame.
class SeeThroughView extends StatelessWidget {
  /// Takes nothing: the box and what is behind it are fixed.
  const SeeThroughView({super.key});

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: <Widget>[
      const ColoredBox(color: behind),
      Scene3D(
        clearColor: LinearColor(0.0, 0.0, 0.0, 0.0),
        children: <Widget>[
          Camera3D(position: Vector3(2.0, 1.5, 3.0), target: Vector3.zero()),
          const Light3D.sun(),
          Material3D(
            baseColor: LinearColor.fromSrgb(0.9, 0.42, 0.28),
            children: <Widget>[Mesh3D(shape: CuboidShape())],
          ),
        ],
      ),
    ],
  );
}
