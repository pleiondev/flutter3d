/// A debug view draws through its lighting model's debug twin, and only
/// while a view is on.
///
/// The stages every frame draws are compiled without the debug views
/// (`F3D_DEBUG_VIEWS` in `surface.glsl`): an untaken branch on a uniform
/// still cost a phone a tenth of its frame. So the renderer has to pick the
/// twin of the stage a draw would use, `<stage>Debug`, for exactly the draws
/// that show a view — the frame's, or a subtree's own — and go back to the
/// plain stages when the view is turned off. The opaque variant has its own
/// twin, so a draw keeps the variant's code, and its picture, under a view.
///
/// Held on `FakeBackend`, which records each `FragInfo` bind with the stage
/// it went to, and with the committed `stageBindings`, so the twin is held to
/// what its compiled stage keeps.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_shaders/backend.dart';
import 'package:flutter_test/flutter_test.dart';

/// Three draws told apart by their model: an opaque box (`Pbr`, drawn through
/// `PbrOpaque`), a blended sphere (`Lambert`, through the plain stage) and a
/// masked card (`Toon`, a depth pre-draw and then `ToonOpaque`).
({Scene scene, CameraNode camera, MeshNode box}) _scene(FakeBackend device) {
  final box = MeshNode(
    DeviceMesh.upload(device, CuboidShape(size: Vector3.all(1.0)).build()),
    RenderMaterial(name: 'box'),
    name: 'box',
  )..setPosition(-1.2, 0.0, 0.0);
  final scene = Scene(name: 'debug views')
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

/// Each lit `FragInfo` bind of the frame just drawn: the stage it went to,
/// and `debug_view` as it was handed over.
List<({String stage, Float32List view})> _litBinds(FakeBackend device) => [
  for (final pass in device.passes)
    for (final command in pass.commands)
      if (command
          case RecordedUniformBlock(
            :final shader,
            block: 'FragInfo',
            :final members,
          )
          when members.containsKey('debug_view'))
        (stage: shader.name, view: members['debug_view']!),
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

  List<({String stage, Float32List view})> frame(RenderSettings settings) {
    device.passes.clear();
    renderer.render(
      width: 64,
      height: 48,
      scene: built.scene,
      views: <CameraView>[CameraView(camera: built.camera)],
      settings: settings,
    );
    device.finishOldestFrame();
    return _litBinds(device);
  }

  const off = RenderSettings();
  const normals = RenderSettings(
    debugView: DebugViewSettings(view: DebugView.normal),
  );

  test('with no view on, every draw goes through the plain stages', () {
    final stages = frame(off).map((bind) => bind.stage).toSet();
    expect(stages, <String>{'PbrOpaque', 'Lambert', 'ToonOpaque'});
    expect(device.bindingViolations, isEmpty);
  });

  test('a view on sends every lit draw through the twin of its stage', () {
    frame(off);
    final binds = frame(normals);
    final byStage = <String, Float32List>{
      for (final bind in binds) bind.stage: bind.view,
    };
    // The opaque box and the pre-drawn card through the opaque variant's
    // twin, the blend through the plain stage's.
    expect(byStage.keys.toSet(), <String>{
      'PbrOpaqueDebug',
      'LambertDebug',
      'ToonOpaqueDebug',
    });
    // `DebugView.normal` is code two, on the right of a wipe at nought.
    for (final view in byStage.values) {
      expect(view[0], 2.0);
    }
    expect(device.linkedPipelines, contains('MeshVertex+PbrOpaqueDebug'));
    expect(device.bindingViolations, isEmpty);
  });

  test('turning the view off goes back to the plain stages, linking nothing '
      'new', () {
    frame(off);
    frame(normals);
    final linked = device.linkedPipelines.length;
    final stages = frame(off).map((bind) => bind.stage).toSet();
    expect(stages, <String>{'PbrOpaque', 'Lambert', 'ToonOpaque'});
    expect(
      device.linkedPipelines.length,
      linked,
      reason: 'both variants are held, so switching back is a bind',
    );
  });

  test('a subtree with a view of its own is the one draw through a twin', () {
    built.box.debugView = DebugView.albedo;
    addTearDown(() => built.box.debugView = null);
    final stages = frame(off).map((bind) => bind.stage).toSet();
    expect(stages, <String>{'PbrOpaqueDebug', 'Lambert', 'ToonOpaque'});
  });

  test('and a subtree that turns the view off keeps the plain stage', () {
    built.box.debugView = DebugView.off;
    addTearDown(() => built.box.debugView = null);
    final stages = frame(normals).map((bind) => bind.stage).toSet();
    expect(stages, <String>{'PbrOpaque', 'LambertDebug', 'ToonOpaqueDebug'});
  });
}
