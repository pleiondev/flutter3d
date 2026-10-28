/// Grass over the outdoor floors: blades off what stands on the floor, the
/// ground painted in terrain layers under them.
///
///     flutter test test/meadow_test.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_platformer/src/meadow.dart';
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter_test/flutter_test.dart';

Level _level(String name) => Level.fromJson(
  jsonDecode(File('assets/levels/$name.json').readAsStringSync())
      as Map<String, Object?>,
);

CpuDevice _device() => CpuDevice(
  width: 16,
  height: 9,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

void main() {
  group('the meadow', () {
    test('the outdoor moss floors are meadows; a level of none has none', () {
      expect(MeadowPatch.of(_level('ascent')), hasLength(1));
      expect(MeadowPatch.of(_level('first_steps')), hasLength(4));
      expect(MeadowPatch.of(_level('foundry')), isEmpty);
    });

    test('no grass under what stands on the floor, bare patches between', () {
      // Mutation: skip the `standing` loop and the blades grow through the
      // stone block at (-30, 18).
      final patch = MeadowPatch.of(_level('ascent')).single;
      // The same floor with nothing standing on it grows grass where the
      // block is.
      final open = MeadowPatch(
        rect: patch.rect,
        top: patch.top,
        standing: const <FloorRect>[],
        seed: patch.seed,
      );
      final under = <(double, double)>[
        for (var x = -35.5; x < -24.5; x += 1.0)
          for (var z = 12.5; z < 23.5; z += 1.0) (x, z),
      ];
      expect(under.map((p) => patch.weightAt(p.$1, p.$2)), everyElement(0.0));
      expect(under.map((p) => open.weightAt(p.$1, p.$2)), contains(1.0));
      expect(patch.weightAt(-30.0, 40.0), 0.0, reason: 'off the floor');
      final weights = <double>[
        for (var x = -58.0; x < 58.0; x += 1.0)
          for (var z = -28.0; z < -24.0; z += 1.0) patch.weightAt(x, z),
      ];
      expect(weights.where((w) => w == 1.0), isNotEmpty, reason: 'grass');
      expect(weights.where((w) => w == 0.0), isNotEmpty, reason: 'bare');
    });

    test('grass streams in round the eye over the painted ground', () {
      final device = _device();
      final look = MeadowLook.build(
        device,
        MeadowPatch.of(_level('ascent')).single,
      );
      expect(look.ground.material.lighting, LightingModel.terrainLayers);
      expect(
        look.ground.material.extraTextures,
        contains('material_layer_mask'),
      );
      expect(look.grass.drawn, 0, reason: 'nothing before an eye');
      look.update(Vector3(0.0, 1.7, -10.0), 1.0);
      expect(look.grass.drawn, greaterThan(100));
      expect(look.grass.material.parameters['time']![0], 1.0);
    });
  });
}
