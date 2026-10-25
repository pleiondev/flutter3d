/// `FullscreenEffect(history: true)`: a caller's effect reads what it drew
/// the frame before.
///
///     dart test test/fullscreen_history_test.dart
///
/// The stage adds a quarter to its history's green, so a pixel that climbs
/// frame after frame is a history that was kept, and one that stays put is
/// the picture read again. Drawn on the software rasteriser, with copies and
/// with them masked off, because the two paths keep the history differently
/// and must answer alike.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart' show MaskedDevice;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show LinearColor;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 8;

/// Red one, green the history's plus a quarter: an accumulator.
final class _Accumulate extends CpuFragmentShader {
  const _Accumulate();

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final past = b.textures[FullscreenEffect.defaultHistorySlot]?.sample(
      v[0],
      v[1],
    );
    final green = (past?.y ?? 0.0) + 0.25;
    return Vector4(1.0, green > 1.0 ? 1.0 : green, 0.0, 1.0);
  }
}

final class _Rig {
  _Rig({bool copies = true, required bool history}) {
    cpu = CpuDevice(
      width: _size,
      height: _size,
      shaders: CpuShaderLibrary(<String, CpuStage>{
        ...builtinCpuShaders(),
        'Accumulate': const CpuStage.fragment(_Accumulate()),
      }),
    );
    final device = copies
        ? cpu
        : MaskedDevice(
            cpu,
            disabledFeatures: const <DeviceFeature>[DeviceFeature.textureCopy],
          );
    renderer = Renderer.create(device: device);
    effect = FullscreenEffect.present(
      name: 'accumulate',
      shader: cpu.shaders['Accumulate']!,
      history: history,
    );
    renderer.renderSteps.addNode(effect);
    scene.add(camera);
  }

  late final CpuDevice cpu;
  late final Renderer renderer;
  late final FullscreenEffect effect;
  final Scene scene = Scene();
  final CameraNode camera = CameraNode()..setPosition(0.0, 0.0, 3.0);

  /// The green of the top-left pixel of the next frame.
  Future<int> green() async {
    final result = renderer.render(
      width: _size,
      height: _size,
      scene: scene,
      views: <CameraView>[
        CameraView(
          camera: camera,
          clearColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
        ),
      ],
    );
    final bytes = await cpu.readback(result.frame);
    return bytes.getUint8(1);
  }

  Future<List<int>> greens(int frames) async => <int>[
    for (var i = 0; i < frames; i++) await green(),
  ];
}

void main() {
  test('without history the effect reads the picture every frame', () async {
    final greens = await _Rig(history: false).greens(3);
    expect(greens.toSet(), hasLength(1), reason: '$greens');
  });

  test('with history it reads its own output from the frame before', () async {
    final rig = _Rig(history: true);
    final greens = await rig.greens(3);
    expect(greens[1], greaterThan(greens[0]), reason: '$greens');
    expect(greens[2], greaterThan(greens[1]), reason: '$greens');
    expect(rig.effect.historyFrames, 3);
  });

  test('a device without copies keeps the same history', () async {
    final copied = await _Rig(history: true).greens(3);
    final drawn = await _Rig(history: true, copies: false).greens(3);
    expect(drawn, copied);
  });

  test('resetHistory starts over from the picture', () async {
    final rig = _Rig(history: true);
    final before = await rig.greens(2);
    rig.effect.resetHistory();
    expect(rig.effect.historyFrames, 0);
    expect(await rig.green(), before[0]);
    expect(await rig.green(), before[1]);
  });
}
