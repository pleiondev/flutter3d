/// Measure between two taps: each tap marks a point on the part's surface, a
/// line joins the two, and the distance between them reads in millimetres.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: MeasureBetweenTaps()));

/// The part: a crate 1200 by 400 by 800 millimetres. The scene's unit is the
/// metre, so a distance between two hits is metres, and a thousand of them a
/// millimetre.
final CuboidShape crate = CuboidShape(size: Vector3(1.2, 0.4, 0.8));

/// Where the camera stands.
final Vector3 standpoint = Vector3(1.0, 1.2, 1.6);

/// A line two points long, which lets go of the older point for each new one.
LineStripNode ruler(GraphicsDevice d) =>
    LineStripNode(device: d, material: RenderMaterial.polyline(), capacity: 2);

/// The crate, a line between the last two taps on it and their distance
/// above. Each new tap measures from the one before.
class MeasureBetweenTaps extends StatefulWidget {
  /// Takes nothing: nothing is measured until the first two taps.
  const MeasureBetweenTaps({super.key});

  @override
  State<MeasureBetweenTaps> createState() => _MeasureBetweenTapsState();
}

class _MeasureBetweenTapsState extends State<MeasureBetweenTaps> {
  HitResult? last;
  LineStripNode? line;
  String reading = 'Tap two points on the crate';

  // The line is lifted off the surface along its normal, or the surface hides
  // it in patches; the distance is between the hits themselves.
  void mark(Tap3D tap) => setState(() {
    line?.append(tap.hit.point + tap.hit.normal * 0.005);
    if (last case final from?) {
      reading = '${(from.point.distanceTo(tap.hit.point) * 1000).round()} mm';
    }
    last = tap.hit;
  });

  @override
  Widget build(BuildContext context) => Stack(
    children: <Widget>[
      Scene3D(
        onCreated: (view) => view.scene.add(line = ruler(view.device)),
        children: <Widget>[
          Camera3D(position: standpoint, target: Vector3.zero()),
          const Light3D.sun(),
          Mesh3D(shape: crate, material: RenderMaterial(), onTap: mark),
        ],
      ),
      Text(reading),
    ],
  );
}
