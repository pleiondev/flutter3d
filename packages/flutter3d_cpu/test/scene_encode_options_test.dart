/// `SceneEncodeRequest`'s options, drawn through the software rasteriser: a
/// layer mask, a list of meshes, a cull mode and a material that replaces
/// every mesh's own, each left at null drawing what rc.2 drew.
///
///     dart test test/scene_encode_options_test.dart
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 32;
const int _height = 16;

/// A node that draws a studio scene of its own into a target of its own
/// through `encodeScene`, with whatever options [options] adds, and keeps
/// the picture.
final class _StudioPass extends RenderNode {
  _StudioPass(this.device, this.studio, this.camera, this.options);

  final CpuDevice device;
  final Scene studio;
  final CameraNode camera;
  final SceneEncodeRequest Function(SceneEncodeRequest plain) options;
  Float32List? pixels;

  @override
  String get name => 'studio pass';

  @override
  List<ResourceId> get reads => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  void execute(RenderFrame frame) {
    final color = device.createTexture(
      const RenderTargetDescriptor(
        width: _width,
        height: _height,
        format: TextureFormat.r16g16b16a16Float,
      ),
    );
    final depth = device.createTexture(
      const RenderTargetDescriptor(
        width: _width,
        height: _height,
        format: TextureFormat.d32FloatS8UInt,
      ),
    );
    final encoder = device.beginRenderPass(
      RenderPassDescriptor(
        colors: <ColorTarget>[
          ColorTarget(texture: color, clearValue: ClearColor.transparentBlack),
        ],
        depth: DepthTarget(texture: depth),
      ),
    );
    const full = ScreenRect(width: _width, height: _height);
    encoder.setState(
      const PassState(
        primitiveType: PrimitiveType.triangle,
        depthWrite: true,
        depthCompare: CompareFunction.less,
      ).copyWith(viewport: PassViewport.ofRect(full), scissor: full),
    );
    frame.invalidatePipeline();
    frame.services.encodeScene(
      options(
        SceneEncodeRequest(
          frame: frame,
          encoder: encoder,
          scene: studio,
          viewProjection: toDepthRange(
            camera.viewProjection(_width / _height),
            device.depthRange,
          ),
          cameraPosition: camera.readViewOrigin(),
        ),
      ),
    );
    encoder.submit();
    pixels = Float32List.fromList((color.backend as CpuTexture).pixels);
    frame.resources.provide(
      FrameResourceIds.hdrColor,
      frame.resources.texture(FrameResourceIds.hdrColor),
    );
  }
}

/// The plain request with [layerMask], [meshes], [cullMode] and
/// [overrideMaterial] added.
SceneEncodeRequest Function(SceneEncodeRequest) _with({
  int? layerMask,
  List<MeshNode>? meshes,
  CullMode? cullMode,
  RenderMaterial? overrideMaterial,
}) =>
    (SceneEncodeRequest plain) => SceneEncodeRequest(
      frame: plain.frame,
      encoder: plain.encoder,
      scene: plain.scene,
      viewProjection: plain.viewProjection,
      cameraPosition: plain.cameraPosition,
      layerMask: layerMask,
      meshes: meshes,
      cullMode: cullMode,
      overrideMaterial: overrideMaterial,
    );

RenderMaterial _unlit(LinearColor color) =>
    RenderMaterial(lighting: LightingModel.unlit, baseColor: color);

final class _Stage {
  _Stage() {
    device = CpuDevice(
      width: _width,
      height: _height,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    camera = CameraNode(
      projection: const PerspectiveProjection(
        fieldOfView: 1.0,
        near: 0.1,
        far: 100.0,
      ),
    );
    MeshNode box(String name, LinearColor color, double x, int layer) =>
        MeshNode(
            DeviceMesh.upload(
              device,
              CuboidShape(size: Vector3.all(1.0)).build(),
            ),
            _unlit(color),
            name: name,
          )
          ..setPosition(x, 0.0, -4.0)
          ..layerMask = layer;
    left = box('left', const LinearColor(1, 0, 0), -1.2, 1);
    right = box('right', const LinearColor(0, 0, 1), 1.2, 2);
    // A room round the camera: its faces point out, so from inside every one
    // is a back face.
    room = MeshNode(
      DeviceMesh.upload(device, CuboidShape(size: Vector3.all(40.0)).build()),
      _unlit(const LinearColor(0, 1, 0)),
      name: 'room',
    )..layerMask = 4;
    studio = Scene()
      ..add(camera)
      ..add(left)
      ..add(right)
      ..add(room);
  }

  late final CpuDevice device;
  late final CameraNode camera;
  late final MeshNode left;
  late final MeshNode right;
  late final MeshNode room;
  late final Scene studio;

  /// The studio drawn with [options], as (red, green, blue) summed over the
  /// left half and over the right half of the picture.
  ({Vector3 left, Vector3 right}) draw(
    SceneEncodeRequest Function(SceneEncodeRequest) options,
  ) {
    final pass = _StudioPass(device, studio, camera, options);
    final eye = CameraNode();
    Renderer.create(device: device)
      ..renderSteps.addNode(pass)
      ..render(
        width: _width,
        height: _height,
        scene: Scene()..add(eye),
        views: <CameraView>[CameraView(camera: eye)],
      );
    final pixels = pass.pixels!;
    final l = Vector3.zero();
    final r = Vector3.zero();
    for (var y = 0; y < _height; y++) {
      for (var x = 0; x < _width; x++) {
        final i = (y * _width + x) * 4;
        (x < _width ~/ 2 ? l : r).add(
          Vector3(pixels[i], pixels[i + 1], pixels[i + 2]),
        );
      }
    }
    return (left: l, right: r);
  }
}

void main() {
  test('each mesh on the mask is drawn in its own look', () {
    final it = _Stage();
    final drawn = it.draw(_with(layerMask: 3));
    expect(drawn.left.x, greaterThan(1.0), reason: 'the red box');
    expect(drawn.right.z, greaterThan(1.0), reason: 'the blue box');
  });

  test('a layer mask leaves out the meshes it shares no bit with', () {
    // Mutation: ignore the mask — the red box is drawn on layer 1.
    final it = _Stage();
    final drawn = it.draw(_with(layerMask: 2));
    expect(drawn.left.x, 0.0, reason: 'the red box is on layer 1');
    expect(drawn.right.z, greaterThan(1.0));
    expect(drawn.left.y + drawn.right.y, 0.0, reason: 'the room is layer 4');
  });

  test('a mesh list draws those meshes and no others', () {
    // Mutation: draw the scene's meshes — the blue box comes back.
    final it = _Stage();
    final drawn = it.draw(_with(meshes: <MeshNode>[it.left]));
    expect(drawn.left.x, greaterThan(1.0));
    expect(drawn.right.z, 0.0);
    expect(drawn.left.y + drawn.right.y, 0.0, reason: 'the room is not named');
  });

  test('a hidden mesh in the list stays hidden', () {
    // Mutation: skip the visibility test for a named mesh.
    final it = _Stage();
    it.left.isVisible = false;
    final drawn = it.draw(_with(meshes: <MeshNode>[it.left, it.right]));
    expect(drawn.left.x, 0.0);
    expect(drawn.right.z, greaterThan(1.0));
  });

  test('a cull mode replaces the material\'s', () {
    // Seen from inside, the room is all back faces. Mutation: drop the
    // option on the way to the draw — the room stays culled.
    final it = _Stage();
    final own = it.draw(_with(meshes: <MeshNode>[it.room]));
    expect(own.left.y + own.right.y, 0.0, reason: 'back faces culled');
    final front = it.draw(
      _with(meshes: <MeshNode>[it.room], cullMode: CullMode.frontFace),
    );
    expect(front.left.y, greaterThan(1.0), reason: 'the far walls drawn');
    expect(front.right.y, greaterThan(1.0));
  });

  test('an override material draws every mesh in its own look', () {
    // Mutation: keep each mesh's material — the boxes stay red and blue.
    final it = _Stage();
    final drawn = it.draw(
      _with(layerMask: 3, overrideMaterial: _unlit(const LinearColor(1, 1, 1))),
    );
    for (final half in <Vector3>[drawn.left, drawn.right]) {
      expect(half.x, greaterThan(1.0));
      expect(half.y, closeTo(half.x, 1e-3), reason: 'white, not its own');
      expect(half.z, closeTo(half.x, 1e-3));
    }
  });
}
