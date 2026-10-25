/// A section cut reaches the GPU's stages, and costs the opaque variants
/// nothing while it is off.
///
/// `lib/clip.glsl` is included where `surface.glsl` reads a surface, in the
/// depth pre-draw and in the id stage, and left out of the opaque variants:
/// a `discard` anywhere in a stage turns off early depth for every draw
/// through it. So the renderer has to send a node the cut reaches through the
/// stage that discards, bind the cut there, and go back to the opaque variant
/// for a node the cut does not reach and for every node once it is off.
///
/// Held on `FakeBackend` with the committed `stageBindings`, read off the
/// compiled Metal, so a stage that dropped the block, or a bind to a stage
/// that has no slot for it, fails here.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_shaders/backend.dart';
import 'package:flutter_test/flutter_test.dart';

/// An opaque box (`Pbr`), a blended sphere (`Lambert`) and a masked card
/// (`Toon`, pre-drawn), as `debug_view_variant_test.dart` builds them.
({Scene scene, CameraNode camera, MeshNode box}) _scene(FakeBackend device) {
  final box = MeshNode(
    DeviceMesh.upload(device, CuboidShape(size: Vector3.all(1.0)).build()),
    RenderMaterial(name: 'box'),
    name: 'box',
  )..setPosition(-1.2, 0.0, 0.0);
  final scene = Scene(name: 'cut')
    ..add(box)
    ..add(
      MeshNode(
        DeviceMesh.upload(device, SphereShape(radius: 0.5).build()),
        RenderMaterial(
          name: 'glass',
          lighting: LightingModel.lambert,
          alphaMode: MaterialAlphaMode.blend,
          baseColor: LinearColor.fromSrgb(1.0, 1.0, 1.0, 0.5),
        ),
        name: 'glass',
      ),
    )
    ..add(
      MeshNode(
        DeviceMesh.upload(
          device,
          CuboidShape(size: Vector3(1.0, 1.0, 0.1)).build(),
        ),
        RenderMaterial(
          name: 'leaf',
          lighting: LightingModel.toon,
          alphaMode: MaterialAlphaMode.mask,
          alphaCutoff: 0.5,
        ),
        name: 'leaf',
      )..setPosition(1.2, 0.0, 0.0),
    )
    ..add(
      LightNode(name: 'sun')
        ..setPosition(2.0, 4.0, 3.0)
        ..lookAt(Vector3.zero()),
    );
  final camera = CameraNode(name: 'eye')..setPosition(0.0, 0.0, 5.0);
  scene.add(camera);
  return (scene: scene, camera: camera, box: box);
}

/// The stage each lit `FragInfo` bind of the last frame went to.
Set<String> _litStages(FakeBackend device) => {
  for (final pass in device.passes)
    for (final command in pass.commands)
      if (command case RecordedUniformBlock(:final shader, block: 'FragInfo'))
        shader.name,
};

/// Each `ClipInfo` bind of the last frame: the stage and the plane count.
List<({String stage, double planes})> _clipBinds(FakeBackend device) => [
  for (final pass in device.passes)
    for (final command in pass.commands)
      if (command case RecordedUniformBlock(
        :final shader,
        block: 'ClipInfo',
        :final members,
      ))
        (stage: shader.name, planes: members['clip_params']![0]),
];

void main() {
  late FakeBackend device;
  late Renderer renderer;
  late ({Scene scene, CameraNode camera, MeshNode box}) built;

  setUp(() {
    device = FakeBackend(stageBindings: stageBindings);
    final texel = device.createTextureFromPixels(
      width: 1,
      height: 1,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData(4),
    );
    renderer = Renderer.create(
      device: device,
      fallbackAlbedo: texel,
      fallbackNormal: texel,
    );
    built = _scene(device);
  });

  void frame(RenderSettings settings) {
    device.passes.clear();
    renderer.render(
      width: 64,
      height: 48,
      scene: built.scene,
      views: <CameraView>[CameraView(camera: built.camera)],
      settings: settings,
    );
    device.finishOldestFrame();
  }

  const off = RenderSettings();
  final cut = RenderSettings(
    clipping: ClippingSettings(
      planes: <ClipPlane>[
        ClipPlane(
          normal: Vector3(0.0, 0.0, -1.0),
          point: const WorldPosition(0.0, 0.0, 0.0),
        ),
      ],
    ),
  );

  test('the compiled stages keep the cut where a surface is read', () {
    // Mutation: drop `#include <lib/clip.glsl>` from `surface.glsl`, or the
    // call, and regenerate; every lit entry here loses the block.
    for (final stage in <String>[
      'Unlit',
      'Lambert',
      'BlinnPhong',
      'Pbr',
      'PbrLayered',
      'Toon',
      'Xray',
      'Impostor',
      'DepthPredraw',
      'ObjectId',
    ]) {
      expect(stageBindings[stage]!.blocks, contains('ClipInfo'), reason: stage);
    }
    expect(renderer.drawsClipping, isTrue);
  });

  test('the opaque variants are compiled without it', () {
    // Mutation: include `clip.glsl` with `F3D_OPAQUE` defined; the variant
    // then discards and loses its early depth on every draw.
    for (final stage in <String>[
      'UnlitOpaque',
      'LambertOpaque',
      'BlinnPhongOpaque',
      'PbrOpaque',
      'PbrLayeredOpaque',
      'ToonOpaque',
    ]) {
      expect(
        stageBindings[stage]!.blocks,
        isNot(contains('ClipInfo')),
        reason: stage,
      );
    }
  });

  test('with no cut, the opaque box draws through its variant', () {
    frame(off);
    expect(_litStages(device), <String>{'PbrOpaque', 'Lambert', 'ToonOpaque'});
    // Bound where a stage keeps it, and cutting nothing.
    expect(_clipBinds(device).map((b) => b.planes).toSet(), <double>{0.0});
    expect(device.bindingViolations, isEmpty);
  });

  test('a cut sends the box through the stage that discards, and binds', () {
    // Mutation: drop `sectioned` from the opaque-stage choice; the box then
    // goes through `PbrOpaque`, which cannot cut it.
    frame(cut);
    expect(_litStages(device), <String>{'Pbr', 'Lambert', 'ToonOpaque'});
    final binds = _clipBinds(device);
    final cutStages = {
      for (final b in binds)
        if (b.planes == 1.0) b.stage,
    };
    // The card's pre-draw makes its cut; its lit half follows it `equal`.
    expect(cutStages, <String>{'Pbr', 'Lambert', 'DepthPredraw'});
    expect(device.bindingViolations, isEmpty);
  });

  test('a node the cut does not reach keeps its opaque variant', () {
    built.box.clippable = false;
    frame(cut);
    expect(_litStages(device), contains('PbrOpaque'));
    expect(_litStages(device), isNot(contains('Pbr')));
    expect(device.bindingViolations, isEmpty);
  });

  test('turning the cut off goes back to the opaque variant', () {
    frame(cut);
    frame(off);
    expect(_litStages(device), <String>{'PbrOpaque', 'Lambert', 'ToonOpaque'});
  });
}
