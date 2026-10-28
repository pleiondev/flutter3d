/// A sign over every checkpoint, said in the player's language.
///
///     flutter test test/checkpoint_signs_test.dart
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart' hide Matrix4;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_platformer/src/checkpoint_signs.dart';
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter3d_game_ui/flutter3d_game_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Level _level(String name) => Level.fromJson(
  jsonDecode(File('assets/levels/$name.json').readAsStringSync())
      as Map<String, Object?>,
);

GameStrings _strings() => GameStrings.fromJson(
  jsonDecode(File('assets/strings.json').readAsStringSync())
      as Map<String, Object?>,
);

CpuDevice _device() => CpuDevice(
  width: 16,
  height: 9,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

/// Every run drawn as one block, at once.
final class _Blocks extends TextRasterizer {
  @override
  RasterizedText rasterize(TextRasterRequest request) {
    final width = 4 * request.text.length + 1;
    return RasterizedText(
      width: width,
      height: 8,
      coverage: Uint8List(width * 8)..fillRange(0, width * 8, 255),
      baseline: 6.0,
    );
  }
}

void main() {
  group('the checkpoint signs', () {
    test('one over every checkpoint, in the player\'s language', () async {
      // Mutation: build them with the key and not `labels.applyLater`, and
      // a Russian player reads "Checkpoint".
      final level = _level('first_steps');
      final atlas = TextAtlas(device: _device(), rasterizer: _Blocks());
      final signs = await CheckpointSigns.build(
        level: level,
        atlas: atlas,
        strings: _strings(),
        locale: const Locale('ru'),
      );
      expect(signs.nodes, hasLength(5));
      expect(signs.nodes.first.text, 'Контрольная точка');
      expect(
        signs.nodes.first.sceneMatrix.getTranslation().y,
        greaterThan(
          level.entities.firstWhere((e) => e.type == 'checkpoint').position.y,
        ),
        reason: 'over the post, not in it',
      );
      signs.labels.apply(const Locale('en'));
      expect(signs.nodes.first.text, 'Checkpoint');
    });
  });
}
