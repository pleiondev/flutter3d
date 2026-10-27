/// Static casters live in an atlas of their own, and a moving caster redraws
/// only itself over a copy of them — `S1`.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/testing.dart' show MaskedDevice;
import 'package:flutter_test/flutter_test.dart';

const int _size = 64;

/// [inner], with the depth it writes dropped: a copy that carries colour
/// alone, as GLSL ES 1.00 has no `gl_FragDepth` to write.
final class _ColourOnly extends CpuFragmentShader {
  const _ColourOnly(this.inner);

  final CpuFragmentShader inner;

  @override
  Vector4? run(Float32List v, ShaderBindings bindings, FragmentContext c) {
    final colour = inner.run(v, bindings, c);
    c.fragDepth = null;
    return colour;
  }
}

/// A floor that receives, a row of walls, and one block that moves, with the
/// walls marked static when [static].
({Scene scene, MeshNode mover, CameraNode camera}) _scene(
  CpuDevice device, {
  required bool static,
}) {
  final floor = DeviceMesh.upload(
    device,
    CuboidShape(size: Vector3(20, 0.1, 20)).build(),
  );
  final block = DeviceMesh.upload(device, CuboidShape().build());
  final scene = Scene()
    ..add(
      MeshNode(
          floor,
          RenderMaterial(
            name: 'floor',
            baseColor: LinearColor.fromSrgb(0.9, 0.9, 0.9, 1.0),
          ),
        )
        ..setPosition(0.0, -1.0, 0.0)
        ..shadowCasting = ShadowCastingMode.off,
    )
    ..add(
      LightNode(intensity: 6.0 * LightNode.legacyUnit, castsShadow: true)
        ..setPosition(4.0, 5.0, 0.01)
        ..lookAt(Vector3.zero()),
    );
  for (var i = 0; i < 5; i++) {
    scene.add(
      MeshNode(block, RenderMaterial(name: 'wall $i'))
        ..setPosition(-4.0 + i * 2.0, 0.0, -2.0)
        ..shadowIsStatic = static,
    );
  }
  final mover = scene.add(
    MeshNode(block, RenderMaterial(name: 'mover'), name: 'mover')
      ..setPosition(-1.0, 0.0, 1.0),
  );
  final camera = scene.add(CameraNode())
    ..setPosition(0.0, 4.0, 6.0)
    ..lookAt(Vector3(0.0, 0.0, -1.0));
  return (scene: scene, mover: mover, camera: camera);
}

/// A tall wall between the light and a block that moves, the wall marked
/// static when [static]: the block stands in the wall's shadow, farther
/// from the light than the wall, and its top and the face towards the light
/// are in view.
({Scene scene, MeshNode mover, CameraNode camera}) _behindWall(
  CpuDevice device, {
  required bool static,
}) {
  final floor = DeviceMesh.upload(
    device,
    CuboidShape(size: Vector3(20, 0.1, 20)).build(),
  );
  final wall = DeviceMesh.upload(
    device,
    CuboidShape(size: Vector3(0.2, 5.0, 3.0)).build(),
  );
  final block = DeviceMesh.upload(device, CuboidShape().build());
  final scene = Scene()
    ..add(
      MeshNode(
          floor,
          RenderMaterial(baseColor: LinearColor.fromSrgb(0.9, 0.9, 0.9, 1.0)),
        )
        ..setPosition(0.0, -0.55, 0.0)
        ..shadowCasting = ShadowCastingMode.off,
    )
    ..add(
      LightNode(intensity: 6.0 * LightNode.legacyUnit, castsShadow: true)
        ..setPosition(5.0, 5.0, 0.01)
        ..lookAt(Vector3.zero()),
    )
    ..add(
      MeshNode(wall, RenderMaterial(name: 'wall'))
        ..setPosition(2.0, 1.5, 0.0)
        ..shadowIsStatic = static,
    );
  final mover = scene.add(
    MeshNode(block, RenderMaterial(name: 'mover'), name: 'mover'),
  );
  final camera = scene.add(CameraNode())
    ..setPosition(3.0, 2.0, 6.0)
    ..lookAt(Vector3.zero());
  return (scene: scene, mover: mover, camera: camera);
}

/// A field of small static blocks, sixty of them, for a walk over: enough
/// that a strip holds a few and a whole tile holds many.
({Scene scene, CameraNode camera}) _field(CpuDevice device) {
  final floor = DeviceMesh.upload(
    device,
    CuboidShape(size: Vector3(30, 0.1, 30)).build(),
  );
  final block = DeviceMesh.upload(
    device,
    CuboidShape(size: Vector3(0.4, 0.8, 0.4)).build(),
  );
  final scene = Scene()
    ..add(
      MeshNode(
          floor,
          RenderMaterial(baseColor: LinearColor.fromSrgb(0.9, 0.9, 0.9, 1.0)),
        )
        ..setPosition(0.0, -0.45, 0.0)
        ..shadowCasting = ShadowCastingMode.off,
    )
    ..add(
      LightNode(intensity: 6.0 * LightNode.legacyUnit, castsShadow: true)
        ..setPosition(4.0, 5.0, 0.01)
        ..lookAt(Vector3.zero()),
    );
  for (var i = 0; i < 12; i++) {
    for (var j = 0; j < 5; j++) {
      scene.add(
        MeshNode(block, RenderMaterial())
          ..setPosition(-6.0 + i * 1.1, 0.0, -3.0 + j * 1.2)
          ..shadowIsStatic = true,
      );
    }
  }
  final camera = scene.add(CameraNode());
  return (scene: scene, camera: camera);
}

const RenderSettings _settings = RenderSettings(
  shadows: ShadowSettings(enabled: true, cascades: 3),
);

void main() {
  int cascadeDraws(FrameResult frame) => frame.passes
      .where((p) => p.name == 'directional shadows')
      .fold(0, (a, p) => a + p.drawCalls);

  CpuDevice device() => CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );

  FrameResult render(Renderer renderer, Scene scene, CameraNode camera) =>
      renderer.render(
        width: _size,
        height: _size,
        scene: scene,
        views: <CameraView>[CameraView(camera: camera)],
        settings: _settings,
      );

  test('a moving caster over static walls draws itself and a copy', () {
    final gpu = device();
    final built = _scene(gpu, static: true);
    final renderer = Renderer.create(device: gpu);
    render(renderer, built.scene, built.camera);
    expect(cascadeDraws(render(renderer, built.scene, built.camera)), 0);

    built.mover.translate(0.5, 0.0, 0.0);
    final moved = cascadeDraws(render(renderer, built.scene, built.camera));
    // At most one copy and the mover per cascade: the five walls are not
    // drawn again. Mutation: drop `only: false` from the frame's draw. Every
    // wall is drawn into every tile it is in, on top of its own copy.
    expect(moved, greaterThan(0));
    expect(moved, lessThanOrEqualTo(3 * 2));
  });

  test('the split draws what drawing everything draws', () async {
    final gpu = device();
    Future<List<int>> pixels(FrameResult result) async {
      final bytes = await gpu.readback(result.frame);
      return <int>[
        for (var i = 0; i < _size * _size * 4; i++) bytes.getUint8(i),
      ];
    }

    final split = _scene(gpu, static: true);
    final whole = _scene(gpu, static: false);
    final splitRenderer = Renderer.create(device: gpu);
    final wholeRenderer = Renderer.create(device: gpu);
    for (var step = 0; step < 4; step++) {
      final a = await pixels(render(splitRenderer, split.scene, split.camera));
      final b = await pixels(render(wholeRenderer, whole.scene, whole.camera));
      // Mutation: copy colour without `gl_FragDepth`. The mover's shadow is
      // drawn over the walls' wherever it is farther from the light.
      expect(a, b, reason: 'frame $step');
      split.mover.translate(0.0, 0.0, -0.8);
      whole.mover.translate(0.0, 0.0, -0.8);
    }
  });

  test('without fragment depth every caster is drawn into the tile', () async {
    // Impeller's OpenGL ES path, on the software rasteriser: a device that
    // does not list `fragmentDepth`, and a `ShadowCopy` that writes colour
    // alone, as `shadow_copy.frag` does under `IMPELLER_TARGET_OPENGLES`.
    final cpu = CpuDevice(
      width: _size,
      height: _size,
      shaders: CpuShaderLibrary(<String, CpuStage>{
        ...builtinCpuShaders(),
        'ShadowCopy': CpuStage.fragment(
          _ColourOnly(builtinCpuShaders()['ShadowCopy']!.fragment!),
        ),
      }),
    );
    final gpu = MaskedDevice(
      cpu,
      disabledFeatures: const <DeviceFeature>{DeviceFeature.fragmentDepth},
    );
    Future<List<int>> pixels(FrameResult result) async {
      final bytes = await gpu.readback(result.frame);
      return <int>[
        for (var i = 0; i < _size * _size * 4; i++) bytes.getUint8(i),
      ];
    }

    FrameResult draw(Renderer renderer, Scene scene, CameraNode camera) =>
        renderer.render(
          width: _size,
          height: _size,
          scene: scene,
          views: <CameraView>[CameraView(camera: camera)],
          settings: _settings,
        );

    final split = _behindWall(cpu, static: true);
    final whole = _behindWall(cpu, static: false);
    final splitRenderer = Renderer.create(device: gpu);
    final wholeRenderer = Renderer.create(device: gpu);
    for (var step = 0; step < 4; step++) {
      final drawn = draw(splitRenderer, split.scene, split.camera);
      final reference = draw(wholeRenderer, whole.scene, whole.camera);
      // Mutation: drop the `fragmentDepth` test from the split. The tile
      // starts from a copy with no depth in it, the block behind the wall
      // writes its farther depth over the wall's, and its own top and its
      // face towards the light come out lit.
      expect(
        await pixels(drawn),
        await pixels(reference),
        reason: 'frame $step',
      );
      // The wall marked static is drawn as often as an unmarked one: no
      // copy, and no static atlas to copy from.
      expect(cascadeDraws(drawn), cascadeDraws(reference), reason: '$step');
      split.mover.translate(-0.15, 0.0, 0.0);
      whole.mover.translate(-0.15, 0.0, 0.0);
    }
  });

  test('a camera walking over static walls scrolls their tiles', () async {
    final gpu = device();
    Future<List<int>> pixels(FrameResult result) async {
      final bytes = await gpu.readback(result.frame);
      return <int>[
        for (var i = 0; i < _size * _size * 4; i++) bytes.getUint8(i),
      ];
    }

    void place(CameraNode camera, int step) {
      final x = -2.0 + step * 0.35;
      camera
        ..setPosition(x, 4.0, 6.0)
        ..lookAt(Vector3(x, 0.0, -1.0));
    }

    final walk = _field(gpu);
    final kept = Renderer.create(device: gpu);
    final draws = <int>[];
    for (var step = 0; step < 8; step++) {
      place(walk.camera, step);
      final result = render(kept, walk.scene, walk.camera);
      draws.add(cascadeDraws(result));
      final cached = await pixels(result);

      final fresh = _field(gpu);
      place(fresh.camera, step);
      final drawn = await pixels(
        render(Renderer.create(device: gpu), fresh.scene, fresh.camera),
      );
      // A scrolled tile holds the depths it held, moved and offset, where a
      // fresh one computes them again; the two may round apart by a hair at
      // a shadow's very edge, and nowhere else.
      var differ = 0;
      for (var i = 0; i < cached.length; i++) {
        if ((cached[i] - drawn[i]).abs() > 2) differ++;
      }
      // Mutation: flip the sign of the scroll in the copy. The walls'
      // shadows walk the wrong way and most of the floor disagrees.
      expect(differ, lessThan(cached.length ~/ 200), reason: 'frame $step');
    }
    // Every frame after the first draws the blocks of the strips that came
    // into view, not of whole tiles: measured, a dozen draws a frame where
    // redrawing the moved tiles takes sixty-eight. Mutation: return null
    // from `_scrollBetween`. Every moved tile draws all its blocks again.
    for (final later in draws.skip(1)) {
      expect(later, lessThan(draws.first ~/ 4));
    }
  });
}
