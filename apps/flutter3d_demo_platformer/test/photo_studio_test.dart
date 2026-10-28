/// Photo mode's studio: the level put away and back, a shadow catcher, a
/// backdrop and a cut-out with its alpha kept.
///
///     flutter test test/photo_studio_test.dart
library;

import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_platformer/src/photo_studio.dart';
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter_test/flutter_test.dart';

CpuDevice _device() => CpuDevice(
  width: 16,
  height: 9,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

void main() {
  group('the studio', () {
    test('hides the level and puts it back exactly as it was', () {
      // Mutation: show every node on `unstage`, and a lamp the level had
      // switched off comes back on.
      final device = _device();
      final scene = Scene();
      final runner = scene.add(SceneNode(name: 'runner'));
      final wall = scene.add(SceneNode(name: 'wall'));
      final off = scene.add(SceneNode(name: 'off')..isVisible = false);
      final studio = PhotoStudio();
      void turn() => studio.turn(
        device: device,
        scene: scene,
        feet: Vector3.zero(),
        keep: <SceneNode>[runner],
      );
      turn();
      expect(studio.shot, StudioShot.studio);
      expect(wall.isVisible, isFalse);
      expect(runner.isVisible, isTrue);
      expect(
        scene.meshes.map((m) => m.material.lighting),
        contains(LightingModel.shadowCatcher),
      );
      expect(studio.sky(const SkySettings(), device).backdrop, isNotNull);
      expect(studio.alpha, PhotoAlpha.opaque);
      turn();
      expect(studio.shot, StudioShot.cutout);
      expect(studio.alpha, PhotoAlpha.keep);
      expect(studio.clearColor(LinearColor.black).a, 0.0);
      turn();
      expect(studio.shot, StudioShot.scene);
      expect(wall.isVisible, isTrue);
      expect(off.isVisible, isFalse);
      expect(scene.root.children, <SceneNode>[runner, wall, off]);
    });
  });
}
