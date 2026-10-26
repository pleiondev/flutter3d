/// A label on a part of a model that follows it and hides behind it.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: LabelFollowsAPart()));

/// A box on a wall's near side under an orbit camera, with a card pinned
/// above the box's top corner by a leader line. Turn the view and the card
/// follows the corner; turn it round behind the wall and the card hides until
/// the corner is in sight again. The card is an ordinary Flutter widget: it
/// takes taps and is read by a screen reader like any other.
class LabelFollowsAPart extends StatelessWidget {
  /// Takes nothing: the box, the wall and the label are fixed in [build].
  const LabelFollowsAPart({super.key});

  @override
  Widget build(BuildContext context) => Scene3D(
    children: <Widget>[
      const OrbitCamera3D(distance: 6.0, pitch: 0.3),
      const Light3D.sun(),
      Material3D(
        baseColor: LinearColor.fromSrgb(0.5, 0.55, 0.6),
        children: <Widget>[
          Mesh3D(shape: CuboidShape(), position: Vector3(0.0, 0.5, 0.8)),
          Mesh3D(
            shape: CuboidShape(size: Vector3(3.0, 2.0, 0.2)),
            position: Vector3(0.0, 1.0, 0.0),
          ),
        ],
      ),
      const Anchored3D(
        // A place in the world: the box's top corner nearest the eye.
        position: WorldPosition(0.5, 1.0, 1.3),
        alignment: Alignment.bottomCenter,
        offset: Offset(0.0, -12.0),
        leader: AnchorLeader3D(),
        child: Card(
          child: Padding(padding: EdgeInsets.all(6.0), child: Text('Corner')),
        ),
      ),
    ],
  );
}
