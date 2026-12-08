// An example's frame code, not a fixed step.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A day and a night: the physical sky and the sun that lights the scene
/// turned together, a whole day in thirty seconds.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: DayAndNight()));

/// The robot on a lawn under a sky that scatters the sun as it climbs and sets. The
/// sky points at the sun and the light comes from it, so both are made from
/// one direction every frame.
class DayAndNight extends StatefulWidget {
  /// Takes nothing: the day starts at nine in the morning.
  const DayAndNight({super.key});

  @override
  State<DayAndNight> createState() => _DayAndNightState();
}

class _DayAndNightState extends State<DayAndNight> {
  double hour = 9.0;

  @override
  Widget build(BuildContext context) {
    final angle = (hour - 6.0) / 12.0 * math.pi;
    final toSun = Vector3(math.cos(angle), math.sin(angle), -0.3).normalized();
    return Scene3D(
      view: ViewSettings(
        settings: RenderSettings(
          sky: SkySettings(enabled: true, directionToSun: toSun),
        ),
      ),
      onFrame: (f) => setState(() => hour = (hour + f.seconds * 0.8) % 24.0),
      children: <Widget>[
        Camera3D(position: Vector3(0, 3, 10), target: Vector3(0, 2, 0)),
        // Below the horizon the sky still glows, but nothing is lit by it.
        if (toSun.y > 0.0) Light3D.sun(direction: -toSun),
        Model3D(source: 'hub:78dc9583-8811-4f31-b9de-33c49f928f92@1'),
        Material3D(
          baseColor: LinearColor.fromSrgb(0.35, 0.45, 0.3),
          children: const <Widget>[
            Mesh3D(shape: PlaneShape(width: 40, depth: 40)),
          ],
        ),
      ],
    );
  }
}
