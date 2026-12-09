/// A thousand sparks without compute: one instanced batch drawn in one call,
/// each spark placed on the CPU every frame, which every backend runs.
library;

// An example's frame code, not a fixed step.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;

import 'package:flutter/material.dart' hide Matrix4;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: InstancedParticles()));

/// How many sparks there are.
const int sparks = 1000;

/// How long a spark flies before it is thrown again, in seconds.
const double life = 2.0;

/// Where spark [i] is [t] seconds in: thrown up and out at its own angle,
/// falling under gravity, and thrown again every [life] seconds, each spark a
/// little after the one before.
Vector3 sparkAt(int i, double t) {
  final age = (t + i * life / sparks) % life;
  final r = (0.4 + i % 7 * 0.1) * age, a = i * 2.4;
  return Vector3(math.cos(a) * r, (5 - 4.9 * age) * age, math.sin(a) * r);
}

/// Moves every spark of [batch] to where it is at [t]: twenty floats each,
/// one upload a frame. Past a hundred thousand or so, a material's vertex
/// block reading `instance` and a `time` uniform moves them on the GPU
/// instead: a `.f3dmat` the build hook compiles, as
/// https://flutter3d.pleion.dev/core/own-material/ walks through.
void fly(InstancedMeshNode batch, double t) {
  final place = Matrix4.identity();
  for (var i = 0; i < sparks; i++) {
    batch.setTransform(i, place..setTranslation(sparkAt(i, t)));
  }
}

/// How long the sparks have been flying, in seconds.
double flying = 0.0;

/// A fountain of sparks, glowing orange, under the view's own camera.
class InstancedParticles extends StatelessWidget {
  /// Takes nothing: the batch is built once the device is open.
  const InstancedParticles({super.key});

  @override
  Widget build(BuildContext context) => Flutter3dView(
    onCreated: (engine) {
      final spark = CuboidShape(size: Vector3.all(0.04)).build();
      final mesh = DeviceMesh.upload(engine.device, spark);
      final glow = RenderMaterial(emissive: LinearColor(1.0, 0.5, 0.1));
      engine.scene.add(
        InstancedMeshNode(mesh, glow, capacity: sparks)..count = sparks,
      );
    },
    onFrame: (EngineFrame f) => fly(
      f.engine.scene.meshes.first as InstancedMeshNode,
      flying += f.seconds,
    ),
  );
}
