// Runs in the headless engine the visionOS app starts: no view, no
// package:flutter. The engine's renderer draws a lit floor and a turning
// cube on the wgpu drawing device, each frame into the textures the
// compositor hands the app, through each view's pose and projection; the
// app's render thread waits for it (frame_bridge.dart).
//
// The driver of the frames, not a step: the wall clock turns the cube.
// ignore_for_file: flutter3d_lints/step_reads_no_clock
//
// A headless engine inside a host app has no logger: `print` is what
// reaches Xcode's console.
// ignore_for_file: avoid_print
import 'dart:ffi';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_shaders/engine_wgsl.dart' show webGpuEngineShaders;
import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';
import 'package:vector_math/vector_math.dart';

import 'src/frame_bridge.dart';
import 'src/view_depth.dart';

/// The cube's turn, in radians a second.
const double _spin = 0.8;

/// The fraction of the compositor's texture size each view is drawn at,
/// stretched over it by the target: the simulator's views are 3840 by 2160.
const double _scale = 0.5;

@pragma('vm:entry-point')
Future<void> main() async {
  final device = await WgpuDrawing.open(
    request: const DeviceRequest(width: 64, height: 64, label: 'visionos'),
    stages: webGpuEngineShaders,
    backend: WgpuBackend.metal,
  );
  print('f3d: wgpu device on ${WgpuDrawing.adapterInfo(device)?.name}');
  final renderer = Renderer.create(device: device);
  final depth = ViewDepthNode();
  renderer.renderSteps.addNode(depth);
  final target = WgpuDrawing.createCompositorTarget(device);
  final scene = Scene();
  final stage = SceneNode(name: 'stage');
  scene.add(stage);
  final cube = _fill(stage, device);
  var placed = false;
  final views = <CameraView>[];
  final clock = Stopwatch()..start();
  var drawn = 0;

  ImmersiveFrames.attach((ImmersiveFrame frame) {
    final angle = _spin * clock.elapsedMicroseconds / 1e6;
    cube.setRotation(
      Quaternion.axisAngle(Vector3(0.0, 1.0, 0.0), angle) *
          Quaternion.axisAngle(Vector3(1.0, 0.0, 0.0), angle * 0.5),
    );
    while (views.length < frame.viewCount) {
      final eye = CameraNode(name: 'eye.${views.length}');
      scene.add(eye);
      views.add(CameraView(camera: eye));
    }
    if (!placed && frame.viewCount > 0) {
      placed = true;
      final head = eyePosition(frame.views[0]);
      // The floor under the head where the space opened. An origin on the
      // floor, as a headset's is, keeps it there; one at the eyes, as the
      // simulator's is, puts it a standing height below them.
      stage.setPosition(head.x, head.y < 1.0 ? head.y - 1.6 : 0.0, head.z);
      print('f3d: head at $head when the space opened');
    }
    for (var i = 0; i < frame.viewCount; i++) {
      final view = frame.views[i];
      final texture = frame.textures[view.texture];
      final camera = views[i].camera;
      placeEye(camera, view, near: frame.nearPlane, far: frame.farPlane);
      final result = renderer.render(
        width: (texture.width * _scale).round(),
        height: (texture.height * _scale).round(),
        scene: scene,
        views: <CameraView>[views[i]],
      );
      target.draw(
        result.frame,
        color: WgpuMetalTexture(
          address: texture.color.address,
          format: texture.colorSrgb != 0
              ? TextureFormat.b8g8r8a8UNormIntSRGB
              : TextureFormat.b8g8r8a8UNormInt,
          width: texture.width,
          height: texture.height,
          layers: texture.layers,
        ),
        depth: texture.depth == nullptr
            ? null
            : WgpuMetalTexture(
                address: texture.depth.address,
                format: TextureFormat.d32Float,
                width: texture.width,
                height: texture.height,
                layers: texture.layers,
              ),
        layer: view.slice,
        viewDepth: depth.texture,
        near: frame.nearPlane,
        far: frame.farPlane,
      );
    }
    // The compositor's present follows this on the app's queue, and wgpu
    // submits on a queue of its own.
    target.finish();
    if (drawn++ == 0) {
      print(
        'f3d: first frame drawn by the engine: ${frame.viewCount} view(s), '
        'depth from the surface buffer: ${depth.texture != null}',
      );
    }
  });
  print('f3d: dart scene running');
}

/// The floor and the lights of the window example, and its cube, two
/// metres ahead of where the space opened, at the height of a hand, all on
/// [stage]: the cube, for the frames to turn.
MeshNode _fill(SceneNode stage, GraphicsDevice device) {
  final floor = MeshNode(
    DeviceMesh.upload(
      device,
      const PlaneShape(width: 24.0, depth: 24.0).build(),
    ),
    RenderMaterial(
      name: 'floor',
      baseColor: LinearColor.fromSrgb(0.32, 0.34, 0.38),
      roughness: 0.9,
    ),
    name: 'floor',
  );
  final cube = MeshNode(
    DeviceMesh.upload(device, CuboidShape(size: Vector3.all(0.5)).build()),
    RenderMaterial(
      name: 'cube',
      baseColor: LinearColor.fromSrgb(0.85, 0.25, 0.12),
      roughness: 0.35,
    ),
    name: 'cube',
  )..setPosition(0.0, 1.2, -2.0);
  final sun = LightNode(name: 'sun')
    ..setPosition(4.0, 8.0, 3.0)
    ..lookAt(Vector3.zero());
  final lamp = LightNode.lumens(
    900.0,
    color: const LinearColor(0.6, 0.75, 1.0),
    range: 10.0,
    name: 'lamp',
  )..setPosition(-1.5, 1.5, -1.0);
  stage
    ..add(floor)
    ..add(cube)
    ..add(sun)
    ..add(lamp);
  return cube;
}
