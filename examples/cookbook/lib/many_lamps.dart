/// Sixty lamps, eight lights: every lamp glows, and the eight nearest the
/// camera light the room, moved to new lamps as the camera moves.
library;

// An example's frame code, not a fixed step.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: ManyLamps()));

/// Sixty lamps on three rings: more than the eight lights a draw is lit by.
final List<Vector3> lamps = <Vector3>[
  for (var i = 0; i < 60; i++)
    Vector3(math.cos(i * 0.1), 0.2, math.sin(i * 0.1))..scale(4.0 + i % 3),
];

/// A lamp's shape: a small ball.
const SphereShape bulb = SphereShape(radius: 0.2);

/// A lamp's glass: it glows whether or not a light sits in it.
final RenderMaterial glow = RenderMaterial(emissive: LinearColor(1, 0.6, 0.2));

/// How far the camera has circled, in radians.
double circling = 0.0;

/// The camera the scene draws through, once the scene is built.
CameraNode? eye;

/// Puts the camera [turn] radians round its circle, and each of the
/// [scene]'s lights on one of the lamps nearest it; the other lamps only
/// glow, and a glow costs no light at all.
void follow(Scene scene, CameraNode camera, double turn) {
  final eye = Vector3(math.cos(turn) * 9, 3.0, math.sin(turn) * 9);
  camera.setPositionFrom(eye);
  camera.lookAt(Vector3.zero());
  // Nearest first; the order of the list means nothing else.
  lamps.sort((a, b) => a.distanceTo(eye).compareTo(b.distanceTo(eye)));
  for (final (i, light) in scene.lights.indexed) {
    light.setPositionFrom(lamps[i]);
  }
}

/// A floor and sixty glowing lamps, with as many point lights as one draw
/// takes (`LightNode.maxLights`), so `Scene.overflowingLights` stays nought.
class ManyLamps extends StatelessWidget {
  /// Takes nothing: the lamps are fixed and the camera moves on its own.
  const ManyLamps({super.key});

  @override
  Widget build(BuildContext context) => Scene3D(
    onCreated: (scene) => eye = scene.camera,
    // A tenth of a radian a second: once round in about a minute.
    onFrame: (f) => follow(f.engine.scene, eye!, circling += f.seconds / 10),
    children: <Widget>[
      Mesh3D(
        shape: const PlaneShape(width: 20, depth: 20),
        material: RenderMaterial(),
      ),
      for (final at in lamps) Mesh3D(shape: bulb, position: at, material: glow),
      for (var i = 0; i < LightNode.maxLights; i++)
        Light3D.point(position: lamps[i], range: 5.0),
    ],
  );
}
