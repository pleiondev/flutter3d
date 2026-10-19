/// A level loaded from a file: a courtyard written as JSON, built into a
/// scene with its collision, and looked at from where somebody stands in it.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_game/flutter3d_game.dart';

void main() => runApp(const MaterialApp(home: LevelFromAFile()));

/// `assets/levels/courtyard.json` read from the bundle, its brushes baked
/// into one surface per material and its sun lit, and the camera put at eye
/// height on the level's spawn. The walk that carries the camera is the one a
/// game moves with its keys; here it only stands.
class LevelFromAFile extends StatelessWidget {
  /// Takes nothing: the level is read once the view has opened its device.
  const LevelFromAFile({super.key});

  /// Reads the level, builds it on [engine]'s device and stands in it.
  Future<void> open(Flutter3dEngine engine) async {
    final level = await loadLevelAsset('assets/levels/courtyard.json');
    final loaded = await const LevelLoader().build(
      level,
      device: engine.device,
      // Every entity type the file names is accepted, and none spawns yet.
      registry: registryFor(level),
    );
    final spawn = LevelWalk.spawnIn(level);
    engine.scene = loaded.scene;
    LevelWalk(
      world: loaded.collision,
      at: spawn.at,
      yaw: spawn.yaw,
    ).placeCamera(engine.camera);
  }

  @override
  Widget build(BuildContext context) =>
      Flutter3dView(onCreated: (engine) => open(engine).ignore());
}
